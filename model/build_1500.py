"""Map the MNIST network onto the four processors of AK130-1500 and write
memory images, event vectors and expected results for the testbench."""
import sys, json
import numpy as np
from torchvision import datasets
import aknet
from qat import load_net

net, prefix, nimg = sys.argv[1], sys.argv[2], int(sys.argv[3])
layers, meta = load_net(net)
in_shape = tuple(meta['in_shape'])
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
X = (te.data.numpy() >> 4).astype(np.int64)
y = te.targets.numpy()

# software accuracy on a larger sample (bit-exact model is slow in Python)
NACC = int(sys.argv[4]) if len(sys.argv) > 4 else 500
hits = 0
stats = None
for i in range(NACC):
    idx, val, st = aknet.run(layers, in_shape, aknet.image_events(X[i]))
    hits += int(idx == y[i])
    stats = st['events'] if stats is None else [a + b for a, b in zip(stats, st['events'])]
print('golden accuracy on %d images: %.4f' % (NACC, hits / NACC))

# layer 1 is split over processors 0 and 1 (filters 0-3 / 4-7)
L1, L2, L3, L4 = layers
half = L1['w'].shape[0] // 2
a = dict(L1, w=L1['w'][:half], b=L1['b'][:half])
b = dict(L1, w=L1['w'][half:], b=L1['b'][half:], coff=half)
shp = aknet.shapes(layers, in_shape)
s2 = (shp[1][0], shp[1][1], shp[1][2])
s3 = (shp[2][0], shp[2][1], shp[2][2])
plan = [([a], in_shape), ([b], in_shape), ([L2], s2), ([L3, L4], s3)]
used = []
for i, (ls, shape) in enumerate(plan):
    mem, pots = aknet.compile_net(ls, shape, 512, 1024)
    used.append({'weight_words': len(mem), 'potentials': pots})
    open('%s_mem%d.hex' % (prefix, i), 'w').write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem) + '\n')
    open('%s_mem%d.vh' % (prefix, i), 'w').write('localparam NW%d = %d;\n' % (i, len(mem)))

vec, exp = [], []
for i in range(nimg):
    ev = aknet.image_events(X[i])
    idx, val, st = aknet.run(layers, in_shape, ev)
    vec += [aknet.ev_word(*e) for e in ev] + [aknet.ev_word(0, 0, 0, 0, 1)]
    exp.append((aknet.result_word(idx, val), int(y[i])))
open(prefix + '_vec.hex', 'w').write('\n'.join('%06x' % v for v in vec) + '\n')
open(prefix + '_exp.hex', 'w').write('\n'.join('%08x %x' % e for e in exp) + '\n')
open(prefix + '_tb.vh', 'w').write('localparam NVEC = %d;\nlocalparam NIMG = %d;\n' % (len(vec), nimg))
info = {'golden_accuracy': hits / NACC, 'golden_images': NACC, 'torch_test_acc': meta['torch_test_acc'],
        'avg_events_per_layer': [s / NACC for s in stats], 'memory': used}
print(json.dumps(info, indent=1))
json.dump(info, open(prefix + '_info.json', 'w'), indent=1)

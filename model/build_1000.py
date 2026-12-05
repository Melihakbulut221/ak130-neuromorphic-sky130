"""AK130-1000 demo: the convolution layers are trained offline, the
classifier is learned on the chip from a few labelled examples per class.
Writes memory images, the mailbox word stream and expected results."""
import sys, json
import numpy as np
from torchvision import datasets
import aknet
from qat import load_net

net, prefix = sys.argv[1], sys.argv[2]
SHOTS = int(sys.argv[3]) if len(sys.argv) > 3 else 10      # learning examples per class
NTEST = int(sys.argv[4]) if len(sys.argv) > 4 else 100
NPC = 4
layers, meta = load_net(net)
in_shape = tuple(meta['in_shape'])
tr = datasets.MNIST('/tmp/mnist', train=True, download=True)
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
Xtr, ytr = tr.data.numpy(), tr.targets.numpy()
Xte, yte = te.data.numpy(), te.targets.numpy()


def features(img8):
    """8-bit image -> 256 binary features (output events of the last conv layer)."""
    ev = aknet.image_events((img8 >> 4).astype(np.int64))
    shp = aknet.shapes(layers, in_shape)
    cur = ev
    for i, L in enumerate(layers):
        _, _, st = aknet.run([L], (shp[i][0], shp[i][1], shp[i][2]), cur)
        cur = st['out_events']
    a = np.zeros(256, dtype=np.int64)
    for (x, y, c, v) in cur:
        a[(y * 4 + x) * 16 + c] = 1
    return a


# learning set: SHOTS examples per class, interleaved 0,1,...,9,0,1,...
order = []
per = [np.where(ytr == c)[0] for c in range(10)]
MAXS = max(20, SHOTS)
for s in range(MAXS):
    order += [int(per[c][s]) for c in range(10)]
Ftr = np.array([features(Xtr[i]) for i in order])
Ltr = np.array([int(ytr[i]) for i in order])
NT_SWEEP = 1000
VAL0 = 1000                      # parameters are chosen on test images 1000..1999, reported on 0..999
Fte = np.array([features(Xte[i]) for i in range(NT_SWEEP)])
Fva = np.array([features(Xte[VAL0 + i]) for i in range(NT_SWEEP)])
med = int(np.median(Ftr.sum(1)))
print('active features per image: median %d, min %d, max %d' % (med, Ftr.sum(1).min(), Ftr.sum(1).max()))


def init_w(nw, seed=1):
    rng = np.random.RandomState(seed)
    W = np.zeros((10 * NPC, 256), dtype=np.int64)
    for j in range(len(W)):
        W[j, rng.choice(256, nw, replace=False)] = 1
    return W


def trial(shots, nw, comp, decay_frac, F, labels, nmin_frac=0.1):
    ln = aknet.Learner(init_w(nw), NPC, nw, max(1, int(nw * nmin_frac)), max(1, int(nw * decay_frac)), comp)
    for i in range(shots * 10):
        ln.learn(Ftr[i], int(Ltr[i]))
    hit = sum(int(ln.infer(F[i])[0] // NPC == labels[i]) for i in range(len(F)))
    return hit / len(F), ln


best, bestacc = None, -1
for nw in sorted({min(200, max(8, v)) for v in (med // 2, med, int(1.3 * med))}):
    for comp in (0, 4, 8, 15):
        for dec in (0.25, 0.5):
            acc, _ = trial(SHOTS, nw, comp, dec, Fva, yte[VAL0:VAL0 + NT_SWEEP])
            print('num_weights %3d  competition %2d  decay %.2f  validation accuracy %.3f' % (nw, comp, dec, acc), flush=True)
            if acc > bestacc:
                best, bestacc = (nw, comp, dec), acc
NW, COMP, DEC = best
sweep = {}
for shots in (1, 2, 5, 10, 20):
    acc, ln_ = trial(shots, NW, COMP, DEC, Fte, yte[:NT_SWEEP])
    sweep['shots%d' % shots] = acc
    print('chosen (num_weights %d, competition %d, decay %.2f): shots %2d -> test accuracy %.3f, %d neurons used'
          % (NW, COMP, DEC, shots, acc, int((ln_.cnt > 0).sum())), flush=True)

# ---- hardware images
L1, L2, L3 = layers
half = L1['w'].shape[0] // 2
a = dict(L1, w=L1['w'][:half], b=L1['b'][:half])
b = dict(L1, w=L1['w'][half:], b=L1['b'][half:], coff=half)
shp = aknet.shapes(layers, in_shape)
nmin, decay = max(1, int(NW * 0.1)), max(1, int(NW * DEC))
W0 = init_w(NW)
fc = dict(type='fc', wbits=1, shift=0, amax=0, w=W0.reshape(10 * NPC, 4, 4, 16), b=np.zeros(10 * NPC, dtype=np.int64),
          learn=dict(npc=NPC, nswap=NW, nmin=nmin, decay=decay, comp=COMP))
plan = [([a], in_shape), ([b], in_shape), ([L2, L3], shp[1][:3]), ([fc], (4, 4, 16))]
used = []
for i, (ls, shape) in enumerate(plan):
    mem, pots = aknet.compile_net(ls, tuple(shape), 512, 1024)
    used.append({'weight_words': len(mem), 'potentials': pots})
    open('%s_mem%d.hex' % (prefix, i), 'w').write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem) + '\n')
    open('%s_mem%d.vh' % (prefix, i), 'w').write('localparam NW%d = %d;\n' % (i, len(mem)))

# ---- frame stream: learning frames, then test frames
ln = aknet.Learner(W0, NPC, NW, nmin, decay, COMP)
words, exp = [], []
lastk = 0


def frame(img8, label, learn):
    flat = img8.reshape(-1)
    for i in range(0, len(flat), 3):
        px = [int(v) for v in flat[i:i + 3]]
        w = (1 << 28) | (len(px) << 24)
        for j, v in enumerate(px):
            w |= v << (8 * j)
        words.append(w)
    words.append((2 << 28) | (int(learn) << 8) | int(label))


for i in range(SHOTS * 10):
    frame(Xtr[order[i]], Ltr[i], True)
    (idx, val), g, k = ln.learn(Ftr[i], int(Ltr[i]))
    lastk = k
    exp.append((aknet.result_word(idx, val), k, int(Ltr[i])))
hits = 0
for i in range(NTEST):
    frame(Xte[i], 0, False)
    idx, val = ln.infer(Fte[i])
    hits += int(idx // NPC == yte[i])
    exp.append((aknet.result_word(idx, val), lastk, 0x100 | int(yte[i])))
open(prefix + '_mbox.hex', 'w').write('\n'.join('%08x' % w for w in words) + '\n')
open(prefix + '_exp.hex', 'w').write('\n'.join('%08x %x %x' % e for e in exp) + '\n')
open(prefix + '_tb.vh', 'w').write('localparam NMB = %d;\nlocalparam NFR = %d;\n' % (len(words), len(exp)))
info = {'shots_per_class': SHOTS, 'neurons_per_class': NPC, 'num_weights': NW, 'competition': COMP, 'decay': DEC,
        'accuracy_vs_shots_1000_images': sweep,
        'test_images': NTEST, 'golden_accuracy_after_learning': hits / NTEST,
        'neurons_that_learned': int((ln.cnt > 0).sum()),
        'extractor_torch_acc': meta['torch_test_acc'], 'memory': used}
print(json.dumps(info, indent=1))
json.dump(info, open(prefix + '_info.json', 'w'), indent=1)

"""Bit-serial spike expansion (SpikingBrain 2.0 style) on the AK130 networks:
how many kernel passes, weight reads and potential updates it costs compared
with the multi-bit events of the normal datapath. Software model only."""
import sys, json
import numpy as np
from torchvision import datasets
import aknet
from qat import load_net

net, n = sys.argv[1], int(sys.argv[2])
layers, meta = load_net(net)
in_shape = tuple(meta['in_shape'])
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
X = (te.data.numpy() >> 4).astype(np.int64)
nl = len(layers)
hist = np.zeros((nl, 16), dtype=np.int64)       # value histogram of the events entering each layer
upd = upd_b = 0
for i in range(n):
    chip = aknet.Chip(layers, in_shape)
    ev = aknet.image_events(X[i])
    # events entering every layer: rerun layer by layer through the model
    _, _, st = chip.frame(ev)
    upd += st['updates']; upd_b += st['updates_bits']
    # input-layer values and the per-layer output values
    for (_, _, _, v) in ev:
        hist[0, v] += 1
    # recompute intermediate activations with one-layer chips
    cur, shp = ev, in_shape
    for li, L in enumerate(layers[:-1]):
        _, _, s1 = aknet.Chip([L], shp).frame(cur)
        cur = s1['out_events']
        for (_, _, _, v) in cur:
            hist[li + 1, v] += 1
        sh = aknet.shapes([L], shp)[0]
        shp = (sh[3], sh[4], sh[5])
pc = np.array([bin(v).count('1') for v in range(16)])
out = {'images': n, 'layers': []}
for li in range(nl):
    h = hist[li]; ev = int(h.sum())
    bits = int((h * pc).sum())
    out['layers'].append({'layer': li, 'events': ev / n, 'spikes_bitserial': bits / n,
                          'avg_set_bits': bits / max(ev, 1),
                          'zero_bit_fraction_of_4bit_planes': 1 - bits / max(4 * ev, 1),
                          'value_hist': h.tolist()})
out['kernel_updates_multibit'] = upd / n
out['kernel_updates_bitserial'] = upd_b / n
out['update_ratio'] = upd_b / upd
print(json.dumps(out, indent=1))

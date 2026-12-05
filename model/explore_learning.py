"""Compare variants of the on-chip learning rule in software before changing the RTL."""
import sys, numpy as np
from torchvision import datasets
import aknet
from qat import load_net

layers, meta = load_net(sys.argv[1])
in_shape = tuple(meta['in_shape'])
tr = datasets.MNIST('/tmp/mnist', train=True, download=True)
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
Xtr, ytr, Xte, yte = tr.data.numpy(), tr.targets.numpy(), te.data.numpy(), te.targets.numpy()
W1, W2, W3 = [L['w'] for L in layers]


def features(img8):
    cur = aknet.image_events((img8 >> 4).astype(np.int64))
    shp = aknet.shapes(layers, in_shape)
    for i, L in enumerate(layers):
        cur = aknet.run([L], shp[i][:3], cur)[2]['out_events']
    a = np.zeros(256, dtype=np.int64)
    for (x, y, c, v) in cur:
        a[(y * 4 + x) * 16 + c] = 1
    return a


MAXS = 50
per = [np.where(ytr == c)[0] for c in range(10)]
order = [int(per[c][s]) for s in range(MAXS) for c in range(10)]
Ftr = np.array([features(Xtr[i]) for i in order]); Ltr = np.array([int(ytr[i]) for i in order])
NT = 1000
Fte = np.array([features(Xte[i]) for i in range(NT)]); Lte = yte[:NT]
med = int(np.median(Ftr.sum(1)))
print('median active', med, flush=True)


def run_rule(shots, npc, nw, comp, decay, nmin, select, seed=1, mask_unlearned=True):
    rng = np.random.RandomState(seed)
    N = 10 * npc
    W = np.zeros((N, 256), dtype=np.int64)
    for j in range(N):
        W[j, rng.choice(256, nw, replace=False)] = 1
    nswap = np.full(N, nw); cnt = np.zeros(N, dtype=np.int64)
    for i in range(shots * 10):
        a, lab = Ftr[i], Ltr[i]
        pot = W @ a
        grp = np.arange(lab * npc, (lab + 1) * npc)
        g = grp[np.argmax(pot[grp] - comp * cnt[grp])]
        add = np.where((W[g] == 0) & (a == 1))[0]; rem = np.where((W[g] == 1) & (a == 0))[0]
        k = min(len(add), len(rem), int(nswap[g]))
        if k:
            if select == 'first':
                off = rng.randint(8) * 32
                add = add[np.argsort((add - off) % 256)][:k]; rem = rem[np.argsort((rem - off) % 256)][:k]
            else:
                add = rng.choice(add, k, replace=False); rem = rng.choice(rem, k, replace=False)
            W[g, add] = 1; W[g, rem] = 0
        nswap[g] = max(nmin, nswap[g] - decay); cnt[g] += 1
    pot = Fte @ W.T
    if mask_unlearned:
        pot = np.where(cnt[None, :] > 0, pot, -1)
    return float(np.mean(np.argmax(pot, 1) // npc == Lte)), int((cnt > 0).sum())


def centroid(shots, binar=None):
    C = np.array([Ftr[:shots * 10][Ltr[:shots * 10] == c].mean(0) for c in range(10)])
    if binar:
        B = np.zeros_like(C)
        for c in range(10):
            B[c, np.argsort(-C[c])[:binar]] = 1
        C = B
        return float(np.mean(np.argmax(Fte @ C.T, 1) == Lte))
    d = ((Fte[:, None, :] - C[None]) ** 2).sum(2)
    return float(np.mean(np.argmin(d, 1) == Lte))


for shots in (1, 5, 10, 20, 50):
    print('shots %2d  nearest centroid %.3f  binarised centroid(top %d) %.3f' % (shots, centroid(shots), med, centroid(shots, med)), flush=True)
for select in ('first', 'random'):
    for npc in (1, 4):
        for nwf in (0.5, 1.0):
            for comp in (0, 8) if npc > 1 else (0,):
                for decay_f, nmin_f in ((0.5, 0.1), (0.25, 0.1), (0.25, 0.25), (0.1, 0.05), (0.0, 0.25), (0.0, 0.1)):
                    nw = max(8, int(med * nwf))
                    res = []
                    for shots in (1, 5, 10, 20, 50):
                        nsw0 = nw if decay_f else max(1, int(nw * nmin_f))
                        acc = np.mean([run_rule(shots, npc, nw, comp, int(nw * decay_f), max(1, int(nw * nmin_f)), select, seed)[0] for seed in (1, 2)])
                        res.append('%.3f' % acc)
                    print('select %-6s npc %d nw %3d comp %2d decay %.2f nmin %.2f : %s' % (select, npc, nw, comp, decay_f, nmin_f, ' '.join(res)), flush=True)

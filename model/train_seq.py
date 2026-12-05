"""Temporal demo: MNIST read row by row (28 time steps, one 28-pixel row per
step). Causal temporal convolutions + an integrating read-out, the kind of
network the temporal layers of Akida 2 / Pico (TENNs) are meant for.
Trains with quantisation in integer units and writes memory images and test
vectors for AK130-1500 (one layer per processor)."""
import sys, json
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F
from torchvision import datasets
from qat import ste
import aknet

torch.manual_seed(0); np.random.seed(0)
prefix = sys.argv[1]
EPOCHS = int(sys.argv[2]) if len(sys.argv) > 2 else 10
NSEQ = int(sys.argv[3]) if len(sys.argv) > 3 else 100
netfile = sys.argv[4] if len(sys.argv) > 4 else None

tr = datasets.MNIST('/tmp/mnist', train=True, download=True)
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
Xtr = (tr.data >> 4).float().unsqueeze(1); ytr = tr.targets      # [B, 1, time, x]
Xte = (te.data >> 4).float().unsqueeze(1); yte = te.targets


class TConv(nn.Module):
    """Causal temporal convolution over [B, C, time, x]: kernel T x K, stride 2 along x."""
    def __init__(self, cin, f, T, k=3, wbits=4, amax=15):
        super().__init__()
        self.T, self.k, self.wbits, self.amax, self.shift = T, k, wbits, amax, 0
        lim = 2 ** (wbits - 1)
        self.lo, self.hi = -lim, lim - 1
        self.w = nn.Parameter(torch.empty(f, cin, T, k).uniform_(-lim * 0.6, lim * 0.6))
        self.b = nn.Parameter(torch.zeros(f))

    def wq(self):
        return ste(self.w, torch.round(torch.clamp(self.w, self.lo, self.hi)))

    def pot(self, x):
        x = F.pad(x, (1, 1, self.T - 1, 0))
        return F.conv2d(x, self.wq(), None, (1, 2)) + ste(self.b, torch.round(self.b)).view(1, -1, 1, 1)

    def act(self, p):
        s = p / (2 ** self.shift)
        return ste(torch.clamp(s, 0, self.amax), torch.clamp(torch.floor(s), 0, self.amax))

    def calibrate(self, x):
        with torch.no_grad():
            p = self.pot(x)
            q = torch.quantile(p[p > 0][:200000], 0.99).item()
            self.shift = max(0, int(np.ceil(np.log2(max(q, 1) / (self.amax + 1)))))
            return self.act(p)

    def export(self):
        w = torch.round(torch.clamp(self.w, self.lo, self.hi)).detach().numpy().astype(np.int64)
        w = w[:, :, ::-1, :].copy()            # hardware tap k multiplies the input k frames ago
        f, c, T, k = w.shape
        return dict(type='conv', k=k, stride=2, pad=1, k1d=1, T=T, wbits=self.wbits, shift=self.shift,
                    amax=self.amax, w=w.reshape(f, c, T, 1, k),
                    b=torch.round(self.b).detach().numpy().astype(np.int64))


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.c1 = TConv(1, 12, T=4, wbits=8)
        self.c2 = TConv(12, 24, T=4)
        self.c3 = TConv(24, 16, T=2)
        self.fw = nn.Parameter(torch.empty(10, 64).uniform_(-4, 4))
        self.fb = nn.Parameter(torch.zeros(10))
        self.Tmp = 1.0

    def feats(self, x):
        a = self.c1.act(self.c1.pot(x))
        a = self.c2.act(self.c2.pot(a))
        a = self.c3.act(self.c3.pot(a))                    # [B, 16, time, 4]
        return a.permute(0, 2, 3, 1).reshape(a.shape[0], a.shape[2], -1)   # [B, time, x*16 + c]

    def forward(self, x):
        wq = ste(self.fw, torch.round(torch.clamp(self.fw, -8, 7)))
        # the read-out integrates over all time steps
        return self.feats(x).sum(1) @ wq.t() + ste(self.fb, torch.round(self.fb))


net = Net()
with torch.no_grad():
    xs = Xtr[:3000]
    a = net.c1.calibrate(xs); a = net.c2.calibrate(a); a = net.c3.calibrate(a)
    net.Tmp = float(net(xs).std())
print('shifts', net.c1.shift, net.c2.shift, net.c3.shift, 'T', net.Tmp, flush=True)
groups = []
for l in (net.c1, net.c2, net.c3):
    groups.append({'params': [l.w], 'lr': 0.006 * 2 ** (l.wbits - 1)})
    groups.append({'params': [l.b], 'lr': 0.02 * 2 ** l.shift * 4})
groups.append({'params': [net.fw], 'lr': 0.006 * 8})
groups.append({'params': [net.fb], 'lr': 0.02 * net.Tmp})
opt = torch.optim.Adam(groups)
steps = EPOCHS * (len(Xtr) // 128)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, [g['lr'] for g in groups], total_steps=steps, pct_start=0.15)
for ep in range(EPOCHS):
    idx = torch.randperm(len(Xtr))
    for i in range(0, len(idx) - 127, 128):
        b = idx[i:i + 128]
        x = torch.roll(Xtr[b], int(np.random.randint(-2, 3)), 3)
        loss = F.cross_entropy(net(x) / net.Tmp, ytr[b])
        opt.zero_grad(); loss.backward(); opt.step(); sched.step()
    with torch.no_grad():
        acc = (net(Xte).argmax(1) == yte).float().mean().item()
    print(f'epoch {ep + 1} loss {loss.item():.3f} test acc {acc:.4f}', flush=True)

fcw = torch.round(torch.clamp(net.fw, -8, 7)).detach().numpy().astype(np.int64)
layers = [net.c1.export(), net.c2.export(), net.c3.export(),
          dict(type='fc', wbits=4, shift=0, amax=0, keep=1, w=fcw.reshape(10, 1, 4, 16),
               b=torch.round(net.fb).detach().numpy().astype(np.int64))]
in_shape = (1, 28, 1)
shp = aknet.shapes(layers, in_shape)
used = []
for i, L in enumerate(layers):
    mem, pots = aknet.compile_net([L], shp[i][:3], 512, 1024)
    used.append({'weight_words': len(mem), 'potentials': pots})
    open('%s_mem%d.hex' % (prefix, i), 'w').write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem) + '\n')
    open('%s_mem%d.vh' % (prefix, i), 'w').write('localparam NW%d = %d;\n' % (i, len(mem)))

X = (te.data.numpy() >> 4).astype(np.int64)
vec, exp, hits, nev = [], [], 0, 0
chip = aknet.Chip(layers, in_shape)
for n in range(NSEQ):
    chip.reset()
    for t in range(28):
        ev = [(x, 0, 0, int(X[n, t, x])) for x in range(28) if X[n, t, x]]
        idx, val, st = chip.frame(ev)
        nev += sum(st['events'])
        vec += [aknet.ev_word(*e) for e in ev] + [aknet.ev_word(0, 0, 0, 0, 1)]
        exp.append((aknet.result_word(idx, val), (0x100 if t == 27 else 0) | int(yte[n])))
    hits += int(idx == int(yte[n]))
open(prefix + '_vec.hex', 'w').write('\n'.join('%06x' % v for v in vec) + '\n')
open(prefix + '_exp.hex', 'w').write('\n'.join('%08x %x' % e for e in exp) + '\n')
open(prefix + '_tb.vh', 'w').write('localparam NVEC = %d;\nlocalparam NSEQ = %d;\n' % (len(vec), NSEQ))
info = {'torch_test_acc': acc, 'golden_accuracy': hits / NSEQ, 'sequences': NSEQ,
        'avg_events_per_sequence': nev / NSEQ, 'memory': used}
print(json.dumps(info, indent=1))
json.dump(info, open(prefix + '_info.json', 'w'), indent=1)
assert abs(hits / NSEQ - (net(Xte[:NSEQ]).argmax(1) == yte[:NSEQ]).float().mean().item()) < 1e-6, 'golden != torch'

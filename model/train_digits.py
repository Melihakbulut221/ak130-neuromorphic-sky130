"""Train the AK130-Pico demo network (8x8 digits, 4-bit pixels) with
quantisation-aware training directly in integer units, then export the
memory image and test vectors."""
import json, sys
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F
from sklearn.datasets import load_digits
import aknet

torch.manual_seed(0); np.random.seed(0)
out = sys.argv[1] if len(sys.argv) > 1 else 'build/pico'

d = load_digits()
X = np.clip(d.images, 0, 15).astype(np.int64)          # [N, 8, 8] 0..15
y = d.target
perm = np.random.permutation(len(X))
ntest = 360
te, tr = perm[:ntest], perm[ntest:]
Xtr = torch.tensor(X[tr], dtype=torch.float32).unsqueeze(1)
ytr = torch.tensor(y[tr])
Xte = torch.tensor(X[te], dtype=torch.float32).unsqueeze(1)
yte = torch.tensor(y[te])


def ste(x, q):
    return x + (q - x).detach()


class QLayer(nn.Module):
    def __init__(self, kind, cin, f, k=1, stride=1, pad=0, wbits=4, amax=15, fan_hw=1):
        super().__init__()
        self.kind, self.k, self.stride, self.pad = kind, k, stride, pad
        self.wbits, self.amax, self.shift = wbits, amax, 0
        lim = 2 ** (wbits - 1)
        shape = (f, cin, k, k) if kind == 'conv' else (f, fan_hw * cin)
        self.w = nn.Parameter(torch.empty(shape).uniform_(-lim * 0.6, lim * 0.6))
        self.b = nn.Parameter(torch.zeros(f))
        self.lo, self.hi = -lim, lim - 1

    def wq(self):
        return ste(self.w, torch.round(torch.clamp(self.w, self.lo, self.hi)))

    def pot(self, x):
        bq = ste(self.b, torch.round(self.b))
        if self.kind == 'conv':
            return F.conv2d(x, self.wq(), None, self.stride, self.pad) + bq.view(1, -1, 1, 1)
        return F.linear(x, self.wq()) + bq

    def act(self, p):
        s = p / (2 ** self.shift)
        return ste(torch.clamp(s, 0, self.amax), torch.clamp(torch.floor(s), 0, self.amax))


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.c1 = QLayer('conv', 1, 6, k=3, stride=2, pad=1, wbits=4, amax=15)
        self.f1 = QLayer('fc', 6, 10, wbits=4, amax=0, fan_hw=16)
        self.T = 1.0

    def feats(self, x):
        a = self.c1.act(self.c1.pot(x))                 # [B, 6, 4, 4]
        return a.permute(0, 2, 3, 1).reshape(len(x), -1)  # y, x, c order

    def forward(self, x):
        return self.f1.pot(self.feats(x))


net = Net()
with torch.no_grad():                                   # calibrate shift and temperature
    p = net.c1.pot(Xtr)
    q = torch.quantile(p[p > 0], 0.99).item()
    net.c1.shift = max(0, int(np.ceil(np.log2(q / 16))))
    net.T = float(net(Xtr).std())
print('shift', net.c1.shift, 'T', net.T)

opt = torch.optim.Adam([{'params': [net.c1.w, net.f1.w], 'lr': 0.05},
                        {'params': [net.c1.b, net.f1.b], 'lr': 0.5}])
EPOCHS = 150
sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, EPOCHS)
for ep in range(EPOCHS):
    idx = torch.randperm(len(Xtr))
    for i in range(0, len(idx), 64):
        b = idx[i:i + 64]
        loss = F.cross_entropy(net(Xtr[b]) / net.T, ytr[b])
        opt.zero_grad(); loss.backward(); opt.step()
    sched.step()
    if ep % 10 == 9:
        with torch.no_grad():
            acc = (net(Xte).argmax(1) == yte).float().mean().item()
        print(f'epoch {ep + 1} loss {loss.item():.3f} test acc {acc:.4f}')


def q(l):
    return torch.round(torch.clamp(l.w, l.lo, l.hi)).detach().numpy().astype(np.int64)


layers = [
    dict(type='conv', k=3, stride=2, pad=1, wbits=4, shift=net.c1.shift, amax=15,
         w=q(net.c1), b=torch.round(net.c1.b).detach().numpy().astype(np.int64)),
    dict(type='fc', wbits=4, shift=0, amax=0,
         w=q(net.f1).reshape(10, 4, 4, 6),
         b=torch.round(net.f1.b).detach().numpy().astype(np.int64)),
]
info = aknet.export(out, layers, (8, 8, 1), X[te], y[te], wa_words=256, pa_words=128)
with torch.no_grad():
    info['torch_test_acc'] = (net(Xte).argmax(1) == yte).float().mean().item()
print(json.dumps(info, indent=1))
json.dump(info, open(out + '_info.json', 'w'), indent=1)
assert abs(info['accuracy'] - info['torch_test_acc']) < 1e-6, 'golden model != torch'

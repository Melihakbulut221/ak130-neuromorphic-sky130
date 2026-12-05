"""Train the AK130-1500 demo network: MNIST 28x28, 4-bit pixels.
conv3x3/2 x8 -> conv3x3/2 x16 -> conv3x3/2 x16 -> fc10 (2-bit weights)."""
import sys, json
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F
from torchvision import datasets
from qat import QLayer, flat_hwc, save_net

torch.manual_seed(0); np.random.seed(0)
out = sys.argv[1] if len(sys.argv) > 1 else '../nets/mnist.json'
EPOCHS = int(sys.argv[2]) if len(sys.argv) > 2 else 12
LEARN = len(sys.argv) > 3 and sys.argv[3] == 'learn'   # feature extractor for on-chip learning

tr = datasets.MNIST('/tmp/mnist', train=True, download=True)
te = datasets.MNIST('/tmp/mnist', train=False, download=True)
Xtr = (tr.data >> 4).float().unsqueeze(1); ytr = tr.targets
Xte = (te.data >> 4).float().unsqueeze(1); yte = te.targets


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.c1 = QLayer('conv', 1, 8, k=3, stride=2, pad=1)
        f2 = 15 if LEARN else 16
        self.c2 = QLayer('conv', 8, f2, k=3, stride=2, pad=1)
        self.c3 = QLayer('conv', f2, 16, k=3, stride=2, pad=1, amax=1 if LEARN else 15)
        self.f1 = QLayer('fc', 16, 10, wbits=2, amax=0, fan_hw=16)
        self.T = 1.0

    def forward(self, x):
        a = self.c1.act(self.c1.pot(x))
        a = self.c2.act(self.c2.pot(a))
        a = self.c3.act(self.c3.pot(a))
        self.a3 = a
        return self.f1.pot(flat_hwc(a))


net = Net()
with torch.no_grad():
    xs = Xtr[:4000]
    a = net.c1.calibrate(xs); a = net.c2.calibrate(a); a = net.c3.calibrate(a)
    net.T = float(net.f1.pot(flat_hwc(a)).std())
print('shifts', net.c1.shift, net.c2.shift, net.c3.shift, 'T', net.T)

groups = []
for l in (net.c1, net.c2, net.c3, net.f1):
    lim = 2 ** (l.wbits - 1)
    groups.append({'params': [l.w], 'lr': 0.006 * lim})
    groups.append({'params': [l.b], 'lr': 0.02 * (net.T if l is net.f1 else 2 ** l.shift * 4)})
opt = torch.optim.Adam(groups)
steps = EPOCHS * (len(Xtr) // 128)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, [g['lr'] for g in groups], total_steps=steps, pct_start=0.15)
for ep in range(EPOCHS):
    idx = torch.randperm(len(Xtr))
    for i in range(0, len(idx) - 127, 128):
        b = idx[i:i + 128]
        x = Xtr[b]
        # small random shifts as augmentation
        dx, dy = np.random.randint(-2, 3, 2)
        x = torch.roll(x, (int(dy), int(dx)), (2, 3))
        loss = F.cross_entropy(net(x) / net.T, ytr[b])
        if LEARN:   # on-chip learning needs sparse binary features: about 20 % active, every channel used
            loss = loss + 20.0 * ((net.a3.mean((0, 2, 3)) - 0.2) ** 2).mean()
        opt.zero_grad(); loss.backward(); opt.step(); sched.step()
    with torch.no_grad():
        acc = (net(Xte).argmax(1) == yte).float().mean().item()
    if LEARN:
        print('active fraction %.3f' % net.a3.mean().item())
    print(f'epoch {ep + 1} loss {loss.item():.3f} test acc {acc:.4f}', flush=True)

layers = [net.c1.export(), net.c2.export(), net.c3.export(), net.f1.export(hwc=(4, 4, 16))]
if LEARN:
    layers = layers[:3]          # the classifier is learned on the chip
save_net(out, layers, {'dataset': 'mnist', 'in_shape': [28, 28, 1], 'torch_test_acc': acc, 'epochs': EPOCHS})
print('saved', out)

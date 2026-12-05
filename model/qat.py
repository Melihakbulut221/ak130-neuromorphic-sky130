"""Quantisation-aware training in the integer units of the AK130 hardware."""
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F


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

    def calibrate(self, x):
        with torch.no_grad():
            p = self.pot(x)
            q = torch.quantile(p[p > 0][:200000], 0.99).item()
            self.shift = max(0, int(np.ceil(np.log2(max(q, 1) / (self.amax + 1)))))
            return self.act(p)

    def export(self, hwc=None):
        w = torch.round(torch.clamp(self.w, self.lo, self.hi)).detach().numpy().astype(np.int64)
        if self.kind == 'fc' and hwc is not None:
            w = w.reshape(w.shape[0], *hwc)
        d = dict(type=self.kind, wbits=self.wbits, shift=self.shift, amax=self.amax, w=w,
                 b=torch.round(self.b).detach().numpy().astype(np.int64))
        if self.kind == 'conv':
            d.update(k=self.k, stride=self.stride, pad=self.pad)
        return d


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


def flat_hwc(a):
    """[B, C, H, W] -> [B, H*W*C] in the order the hardware numbers fc inputs."""
    return a.permute(0, 2, 3, 1).reshape(len(a), -1)


def save_net(path, layers, meta):
    import json
    out = [{k: (v.tolist() if hasattr(v, 'tolist') else v) for k, v in L.items()} for L in layers]
    json.dump({'layers': out, 'meta': meta}, open(path, 'w'))


def load_net(path):
    import json
    d = json.load(open(path))
    for L in d['layers']:
        L['w'] = np.array(L['w'], dtype=np.int64)
        L['b'] = np.array(L['b'], dtype=np.int64)
    return d['layers'], d['meta']

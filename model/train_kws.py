"""Keyword spotting on AK130-Pico: Google Speech Commands v0.02, four keywords
(yes, no, stop, go) + "other". The host computes 16 log-mel bands every 20 ms
(4 bits each) and sends one frame of events per step; the chip runs two
temporal convolution layers and an integrating read-out, all three layers on
its single processor, and gives its decision after 50 frames (1 s)."""
import sys, os, json, tarfile, urllib.request, wave, io
import numpy as np
import torch, torch.nn as nn, torch.nn.functional as F
from qat import ste, TConv
import aknet

torch.manual_seed(0); np.random.seed(0)
prefix = sys.argv[1]
EPOCHS = int(sys.argv[2]) if len(sys.argv) > 2 else 30
NSEQ = int(sys.argv[3]) if len(sys.argv) > 3 else 100
KEYS = ['yes', 'no', 'stop', 'go']
OTHER = ['up', 'down', 'left', 'right', 'on', 'off']
NB, NFR, HOP, NFFT = 16, 50, 320, 512
URL = 'http://download.tensorflow.org/data/speech_commands_v0.02.tar.gz'
cache = '/tmp/kws_feats.npz'


def mel_fb():
    def hz2mel(f): return 2595 * np.log10(1 + f / 700)
    def mel2hz(m): return 700 * (10 ** (m / 2595) - 1)
    pts = mel2hz(np.linspace(hz2mel(100), hz2mel(7000), NB + 2))
    bins = pts / 16000 * NFFT
    fb = np.zeros((NB, NFFT // 2 + 1), dtype=np.float32)
    k = np.arange(NFFT // 2 + 1)
    for i in range(NB):
        l, c, r = bins[i], bins[i + 1], bins[i + 2]
        fb[i] = np.maximum(0, np.minimum((k - l) / (c - l), (r - k) / (r - c)))
    return torch.tensor(fb)


if not os.path.exists(cache):
    print('downloading', URL, flush=True)
    urllib.request.urlretrieve(URL, '/tmp/sc.tar.gz')
    wavs, labs, names = [], [], []
    test_list = val_list = None
    rng = np.random.RandomState(0)
    with tarfile.open('/tmp/sc.tar.gz') as tf:
        for m in tf:
            n = m.name.lstrip('./')
            if n in ('testing_list.txt', 'validation_list.txt'):
                s = set(tf.extractfile(m).read().decode().split())
                if n.startswith('test'): test_list = s
                else: val_list = s
                continue
            d = n.split('/')[0]
            if not n.endswith('.wav') or d not in KEYS + OTHER:
                continue
            if d in OTHER and rng.rand() > 4.0 / len(OTHER) / 4 * 1.0:
                continue
            w = wave.open(io.BytesIO(tf.extractfile(m).read()))
            x = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768
            buf = np.zeros(16000, dtype=np.float32); buf[:min(16000, len(x))] = x[:16000]
            wavs.append(buf); labs.append(KEYS.index(d) if d in KEYS else len(KEYS)); names.append(n)
    os.remove('/tmp/sc.tar.gz')
    X = torch.tensor(np.stack(wavs))
    fb = mel_fb()
    feats = []
    for i in range(0, len(X), 2000):
        S = torch.stft(X[i:i + 2000], NFFT, HOP, window=torch.hann_window(NFFT), center=True, return_complex=True).abs() ** 2
        feats.append(10 * torch.log10(torch.einsum('mf,bft->btm', fb, S)[:, :NFR] + 1e-10))
    feats = torch.cat(feats).numpy()                              # [B, 50, 16] dB
    split = np.array([2 if n in test_list else 1 if n in val_list else 0 for n in names])
    np.savez(cache, feats=feats, labs=np.array(labs), split=split)
d = np.load(cache)
feats, labs, split = d['feats'], d['labs'], d['split']
# fixed 4-bit scale: 0 below the floor, 3 dB per step
FLOOR = float(np.percentile(feats[split == 0], 45))
STEP = 3.0
Q = np.clip(np.floor((feats - FLOOR) / STEP) + 1, 0, 15).astype(np.int64)
print('clips', len(Q), 'per class', np.bincount(labs).tolist(), 'floor %.1f dB' % FLOOR,
      'active bins %.1f%%' % (100 * (Q > 0).mean()), flush=True)
Xtr = torch.tensor(Q[split == 0]).float().unsqueeze(1); ytr = torch.tensor(labs[split == 0])
Xva = torch.tensor(Q[split == 1]).float().unsqueeze(1); yva = torch.tensor(labs[split == 1])
Xte = torch.tensor(Q[split == 2]).float().unsqueeze(1); yte = torch.tensor(labs[split == 2])
NC = len(KEYS) + 1


class Net(nn.Module):
    def __init__(self):
        super().__init__()
        self.c1 = TConv(1, 6, T=4, wbits=4, amax=7)
        self.c2 = TConv(6, 16, T=4, wbits=2, amax=3)
        self.fw = nn.Parameter(torch.empty(NC, 64).uniform_(-4, 4))
        self.fb = nn.Parameter(torch.zeros(NC))
        self.Tmp = 1.0

    def feats(self, x):
        a = self.c1.act(self.c1.pot(x))
        a = self.c2.act(self.c2.pot(a))                    # [B, 16, time, 4]
        return a.permute(0, 2, 3, 1).reshape(a.shape[0], a.shape[2], -1)

    def forward(self, x):
        wq = ste(self.fw, torch.round(torch.clamp(self.fw, -8, 7)))
        return self.feats(x).sum(1) @ wq.t() + ste(self.fb, torch.round(self.fb))


net = Net()
with torch.no_grad():
    xs = Xtr[:3000]
    a = net.c1.calibrate(xs); a = net.c2.calibrate(a)
    net.Tmp = float(net(xs).std())
print('shifts', net.c1.shift, net.c2.shift, 'T', net.Tmp, flush=True)
groups = []
for l in (net.c1, net.c2):
    groups.append({'params': [l.w], 'lr': 0.006 * 2 ** (l.wbits - 1)})
    groups.append({'params': [l.b], 'lr': 0.02 * 2 ** l.shift * 4})
groups.append({'params': [net.fw], 'lr': 0.006 * 8})
groups.append({'params': [net.fb], 'lr': 0.02 * net.Tmp})
opt = torch.optim.Adam(groups)
steps = EPOCHS * (len(Xtr) // 128)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, [g['lr'] for g in groups], total_steps=steps, pct_start=0.15)
best, best_state = 0, None
for ep in range(EPOCHS):
    idx = torch.randperm(len(Xtr))
    for i in range(0, len(idx) - 127, 128):
        b = idx[i:i + 128]
        x = torch.roll(Xtr[b], int(np.random.randint(-4, 5)), 2)       # shift in time
        loss = F.cross_entropy(net(x) / net.Tmp, ytr[b])
        opt.zero_grad(); loss.backward(); opt.step(); sched.step()
    with torch.no_grad():
        va = (net(Xva).argmax(1) == yva).float().mean().item()
    if va >= best:
        best, best_state = va, {k: v.clone() for k, v in net.state_dict().items()}
    if ep % 5 == 4 or ep == EPOCHS - 1:
        print(f'epoch {ep + 1} loss {loss.item():.3f} validation acc {va:.4f}', flush=True)
net.load_state_dict(best_state)
with torch.no_grad():
    pred = net(Xte).argmax(1)
    acc = (pred == yte).float().mean().item()
    conf = np.zeros((NC, NC), dtype=int)
    for t, p in zip(yte.tolist(), pred.tolist()):
        conf[t, p] += 1
print('test accuracy %.4f (validation %.4f)' % (acc, best))
print('confusion (rows true: %s other)\n%s' % (' '.join(KEYS), conf))

fcw = torch.round(torch.clamp(net.fw, -8, 7)).detach().numpy().astype(np.int64)
layers = [net.c1.export(), net.c2.export(),
          dict(type='fc', wbits=4, shift=0, amax=0, keep=1, w=fcw.reshape(NC, 1, 4, 16),
               b=torch.round(net.fb).detach().numpy().astype(np.int64))]
in_shape = (1, NB, 1)
mem, pots = aknet.compile_net(layers, in_shape, 256, 512)
open(prefix + '_mem.hex', 'w').write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem) + '\n')
Xq = Q[split == 2]; yq = labs[split == 2]
vec, exp, hits, nev, nin = [], [], 0, 0, 0
chip = aknet.Chip(layers, in_shape)
for n in range(NSEQ):
    chip.reset()
    for t in range(NFR):
        ev = [(x, 0, 0, int(Xq[n, t, x])) for x in range(NB) if Xq[n, t, x]]
        idx, val, st = chip.frame(ev)
        nev += sum(st['events']); nin += len(ev)
        vec += [aknet.ev_word(*e) for e in ev] + [aknet.ev_word(0, 0, 0, 0, 1)]
        exp.append((aknet.result_word(idx, val), (0x100 if t == NFR - 1 else 0) | int(yq[n])))
    hits += int(idx == int(yq[n]))
open(prefix + '_vec.hex', 'w').write('\n'.join('%06x' % v for v in vec) + '\n')
open(prefix + '_exp.hex', 'w').write('\n'.join('%08x %x' % e for e in exp) + '\n')
open(prefix + '_tb.vh', 'w').write('localparam NWORDS = %d;\nlocalparam NVEC = %d;\nlocalparam NSEQ = %d;\nlocalparam NFRM = %d;\nlocalparam NLAYERS = %d;\n'
                                   % (len(mem), len(vec), NSEQ, NFR, len(layers)))
info = {'torch_test_acc': acc, 'validation_acc': best, 'test_clips': int(len(yq)), 'golden_accuracy_first_clips': hits / NSEQ,
        'sequences': NSEQ, 'avg_input_events_per_clip': nin / NSEQ, 'avg_events_per_clip_all_layers': nev / NSEQ,
        'weight_words': len(mem), 'potentials': pots, 'classes': KEYS + ['other'], 'confusion': conf.tolist()}
print(json.dumps(info, indent=1))
json.dump(info, open(prefix + '_info.json', 'w'), indent=1)
assert abs(hits / NSEQ - (pred[:NSEQ] == yte[:NSEQ]).float().mean().item()) < 1e-6, 'golden != torch'

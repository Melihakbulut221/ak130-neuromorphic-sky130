"""Bit-exact software model of the AK130 neural processor and its memory compiler.

A network is a list of layer dicts:
  type 'conv' | 'fc', k, stride, pad, wbits (1/2/4/8), shift, amax,
  optional: T (temporal taps 1/2/4/8), k1d (kernel K wide, 1 high), coff, learn
  w : int array  conv [F, C, (T,) KH, KW]   fc [F, Hin, Win, Cin(, T)]
  b : int array [F]
"""
import numpy as np

WMODE = {1: 0, 2: 1, 4: 2, 8: 3}


def geom(L):
    """(T, KH, KW, pad_y, pad_x, stride) of a layer."""
    T = L.get('T', 1)
    if L['type'] == 'fc':
        return T, 1, 1, 0, 0, 1
    k = L['k']
    return T, (1 if L.get('k1d') else k), k, (0 if L.get('k1d') else L['pad']), L['pad'], L['stride']


def shapes(layers, in_shape):
    """in_shape = (H, W, C). Returns per-layer (Hin, Win, Cin, Hout, Wout, F)."""
    h, w, c = in_shape
    out = []
    for L in layers:
        f = L['w'].shape[0]
        if L['type'] == 'conv':
            T, kh, kw, py, px, s = geom(L)
            ho = (h + 2 * py - kh) // s + 1
            wo = (w + 2 * px - kw) // s + 1
        else:
            ho = wo = 1
        out.append((h, w, c, ho, wo, f))
        h, w, c = ho, wo, f
    return out


def norm_w(L, hin, win, cin):
    """Weights as [F, slots, T, KH, KW] (conv: slots = C; fc: slots = Hin*Win*Cin)."""
    T, kh, kw, _, _, _ = geom(L)
    w = np.asarray(L['w'])
    f = w.shape[0]
    if L['type'] == 'conv':
        return w.reshape(f, cin, T, kh, kw)
    return w.reshape(f, hin * win * cin, T, 1, 1)


def compile_net(layers, in_shape, wa_words, pa_words):
    """Returns the weight-memory image (list of 32-bit words)."""
    shp = shapes(layers, in_shape)
    mem = [0] * (8 * len(layers))
    pbase = 0
    for i, (L, (hin, win, cin, ho, wo, f)) in enumerate(zip(layers, shp)):
        fc = L['type'] == 'fc'
        T, kh, kw, py, px, s = geom(L)
        k = 1 if fc else L['k']
        s2 = int(s == 2)
        wb = L['wbits']
        per = 32 // wb
        flat = norm_w(L, hin, win, cin).reshape(f, -1)     # slot, kt, ky, kx
        fstride = flat.shape[1]
        pstride = 1 if fc else ho * wo
        tstride = f * pstride
        wbase = len(mem)
        allw = flat.reshape(-1)
        nwords = (len(allw) + per - 1) // per
        words = [0] * nwords
        mask = (1 << wb) - 1
        for n, v in enumerate(allw):
            v = int(v)
            if wb == 1:
                assert v in (0, 1)
            else:
                assert -(1 << (wb - 1)) <= v < (1 << (wb - 1))
            words[n // per] |= (v & mask) << ((n % per) * wb)
        mem += words
        bbase = len(mem)
        ns = L['learn']['nswap'] if L.get('learn') else 0
        mem += [(int(b) & 0xFFFF) | (ns << 16) for b in L['b']]
        assert all(-32768 <= int(b) <= 32767 for b in L['b'])
        tlog = {1: 0, 2: 1, 4: 2, 8: 3}[T]
        w0 = (int(fc) | (k << 1) | (px << 4) | (s2 << 6) | (WMODE[wb] << 7)
              | (L['shift'] << 9) | (L['amax'] << 13) | (int(bool(L.get('k1d'))) << 17)
              | (win << 18) | (hin << 24) | (tlog << 30))
        w1 = cin | (f << 9) | (wo << 18) | (ho << 24)
        w2 = fstride | (pstride << 16)
        w3 = wbase | (bbase << 16)
        w4 = pbase | (L.get('coff', 0) << 16)
        assert fstride < 65536 and pstride < 4096
        lr = L.get('learn')
        w5 = (lr['npc'] | (lr['nmin'] << 8) | (lr['decay'] << 16) | ((fstride // 32) << 24) | (lr.get('comp', 0) << 28)) if lr else 0
        mem[8 * i:8 * i + 7] = [w0, w1, w2, w3, w4, w5, tstride | (int(bool(L.get('keep'))) << 16)]
        pbase += tstride * T
    assert len(mem) <= wa_words, f'weight memory {len(mem)} > {wa_words} words'
    assert pbase <= pa_words, f'potential memory {pbase} > {pa_words}'
    return mem, pbase


class Chip:
    """Frame-by-frame model with state (temporal planes). Mirrors the hardware
    order: accumulate, then scan f, y, x."""

    def __init__(self, layers, in_shape):
        self.layers, self.shp = layers, shapes(layers, in_shape)
        self.reset()

    def reset(self):
        self.tc = 0
        self.pot = [np.zeros((geom(L)[0], f, ho, wo), dtype=np.int64)
                    for L, (_, _, _, ho, wo, f) in zip(self.layers, self.shp)]

    def frame(self, events):
        stats = {'events': [len(events)], 'updates': 0, 'updates_bits': 0}
        win = (0, 0)
        for li, (L, (hin, win_, cin, ho, wo, f)) in enumerate(zip(self.layers, self.shp)):
            T, kh, kw, py, px, s = geom(L)
            w = norm_w(L, hin, win_, cin)
            pot = self.pot[li]
            fc = L['type'] == 'fc'
            for (x, y, c, v) in events:
                slot = (y * win_ + x) * cin + c if fc else c
                for kt in range(T):
                    pl = (self.tc + kt) % T
                    if fc:
                        pot[pl, :, 0, 0] += v * w[:, slot, kt, 0, 0]
                        stats['updates'] += f
                        stats['updates_bits'] += f * bin(v).count('1')
                        continue
                    for ky in range(kh):
                        ty = y + py - ky
                        if ty < 0 or ty % s or ty // s >= ho:
                            continue
                        for kx in range(kw):
                            tx = x + px - kx
                            if tx < 0 or tx % s or tx // s >= wo:
                                continue
                            pot[pl, :, ty // s, tx // s] += v * w[:, slot, kt, ky, kx]
                            stats['updates'] += f
                            stats['updates_bits'] += f * bin(v).count('1')
            assert pot.max() <= 32767 and pot.min() >= -32768, 'potential overflow'
            pl = self.tc % T
            tot = pot[pl] + np.asarray(L['b'], dtype=np.int64).reshape(f, 1, 1)
            if not L.get('keep'):
                pot[pl] = 0
            act = np.minimum(np.maximum(tot, 0) >> L['shift'], L['amax'])
            flat = tot.reshape(-1)
            wi = int(np.argmax(flat))              # first maximum, scan order
            win = (wi // (ho * wo), int(flat[wi]))
            coff = L.get('coff', 0)
            events = [(x, y, c + coff, int(act[c, y, x]))
                      for c in range(f) for y in range(ho) for x in range(wo) if act[c, y, x]]
            stats['events'].append(len(events))
        stats['out_events'] = events
        self.tc += 1
        return win[0], win[1], stats


def run(layers, in_shape, events):
    """One frame on a freshly reset chip."""
    return Chip(layers, in_shape).frame(events)


def image_events(img):
    """img: int array [H, W] or [H, W, C] with values 0..15 -> events, row-major."""
    if img.ndim == 2:
        img = img[:, :, None]
    ev = []
    h, w, c = img.shape
    for y in range(h):
        for x in range(w):
            for ch in range(c):
                if img[y, x, ch]:
                    ev.append((x, y, ch, int(img[y, x, ch])))
    return ev


def ev_word(x, y, c, v, eof=0):
    return (eof << 22) | (c << 14) | (y << 9) | (x << 4) | v


def result_word(idx, val):
    return ((val & 0x1FFFF) << 15) | idx


def export(prefix, layers, in_shape, images, labels, wa_words, pa_words):
    """Write memory image, event vectors, expected results and TB parameters."""
    mem, pots = compile_net(layers, in_shape, wa_words, pa_words)
    with open(prefix + '_mem.hex', 'w') as fh:
        fh.write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem) + '\n')
    vec, exp, correct, tot_ev, tot_upd = [], [], 0, 0, 0
    layer_ev = None
    for img, lab in zip(images, labels):
        ev = image_events(img)
        idx, val, st = run(layers, in_shape, ev)
        vec += [ev_word(*e) for e in ev] + [ev_word(0, 0, 0, 0, 1)]
        exp.append((result_word(idx, val), int(lab)))
        correct += int(idx == lab)
        tot_upd += st['updates']
        layer_ev = st['events'] if layer_ev is None else [a + b for a, b in zip(layer_ev, st['events'])]
    with open(prefix + '_vec.hex', 'w') as fh:
        fh.write('\n'.join('%06x' % v for v in vec) + '\n')
    with open(prefix + '_exp.hex', 'w') as fh:
        fh.write('\n'.join('%08x %x' % e for e in exp) + '\n')
    with open(prefix + '_tb.vh', 'w') as fh:
        fh.write('localparam NWORDS = %d;\nlocalparam NVEC = %d;\nlocalparam NIMG = %d;\n'
                 'localparam NLAYERS = %d;\n' % (len(mem), len(vec), len(images), len(layers)))
    n = len(images)
    info = {'mem_words': len(mem), 'potentials': pots, 'images': n,
            'accuracy': correct / n, 'avg_events_per_layer': [e / n for e in layer_ev],
            'avg_updates': tot_upd / n}
    return info


# ---------------------------------------------------------------- learning
class Learner:
    """Bit-exact model of ak_learn + the learning-related part of ak_scan.
    W: [N, NIN] 0/1 weights of the learning layer."""

    def __init__(self, W, npc, nswap, nmin, decay, comp):
        self.W = W.copy().astype(np.int64)
        n = len(W)
        self.npc, self.nmin, self.decay, self.comp = npc, nmin, decay, comp
        self.nswap = np.full(n, nswap, dtype=np.int64)
        self.cnt = np.zeros(n, dtype=np.int64)
        self.lfsr = 0xACE1
        self.nw = W.shape[1] // 32

    def infer(self, act):
        """act: 0/1 vector [NIN]. Returns (idx, val) like the hardware result."""
        pot = self.W @ act
        idx, val, first = 0, 0, True
        for j in range(len(pot)):
            if self.cnt[j] != 0 and (first or pot[j] > val):
                idx, val, first = j, int(pot[j]), False
        return idx, val

    def learn(self, act, label):
        res = self.infer(act)
        pot = self.W @ act
        lo = label * self.npc
        g, gv, first = 0, 0, True
        for j in range(lo, lo + self.npc):
            gs = int(pot[j]) - self.comp * int(self.cnt[j])
            if first or gs > gv:
                g, gv, first = j, gs, False
        off = self.lfsr & 15
        self.lfsr = (self.lfsr >> 1) ^ (0xB400 if self.lfsr & 1 else 0)
        row = self.W[g]
        cadd = int(np.sum((row == 0) & (act == 1)))
        crem = int(np.sum((row == 1) & (act == 0)))
        k = min(cadd, crem, int(self.nswap[g]))
        radd = rrem = k
        for wi in range(self.nw):
            w = (wi + off) & (self.nw - 1)
            for b in range(32):
                i = w * 32 + b
                if row[i] == 0 and act[i] == 1 and radd:
                    row[i] = 1; radd -= 1
                elif row[i] == 1 and act[i] == 0 and rrem:
                    row[i] = 0; rrem -= 1
        ns = int(self.nswap[g])
        if ns > self.nmin + self.decay:
            ns -= self.decay
        elif ns > self.nmin:
            ns = self.nmin
        self.nswap[g] = ns
        self.cnt[g] = min(255, self.cnt[g] + 1)
        return res, g, k

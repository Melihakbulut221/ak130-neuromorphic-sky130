"""Random-network regression: many small networks with random geometry, weight
width, temporal taps and options; the RTL must match the software model on all."""
import sys, numpy as np
import aknet

out, nnet, seed = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]) if len(sys.argv) > 3 else 1
rng = np.random.RandomState(seed)
WA, PA = 4096, 4096


def rand_net():
    h, w, c = rng.randint(2, 11), rng.randint(2, 11), rng.randint(1, 5)
    in_shape = (h, w, c)
    layers = []
    nl = rng.randint(1, 4)
    for li in range(nl):
        last = li == nl - 1
        wb = int(rng.choice([1, 2, 4, 8]))
        T = int(rng.choice([1, 1, 2, 4, 8]))
        f = rng.randint(1, 7)
        lo, hi = (0, 1) if wb == 1 else (-(1 << (wb - 1)), (1 << (wb - 1)) - 1)
        if wb == 8:
            lo, hi = -40, 40
        L = dict(wbits=wb, shift=int(rng.randint(0, 6)), amax=int(rng.choice([1, 3, 7, 15])))
        if T > 1:
            L['T'] = T
        if (last and rng.rand() < 0.6) or min(h, w) < 2:
            L.update(type='fc')
            shape = (f, h, w, c) + ((T,) if T > 1 else ())
            ho = wo = 1
        else:
            k = rng.randint(1, min(5, w) + 1)
            k1d = rng.rand() < 0.25
            if not k1d:
                k = min(k, h)
            pad = rng.randint(0, min(3, k - 1) + 1)
            s = int(rng.choice([1, 2]))
            L.update(type='conv', k=int(k), stride=s, pad=int(pad))
            if k1d:
                L['k1d'] = 1
            T_, kh, kw, py, px, s = aknet.geom(L)
            ho, wo = (h + 2 * py - kh) // s + 1, (w + 2 * px - kw) // s + 1
            shape = (f, c) + ((T,) if T > 1 else ()) + (kh, kw)
        L['w'] = rng.randint(lo, hi + 1, size=shape)
        L['b'] = rng.randint(-20, 60, size=f)
        if last:
            if rng.rand() < 0.5:
                L['amax'] = 0
            if rng.rand() < 0.3:
                L['keep'] = 1
        layers.append(L)
        h, w, c = ho, wo, f
    return layers, in_shape


mem_all, vec_all, exp_all, tab = [], [], [], []
kinds = {}
tries = 0
while len(tab) < nnet:
    tries += 1
    layers, in_shape = rand_net()
    try:
        mem, _ = aknet.compile_net(layers, in_shape, WA, PA)
        chip = aknet.Chip(layers, in_shape)
        nfr = rng.randint(3, 13)
        vec, exp = [], []
        dens = rng.choice([0.0, 0.1, 0.3, 0.7])
        for fr in range(nfr):
            img = rng.randint(1, 16, size=in_shape) * (rng.rand(*in_shape) < dens * rng.rand() * 2)
            ev = aknet.image_events(img)
            idx, val, st = chip.frame(ev)
            vec += [aknet.ev_word(*e) for e in ev] + [aknet.ev_word(0, 0, 0, 0, 1)]
            exp.append(aknet.result_word(idx, val))
    except AssertionError:
        continue
    tab.append((len(mem_all), len(mem), len(layers), nfr))
    mem_all += mem; vec_all += vec; exp_all += exp
    for L in layers:
        key = '%s w%d T%d%s%s' % (L['type'], L['wbits'], L.get('T', 1), ' k1d' if L.get('k1d') else '', ' keep' if L.get('keep') else '')
        kinds[key] = kinds.get(key, 0) + 1
open(out + '_mem.hex', 'w').write('\n'.join('%08x' % (w & 0xFFFFFFFF) for w in mem_all) + '\n')
open(out + '_vec.hex', 'w').write('\n'.join('%06x' % v for v in vec_all) + '\n')
open(out + '_exp.hex', 'w').write('\n'.join('%08x' % v for v in exp_all) + '\n')
open(out + '_tab.hex', 'w').write('\n'.join('%x %x %x %x' % t for t in tab) + '\n')
open(out + '_tb.vh', 'w').write('localparam NWORDS = %d;\nlocalparam NVEC = %d;\nlocalparam NFR = %d;\nlocalparam NNET = %d;\n'
                                % (len(mem_all), len(vec_all), len(exp_all), nnet))
print('%d networks (%d tried), %d frames, %d events' % (nnet, tries, len(exp_all), len(vec_all) - len(exp_all)))
print('layer kinds:', ', '.join('%s: %d' % kv for kv in sorted(kinds.items())))

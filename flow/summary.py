"""Collect the sign-off numbers of a LibreLane run into results/<chip>/."""
import json, os, sys, glob, shutil
run, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
mfile = os.path.join(run, 'final', 'metrics.json')
if not os.path.exists(mfile):
    cands = sorted(glob.glob(os.path.join(run, '*', 'state_out.json')))
    print('no final metrics; last step:', cands[-1] if cands else None)
    m = json.load(open(cands[-1])).get('metrics', {}) if cands else {}
else:
    m = json.load(open(mfile))
keys = ['design__instance__count', 'design__instance__count__stdcell', 'design__instance__area',
        'design__die__area', 'design__core__area', 'design__instance__utilization',
        'timing__setup__ws', 'timing__hold__ws', 'timing__setup__tns', 'timing__hold__tns',
        'timing__setup_vio__count', 'timing__hold_vio__count',
        'design__max_slew_violation__count', 'design__max_cap_violation__count',
        'design__max_fanout_violation__count', 'power__total', 'power__internal__total',
        'power__switching__total', 'power__leakage__total', 'route__wirelength',
        'route__drc_errors', 'magic__drc_error__count', 'klayout__drc_error__count',
        'design__lvs_error__count', 'design__xor_difference__count',
        'antenna__violating__nets', 'antenna__violating__pins', 'route__antenna_violation__count',
        'design__instance__count__macros', 'ir__drop__worst']
sel = {k: v for k, v in m.items() if any(k == x or k.startswith(x + '__corner') for x in keys)}
json.dump(m, open(os.path.join(out, 'metrics_all.json'), 'w'), indent=1, sort_keys=True)
json.dump(sel, open(os.path.join(out, 'metrics.json'), 'w'), indent=1, sort_keys=True)
for k in keys:
    if k in m:
        print(f'{k:45s} {m[k]}')
for k in sorted(m):
    if ('setup__ws' in k or 'hold__ws' in k or 'max_slew' in k) and 'corner' in k:
        print(f'{k:70s} {m[k]}')
steps = sorted(os.path.basename(p) for p in glob.glob(os.path.join(run, '[0-9]*')))
open(os.path.join(out, 'steps.txt'), 'w').write('\n'.join(steps) + '\n')
print('steps:', len(steps), 'last:', steps[-1] if steps else None)
for pat in ('final/render/*.png', '*-klayout-render/*.png', 'final/*.png'):
    for p in glob.glob(os.path.join(run, pat)):
        shutil.copy(p, os.path.join(out, 'layout.png')); print('render', p)
for p in glob.glob(os.path.join(run, 'error.log')) + glob.glob(os.path.join(run, 'warning.log')):
    shutil.copy(p, out)

if not os.path.exists(mfile):
    last = sorted(glob.glob(os.path.join(run, '[0-9]*')))
    if last:
        for lg in sorted(glob.glob(os.path.join(last[-1], '*.log')) + glob.glob(os.path.join(last[-1], '*.rpt'))):
            print('=====', lg)
            print(''.join(l for l in open(lg, errors='replace').readlines() if 'STA-1140' not in l and 'Reading timing' not in l)[-5000:])

# details of the slow-corner electrical violations and the worst timing path
sta = sorted(glob.glob(os.path.join(run, '*-openroad-stapostpnr')))
if sta:
    d = os.path.join(sta[-1], 'nom_ss_100C_1v60')
    print('STA files:', sorted(os.listdir(d))[:30] if os.path.isdir(d) else os.listdir(sta[-1])[:30])
    for name in ('checks.rpt', 'violator_list.rpt', 'max.rpt'):
        f = os.path.join(d, name)
        if os.path.exists(f):
            lines = open(f, errors='replace').readlines()
            print('=====', name, len(lines), 'lines')
            print(''.join(lines[:70])[:6000])
            open(os.path.join(out, 'ss_' + name), 'w').write(''.join(lines[:400] if name == 'max.rpt' else lines[:3000]))

# what the Magic DRC and the XOR found
import re, collections
for rpt in glob.glob(os.path.join(run, '*-magic-drc', 'reports', '*.rpt')) + glob.glob(os.path.join(run, '*-magic-drc', '*.rpt')):
    txt = open(rpt, errors='replace').read()
    print('=====', rpt, len(txt), 'bytes')
    rules = collections.Counter()
    cur = None
    for line in txt.splitlines():
        if line.strip() and not re.match(r'^[-0-9. ]+(um)?( |$)', line.strip()) and not line.startswith('-') and not line.startswith('['):
            cur = line.strip()[:110]
        elif cur and re.match(r'^-?[0-9.]+(um)? ', line.strip()):
            rules[cur] += 1
    for r, n in rules.most_common(12):
        print('%8d  %s' % (n, r))
    open(os.path.join(out, 'magic_drc_rules.txt'), 'w').write('\n'.join('%d\t%s' % (n, r) for r, n in rules.most_common()) + '\n')
    break
for rpt in glob.glob(os.path.join(run, '*-klayout-xor', '*.log')) + glob.glob(os.path.join(run, '*-klayout-xor', 'reports', '*')):
    if os.path.isfile(rpt) and os.path.getsize(rpt) < 200000:
        print('=====', rpt); print(open(rpt, errors='replace').read()[-1500:])

# illegal overlaps reported by the Magic extraction (which cells, how many)
import re as _re, collections as _c
for lg in glob.glob(os.path.join(run, '*-magic-spiceextraction', '*.log')) + glob.glob(os.path.join(run, '*-magic-spiceextraction', '*', '*')):
    try:
        t = open(lg, errors='replace').read()
    except (IsADirectoryError, OSError):
        continue
    hits = [l for l in t.split('\n') if 'llegal overlap' in l]
    if not hits:
        continue
    kinds = _c.Counter(_re.sub(r'[-\d.]+', '#', l.strip())[:160] for l in hits)
    ctx = []
    i = t.find('llegal overlap')
    ctx = t[max(0, i - 600):i + 900]
    with open(os.path.join(out, 'magic_overlaps.txt'), 'w') as f:
        f.write('%d lines with "illegal overlap" in %s\n' % (len(hits), os.path.basename(lg)))
        for k, n in kinds.most_common(30):
            f.write('%d\t%s\n' % (n, k))
        f.write('\n--- context of the first one\n' + ctx + '\n')
    break

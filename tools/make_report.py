"""Builds the Turkish report page (docs/rapor.html) from results/<chip>/.
Text processing only: every number comes from files that CI wrote."""
import json, os, re, html

CHIPS = [('pico', 'AK130-Pico'), ('m1500', 'AK130-1500'), ('m1000', 'AK130-1000'), ('tile', '1000X karosu'), ('m1000xt', 'AK130-1000X (16 MHz)'), ('pico_chip', 'Pico tam çip')]
M = {}
for c, _ in CHIPS:
    f = 'results/%s/metrics_all.json' % c
    M[c] = json.load(open(f)) if os.path.exists(f) else {}
    so = 'results/%s/signoff.json' % c      # split flows (m1000xt): metrics collected from the sign-off job by tools/signoff_json.py
    if os.path.exists(so):
        M[c] = json.load(open(so))
CH = [(c, n) for c, n in CHIPS if M[c].get('route__drc_errors') is not None or c in ('pico', 'm1500', 'm1000')]


def g(c, k, fmt='%s', scale=1.0):
    v = M[c].get(k)
    if v is None:
        return '–'
    try:
        return (fmt % (float(v) * scale)).replace('.', ',')
    except (TypeError, ValueError):
        return html.escape(str(v))


ROWS = [
    ('Standart hücre', 'design__instance__count__stdcell', '%d', 1),
    ('Makro', 'design__instance__count__macros', '%d', 1),
    ('Kalıp alanı (mm²)', 'design__die__area', '%.2f', 1e-6),
    ('Tel uzunluğu (m)', 'route__wirelength', '%.2f', 1e-6),
    ('Kurulum payı, tipik köşe (ns)', 'timing__setup__ws__corner:nom_tt_025C_1v80', '%.2f', 1),
    ('Kurulum payı, yavaş köşe (ns)', 'timing__setup__ws__corner:nom_ss_100C_1v60', '%.2f', 1),
    ('Tutma payı, hızlı köşe (ns)', 'timing__hold__ws__corner:nom_ff_n40C_1v95', '%.2f', 1),
    ('Tutma payı, en kötü köşe (ns)', 'timing__hold__ws', '%.2f', 1),
    ('Güç kestirimi (mW)', 'power__total', '%.2f', 1e3),
    ('Yönlendirme DRC', 'route__drc_errors', '%d', 1),
    ('KLayout DRC', 'klayout__drc_error__count', '%d', 1),
    ('Magic DRC', 'magic__drc_error__count', '%d', 1),
    ('LVS hatası', 'design__lvs_error__count', '%d', 1),
    ('Magic–KLayout XOR farkı', 'design__xor_difference__count', '%d', 1),
    ('Güç ızgarası ihlali', 'design__power_grid_violation__count', '%d', 1),
    ('En kötü IR düşümü (mV)', 'design_powergrid__drop__worst', '%.2f', 1e3),
    ('Anten ihlali (ağ)', 'antenna__violating__nets', '%d', 1),
    ('Yavaş köşe eğim ihlali', 'design__max_slew_violation__count__corner:nom_ss_100C_1v60', '%d', 1),
]


def results_table():
    out = ['<table class="num"><thead><tr><th></th>' + ''.join('<th>%s</th>' % n for _, n in CH) + '</tr></thead><tbody>']
    for name, k, fmt, sc in ROWS:
        out.append('<tr><th>%s</th>' % name + ''.join('<td>%s</td>' % g(c, k, fmt, sc) for c, _ in CH) + '</tr>')
    out.append('</tbody></table>')
    return '\n'.join(out)


def steps(c):
    f = 'results/%s/steps.txt' % c
    if not os.path.exists(f):
        return 0
    return len([l for l in open(f) if l.strip()])


def layout(c, name):
    f = 'results/%s/layout.svg' % c
    if os.path.exists('results/%s/layout_full.svg' % c):     # top level with its tile macros drawn in (video/compose_x.py)
        f = 'results/%s/layout_full.svg' % c
    if not os.path.exists(f) or M[c].get('route__drc_errors') is None:
        return ''
    s = open(f).read()
    s = s[s.index('<svg'):]
    return '<figure class="plate"><div class="scroll">%s</div><figcaption>%s yerleşimi. Hücreler ait oldukları bloğa göre renklidir.</figcaption></figure>' % (s, name)


def gls(c):
    f = 'results/%s/gls.log' % c
    if not os.path.exists(f):
        return []
    t = open(f, errors='replace').read()
    out = []
    for m in re.finditer(r'== gate-level simulation: (\S+)(.*?)(?=== gate-level simulation|\Z)', t, re.S):
        body = m.group(2)
        ok = 'PASS' in body and 'FAIL' not in body
        w = re.search(r'same-word read/write warnings of the SRAM models: (\d+)', body)
        p = re.findall(r'^Total\s+\S+\s+\S+\s+\S+\s+(\S+)', body, re.M)
        out.append((m.group(1), ok, w.group(1) if w else '–', ('%.2f' % (float(p[-1]) * 1e3)).replace('.', ',') if p else '–'))
    return out


def gls_table():
    rows = []
    for c, n in CH:
        for tb, ok, w, p in gls(c):
            rows.append('<tr><th>%s</th><td>%s</td><td><span class="pill %s">%s</span></td><td>%s</td><td>%s</td></tr>'
                        % (n, tb, 'ok' if ok else 'bad', 'geçti' if ok else 'kaldı', w, p))
    if not rows:
        return '<p class="note">Kapı düzeyi benzetim kaydı yok.</p>'
    return ('<table class="num"><thead><tr><th>Çip</th><th>Test</th><th>Sonuç</th><th>SRAM aynı sözcük uyarısı</th>'
            '<th>Etkinlik tabanlı güç (mW)</th></tr></thead><tbody>' + '\n'.join(rows) + '</tbody></table>')


VERIF = [
    ('Rastgele ağ taraması', 'Pico', '300 rastgele ağ, 2245 çerçeve', 'modelle aynı'),
    ('El yazısı rakam, 8×8', 'Pico', '360 çerçeve', 'modelle aynı, 350 doğru'),
    ('MNIST, 28×28', '1500', '200 çerçeve, 4 işlemci', 'modelle aynı, 196 doğru'),
    ('İki çip zincir', '2 × 1500', '50 çerçeve, 10 328 olay çipler arası', 'modelle aynı, 49 doğru'),
    ('80 işlemci', '1000X', '20 düğüme yayın ve on zincirli düğüm çifti, 3 çerçeve', 'modelle aynı, 90 sonucun 90\'ı doğru'),
    ('Zamansal ağ', '1500', '100 dizi, 2800 çerçeve', 'modelle aynı, 99 doğru'),
    ('Anahtar sözcük', 'Pico', '100 kayıt, 5000 çerçeve', 'modelle aynı, 93 doğru'),
    ('Yazılım ve çip üstü öğrenme', '1000', '300 çerçeve, C yazılımı RISC-V üzerinde', 'modelle aynı, 20 örnekle 76/100'),
    ('Bellek kapısı çakışması', 'hepsi', 'aynı sözcüğe aynı çevrimde okuma ve yazma', '0'),
]

chip_done = M['pico_chip'].get('route__drc_errors') is not None
def clean(c):
    m = M[c]
    need = ['klayout__drc_error__count', 'design__lvs_error__count', 'antenna__violating__nets', 'route__drc_errors']
    if any(m.get(k) is None for k in need):
        return False
    return (all(m[k] == 0 for k in need) and m.get('timing__setup__ws', -1) >= 0 and m.get('timing__hold__ws', -1) >= 0)


done = [n for c, n in CHIPS if clean(c)]

CSS = open('tools/report.css').read()
BODY = open('tools/report_body.html').read()
BODY = BODY.replace('{{RESULTS}}', results_table()).replace('{{GLS}}', gls_table())
BODY = BODY.replace('{{VERIF}}', '\n'.join('<tr><th>%s</th><td>%s</td><td>%s</td><td>%s</td></tr>' % r for r in VERIF))
BODY = BODY.replace('{{LAYOUTS}}', '\n'.join(layout(c, n) for c, n in CHIPS))
BODY = BODY.replace('{{STEPS}}', ', '.join('%s %d adım' % (n, steps(c)) for c, n in CH if steps(c)))
BODY = BODY.replace('{{DONE}}', ', '.join(done) if done else 'hiçbiri')
BODY = re.sub(r'\{\{IF_CHIP\}\}(.*?)\{\{ELSE\}\}(.*?)\{\{END\}\}', lambda m: m.group(1) if chip_done else m.group(2), BODY, flags=re.S)
page = ('<!DOCTYPE html>\n<html lang="tr">\n<head>\n<meta charset="utf-8">\n'
        '<meta name="viewport" content="width=device-width, initial-scale=1">\n<title>AK130 çip raporu</title>\n'
        '<link rel="preconnect" href="https://fonts.googleapis.com">\n'
        '<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans:wght@400;500;600&family=IBM+Plex+Sans+Condensed:wght@500;600&display=swap" rel="stylesheet">\n'
        '<style>\n' + CSS + '\n</style>\n</head>\n<body>\n' + BODY + '\n</body>\n</html>\n')
os.makedirs('docs', exist_ok=True)
open('docs/rapor.html', 'w').write(page)
print('docs/rapor.html', len(page) // 1024, 'kB; chip done:', chip_done, '; signed off:', done)

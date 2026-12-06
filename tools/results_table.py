"""Markdown table of the sign-off numbers in results/<chip>/metrics_all.json."""
import json, os
chips = [('pico', 'AK130-Pico'), ('m1500', 'AK130-1500'), ('m1000', 'AK130-1000'), ('node', '1000X düğümü (4 işlemci)'), ('m1000x', 'AK130-1000X (80 işlemci)'), ('pico_chip', 'Pico tam çip (pad halkalı)')]
chips = [c for c in chips if os.path.exists('results/%s/metrics_all.json' % c[0])]
M = {}
for c, _ in chips:
    f = 'results/%s/metrics_all.json' % c
    M[c] = json.load(open(f)) if os.path.exists(f) else {}


def g(c, k, fmt='%s', scale=1.0):
    v = M[c].get(k)
    if v is None:
        return '–'
    return fmt % (v * scale) if isinstance(v, (int, float)) else str(v)


rows = [
    ('Standart hücre', 'design__instance__count__stdcell', '%d', 1),
    ('Makro', 'design__instance__count__macros', '%d', 1),
    ('Kalıp alanı (mm²)', 'design__die__area', '%.2f', 1e-6),
    ('Tel uzunluğu (m)', 'route__wirelength', '%.2f', 1e-6),
    ('Kurulum payı, tipik köşe (ns)', 'timing__setup__ws__corner:nom_tt_025C_1v80', '%.2f', 1),
    ('Kurulum payı, yavaş köşe (ns)', 'timing__setup__ws__corner:nom_ss_100C_1v60', '%.2f', 1),
    ('Tutma payı, hızlı köşe (ns)', 'timing__hold__ws__corner:nom_ff_n40C_1v95', '%.2f', 1),
    ('Güç, yerleşim sonrası kestirim (mW)', 'power__total', '%.2f', 1e3),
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
print('| | ' + ' | '.join(n for _, n in chips) + ' |')
print('|---|' + '---|' * len(chips))
for name, k, fmt, sc in rows:
    print('| %s | ' % name + ' | '.join(g(c, k, fmt, sc) for c, _ in chips) + ' |')

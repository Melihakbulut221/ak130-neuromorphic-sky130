"""Building blocks of the MINV-4000 video (adapted from dc_power/hf/kit.py via the quarter-brick thermal video).

A Scene collects SVG markup, HTML markup and JavaScript lines that place GSAP tweens on the one root timeline at
absolute seconds. build.py assembles the scenes into film/index.html, which `hyperframes render` turns into video.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import narr as E  # noqa: E402  (narration, sentence splitting, pronunciation)

W, H = 1920, 1080
LEAD = 2.0                                    # seconds of cover card before the narration
VMIN, VMAX = 99.0, 116.0                       # heat-map colour scale (inferno)
INK, MUTED, DIMC, LINE = "#EAF0FA", "#8D9AB5", "#56627C", "#25324D"
BG, PANEL, PANEL2 = "#060A13", "#0C1322", "#131D31"
AMBER, CYAN, RED, GREEN = "#FFB224", "#38D6F5", "#FF5D6C", "#3CE28E"
VIOLET, ORANGE, BLUE, YELLOW, COPPER, PINK = "#A78BFA", "#FF8A3D", "#5B9BFF", "#FFD84D", "#E08A4C", "#FF6FA8"
MONO = "'JetBrains Mono', monospace"
NETC = {"GND": "#8D9AB5", "VIN": ORANGE, "SW": VIOLET, "MID": YELLOW, "SEC_D1": BLUE, "SEC_D2": GREEN, "VOUT": PINK, "SIG": INK}
RES = os.path.join(ROOT, "results")


def J(x):
    return json.dumps(x, ensure_ascii=False)


def res_json(name):
    with open(os.path.join(RES, name)) as f:
        return json.load(f)


def caption_chunks(sen, maxc=56):
    words, out, cur = sen.split(), [], ""
    for w in words:
        cand = (cur + " " + w).strip()
        if len(cand) > maxc and cur:
            out.append(cur)
            cur = w
        else:
            cur = cand
            if cur[-1] in ",:;" and len(cur) >= 30:
                out.append(cur)
                cur = ""
    if cur:
        out.append(cur)
    if len(out) > 1 and len(out[-1]) < 14 and len(out[-2]) + len(out[-1]) < maxc + 14:
        last = out.pop()
        out[-1] += " " + last
    return out


def captions(tm):
    """[(start, end, text)] for every caption chunk."""
    caps = []
    for _, sen, t, d in tm.items:
        ch = caption_chunks(sen)
        wts = [len(E.speech(c)) + (5 if c[-1] in ",:;" else 0) for c in ch]
        tot, acc, span = sum(wts), 0, len(E.tts(sen)) / E.SR
        for c, w in zip(ch, wts):
            a = t + span * acc / tot
            acc += w
            b = t + span * acc / tot
            caps.append([a, b, c])
        caps[-1][1] = min(t + d - 0.06, t + span + 0.3)
    return caps


# ----------------------------------------------------------------------------
# SVG primitives
# ----------------------------------------------------------------------------
def esc(s):
    return str(s).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def R(x, y, w, h, stroke=LINE, fill=PANEL2, rx=16, sw=2.5, id=None, extra=""):
    i = f' id="{id}"' if id else ""
    return f'<rect{i} x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{rx}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}" {extra}/>'


def Tx(x, y, s, size=28, fill=INK, w=700, anchor="start", id=None, font=None, extra="", lh=1.25):
    i = f' id="{id}"' if id else ""
    f = f' font-family="{font}"' if font else ""
    lines = s if isinstance(s, (list, tuple)) else [s]
    if len(lines) == 1:
        body = esc(lines[0])
    else:
        body = "".join(f'<tspan x="{x:.1f}" dy="{0 if k == 0 else size * lh:.1f}">{esc(l)}</tspan>' for k, l in enumerate(lines))
    return f'<text{i} x="{x:.1f}" y="{y:.1f}" font-size="{size}" font-weight="{w}" fill="{fill}" text-anchor="{anchor}"{f} {extra}>{body}</text>'


def P(d, stroke=INK, sw=3, fill="none", id=None, dash=None, draw=False, extra="", cap="round", op=None):
    i = f' id="{id}"' if id else ""
    da = f' stroke-dasharray="{dash}"' if dash else ""
    if draw:
        da = ' pathLength="1" stroke-dasharray="1 1"'
    o = f' stroke-opacity="{op}"' if op is not None else ""
    return f'<path{i} d="{d}" stroke="{stroke}" stroke-width="{sw}" fill="{fill}" stroke-linecap="{cap}" stroke-linejoin="round"{da}{o} {extra}/>'


def G(id, inner, extra=""):
    return f'<g id="{id}" {extra}>{inner if isinstance(inner, str) else "".join(inner)}</g>'


def tri(x, y, ang, col, size=13, id=None):
    """Arrow head pointing in direction ang (degrees, 0 = right, 90 = down) with its tip at (x, y)."""
    i = f' id="{id}"' if id else ""      # the id sits on an untransformed wrapper, so tweens never touch the placement
    return f'<g{i}><polygon points="0,0 {-size * 1.5},{-size * 0.75} {-size * 1.5},{size * 0.75}" fill="{col}" transform="translate({x:.1f} {y:.1f}) rotate({ang})"/></g>'


def polyd(pts):
    return "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in pts)


def curve(xs, ys, fx, fy, n=800):
    """Path data of a sampled curve, decimated to about n pixel columns while keeping its extremes."""
    xs, ys = np.asarray(xs, float), np.asarray(ys, float)
    if len(xs) > 2 * n:
        idx = np.linspace(0, len(xs), n + 1).astype(int)
        px, py = [], []
        for a, b in zip(idx[:-1], idx[1:]):
            if b <= a:
                continue
            seg = ys[a:b]
            i0, i1 = a + int(np.argmin(seg)), a + int(np.argmax(seg))
            for k in sorted({a, i0, i1, b - 1}):
                px.append(xs[k])
                py.append(ys[k])
        xs, ys = np.array(px), np.array(py)
    return "M" + " L".join(f"{fx(x):.1f} {fy(y):.1f}" for x, y in zip(xs, ys))


def ind_h(x1, x2, y, n=4):
    """Inductor drawn as n humps on a horizontal wire."""
    r = (x2 - x1) / (2 * n)
    d = f"M{x1:.1f} {y:.1f}"
    for k in range(n):
        d += f" a{r:.1f} {r * 1.5:.1f} 0 0 1 {2 * r:.1f} 0"
    return d


def ind_v(x, y1, y2, n=4, side=1):
    r = (y2 - y1) / (2 * n)
    d = f"M{x:.1f} {y1:.1f}"
    for k in range(n):
        d += f" a{r * 1.4:.1f} {r:.1f} 0 0 {1 if side > 0 else 0} 0 {2 * r:.1f}"
    return d


# ----------------------------------------------------------------------------
# Scene
# ----------------------------------------------------------------------------
class Scene:
    def __init__(self, sid, t0, t1, enter="rise"):
        self.id, self.t0, self.t1, self.enter = sid, t0, t1, enter
        self.v, self.h, self.j, self.org = [], [], [], {}

    # -- selectors
    def q(self, name):
        return name if name[0] in "#." else f"#{self.id}-{name}"

    def sel(self, names):
        if isinstance(names, (list, tuple)):
            return ",".join(self.q(n) for n in names)
        return self.q(names)

    def n(self, name):
        return f"{self.id}-{name}"

    # -- markup
    def svg(self, *xs):
        self.v.extend(xs)

    def html(self, x):
        self.h.append(x)

    def div(self, name, x, y, text, size=30, color=INK, weight=600, w=None, align="left", font=None, style="", cls=""):
        wd = f"width:{w}px;" if w else "white-space:nowrap;"
        ff = f"font-family:{font};" if font else ""
        self.h.append(f'<div id="{self.n(name)}" class="abs {cls}" style="left:{x}px;top:{y}px;{wd}font-size:{size}px;'
                      f'color:{color};font-weight:{weight};text-align:{align};{ff}{style}">{text}</div>')

    def title(self, text, t, size=58, y=128, sub=None, tsub=None):
        if t - self.t0 < 1.0:
            t = self.t0 + 0.12                # the title arrives with the scene, not with the first word
        self.div("title", 80, y, esc(text), size=size, weight=900, style="letter-spacing:-0.02em;")
        self.words("title", t)
        if sub:
            self.div("sub", 82, y + size * 1.32, esc(sub), size=27, color=MUTED, weight=500)
            self.blur("sub", t + 0.5 if tsub is None else tsub)

    def card(self, name, x, y, w, h, title, sub=None, col=AMBER, ts=30, ss=20, fill=PANEL2, tcol=INK, sw=3, rx=18, scol=MUTED):
        lines = title.split("\n")
        cx = x + w / 2
        block = len(lines) * ts * 1.2 + ((ss * 1.5) if sub else 0)
        ty = y + h / 2 - block / 2 + ts * 0.9
        inner = R(x, y, w, h, stroke=col, fill=fill, rx=rx, sw=sw, id=self.n(name + "-r"))
        inner += Tx(cx, ty, lines, size=ts, fill=tcol, w=800, anchor="middle", lh=1.2)
        if sub:
            inner += Tx(cx, ty + (len(lines) - 1) * ts * 1.2 + ss * 1.55, sub, size=ss, fill=scol, w=500, anchor="middle")
        self.v.append(G(self.n(name), inner))
        self.org[name] = f"{cx:.1f} {y + h / 2:.1f}"

    def wire(self, name, pts, col=AMBER, sw=5, flow=True, head=None, base=0.3, dash="3 20", fsw=None):
        """A connection: a dim base line that is drawn, plus bright moving dashes on top (name + 'f')."""
        d = pts if isinstance(pts, str) else polyd(pts)
        self.v.append(P(d, col, sw, id=self.n(name), draw=True, op=base))
        if flow:
            self.v.append(P(d, col, fsw or sw, id=self.n(name + "f"), dash=dash))
        if head:
            self.v.append(tri(head[0], head[1], head[2], col, id=self.n(name + "h"), size=sw * 2.6))

    # -- animation (absolute seconds on the root timeline)
    def fin(self, n, t, **o):
        self.j.append(f"K.fin({J(self.sel(n))},{t:.3f},{J(o)});")

    def blur(self, n, t, **o):
        self.j.append(f"K.blur({J(self.sel(n))},{t:.3f},{J(o)});")

    def pop(self, n, t, **o):
        if "so" not in o and isinstance(n, str) and n in self.org:
            o["so"] = self.org[n]
        self.j.append(f"K.pop({J(self.sel(n))},{t:.3f},{J(o)});")

    def to(self, n, t, d=0.4, e="power2.inOut", **v):
        self.j.append(f"K.to({J(self.sel(n))},{t:.3f},{J(v)},{d},{J(e)});")

    def set(self, n, t, **v):
        self.j.append(f"K.tl.set({J(self.sel(n))},{J(v)},{t:.3f});")

    def draw(self, n, t, d=1.0, **o):
        self.j.append(f"K.draw({J(self.sel(n))},{t:.3f},{d},{J(o)});")

    def flow(self, n, t0, t1=None, speed=70, to=1.0):
        t1 = self.t1 if t1 is None else t1
        self.j.append(f"K.flow({J(self.sel(n))},{t0:.3f},{t1:.3f},{speed},{to});")

    def link(self, name, t, d=0.6, speed=70, t1=None, head=True):
        """Draw a wire made by wire(), then let its dashes run until the end of the scene."""
        self.draw(name, t, d)
        self.flow(name + "f", t + d * 0.6, t1, speed)
        if head:
            self.fin(name + "h", t + d * 0.85, d=0.25, y=0)

    def count(self, n, a, b, t, d=1.2, dec=0, pre="", suf="", sep=True, e="out"):
        self.j.append(f"K.count({J(self.q(n))},{a},{b},{t:.3f},{d},{J(dict(dec=dec, pre=pre, suf=suf, sep=sep, e=e))});")

    def wipe(self, n, t, d, e="none"):
        self.j.append(f"K.wipe({J(self.sel(n))},{t:.3f},{d},{J(e)});")

    def ft(self, n, t, d, frm, to, e="expo.out"):
        """A free fromTo for the cases the named helpers do not cover."""
        self.j.append(f"K.tl.fromTo({J(self.sel(n))},{J(frm)},{J(dict(to, duration=d, ease=e))},{t:.3f});")

    def cseq(self, n, stages, dec=0, pre="", suf="", sep=True):
        """A number that changes in several stages: [[t, duration, from, to], ...]."""
        self.j.append(f"K.cseq({J(self.q(n))},{J(stages)},{J(dict(dec=dec, pre=pre, suf=suf, sep=sep))});")

    def words(self, n, t, **o):
        self.j.append(f"K.words({J(self.q(n))},{t:.3f},{J(o)});")

    def js(self, x):
        self.j.append(x)

    # -- charts: frame and grid in the scene's SVG, curves in an HTML-positioned layer that can be wiped
    def chart(self, name, x, y, w, h, xlim, ylim, xt=(), yt=(), xlabel=None, ylabel=None, title=None, ycol=MUTED,
              xfmt="{:g}", yfmt="{:g}", tcol=INK, right=None):
        fx = lambda v: (v - xlim[0]) / (xlim[1] - xlim[0]) * w
        fy = lambda v: h - (v - ylim[0]) / (ylim[1] - ylim[0]) * h
        p = [R(x, y, w, h, stroke=LINE, fill=PANEL, rx=10, sw=2)]
        for v in xt:
            p.append(P(f"M{x + fx(v):.1f} {y} V{y + h}", LINE, 1.2))
            p.append(Tx(x + fx(v), y + h + 30, xfmt.format(v), size=19, fill=MUTED, w=500, anchor="middle", font=MONO))
        for v in yt:
            p.append(P(f"M{x} {y + fy(v):.1f} H{x + w}", LINE, 1.2))
            p.append(Tx(x - 12, y + fy(v) + 7, yfmt.format(v), size=19, fill=ycol, w=500, anchor="end", font=MONO))
        if right:
            rlim, rt, rcol, rfmt = right
            for v in rt:
                yy = y + h - (v - rlim[0]) / (rlim[1] - rlim[0]) * h
                p.append(Tx(x + w + 12, yy + 7, rfmt.format(v), size=19, fill=rcol, w=500, anchor="start", font=MONO))
        if xlabel:
            p.append(Tx(x + w / 2, y + h + 62, xlabel, size=20, fill=MUTED, w=500, anchor="middle"))
        if ylabel:
            p.append(Tx(x, y - 14, ylabel, size=20, fill=ycol, w=600))
        if title:
            p.append(Tx(x, y - 16, title, size=24, fill=tcol, w=700))
        self.v.append(G(self.n(name), p))
        return fx, fy

    def canvas(self, name, x, y, w, h, style=""):
        self.h.append(f'<canvas id="{self.n(name)}" class="abs" width="{w}" height="{h}" style="left:{x}px;top:{y}px;width:{w}px;height:{h}px;{style}"></canvas>')

    def heat(self, name, data, t0, t1, ease="lin"):
        self.j.append(f"K.heat({J('#' + self.n(name))},{J(data)},{t0:.3f},{t1:.3f},{J(dict(ease=ease))});")

    def series(self, name, t0, t1, vals, dec=0, suf=""):
        self.j.append(f"K.series({J('#' + self.n(name))},{t0:.3f},{t1:.3f},{J([round(float(v), 3) for v in vals])},{J(dict(dec=dec, suf=suf, sep=False))});")

    def img(self, name, src, x, y, w, h=None, style=""):
        hh = f"height:{h}px;" if h else ""
        self.h.append(f'<img id="{self.n(name)}" class="abs" src="assets/{src}" style="left:{x}px;top:{y}px;width:{w}px;{hh}{style}"/>')

    def layer(self, name, x, y, w, h, inner):
        self.h.append(f'<svg id="{self.n(name)}" class="abs" style="left:{x}px;top:{y}px" width="{w}" height="{h}" '
                      f'viewBox="0 0 {w} {h}">{inner if isinstance(inner, str) else "".join(inner)}</svg>')

    # -- output
    def render(self):
        z = f'<section id="{self.id}" class="clip scene" data-start="{self.t0:.3f}" data-duration="{self.t1 - self.t0:.3f}" data-track-index="1">'
        z += f'<div class="stage" id="{self.id}-stage">'
        z += f'<svg class="abs" style="left:0;top:0" width="{W}" height="{H}" viewBox="0 0 {W} {H}">' + "".join(self.v) + "</svg>"
        z += "".join(self.h) + "</div></section>\n"
        return z

    def script(self):
        head = f"K.scene({J('#' + self.id + '-stage')},{self.t0:.3f},{self.t1:.3f},{J(self.enter)});"
        return f"// ---- {self.id}\n" + head + "\n" + "\n".join(self.j) + "\n"


KIT_JS = r"""
/* Small animation kit on top of GSAP. Everything is placed on one paused timeline at absolute seconds,
   so every frame is a function of time alone (HyperFrames seeks frame by frame). */
(function () {
  const tl = gsap.timeline({ paused: true });
  const K = { tl: tl, counters: [] };
  const D = (o, k, v) => (o && o[k] !== undefined ? o[k] : v);
  K.fin = (s, t, o) => tl.fromTo(s, { opacity: 0, x: D(o, "x", 0), y: D(o, "y", 26) },
    { opacity: D(o, "to", 1), x: 0, y: 0, duration: D(o, "d", 0.6), ease: D(o, "e", "expo.out"), stagger: D(o, "st", 0) }, t);
  K.blur = (s, t, o) => tl.fromTo(s, { opacity: 0, filter: "blur(14px)" },
    { opacity: D(o, "to", 1), filter: "blur(0px)", duration: D(o, "d", 0.5), ease: "power3.out", stagger: D(o, "st", 0) }, t);
  K.pop = (s, t, o) => {
    const from = { opacity: 0, scale: D(o, "s", 0.6) }, to = { opacity: 1, scale: 1, duration: D(o, "d", 0.55),
      ease: D(o, "e", "back.out(1.7)"), stagger: D(o, "st", 0) };
    if (o && o.so) from.svgOrigin = o.so; else from.transformOrigin = "50% 50%";
    return tl.fromTo(s, from, to, t);
  };
  K.to = (s, t, v, d, e) => tl.to(s, Object.assign({ duration: d, ease: e || "power2.inOut" }, v), t);
  K.draw = (s, t, d, o) => {
    tl.fromTo(s, { strokeDashoffset: 1 }, { strokeDashoffset: 0, duration: d, ease: D(o, "e", "power2.inOut"), stagger: D(o, "st", 0) }, t);
    tl.fromTo(s, { opacity: 0 }, { opacity: D(o, "to", 1), duration: 0.02, stagger: D(o, "st", 0) }, t);
  };
  K.flow = (s, t0, t1, speed, to) => {
    tl.fromTo(s, { strokeDashoffset: 0 }, { strokeDashoffset: -speed * (t1 - t0), duration: t1 - t0, ease: "none" }, t0);
    tl.fromTo(s, { opacity: 0 }, { opacity: to, duration: 0.5, ease: "power2.out" }, t0);
  };
  K.wipe = (s, t, d, e) => tl.fromTo(s, { clipPath: "inset(0% 100% 0% 0%)" }, { clipPath: "inset(0% 0% 0% 0%)", duration: d, ease: e || "none" }, t);
  K.words = (s, t, o) => {
    const el = document.querySelector(s);
    const parts = el.textContent.split(" ");
    el.textContent = "";
    const spans = parts.map((w, i) => {
      const sp = document.createElement("span");
      sp.textContent = w;
      sp.style.display = "inline-block";
      sp.style.whiteSpace = "pre";
      el.appendChild(sp);
      if (i < parts.length - 1) el.appendChild(document.createTextNode(" "));
      return sp;
    });
    tl.fromTo(spans, { opacity: 0, filter: "blur(10px)", y: D(o, "y", 14) },
      { opacity: 1, filter: "blur(0px)", y: 0, duration: D(o, "d", 0.42), ease: "power3.out", stagger: D(o, "st", 0.07) }, t);
  };
  const EASE = { out: (p) => 1 - Math.pow(1 - p, 3), lin: (p) => p, inout: (p) => (p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2) };
  K.fmt = (v, o) => {
    let s = v.toFixed(o.dec || 0);
    if (o.sep !== false) { const q = s.split("."); q[0] = q[0].replace(/\B(?=(\d{3})+(?!\d))/g, ","); s = q.join("."); }
    return (o.pre || "") + s + (o.suf || "");
  };
  K.count = (s, a, b, t, d, o) => {
    const el = document.querySelector(s);
    el.textContent = K.fmt(a, o);
    K.counters.push({ el: el, a: a, b: b, t: t, d: d, o: o, last: null });
  };
  K.cseq = (s, st, o) => {
    const el = document.querySelector(s);
    el.textContent = K.fmt(st[0][2], o);
    K.counters.push({ el: el, seq: st, o: o, last: null });
  };
  K.sync = (time) => {
    for (const c of K.counters) {
      let v;
      if (c.seq) {
        v = c.seq[0][2];
        for (const q of c.seq) if (time >= q[0]) v = q[2] + (q[3] - q[2]) * EASE.out(Math.min(1, (time - q[0]) / q[1]));
      } else {
        const p = Math.min(1, Math.max(0, (time - c.t) / c.d));
        v = c.a + (c.b - c.a) * EASE[c.o.e || "out"](p);
      }
      const txt = K.fmt(v, c.o);
      if (txt !== c.last) { c.el.textContent = txt; c.last = txt; }
    }
    for (const h of (K.hooks || [])) h(time);
  };
  K.scene = (s, t0, t1, kind) => {
    const from = { opacity: 0 }, to = { opacity: 1, duration: 0.6, ease: "expo.out" };
    if (kind === "rise") { from.y = 44; to.y = 0; }
    else if (kind === "left") { from.x = 110; to.x = 0; }
    else if (kind === "right") { from.x = -110; to.x = 0; }
    else if (kind === "zoom") { from.scale = 1.07; to.scale = 1; from.transformOrigin = "50% 50%"; }
    else if (kind === "in") { from.scale = 0.93; to.scale = 1; from.transformOrigin = "50% 50%"; }
    from.filter = "blur(12px)"; to.filter = "blur(0px)";
    if (kind !== "none") tl.fromTo(s, from, to, t0 + 0.02);      // "none": complete on the very first frame (the cover)
    tl.to(s, { opacity: 0, filter: "blur(10px)", duration: 0.3, ease: "power2.in" }, t1 - 0.32);
  };
  /* heat maps: frames of a temperature field (uint8, scaled vmin..vmax) drawn on a canvas as a function of time */
  K.hooks = [];
  const B64 = (s) => { const b = atob(s), u = new Uint8Array(b.length); for (let i = 0; i < b.length; i++) u[i] = b.charCodeAt(i); return u; };
  K.heat = (sel, name, t0, t1, o) => {
    const d = window.HEAT[name], cv = document.querySelector(sel), ctx = cv.getContext("2d");
    if (!d.u) d.u = B64(d.b64);
    const lut = B64(window.HEAT.__lut);                       // 256 x RGB
    const off = document.createElement("canvas"); off.width = d.w; off.height = d.h;
    const octx = off.getContext("2d"), img = octx.createImageData(d.w, d.h), n = d.w * d.h;
    const ease = (o && o.ease) || "lin";
    let last = -1;
    K.hooks.push((time) => {
      let p = Math.min(1, Math.max(0, (time - t0) / Math.max(1e-6, t1 - t0)));
      if (ease === "inout") p = p < 0.5 ? 4 * p * p * p : 1 - Math.pow(-2 * p + 2, 3) / 2;
      const f = p * (d.n - 1), k = Math.min(d.n - 2, Math.floor(f)), w = d.n > 1 ? f - k : 0;
      const key = Math.round(f * 200);
      if (key === last) return;
      last = key;
      for (let i = 0; i < n; i++) {
        const a = d.u[(d.n > 1 ? k : 0) * n + i], b = d.n > 1 ? d.u[(k + 1) * n + i] : a;
        const v = Math.round(a + (b - a) * w) * 3;
        img.data[4 * i] = lut[v]; img.data[4 * i + 1] = lut[v + 1]; img.data[4 * i + 2] = lut[v + 2]; img.data[4 * i + 3] = 255;
      }
      octx.putImageData(img, 0, 0);
      ctx.imageSmoothingEnabled = true; ctx.imageSmoothingQuality = "high";
      ctx.clearRect(0, 0, cv.width, cv.height);
      ctx.drawImage(off, 0, 0, cv.width, cv.height);
    });
  };
  /* a number that follows a series sampled evenly between t0 and t1 */
  K.series = (sel, t0, t1, vals, o) => {
    const el = document.querySelector(sel);
    let last = null;
    K.hooks.push((time) => {
      const p = Math.min(1, Math.max(0, (time - t0) / Math.max(1e-6, t1 - t0)));
      const f = p * (vals.length - 1), k = Math.min(vals.length - 2, Math.floor(f)), w = f - k;
      const v = vals.length > 1 ? vals[k] + (vals[k + 1] - vals[k]) * w : vals[0];
      const txt = K.fmt(v, o || {});
      if (txt !== last) { el.textContent = txt; last = txt; }
    });
  };
  K.done = (id) => {
    tl.eventCallback("onUpdate", () => K.sync(tl.time()));
    window.addEventListener("hf-seek", (e) => K.sync(e.detail.time));
    window.__timelines = window.__timelines || {};
    window.__timelines[id] = tl;
    K.sync(0);
  };
  window.K = K;
})();
"""

CSS = f"""
* {{ margin: 0; padding: 0; box-sizing: border-box; }}
html, body {{ width: {W}px; height: {H}px; overflow: hidden; background: {BG}; }}
#root {{ position: relative; width: {W}px; height: {H}px; overflow: hidden; background: {BG}; font-family: Inter, sans-serif; color: {INK}; }}
.abs {{ position: absolute; }}
.scene {{ position: absolute; left: 0; top: 0; width: {W}px; height: {H}px; }}
.stage {{ position: absolute; left: 0; top: 0; width: {W}px; height: {H}px; }}
#bg {{ position: absolute; left: 0; top: 0; width: {W}px; height: {H}px; }}
#bg-grid {{ position: absolute; left: -80px; top: -80px; width: {W + 160}px; height: {H + 160}px;
  background-image: linear-gradient({LINE}55 1px, transparent 1px), linear-gradient(90deg, {LINE}55 1px, transparent 1px);
  background-size: 80px 80px; opacity: .55; }}
#bg-glow1 {{ position: absolute; left: -300px; top: -420px; width: 1300px; height: 1100px; border-radius: 50%;
  background: radial-gradient(closest-side, #1B3A7A66, transparent); }}
#bg-glow2 {{ position: absolute; left: 1000px; top: 420px; width: 1300px; height: 1100px; border-radius: 50%;
  background: radial-gradient(closest-side, #7A4A1244, transparent); }}
#bg-vig {{ position: absolute; left: 0; top: 0; width: {W}px; height: {H}px;
  background: radial-gradient(ellipse at center, transparent 55%, {BG}E6 100%); }}
#hud {{ position: absolute; left: 0; top: 0; width: {W}px; height: 96px; }}
#prog {{ position: absolute; left: 0; top: 0; width: {W}px; height: 4px; background: linear-gradient(90deg, {AMBER}, {CYAN}); }}
.sec {{ position: absolute; left: 80px; top: 44px; font-size: 22px; font-weight: 700; color: {AMBER}; letter-spacing: .14em; text-transform: uppercase; white-space: nowrap; }}
#caps {{ position: absolute; left: 0; top: 0; width: {W}px; height: {H}px; }}
.cap {{ position: absolute; left: 160px; top: 972px; width: {W - 320}px; text-align: center; }}
.cap span {{ display: inline-block; padding: 10px 28px 12px; border-radius: 14px; background: #060A13CC; font-size: 35px; font-weight: 600;
  color: {INK}; letter-spacing: .005em; box-shadow: 0 0 0 1.5px {LINE}; }}
.mono {{ font-family: {MONO}; }}
.pill {{ display: inline-block; padding: 9px 22px 10px; border-radius: 999px; border: 2px solid {LINE}; background: {PANEL2}; }}
"""

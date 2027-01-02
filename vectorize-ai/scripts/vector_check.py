"""Checks a finished vector file (SVG, EPS or PDF) and measures it against a
reference.

    python scripts/vector_check.py FILE [FILE ...] [--background keep] [--bg 255,255,255]

Only the written file is looked at, never the program's own data. Exit code 1
when a rule is broken."""
from __future__ import annotations

import argparse
import io
import math
import re
import shutil
import subprocess
import sys
import tempfile
import zlib
from dataclasses import dataclass, field
from xml.etree import ElementTree as ET

import cv2
import numpy as np
from PIL import Image
from shapely.geometry import LinearRing

AXIS_DRIFT = 0.5  # px: a line leaning less than this from end to end is an accident
_NUM = re.compile(r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")


@dataclass
class Contour:
    start: tuple[float, float]
    segs: list  # ("L", p) | ("C", p1, p2, p3)
    closed: bool = False

    def nodes(self) -> list[tuple[float, float]]:
        pts = [self.start] + [s[-1] for s in self.segs]
        return pts[:-1] if len(pts) > 1 and math.dist(pts[0], pts[-1]) < 1e-9 else pts

    def edges(self):
        """(kind, from, to) including the straight edge closepath draws."""
        p = self.start
        for s in self.segs:
            yield s[0], p, s[-1]
            p = s[-1]
        if self.closed and math.dist(p, self.start) > 1e-9:
            yield "L", p, self.start

    def flat(self, n: int = 24) -> np.ndarray:
        out, p = [np.array([self.start])], np.array(self.start, float)
        t = np.linspace(0, 1, n + 1)[1:, None]
        for s in self.segs:
            if s[0] == "L":
                out.append(np.array([s[1]]))
            else:
                a, b, c = (np.array(q, float) for q in s[1:])
                out.append((1 - t) ** 3 * p + 3 * (1 - t) ** 2 * t * a + 3 * (1 - t) * t * t * b + t ** 3 * c)
            p = np.array(s[-1], float)
        pts = np.concatenate(out).astype(float)
        if np.hypot(*(pts[0] - pts[-1])) < 1e-9:
            pts = pts[:-1]
        return pts


@dataclass
class Obj:
    contours: list[Contour]
    color: tuple | None  # 0..255 rgb, None = gradient
    rule: str = "nonzero"
    stroke: bool = False


@dataclass
class VectorFile:
    kind: str
    width: float
    height: float
    objects: list[Obj] = field(default_factory=list)
    images: int = 0
    bbox: tuple | None = None


def _area(p: np.ndarray) -> float:
    x, y = p[:, 0], p[:, 1]
    return 0.5 * float((x * np.roll(y, -1) - np.roll(x, -1) * y).sum())


# ---------------------------------------------------------------- SVG
def _arc(p0, rx, ry, rot, large, sweep, p1):
    """SVG elliptical arc -> cubics (F.6 of the SVG specification)."""
    if math.dist(p0, p1) < 1e-12:
        return []
    if rx == 0 or ry == 0:
        return [("L", p1)]
    f = math.radians(rot)
    c, s = math.cos(f), math.sin(f)
    dx, dy = (p0[0] - p1[0]) / 2, (p0[1] - p1[1]) / 2
    x, y = c * dx + s * dy, -s * dx + c * dy
    rx, ry = abs(rx), abs(ry)
    lam = (x / rx) ** 2 + (y / ry) ** 2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x
    k = math.sqrt(max(0.0, num / (rx * rx * y * y + ry * ry * x * x))) * (-1 if large == sweep else 1)
    cx1, cy1 = k * rx * y / ry, -k * ry * x / rx
    cx, cy = c * cx1 - s * cy1 + (p0[0] + p1[0]) / 2, s * cx1 + c * cy1 + (p0[1] + p1[1]) / 2
    a0 = math.atan2((y - cy1) / ry, (x - cx1) / rx)
    a1 = math.atan2((-y - cy1) / ry, (-x - cx1) / rx)
    da = a1 - a0
    if sweep and da < 0:
        da += 2 * math.pi
    if not sweep and da > 0:
        da -= 2 * math.pi
    n = max(1, int(math.ceil(abs(da) / (math.pi / 4))))
    h = da / n
    k = 4 / 3 * math.tan(h / 4)

    def pt(a, da_=0.0):
        u, v = math.cos(a) - da_ * math.sin(a), math.sin(a) + da_ * math.cos(a)
        return (cx + c * rx * u - s * ry * v, cy + s * rx * u + c * ry * v)

    out = [("C", pt(a0 + i * h, k), pt(a0 + (i + 1) * h, -k), pt(a0 + (i + 1) * h)) for i in range(n)]
    out[-1] = out[-1][:-1] + (p1,)
    return out


def _svg_path(d: str) -> list[Contour]:
    toks = re.findall(r"[a-zA-Z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?", d)
    i, cmd, cur, cons, c = 0, "", (0.0, 0.0), [], None

    def num():
        nonlocal i
        i += 1
        return float(toks[i - 1])

    def pt(rel):
        x, y = num(), num()
        return (round(cur[0] + x, 9), round(cur[1] + y, 9)) if rel else (x, y)

    while i < len(toks):
        if toks[i].isalpha():
            cmd = toks[i]
            i += 1
        rel, u = cmd.islower(), cmd.upper()
        if u == "M":
            cur = pt(rel)
            c = Contour(cur, [])
            cons.append(c)
            cmd = "l" if rel else "L"
        elif u == "Z":
            c.closed = True
            cur = c.start
        elif u in "HV":
            v = num()
            cur = ((cur[0] if rel else 0) + v, cur[1]) if u == "H" else (cur[0], (cur[1] if rel else 0) + v)
            c.segs.append(("L", cur))
        elif u == "L":
            cur = pt(rel)
            c.segs.append(("L", cur))
        elif u == "C":
            a, b, e = pt(rel), pt(rel), pt(rel)
            c.segs.append(("C", a, b, e))
            cur = e
        elif u == "Q":
            q, e = pt(rel), pt(rel)
            c.segs.append(("C", tuple(cur[k] + 2 / 3 * (q[k] - cur[k]) for k in (0, 1)), tuple(e[k] + 2 / 3 * (q[k] - e[k]) for k in (0, 1)), e))
            cur = e
        elif u == "A":
            rx, ry, rot, lg, sw = num(), num(), num(), num() != 0, num() != 0
            e = pt(rel)
            c.segs += _arc(cur, rx, ry, rot, lg, sw, e)
            cur = e
        else:
            raise ValueError(f"path command {cmd}")
    return cons


def _ellipse(cx, cy, rx, ry, rot):
    c, s = math.cos(math.radians(rot)), math.sin(math.radians(rot))
    k = 0.5522847498

    def t(u, v):
        return (cx + c * rx * u - s * ry * v, cy + s * rx * u + c * ry * v)

    return Contour(t(1, 0), [("C", t(1, k), t(k, 1), t(0, 1)), ("C", t(-k, 1), t(-1, k), t(-1, 0)), ("C", t(-1, -k), t(-k, -1), t(0, -1)), ("C", t(k, -1), t(1, -k), t(1, 0))], True)


def _hex(v):
    return tuple(int(v[i:i + 2], 16) for i in (1, 3, 5)) if v and v.startswith("#") else None


def parse_svg(data: bytes) -> VectorFile:
    root = ET.fromstring(data)
    vb = [float(x) for x in root.get("viewBox").split()]
    f = VectorFile("svg", vb[2], vb[3], bbox=(vb[0], vb[1], vb[0] + vb[2], vb[1] + vb[3]))

    def walk(el, style):
        tag = el.tag.split("}")[-1]
        st = {**style, **{k: el.get(k) for k in ("fill", "stroke", "fill-rule") if el.get(k)}}
        if tag == "image":
            f.images += 1
        cons = None
        g = lambda k, d=0.0: float(el.get(k, d))  # noqa: E731
        rot = [float(x) for x in _NUM.findall(el.get("transform", ""))]
        if tag == "path":
            cons = _svg_path(el.get("d"))
        elif tag in ("circle", "ellipse"):
            r = g("r")
            cons = [_ellipse(g("cx"), g("cy"), g("rx", r), g("ry", r), rot[0] if rot else 0.0)]
        elif tag == "polygon":
            v = [float(x) for x in _NUM.findall(el.get("points"))]
            p = list(zip(v[::2], v[1::2]))
            cons = [Contour(p[0], [("L", q) for q in p[1:]], True)]
        elif tag == "rect":
            x, y, w, h, r = g("x"), g("y"), g("width"), g("height"), g("rx")
            if r:
                r = min(r, w / 2, h / 2)
                X, Y = x + w, y + h
                corner = lambda u, v: f"A{r} {r} 0 0 1 {u} {v}"  # noqa: E731
                # begun so that closepath draws one of the longer sides
                top = f"{corner(X, y + r)}L{X} {Y - r}{corner(X - r, Y)}L{x + r} {Y}{corner(x, Y - r)}"
                if w >= h:
                    cons = _svg_path(f"M{X - r} {y}{top}L{x} {y + r}{corner(x + r, y)}Z")
                else:
                    cons = _svg_path(f"M{x} {y + r}{corner(x + r, y)}L{X - r} {y}{top}Z")
            else:
                cons = [Contour((x, y), [("L", (x + w, y)), ("L", (x + w, y + h)), ("L", (x, y + h))], True)]
            for c in cons:  # a side of no length, when the ends are half circles
                p, keep = c.start, []
                for g_ in c.segs:
                    if g_[0] == "C" or math.dist(p, g_[-1]) > 0.05:
                        keep.append(g_)
                        p = g_[-1]
                c.segs = keep
            if rot:
                a, cx, cy = math.radians(rot[0]), rot[1], rot[2]
                R = lambda p: (cx + math.cos(a) * (p[0] - cx) - math.sin(a) * (p[1] - cy), cy + math.sin(a) * (p[0] - cx) + math.cos(a) * (p[1] - cy))  # noqa: E731
                cons = [Contour(R(c.start), [(s[0], *map(R, s[1:])) for s in c.segs], True) for c in cons]
        if cons:
            fill, stroke = st.get("fill"), st.get("stroke")
            if fill != "none":
                f.objects.append(Obj(cons, _hex(fill), st.get("fill-rule") or "nonzero"))
            if stroke and stroke != "none":
                f.objects.append(Obj(cons, _hex(stroke), stroke=True))
        if tag != "defs":
            for ch in el:
                walk(ch, st)

    walk(root, {})
    return f


# ---------------------------------------------------------------- EPS / PDF
def _operators(text: str, f: VectorFile) -> None:
    """Path, colour and matrix operators shared by our EPS and PDF output."""
    m, stack, args, cons, cur, color = np.eye(3), [], [], [], None, (0, 0, 0)
    H = f.height

    def P(x, y):
        v = m @ np.array([x, y, 1.0])
        return (round(float(v[0]), 6), round(float(H - v[1]), 6))

    def mat(a):
        return np.array([[a[0], a[2], a[4]], [a[1], a[3], a[5]], [0, 0, 1.0]])

    for tok in re.findall(r"<<.*?>>|\[|\]|[^\s\[\]]+", text):
        if _NUM.fullmatch(tok):
            args.append(float(tok))
            continue
        if tok in ("m", "moveto"):
            cur = Contour(P(*args[-2:]), [])
            cons.append(cur)
        elif tok in ("l", "lineto"):
            cur.segs.append(("L", P(*args[-2:])))
        elif tok in ("c", "curveto"):
            a = args[-6:]
            cur.segs.append(("C", P(*a[:2]), P(*a[2:4]), P(*a[4:])))
        elif tok in ("h", "closepath"):
            cur.closed = True
        elif tok in ("rgb", "rg", "setrgbcolor", "RG"):
            color = tuple(255 * v for v in args[-3:])
        elif tok in ("cmyk", "k", "setcmykcolor", "K"):
            c, mm, y, k = args[-4:]
            color = tuple(255 * (1 - v) * (1 - k) for v in (c, mm, y))
        elif tok in ("f", "f*", "ef", "eofill", "fill", "s", "S", "stroke", "W*", "eoclip", "sh", "shfill"):
            if cons:
                grad = tok in ("W*", "eoclip")
                f.objects.append(Obj(cons, None if grad else color, "nonzero" if tok == "fill" else "evenodd", tok in ("s", "S", "stroke")))
            cons = []
        elif tok in ("gsave", "q"):
            stack.append((m, color))
        elif tok in ("grestore", "Q") and stack:
            m, color = stack.pop()
        elif tok == "translate":
            m = m @ mat([1, 0, 0, 1, *args[-2:]])
        elif tok == "scale":
            m = m @ mat([args[-2], 0, 0, args[-1], 0, 0])
        elif tok in ("cm", "concat"):
            m = m @ mat(args[-6:])
        elif tok in ("image", "colorimage", "imagemask", "Do"):
            f.images += 1
        args = []


def parse_eps(data: bytes) -> VectorFile:
    text = data.decode("latin-1")
    bb = [float(x) for x in re.search(r"%%HiResBoundingBox:([^\n]*)", text).group(1).split()]
    cv = re.search(r"%%VZCanvas:([^\n]*)", text)
    w, h = [float(x) for x in cv.group(1).split()] if cv else bb[2:]
    f = VectorFile("eps", w, h, bbox=(bb[0], h - bb[3], bb[2], h - bb[1]))
    _operators("\n".join(ln for ln in text.split("%%EndProlog")[1].splitlines() if not ln.startswith("%")), f)
    return f


def parse_pdf(data: bytes) -> VectorFile:
    bb = [float(x) for x in re.search(rb"/MediaBox \[([^\]]*)\]", data).group(1).split()]
    cv = re.search(rb"/VZCanvas \[([^\]]*)\]", data)
    w, h = [float(x) for x in cv.group(1).split()] if cv else bb[2:]
    f = VectorFile("pdf", w, h, images=data.count(b"/Subtype /Image"), bbox=(bb[0], h - bb[3], bb[2], h - bb[1]))
    i = data.index(b"stream\n", data.index(b"4 0 obj")) + 7
    _operators(zlib.decompressobj().decompress(data[i:]).decode("latin-1"), f)
    return f


def parse(data: bytes) -> VectorFile:
    if data[:4] == b"%PDF":
        return parse_pdf(data)
    return parse_eps(data) if data[:2] == b"%!" else parse_svg(data)


# ---------------------------------------------------------------- checks
def winding(polys, shape, k: float) -> np.ndarray:
    """Winding number of every pixel centre (exact scan conversion; no
    outline is drawn, so shapes are not inflated by half a pixel)."""
    h, w = shape
    acc = np.zeros(h * (w + 1), np.int32)
    for p in polys:
        a = np.asarray(p, float) * k - 0.5  # pixel centres at integers
        b = np.roll(a, -1, axis=0)
        up = a[:, 1] < b[:, 1]
        lo, hi = np.where(up[:, None], a, b), np.where(up[:, None], b, a)
        r0 = np.clip(np.ceil(lo[:, 1]), 0, h).astype(int)
        r1 = np.clip(np.ceil(hi[:, 1]), 0, h).astype(int)
        n = r1 - r0
        e = np.repeat(np.arange(len(a)), n)
        if e.size == 0:
            continue
        rows = np.arange(e.size) - np.repeat(np.cumsum(n) - n, n) + r0[e]
        t = (rows - lo[e, 1]) / (hi[e, 1] - lo[e, 1])
        x = np.clip(np.ceil(lo[e, 0] + t * (hi[e, 0] - lo[e, 0])), 0, w).astype(int)
        sg = np.where(up[e], 1, -1)
        acc += np.bincount(rows * (w + 1) + x, weights=sg, minlength=acc.size).astype(np.int32)
    return np.cumsum(acc.reshape(h, w + 1), axis=1)[:, :w]


def render_labels(f: VectorFile, k: float = 4.0, rule: str | None = None, window=None) -> np.ndarray:
    """(h, w, 3) float image, NaN where nothing is painted. ``window``:
    (left, top, width, height) in file units instead of the whole page."""
    x0, y0, w_, h_ = window or (0.0, 0.0, f.width, f.height)
    shape = (int(round(h_ * k)), int(round(w_ * k)))
    out = np.full(shape + (3,), np.nan, np.float32)
    for o in f.objects:
        if o.stroke:
            continue
        polys = [c.flat() - (x0, y0) for c in o.contours]
        # only the window the object covers
        lo = np.maximum(np.floor(np.min([p.min(0) for p in polys], 0) * k).astype(int) - 1, 0)
        hi = np.minimum(np.ceil(np.max([p.max(0) for p in polys], 0) * k).astype(int) + 1, shape[::-1])
        if (hi <= lo).any():
            continue
        wn = winding([p - lo / k for p in polys], (hi[1] - lo[1], hi[0] - lo[0]), k)
        m = wn % 2 != 0 if (rule or o.rule) == "evenodd" else wn != 0
        out[lo[1] : hi[1], lo[0] : hi[0]][m] = o.color if o.color is not None else (128, 128, 128)
    return out


def check(f: VectorFile, background: str = "transparent", bg=(255, 255, 255), unit: float = 1.0) -> dict[str, list]:
    """Rule -> violations. ``unit`` = file units per source pixel."""
    v: dict[str, list] = {k: [] for k in ("strokes", "raster", "duplicates", "background", "open", "repeated_end", "loose_end", "self_intersection", "collinear", "micro", "tilted", "direction", "fill_rule")}
    if f.images:
        v["raster"].append(f.images)
    seen: dict = {}
    for oi, o in enumerate(f.objects):
        if o.stroke:
            v["strokes"].append(oi)
        flats = [c.flat() for c in o.contours]
        if background == "transparent" and not o.stroke:
            x0, y0 = np.min([p.min(0) for p in flats], 0)
            x1, y1 = np.max([p.max(0) for p in flats], 0)
            full = (x1 - x0) * (y1 - y0) >= 0.98 * f.width * f.height and len(o.contours[0].nodes()) == 4
            same = o.color is not None and max(abs(a - b) for a, b in zip(o.color, bg)) <= 12
            if full or same:
                v["background"].append((oi, "canvas" if full else "colour"))
        for ci, (c, p) in enumerate(zip(o.contours, flats)):
            key = frozenset((round(x, 1), round(y, 1)) for x, y in c.nodes())
            if key in seen and len(key) > 1:
                v["duplicates"].append((seen[key], (oi, ci)))
            seen.setdefault(key, (oi, ci))
            if not c.closed:
                v["open"].append((oi, ci))
            # a straight last side is left to closepath; a curve that closes
            # the contour has to end in the very point it began in
            gap = math.dist(c.segs[-1][-1], c.start) if c.segs else 1.0
            if c.segs and c.segs[-1][0] == "L" and gap < 1e-6:
                v["repeated_end"].append((oi, ci))
            if c.segs and c.segs[-1][0] == "C" and 1e-6 < gap < 0.25 * unit:
                v["loose_end"].append((oi, ci, round(gap, 4)))
            if p.shape[0] >= 4 and not LinearRing(p).is_simple:
                v["self_intersection"].append((oi, ci, tuple(p.mean(0).round(1))))
            E = list(c.edges())
            for (k0, a, m), (k1, _, b) in zip(E, E[1:] + E[:1]):
                if k0 == k1 == "L":
                    a_, m_, b_ = np.array(a), np.array(m), np.array(b)
                    ln = np.hypot(*(b_ - a_))
                    if ln < 1e-9 or abs(np.cross(np.append(b_ - a_, 0), np.append(m_ - a_, 0))[2]) / ln < 0.03 * unit:
                        v["collinear"].append((oi, ci, m))
            leaning = [(math.dist(a, b), math.atan2(b[1] - a[1], b[0] - a[0])) for k0, a, b in E if k0 == "L"]
            leaning = [(ln, t) for ln, t in leaning if min(abs(math.sin(t)), abs(math.cos(t))) * ln > AXIS_DRIFT * unit]
            for k0, a, b in E:
                ln = math.dist(a, b)
                if ln < 0.05 * unit:
                    v["micro"].append((oi, ci, a))
                elif k0 == "L":
                    drift = min(abs(a[0] - b[0]), abs(a[1] - b[1]))
                    # the end of a bar that leans on purpose leans with it
                    t = math.atan2(b[1] - a[1], b[0] - a[0])
                    along = any(l2 > ln and abs(math.sin(2 * (t - t2))) < 0.02 for l2, t2 in leaning)
                    if 0.012 * unit < drift <= AXIS_DRIFT * unit and drift / ln < math.sin(math.radians(3)) and not along:
                        v["tilted"].append((oi, ci, a, b, round(math.degrees(math.asin(drift / ln)), 2)))
        if not o.stroke:
            for ci, p in enumerate(flats):
                depth = sum(cv2.pointPolygonTest(q.astype(np.float32), tuple(map(float, p[0])), False) > 0 for cj, q in enumerate(flats) if cj != ci)
                if (_area(p) > 0) != (depth % 2 == 0):
                    v["direction"].append((oi, ci))
    a, b = render_labels(f, 2 / unit, "nonzero"), render_labels(f, 2 / unit, "evenodd")
    diff = int((~((a == b) | (np.isnan(a) & np.isnan(b)))).any(-1).sum())
    if diff:
        v["fill_rule"].append(diff)
    return v


def raw_strokes(data: bytes) -> list[str]:
    """Anything in the text of a file that could draw an outline, whether or
    not the drawing model of this checker knows it."""
    if b"<svg" in data[:2000]:
        text = data.decode("utf-8", "replace")
        return [m for m in re.findall(r"stroke[\w-]*\s*[=:]\s*[\"']?\s*[^\"';>]*", text) if not re.search(r"[=:]\s*[\"']?\s*none", m)]
    if data.startswith(b"%PDF"):
        bodies = []
        for m in re.finditer(rb"stream\r?\n(.*?)\r?\nendstream", data, re.S):
            try:
                bodies.append(zlib.decompress(m.group(1)))
            except zlib.error:
                bodies.append(m.group(1))
        text = b"\n".join(b for b in bodies if b.isascii()).decode("latin-1")
        return re.findall(r"(?<![\w/*])(?:S|s|B\*?|b\*?|w)(?![\w*])", text)
    text = "\n".join(l for l in data.decode("latin-1").splitlines() if not l.startswith("%"))
    return re.findall(r"(?<![\w/])(?:stroke|strokepath|setlinewidth|S|s|B|b)(?!\w)|/\w+\s*\{[^}]*stroke[^}]*\}", text)


def _paper(source: np.ndarray) -> np.ndarray:
    return np.median(np.concatenate([source[0], source[-1], source[:, 0], source[:, -1]]), 0)


def ghostscript(data: bytes, source: np.ndarray, k: int = 8) -> np.ndarray | None:
    """An EPS file as another program draws it: RGB, ``k`` pixels per pixel of
    ``source``, on paper of the source's background colour. None where
    Ghostscript is missing."""
    gs = shutil.which("gs")
    if gs is None:
        return None
    h, w = source.shape[:2]
    f = parse(data)
    paper = " ".join(f"{v / 255:.4f}" for v in _paper(source))
    # (by default every pixel an outline touches is filled, half a pixel too much)
    setup = f"0 0 .setfilladjust2 gsave {paper} setrgbcolor clippath fill grestore"
    args = [gs, "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=ppmraw", f"-r{72 * k * w / f.width}", f"-g{w * k}x{h * k}", "-sOutputFile=-"]
    with tempfile.NamedTemporaryFile(suffix=".eps") as t:
        t.write(data)
        t.flush()
        raw = subprocess.run([*args, "-c", setup, "-f", t.name], capture_output=True, check=True).stdout
    return np.asarray(Image.open(io.BytesIO(raw)).convert("RGB"))


def areas(f: VectorFile, source: np.ndarray, painted: np.ndarray | None = None) -> list[dict]:
    """Painted area of every visible shape against the source picture.

    The finished file is drawn (or given, drawn by another program, as
    ``painted``: RGB, a whole number of pixels per source pixel) and laid
    over ``source`` (h, w, 3). Around every patch of one colour the
    difference of the two, measured along the step from that colour to its
    neighbour's, is the area the drawing has too much or too little. Works on
    any flat picture, no knowledge of the true shapes is needed."""
    h, w = source.shape[:2]
    u = f.width / w  # file units per source pixel
    src = source.astype(np.float32)
    paper = _paper(source)  # what shows where nothing is painted

    def draw(window, k):
        x, y, a, b = window
        q = render_labels(f, k / u, window=(x * u, y * u, a * u, b * u))
        return np.where(np.isnan(q), paper, q).astype(np.float32)

    lab = draw((0, 0, w, h), 2)
    code = (lab[..., 0] * 65536 + lab[..., 1] * 256 + lab[..., 2]).astype(np.int64)
    small = code[1::2, 1::2]
    out = []
    for v in np.unique(code):
        col = np.array([v >> 16, (v >> 8) & 255, v & 255], np.float32)
        n, comp, stats, _ = cv2.connectedComponentsWithStats((code == v).astype(np.uint8), connectivity=4)
        for i in range(1, n):
            x, y, bw, bh, area = stats[i]
            if area < 16:
                continue
            X0, Y0, X1, Y1 = max(x // 2 - 3, 0), max(y // 2 - 3, 0), min((x + bw) // 2 + 4, w), min((y + bh) // 2 + 4, h)
            win = (slice(Y0, Y1), slice(X0, X1))
            size = (X1 - X0, Y1 - Y0)
            if painted is None:
                k = int(np.clip(math.sqrt(4e6 / (size[0] * size[1])), 4, 16))
                fine = draw((X0, Y0, *size), k)
            else:
                k = painted.shape[1] // w
                fine = painted[Y0 * k : Y1 * k, X0 * k : X1 * k].astype(np.float32)
            diff = cv2.resize(fine, size, interpolation=cv2.INTER_AREA) - src[win]
            mine = cv2.resize((comp[Y0 * 2 : Y1 * 2, X0 * 2 : X1 * 2] == i).astype(np.float32), size, interpolation=cv2.INTER_AREA)
            zone = cv2.dilate((mine > 0).astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
            inner = cv2.erode((mine >= 1).astype(np.uint8), np.ones((3, 3), np.uint8)) > 0
            other = small[win] != v
            if not other.any():
                continue
            # colour on the far side: of the nearest pixel that is not this one
            _, near = cv2.distanceTransformWithLabels((~other).astype(np.uint8), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
            of = np.zeros(near.max() + 1, np.int64)
            of[near[other]] = small[win][other]
            far = of[near]
            step = col - np.stack([far >> 16, (far >> 8) & 255, far & 255], -1).astype(np.float32)
            share = (diff * step).sum(-1) / np.maximum((step * step).sum(-1), 1.0)
            excess, px = float(share[zone & ~inner].sum()), area / 4
            out.append({"colour": tuple(int(c) for c in col), "at": (int(x // 2), int(y // 2)), "area": float(px), "error": excess / max(px - excess, 1e-6)})
    return out


def _boundary(m):
    return m ^ cv2.erode(m, np.ones((3, 3), np.uint8), borderType=cv2.BORDER_REPLICATE)


def compare(mask: np.ndarray, ref: np.ndarray, k: float, zone: np.ndarray | None = None) -> dict:
    """IoU and edge deviation (source px) of two boolean masks at ``k``x."""
    mask, ref = mask.astype(np.uint8), ref.astype(np.uint8)
    if zone is not None:
        mask, ref = mask * zone, ref * zone
    iou = float((mask & ref).sum()) / max(1, int((mask | ref).sum()))
    A, B = _boundary(mask), _boundary(ref)
    if not A.any() or not B.any():
        return {"iou": iou, "p95": math.inf, "max": math.inf}
    d = [cv2.distanceTransform(1 - y, cv2.DIST_L2, 5)[x > 0] / k for x, y in ((A, B), (B, A))]
    return {"iou": iou, "p95": float(max(np.percentile(x, 95) for x in d)), "max": float(max(x.max() for x in d))}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+")
    ap.add_argument("--background", default="transparent", choices=("transparent", "keep"))
    ap.add_argument("--bg", default="255,255,255", help="background colour of the source")
    ap.add_argument("--source", help="the picture the files were made from: compare the painted area of every shape (flat pictures, page = whole picture)")
    ap.add_argument("--area", type=float, default=3.0, help="largest allowed difference of area, percent")
    a = ap.parse_args()
    bad = 0
    for path in a.files:
        data = open(path, "rb").read()
        f = parse(data)
        v = {k: x for k, x in check(f, a.background, tuple(int(x) for x in a.bg.split(","))).items() if x}
        raw = raw_strokes(data)
        if raw:
            v["stroke operators"] = raw
        if a.source:
            with Image.open(a.source) as im:
                src = np.asarray(im.convert("RGB"))
            wrong = [r for r in areas(f, src) if abs(r["error"]) > a.area / 100]
            if wrong:
                v["area"] = sorted(wrong, key=lambda r: -abs(r["error"]))
        cons = [c for o in f.objects for c in o.contours]
        print(f"{'FAIL' if v else 'ok  '} {path}: {len(f.objects)} objects, {len(cons)} contours, {sum(len(c.nodes()) for c in cons)} nodes")
        for k, x in v.items():
            print(f"     {k}: {len(x)}  e.g. {x[0]}")
        bad += bool(v)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())

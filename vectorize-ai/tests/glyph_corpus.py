"""Small round letters and digits with their exact outlines, taken from the
font files: corners and tangents of a result can be compared with the truth,
which overlap alone does not tell (a bent arc covers almost the same pixels)."""
from __future__ import annotations

import io
import math
import os
from dataclasses import dataclass

import cv2
import numpy as np
from PIL import Image

from clean_corpus import K

FONTS = {
    "inter": "/usr/share/fonts/opentype/inter/Inter-Bold.otf",
    "nimbus": "/usr/share/fonts/opentype/urw-base35/NimbusSans-Bold.otf",
    "carlito": "/usr/share/fonts/truetype/crosextra/Carlito-Bold.ttf",
    "dejavu": "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
}
GLYPHS = "CS2306"
HEIGHTS = (12.0, 13.0, 14.0, 15.0)
CORNER = math.radians(25)


@dataclass
class Glyph:
    char: str
    height: float
    origin: tuple[float, float]  # top left, px
    loops: list  # dense outlines (n, 2) in px


@dataclass
class Sheet:
    data: bytes
    glyphs: list[Glyph]
    size: tuple[int, int]


def _outline(path: str, ch: str, height: float):
    """Loops of a glyph, scaled so that a capital H is ``height`` px."""
    from fontTools.pens.recordingPen import DecomposingRecordingPen
    from fontTools.ttLib import TTFont

    f = TTFont(path)
    gs, cmap = f.getGlyphSet(), f.getBestCmap()

    def record(c):
        pen = DecomposingRecordingPen(gs)
        gs[cmap[ord(c)]].draw(pen)
        loops, cur = [], []
        for op, a in pen.value:
            if op == "moveTo":
                cur = [np.array(a, float)]
            elif op == "lineTo":
                n = max(2, int(np.hypot(*(np.array(a[0]) - cur[-1][-1])) / 12))
                t = np.linspace(0, 1, n + 1)[1:, None]
                cur.append(cur[-1][-1] + (np.array(a[0], float) - cur[-1][-1]) * t)
            elif op == "curveTo":
                t = np.linspace(0, 1, 33)[1:, None]
                p = [cur[-1][-1], *(np.array(q, float) for q in a)]
                cur.append((1 - t) ** 3 * p[0] + 3 * (1 - t) ** 2 * t * p[1] + 3 * (1 - t) * t * t * p[2] + t**3 * p[3])
            elif op == "qCurveTo":
                q = [np.array(v, float) for v in a]
                on = [0.5 * (u + v) for u, v in zip(q[:-2], q[1:-1])] + [q[-1]]
                for c1, e in zip(q[:-1], on):
                    t = np.linspace(0, 1, 17)[1:, None]
                    s = cur[-1][-1]
                    cur.append((1 - t) ** 2 * s + 2 * (1 - t) * t * c1 + t * t * e)
            else:
                p = np.concatenate([c.reshape(-1, 2) for c in cur])
                n = max(2, int(np.hypot(*(p[0] - p[-1])) / 12))
                p = np.concatenate([p, p[-1] + (p[0] - p[-1]) * np.linspace(0, 1, n + 1)[1:, None]])
                keep = np.hypot(*np.diff(p, axis=0).T) > 1e-6
                if keep.sum() > 2:  # (fonts may carry single anchor points)
                    loops.append(p[:-1][keep])
        return loops

    cap = max(p[:, 1].max() for p in record("H"))
    k = height / cap
    return [np.stack([p[:, 0] * k, height - p[:, 1] * k], 1) for p in record(ch)]


def sheet(font: str, fmt: str = "PNG", glyphs: str = GLYPHS, heights=HEIGHTS, quality: int = 90) -> Sheet:
    from vector_check import winding

    rng = np.random.default_rng(len(font) * 7 + len(glyphs))
    cw, rh = 24, 26
    w, h = cw * len(glyphs) + 8, rh * len(heights) + 8
    cov = np.zeros((h * K, w * K), np.uint8)
    out = []
    for r, px in enumerate(heights):
        for c, ch in enumerate(glyphs):
            o = np.array([8 + c * cw, 9 + r * rh]) + rng.uniform(0, 1, 2)
            loops = [p + o for p in _outline(FONTS[font], ch, px)]
            cov[winding(loops, cov.shape, K) != 0] = 255
            out.append(Glyph(ch, px, tuple(o), loops))
    a = cv2.resize(cov, (w, h), interpolation=cv2.INTER_AREA).astype(np.float32)[..., None] / 255
    rgb = 255 * (1 - a) + np.array((238, 24, 32), np.float32) * a
    buf = io.BytesIO()
    Image.fromarray(np.round(rgb).astype(np.uint8)).save(buf, fmt, **({"quality": quality} if fmt == "JPEG" else {}))
    return Sheet(buf.getvalue(), out, (w, h))


def _tangents(p):
    """Unit direction of every edge, and the turn at every point."""
    d = np.roll(p, -1, 0) - p
    d = d / np.maximum(np.hypot(*d.T), 1e-12)[:, None]
    e = np.roll(d, 1, 0)
    return d, np.arctan2(e[:, 0] * d[:, 1] - e[:, 1] * d[:, 0], (e * d).sum(1))


def _corners(loops, step=0.25):
    """Points where the outline turns sharply (within a quarter of a pixel)."""
    out = []
    for p in loops:
        _, t = _tangents(p)
        s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
        for i in np.nonzero(np.abs(t) > math.radians(4))[0]:
            near = np.abs(s - s[i]) <= step
            if abs(t[near].sum()) > CORNER and abs(t[i]) >= np.abs(t[near]).max() - 1e-9:
                out.append((*p[i], t[near].sum()))
    return np.array(out).reshape(-1, 3)


def judge(contours, g: Glyph) -> dict:
    """``contours``: parsed contours of one glyph in source pixels."""
    from vector_check import winding

    got = [c.flat(32) for c in contours]
    got = [p[np.hypot(*(np.roll(p, -1, 0) - p).T) > 1e-6] for p in got]
    lo = np.floor(np.concatenate(g.loops).min(0)) - 2
    k = 16
    shape = tuple(int(v) for v in (np.ptp(np.concatenate(g.loops), axis=0)[::-1] + 6) * k)
    a = winding([p - lo for p in got], shape, k) != 0
    b = winding([p - lo for p in g.loops], shape, k) != 0
    ca, cb = _corners(got), _corners(g.loops)
    far = lambda p, q, r: [x for x in p if not len(q) or np.hypot(*(q[:, :2] - x[:2]).T).min() > r]  # noqa: E731
    false = far(ca, cb, 1.2)
    missed = far([c for c in cb if abs(c[2]) > math.radians(45)], ca, 1.2)
    # direction of the outline along its way, away from true corners
    T = np.concatenate(g.loops)
    Td = np.concatenate([_tangents(p)[0] for p in g.loops])
    err, wt = [], []
    for p in got:
        d = np.roll(p, -1, 0) - p
        ln = np.hypot(*d.T)
        m = p + 0.5 * d
        j = ((m[:, None] - T[None]) ** 2).sum(-1).argmin(1)
        x = np.abs(np.arctan2(d[:, 0] * Td[j, 1] - d[:, 1] * Td[j, 0], (d * Td[j]).sum(1)))
        x = np.minimum(x, math.pi - x)
        ok = np.ones(len(m), bool) if not len(cb) else np.hypot(m[:, None, 0] - cb[None, :, 0], m[:, None, 1] - cb[None, :, 1]).min(1) > 0.9
        err.append(np.degrees(x[ok]))
        wt.append(ln[ok])
    e, w_ = np.concatenate(err), np.concatenate(wt)
    return {
        "iou": float((a & b).sum() / max((a | b).sum(), 1)),
        "area": float(a.sum() / b.sum() - 1),
        "false": len(false),
        "missed": len(missed),
        "tangent": float((e * w_).sum() / w_.sum()),
        "bent": float(w_[e > 20].sum()),  # px of outline more than 20 degrees off
        "corners": false,
    }


def results(f, s: Sheet) -> list[tuple[Glyph, dict, list]]:
    """Judgement of every glyph in a parsed file."""
    from vector_check import Contour

    u = s.size[0] / f.width
    cons = []
    for o in f.objects:
        for c in o.contours:
            cons.append(Contour(tuple(np.multiply(c.start, u)), [(q[0], *(tuple(np.multiply(v, u)) for v in q[1:])) for q in c.segs], True))
    out = []
    for g in s.glyphs:
        p = np.concatenate(g.loops)
        lo, hi = p.min(0) - 2, p.max(0) + 2
        mine = [c for c in cons if np.all(c.flat().mean(0) > lo) and np.all(c.flat().mean(0) < hi)]
        out.append((g, judge(mine, g) if mine else {"iou": 0.0, "area": -1.0, "false": 9, "missed": 9, "tangent": 90.0, "bent": 99.0, "corners": []}, mine))
    return out

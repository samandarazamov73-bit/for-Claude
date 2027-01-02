"""Bottle silhouettes: a short, (almost) straight neck between two corners or
small fillets. Shape of the neck's sides is known exactly."""
from __future__ import annotations

import io
import math
from dataclasses import dataclass

import cv2
import numpy as np
from PIL import Image, ImageFilter

K = 16


@dataclass
class Neck:
    right: tuple  # (x at the top, y0, x at the bottom, y1) of the straight part
    left: tuple


def _fillet(p, r):
    """Corners of a polygon rounded with radius r[i]."""
    out = []
    n = len(p)
    for i in range(n):
        a, b, c = np.array(p[i - 1], float), np.array(p[i], float), np.array(p[(i + 1) % n], float)
        if r[i] <= 0:
            out.append(b[None])
            continue
        u, v = (a - b) / np.hypot(*(a - b)), (c - b) / np.hypot(*(c - b))
        phi = math.acos(float(np.clip(u @ v, -1, 1)))
        t = r[i] / math.tan(phi / 2)
        m = b + (u + v) / np.hypot(*(u + v)) * (r[i] / math.sin(phi / 2))
        s, e = b + u * t - m, b + v * t - m
        w = np.linspace(0, 1, 24)[:, None]
        d = s * (1 - w) + e * w
        out.append(m + d / np.hypot(*d.T)[:, None] * r[i])
    return np.concatenate(out)


def necks(fmt="JPEG", quality=88, blur=0.0, seed=1, n=12, subsampling=2, enlarged=None):
    """(picture, [Neck]): ``n`` bottles with sides slanted by up to 2.5 px
    over some 24 px and fillets of 0 to 3 px. ``enlarged`` = (factor,
    quality): first reduced by the factor, compressed and brought back."""
    from vector_check import winding

    rng = np.random.default_rng(seed)
    cols = 4
    rows = math.ceil(n / cols)
    w, h = 130 * cols, 130 * rows
    cov = np.zeros((h * K, w * K), np.uint8)
    out = []
    for i in range(n):
        ox, oy = 130 * (i % cols) + 65 + rng.uniform(0, 1), 130 * (i // cols) + 8 + rng.uniform(0, 1)
        half, ln, slant = rng.uniform(13, 19), rng.uniform(20, 30), rng.uniform(-2.5, 2.5) * (i % 3 > 0)
        r = rng.uniform(1, 3) * (i % 2)
        y0, y1 = oy + 26, oy + 26 + ln
        t, b = half, half + slant
        poly = [(ox - 34, oy), (ox + 34, oy), (ox + 34, y0 - 4), (ox + t, y0), (ox + b, y1), (ox + 48, y1 + 18), (ox + 48, y1 + 58), (ox - 48, y1 + 58), (ox - 48, y1 + 18), (ox - b, y1), (ox - t, y0), (ox - 34, y0 - 4)]
        rad = [4, 4, 0, r, r, 9, 5, 5, 9, r, r, 0]
        p = _fillet(poly, rad)
        cov |= (winding([p], cov.shape, K) != 0).astype(np.uint8)
        out.append(Neck((ox + t, y0, ox + b, y1), (ox - t, y0, ox - b, y1)))
    a = cv2.resize(cov * 255, (w, h), interpolation=cv2.INTER_AREA).astype(np.float32)[..., None] / 255
    im = Image.fromarray(np.round(255 * (1 - a) + np.array((238, 24, 32), np.float32) * a).astype(np.uint8))
    if blur:
        im = im.filter(ImageFilter.GaussianBlur(blur))
    if enlarged:
        f, q = enlarged
        buf = io.BytesIO()
        im.resize((round(w * f), round(h * f)), Image.BOX).save(buf, "JPEG", quality=q)
        im = Image.open(io.BytesIO(buf.getvalue())).convert("RGB").resize((w, h), Image.BICUBIC)
    buf = io.BytesIO()
    im.save(buf, fmt, **({"quality": quality, "subsampling": subsampling} if fmt == "JPEG" else {}))
    return buf.getvalue(), out, (w, h)


def _dense(p):
    """Points at most 0.3 px apart along a closed outline."""
    out = []
    for a, b in zip(p, np.roll(p, -1, 0)):
        k = max(1, int(np.hypot(*(b - a)) / 0.3))
        out.append(a + (b - a) * np.linspace(0, 1, k + 1)[:-1, None])
    return np.concatenate(out)


def sides(f, necks_, size):
    """For every side of every neck: largest distance of the outline from the
    true straight side, whether it is one line, and its changes of bend."""
    u = size[0] / f.width
    res = []
    for nk in necks_:
        for x0, y0, x1, y1 in (nk.right, nk.left):
            m0, m1 = y0 + 0.2 * (y1 - y0), y1 - 0.2 * (y1 - y0)
            best = None
            for o in f.objects:
                for c in o.contours:
                    q = _dense(c.flat(48) * u)
                    X = x0 + (q[:, 1] - y0) / (y1 - y0) * (x1 - x0)
                    ok = (q[:, 1] > m0) & (q[:, 1] < m1) & (np.abs(q[:, 0] - X) < 4)
                    nodes = np.array(c.nodes()) * u
                    Xn = x0 + (nodes[:, 1] - y0) / (y1 - y0) * (x1 - x0)
                    inner = int(((nodes[:, 1] > m0) & (nodes[:, 1] < m1) & (np.abs(nodes[:, 0] - Xn) < 4)).sum())
                    # curved stretches that lie along the side
                    curved, at = False, np.array(c.start) * u
                    for s in c.segs:
                        e = np.array(s[-1]) * u
                        my = 0.5 * (at + e)
                        if s[0] == "C" and abs(my[0] - (x0 + x1) / 2) < 4 and y0 < my[1] < y1 and abs(e[1] - at[1]) > 0.3 * (y1 - y0):
                            curved = True
                        at = e
                    if ok.any() or inner or curved:
                        d = float(np.abs(q[ok, 0] - X[ok]).max()) if ok.any() else 0.0
                        best = (d, curved, inner)
            res.append(best or (9.0, True, 9))
    return res

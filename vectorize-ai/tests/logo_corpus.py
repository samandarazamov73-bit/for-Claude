"""Ten invented logos of different kinds, with a known exact shape: thin
lines, tiny lettering, circles, many colours, strong compression, a picture
enlarged from a small one. Same conventions as ``clean_corpus``."""
from __future__ import annotations

import io
import math
import os

import cv2
import numpy as np
from PIL import Image, ImageFont

from clean_corpus import FONTS, Canvas, Case, K

_MORE = {
    "light": ("/usr/share/fonts/opentype/inter/Inter-Light.otf", *FONTS["regular"]),
    "italic": ("/usr/share/fonts/truetype/crosextra/Caladea-BoldItalic.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf"),
    **FONTS,
}


def font(kind: str, px: float):
    p = next(p for p in _MORE[kind] if os.path.exists(p))
    return ImageFont.truetype(p, int(round(px * K)))


def centred(c: Canvas, x, y, s, f, col, gap=0.0):
    w = sum(f.getlength(ch) / K + gap for ch in s) - gap
    c.text(x - w / 2, y, s, f, col, gap)


def stroke(c: Canvas, pts, w, col, closed=False):
    """A line of width ``w`` along points, square ends, mitred joints."""
    p = np.array(pts, float)
    n = len(p)
    L, R = [], []
    for i in range(n):
        a = p[i] - p[i - 1] if i or closed else p[1] - p[0]
        b = p[(i + 1) % n] - p[i] if i < n - 1 or closed else a
        a, b = a / np.hypot(*a), b / np.hypot(*b)
        m = np.array([-(a + b)[1], (a + b)[0]])
        m /= np.hypot(*m)
        m *= w / 2 / max(float(m @ np.array([-a[1], a[0]])), 0.3)
        L.append(p[i] + m)
        R.append(p[i] - m)
    if closed:
        for k in range(n):
            j = (k + 1) % n
            c.poly([L[k], L[j], R[j], R[k]], col)
    else:
        c.poly(L + R[::-1], col)


def arc(cx, cy, r, a0, a1, n=180, ry=None):
    t = np.radians(np.linspace(a0, a1, n))
    return np.stack([cx + r * np.cos(t), cy + (ry or r) * np.sin(t)], 1)


def star(cx, cy, R, r, n=5, rot=-90.0):
    return [(cx + (r if i % 2 else R) * math.cos(math.radians(rot + 180 * i / n)), cy + (r if i % 2 else R) * math.sin(math.radians(rot + 180 * i / n))) for i in range(2 * n)]


def bezier(*p, n=80):
    t = np.linspace(0, 1, n)[:, None]
    a, b, c, d = (np.array(v, float) for v in p)
    return (1 - t) ** 3 * a + 3 * t * (1 - t) ** 2 * b + 3 * t * t * (1 - t) * c + t**3 * d


def enlarged(case: Case, factor: float, first: int, second: int) -> Case:
    """The same picture after a life on the web: reduced, compressed,
    enlarged, compressed again."""
    im = Image.open(io.BytesIO(case.data)).convert("RGB")
    w, h = im.size
    for size, q in (((round(w * factor), round(h * factor)), first), ((w, h), second)):
        im = im.resize(size, Image.BOX if size[0] < w else Image.BICUBIC)
        b = io.BytesIO()
        im.save(b, "JPEG", quality=q)
        im = Image.open(io.BytesIO(b.getvalue())).convert("RGB")
    return Case(case.name, b.getvalue(), case.palette, case.truth, case.small, case.size)


def thin_lines():
    c = Canvas(420, 300, [(255, 255, 255), (28, 60, 52)])
    stroke(c, [(70.3, 190), (150, 70.4), (196, 139), (226, 96), (292, 190)], 1.6, 1)
    stroke(c, arc(300.5, 70.5, 26, 0, 360)[:-1], 1.2, 1, True)
    for k in range(4):
        stroke(c, [(60, 204.3 + 7 * k), (360, 204.3 + 7 * k)], 1.0 + 0.4 * k, 1)
    stroke(c, bezier((84, 176), (130, 150), (160, 196), (250, 150)), 1.3, 1)
    centred(c, 210, 244, "NORD PEAK", font("light", 26), 1, 5)
    return c.case("thin_lines")


def tiny_text():
    c = Canvas(460, 260, [(255, 255, 255), (150, 30, 50)])
    c.disc(60, 62, 40, 1)
    c.poly(star(60, 62, 27, 11), 0)
    c.text(116, 30, "HARVEST & SONS", font("bold", 30), 1, 1)
    c.text(118, 70, "ESTABLISHED 1983 · 52 BAKER STREET", font("bold", 12), 1, 1)
    c.text(20, 122, "Organic flour, rye, oat and spelt since 1983", font("regular", 15), 1, 0.5)
    c.text(20, 150, "www.harvest-sons.example  +44 20 5550 3826", font("regular", 12), 1, 0.5)
    c.text(20, 176, "ISO 9001:2015 CERTIFIED 0123456789", font("bold", 10), 1, 0.8)
    c.text(20, 202, "Мука ржаная, овсяная, цельнозерновая", font("bold", 13), 1, 0.6)
    return c.case("tiny_text", "JPEG", 90)


def rings():
    c = Canvas(360, 360, [(255, 255, 255), (20, 70, 150), (230, 60, 40)])
    for r, col in ((160, 1), (150, 0), (146, 1), (143, 0), (100, 2), (88, 0), (60, 1), (22, 0)):
        c.disc(180.4, 179.7, r, col)
    for k in range(24):
        a = math.radians(15 * k)
        c.disc(180.4 + 121.5 * math.cos(a), 179.7 + 121.5 * math.sin(a), 5.5 if k % 2 else 8, 2 if k % 2 else 1)
    c.disc(180.4, 179.7, 9, 2)
    return c.case("rings")


def many_colours():
    pal = [(255, 255, 255), (232, 60, 52), (246, 160, 30), (250, 214, 60), (60, 170, 90), (40, 120, 200), (110, 70, 160), (40, 40, 48)]
    c = Canvas(460, 300, pal)
    for k in range(6):
        a, b = 60 * k - 90, 60 * k - 30
        c.poly(np.concatenate([arc(130, 130, 95, a, b), arc(130, 130, 34, b, a)]), k + 1)
    c.disc(130, 130, 22, 7)
    c.text(246, 84, "prisma", font("bold", 50), 7, 0)
    for k in range(6):
        c.poly([(248 + 30 * k, 152), (278 + 30 * k, 152), (278 + 30 * k, 158), (248 + 30 * k, 158)], k + 1)
    c.text(248, 170, "PRINT · COLOUR · PAPER", font("bold", 14), 7, 1)
    return c.case("many_colours", "JPEG", 85)


def strong_jpeg():
    c = Canvas(400, 380, [(255, 255, 255), (190, 30, 40), (30, 50, 100)])
    out = np.concatenate([[(200, 30)], bezier((200, 30), (240, 54), (290, 60), (330, 56)), bezier((330, 56), (336, 180), (300, 260), (200, 306)), bezier((200, 306), (100, 260), (64, 180), (70, 56)), bezier((70, 56), (110, 60), (160, 54), (200, 30))])
    c.poly(out, 2)
    c.poly((out - (200, 160)) * 0.9 + (200, 160), 1)
    c.poly(star(200, 140, 62, 25), 0)
    centred(c, 200, 216, "1908", font("bold", 34), 0, 2)
    centred(c, 200, 322, "ATHLETIC CLUB", font("bold", 30), 2, 3)
    return c.case("strong_jpeg", "JPEG", 35)


def script():
    c = Canvas(460, 240, [(255, 255, 255), (20, 110, 90), (236, 150, 40)])
    c.text(36, 40, "Belvedere", font("italic", 86), 1, 0, small=False)
    c.poly(np.concatenate([bezier((40, 160), (150, 130), (280, 200), (426, 138)), bezier((426, 138), (280, 216), (150, 146), (40, 160))]), 2)
    c.text(150, 186, "Ristorante Italiano", font("italic", 21), 1, 0.5)
    return c.case("script", "JPEG", 80)


def dark_ground():
    c = Canvas(440, 260, [(16, 22, 34), (236, 196, 110), (245, 245, 245)])
    hexa = [(110 + 70 * math.cos(math.radians(60 * k - 90)), 120 + 70 * math.sin(math.radians(60 * k - 90))) for k in range(6)]
    stroke(c, hexa, 3, 1, True)
    stroke(c, [(110, 70), (110, 170)], 2, 1)
    stroke(c, [(70, 98), (110, 120), (150, 98)], 2, 1)
    c.text(206, 72, "AURUM", font("bold", 46), 2, 2)
    c.text(208, 130, "CAPITAL PARTNERS", font("regular", 17), 1, 2)
    c.text(208, 158, "since 2013", font("light", 15), 2, 1)
    return c.case("dark_ground", "JPEG", 75)


def bottle():
    c = Canvas(420, 420, [(255, 255, 255), (200, 30, 36), (250, 200, 40)])
    half = [(210, 40), (238, 40), (238, 58), (226, 62), (227, 88)]
    half += list(bezier((227, 88), (262, 98), (276, 120), (276, 150)))
    half += [(276, 330), (210, 330)]
    c.poly(half + [(420 - x, y) for x, y in half[::-1]], 1)
    c.poly([(226, 70), (262, 60), (300, 86), (296, 94), (262, 76), (227, 82)], 1)
    c.poly([(144, 190), (276, 190), (276, 262), (144, 262)], 0)
    c.poly(np.concatenate([bezier((210, 198), (236, 222), (232, 240), (212, 254)), bezier((212, 254), (186, 244), (188, 222), (210, 198))]), 2)
    centred(c, 210, 344, "FIRE SAFETY 2013", font("bold", 26), 1, 2)
    centred(c, 210, 380, "SERVICE 03 · 23 · 32", font("bold", 17), 1, 1.5)
    return enlarged(c.case("bottle", "PNG"), 0.5, 60, 85)


def coffee():
    c = Canvas(450, 320, [(255, 255, 255), (92, 56, 36), (222, 178, 120)])
    c.poly(np.concatenate([[(110, 110)], [(250, 110)], bezier((250, 110), (250, 190), (226, 214), (180, 214)), bezier((180, 214), (134, 214), (110, 190), (110, 110))]), 1)
    ring = [arc(252, 142, r, -80, 100, ry=r * 0.95) for r in (32, 21)]
    c.poly(np.concatenate([ring[0], ring[1][::-1]]), 1)
    for x in (146, 180, 214):
        stroke(c, bezier((x, 98), (x - 16, 78), (x + 16, 62), (x, 40)), 5, 2)
    c.poly(np.concatenate([arc(180, 226, 96, 0, 180, ry=14), [(84, 222), (276, 222)]]), 2)
    c.text(296, 128, "кофе", font("bold", 42), 1, 0)
    c.text(298, 178, "СВЕЖАЯ ОБЖАРКА", font("bold", 12), 1, 0.6)
    centred(c, 210, 262, "Зерно № 3 · с 2013 года", font("serif", 20), 1, 0.5)
    return c.case("coffee")


def facets():
    c = Canvas(420, 300, [(255, 255, 255), (20, 60, 120), (40, 120, 190), (120, 190, 230), (244, 120, 40)])
    o = (150.0, 130.0)
    ring = [(150 + 92 * math.cos(math.radians(60 * k - 90)), 130 + 92 * math.sin(math.radians(60 * k - 90))) for k in range(6)]
    for k in range(6):
        c.poly([o, ring[k], ring[(k + 1) % 6]], (1, 2, 3, 1, 2, 3)[k])
    c.poly([(150, 84), (190, 130), (150, 176), (110, 130)], 4)
    c.text(262, 92, "KUBIK", font("bold", 40), 1, 0)
    c.text(264, 142, "3D STUDIO 2023", font("bold", 15), 2, 1)
    centred(c, 210, 246, "ARCHITECTURE & DESIGN", font("regular", 19), 1, 2)
    return c.case("facets", "JPEG", 60)


LOGOS = {f.__name__: f for f in (thin_lines, tiny_text, rings, many_colours, strong_jpeg, script, dark_ground, bottle, coffee, facets)}

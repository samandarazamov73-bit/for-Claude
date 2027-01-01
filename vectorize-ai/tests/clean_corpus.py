"""Pictures with a known exact shape for the clean-output tests.

Every case is drawn at 12x and reduced with a box filter, so the true edge is
known far below a pixel. ``truth`` is a colour-index map at 4x; ``small`` is
the 4x mask of fine detail (lettering), measured separately."""
from __future__ import annotations

import io
import math
import os
import sys
from dataclasses import dataclass

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "scripts"))
K = 12
FONTS = {
    "bold": ("/usr/share/fonts/opentype/inter/Inter-Bold.otf", "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"),
    "regular": ("/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"),
    "serif": ("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",),
}


@dataclass
class Case:
    name: str
    data: bytes
    palette: list  # [0] is the background
    truth: np.ndarray
    small: np.ndarray
    size: tuple[int, int]


def _font(kind: str, px: float):
    for p in FONTS[kind]:
        if os.path.exists(p):
            return ImageFont.truetype(p, int(round(px * K)))
    raise FileNotFoundError(kind)


class Canvas:
    def __init__(self, w: int, h: int, palette):
        self.w, self.h, self.palette = w, h, palette
        self.im = Image.new("L", (w * K, h * K), 0)
        self.sm = Image.new("L", (w * K, h * K), 0)
        self.d, self.s = ImageDraw.Draw(self.im), ImageDraw.Draw(self.sm)

    def poly(self, pts, c):
        from vector_check import winding

        a = np.array(self.im)
        a[winding([np.array(pts, float)], a.shape, K) != 0] = c
        self.im = Image.fromarray(a)
        self.d = ImageDraw.Draw(self.im)

    def disc(self, cx, cy, r, c, ry=None):
        t = np.linspace(0, 2 * math.pi, 1440, endpoint=False)
        self.poly(np.stack([cx + r * np.cos(t), cy + (ry or r) * np.sin(t)], 1), c)

    def text(self, x, y, s, font, c, spacing=0.0, small=True):
        for ch in s:
            m = Image.new("1", self.im.size)  # no anti-aliasing: values are colour indices
            ImageDraw.Draw(m).text((x * K, y * K), ch, font=font, fill=1)
            self.im.paste(c, (0, 0), m)
            if small:
                b = self.d.textbbox((x * K, y * K), ch, font=font)
                self.s.rectangle((b[0] - 2 * K, b[1] - 2 * K, b[2] + 2 * K, b[3] + 2 * K), fill=1)
            x += font.getlength(ch) / K + spacing

    def case(self, name, fmt="PNG", quality=90) -> Case:
        lab = np.array(self.im)
        rgb = np.zeros((self.h, self.w, 3), np.float32)
        for i, col in enumerate(self.palette):
            cov = cv2.resize((lab == i).astype(np.uint8) * 255, (self.w, self.h), interpolation=cv2.INTER_AREA)
            rgb += cov[..., None].astype(np.float32) / 255 * np.array(col, np.float32)
        buf = io.BytesIO()
        Image.fromarray(np.clip(np.round(rgb), 0, 255).astype(np.uint8)).save(buf, fmt, **({"quality": quality} if fmt == "JPEG" else {}))
        q = K // 4
        return Case(name, buf.getvalue(), self.palette, lab[q // 2::q, q // 2::q], np.array(self.sm)[q // 2::q, q // 2::q], (self.w, self.h))


def _logo(size: int, name: str, quality: int) -> Case:
    """The user's logo: large shapes as traced earlier, lettering set in a
    real typeface (the traced letters are no reference for lettering)."""
    from vector_check import parse_svg, winding

    f = parse_svg(open(os.path.join(ROOT, "tests", "fixtures", "logo_source.svg"), "rb").read())
    k = size / f.width
    c = Canvas(size, int(round(f.height * k)), [(255, 255, 255), (238, 24, 32)])
    a = np.zeros((c.h * K, c.w * K), np.uint8)
    for o in f.objects:
        if o.stroke or o.color is None:
            continue
        flats = [x.flat() * k for x in o.contours]
        if np.ptp(flats[0][:, 1]) < 40 * k:
            continue
        a[winding(flats, a.shape, K) % 2 != 0] = int(o.color[1] < 128)
    c.im = Image.fromarray(a)
    c.d = ImageDraw.Draw(c.im)
    c.text(289 * k, 725.5 * k, "NEW TEX ALLIANCE", _font("bold", 28.5 * k), 1, 3.2 * k)
    c.text(457 * k, 468.3 * k, "SINCE 2013", _font("bold", 17.5 * k), 1, 1.0 * k)
    return c.case(name, "JPEG", quality)


def logo():
    return _logo(1133, "logo", 90)


def lowres():
    return _logo(400, "lowres", 60)


def text():
    c = Canvas(430, 190, [(255, 255, 255), (20, 24, 32)])
    y = 8
    for kind, px in (("bold", 13), ("bold", 18), ("regular", 15), ("regular", 20), ("serif", 18), ("bold", 26)):
        c.text(10.3, y + 0.4, "LITHE 2013 NEXA кофе", _font(kind, px), 1, 1.0)
        y += px * 1.45
    return c.case("text")


def circles():
    c = Canvas(420, 300, [(255, 255, 255), (16, 92, 170), (240, 140, 20)])
    c.disc(80.3, 80.6, 60, 1)
    c.disc(80.3, 80.6, 38, 0)
    c.disc(210.5, 70.2, 42.5, 2)
    c.disc(330.4, 80.7, 70, 1, ry=45)
    t = np.linspace(-0.5 * math.pi, 0.9 * math.pi, 400)
    c.poly(np.concatenate([np.stack([85 + 55 * np.cos(t), 220 + 55 * np.sin(t)], 1), np.stack([85 + 37 * np.cos(t[::-1]), 220 + 37 * np.sin(t[::-1])], 1)]), 2)
    for (x, y, w, h, r, col) in ((170, 160, 110, 50, 16, 1), (300, 150, 60, 120, 30, 2), (170, 230, 110, 46, 6, 2)):
        pts = []
        for cx, cy, a0 in ((x + w - r, y + r, -90), (x + w - r, y + h - r, 0), (x + r, y + h - r, 90), (x + r, y + r, 180)):
            a = np.radians(np.linspace(a0, a0 + 90, 60))
            pts.append(np.stack([cx + r * np.cos(a), cy + r * np.sin(a)], 1))
        c.poly(np.concatenate(pts) + 0.3, col)
    return c.case("circles")


def slanted():
    """Coloured ground; bars leaning on purpose by 1.5 to 60 degrees."""
    c = Canvas(460, 330, [(250, 236, 200), (120, 20, 90), (20, 110, 80)])
    for i, deg in enumerate((1.5, 2.5, 4, 8)):
        a = math.radians(deg)
        u, v = np.array([math.cos(a), math.sin(a)]), np.array([-math.sin(a), math.cos(a)])
        p = np.array([20.4, 18.3 + i * 34])
        c.poly([p, p + 200 * u, p + 200 * u + 14 * v, p + 14 * v], 1)
    for i, deg in enumerate((15, 30, 45, 60)):
        a = math.radians(deg)
        u, v = np.array([math.cos(a), math.sin(a)]), np.array([-math.sin(a), math.cos(a)])
        p = np.array([265.4 + i * 42, 20.3])
        c.poly([p, p + 90 * u, p + 90 * u + 9 * v, p + 9 * v], 2)
    c.poly([(40, 310.4), (100, 190.2), (160, 310.4)], 2)
    c.poly([(200, 310), (225, 200), (300, 200), (275, 310)], 1)
    c.poly([(330.5, 250), (375, 205.5), (419.5, 250), (375, 294.5)], 2)
    return c.case("slanted")


def touching():
    c = Canvas(420, 300, [(255, 255, 255), (214, 40, 40), (247, 180, 0), (0, 110, 160), (40, 40, 48), (60, 150, 90)])
    c.disc(110, 110, 84, 3)
    c.poly([(110, 110), (110, 20), (200, 20), (200, 110)], 1)
    c.poly([(110, 110), (200, 110), (200, 200), (110, 200)], 2)
    a = np.array(c.im)
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]] / K
    a[(np.hypot(xx - 110, yy - 110) > 84)] = 0
    c.im = Image.fromarray(a)
    c.d = ImageDraw.Draw(c.im)
    c.disc(110, 110, 22, 4)
    for i, col in enumerate((1, 2, 3, 5)):
        c.poly([(230 + i * 42.3, 30), (272.3 + i * 42.3, 30), (272.3 + i * 42.3, 150.4), (230 + i * 42.3, 150.4)], col)
    c.poly([(40, 220), (380, 220), (380, 280), (40, 280)], 4)
    c.poly([(40, 220), (170, 220), (120, 280), (40, 280)], 5)
    c.poly([(300, 220), (380, 220), (380, 280), (250, 280)], 1)
    c.text(140, 236, "UNIT 47", _font("bold", 26), 2, 1.5, small=True)
    return c.case("touching")


def inverse():
    """Light shapes on a dark ground, strong JPEG noise."""
    c = Canvas(460, 200, [(24, 40, 92), (255, 255, 255), (250, 196, 40)])
    c.disc(70, 70, 48, 2)
    c.disc(70, 70, 26, 0)
    c.text(140, 20, "HILTI", _font("bold", 80), 1, 2, small=False)
    c.text(22, 140, "FINE PRINT 1234 LTE", _font("bold", 17), 1, 1.5)
    c.text(250, 140, "MILLET 777", _font("regular", 22), 2, 1.5)
    return c.case("inverse", "JPEG", 70)


CASES = {f.__name__: f for f in (logo, text, circles, slanted, touching, lowres, inverse)}


def measure(f, case: Case) -> dict:
    """Worst colour of a parsed file against the truth: large and fine."""
    from vector_check import compare, render_labels

    img = render_labels(f, 4.0 * case.size[0] / f.width)
    h, w = case.truth.shape
    img = img[:h, :w]
    pal = np.array(case.palette, np.float32)
    d = np.stack([((img - c) ** 2).sum(-1) for c in pal], -1)
    lab = np.where(np.isnan(img[..., 0]), 0, np.nan_to_num(d).argmin(-1))
    out = {}
    for zone, m in (("large", 1 - case.small), ("small", case.small)):
        rs = [compare(lab == c, case.truth == c, 4.0, m) for c in range(1, len(pal)) if ((case.truth == c) & (m > 0)).sum() > 200]
        if rs:
            out[zone] = {"iou": round(min(r["iou"] for r in rs), 4), "p95": round(max(r["p95"] for r in rs), 3), "max": round(max(r["max"] for r in rs), 3)}
    return out

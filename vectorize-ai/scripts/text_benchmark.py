"""Text accuracy benchmark: lettering in several fonts / sizes / colours /
source qualities (PNG, JPEG q85, an enlarged blurry JPEG), vectorized and
rendered at 4x, compared with the clean 4x rendering (mean absolute error,
0..255). Fonts are taken from the system (Inter, Liberation, FreeFont,
DejaVu); missing ones are skipped.

    python scripts/text_benchmark.py NAME [--save]   # writes res_NAME.json
"""
import io
import json
import os
import sys
import time

R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path[:0] = [os.path.join(R, p) for p in ('', 'image-processing', 'geometry-engine', 'vectorization-engine', 'export-engine')]
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

from export_engine import render_graph
from vectorization_engine import ProcessingOptions, vectorize

S = 4
FONTS = {
    'inter_bold': '/usr/share/fonts/opentype/inter/Inter-Bold.otf',
    'inter_reg': '/usr/share/fonts/opentype/inter/Inter-Regular.otf',
    'inter_light': '/usr/share/fonts/opentype/inter/Inter-Light.otf',
    'serif': '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf',
    'serif_it': '/usr/share/fonts/truetype/freefont/FreeSerifItalic.ttf',
    'sans_bold_it': '/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf',
    'mono': '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf',
}
SIZES = (11, 16, 24, 40)  # font size in px (cap height ~0.72x)
TEXT = 'Vector ВЕКТОР 2025 №7 Rsg'
COLORWAYS = {
    'red_white': ((238, 24, 32), (255, 255, 255)),
    'white_navy': ((255, 255, 255), (28, 52, 110)),
}
QUALITIES = ('png', 'q85', 'soft')


def available_fonts():
    return {k: v for k, v in FONTS.items() if os.path.exists(v)}


def make(font_key, colorway):
    fg, bg = COLORWAYS[colorway]
    W = 760
    H = sum(int(s * 1.6) for s in SIZES) + 20
    big = Image.new('RGB', (W * S, H * S), bg)
    d = ImageDraw.Draw(big)
    y = 10
    rows = []
    for s in SIZES:
        f = ImageFont.truetype(FONTS[font_key], s * S)
        d.text((12 * S + 0.37 * S, y * S + 0.21 * S), TEXT, font=f, fill=fg)
        rows.append((s, y, y + int(s * 1.6)))
        y += int(s * 1.6)
    return big, (W, H), rows


def degrade(big, size, q):
    W, H = size
    clean = big.resize((W, H), Image.BOX)
    buf = io.BytesIO()
    if q == 'png':
        clean.save(buf, 'PNG')
    elif q == 'q85':
        clean.save(buf, 'JPEG', quality=85)
    else:  # an enlarged small image, recompressed
        big.resize((int(W * 0.6), int(H * 0.6)), Image.BOX).resize((W, H), Image.BICUBIC).save(buf, 'JPEG', quality=80)
    return buf.getvalue()


def run(tag, fonts=None, colorways=None, qualities=None, save=False, opts=None):
    out = {}
    t_all = time.time()
    for fk in fonts or available_fonts():
        for cw in colorways or COLORWAYS:
            big, size, rows = make(fk, cw)
            ref = np.asarray(big).astype(np.int16)
            for q in qualities or QUALITIES:
                data = degrade(big, size, q)
                t = time.time()
                g = vectorize(data, opts or ProcessingOptions()).graph
                dt = time.time() - t
                ren = render_graph(g, scale=S)[..., :3][:ref.shape[0], :ref.shape[1]].astype(np.int16)
                for s, y0, y1 in rows:
                    a = ref[y0 * S:y1 * S]
                    b = ren[y0 * S:y1 * S]
                    out[f'{fk}|{cw}|{q}|{s}'] = float(np.abs(a - b).mean())
                out[f'{fk}|{cw}|{q}|time'] = dt
                out[f'{fk}|{cw}|{q}|enh'] = g.stats.get('enhancement')
                if save:
                    os.makedirs(f'img_{tag}', exist_ok=True)
                    cv2.imwrite(f'img_{tag}/{fk}_{cw}_{q}.png', cv2.cvtColor(np.concatenate([ref[::2, ::2], ren[::2, ::2]], 0).astype(np.uint8), cv2.COLOR_RGB2BGR))
    json.dump(out, open(f'res_{tag}.json', 'w'), indent=0)
    print(tag, 'total time %.0f s' % (time.time() - t_all))
    return out


def summary(res, label=''):
    keys = [k for k in res if k.split('|')[-1].isdigit()]
    by = {}
    for k in keys:
        fk, cw, q, s = k.split('|')
        for grp in (f'size {s}', f'q {q}', f'font {fk}', 'ALL'):
            by.setdefault(grp, []).append(res[k])
    times = [v for k, v in res.items() if k.endswith('|time')]
    print(label, ' '.join(f'{g}={np.mean(v):.2f}' for g, v in sorted(by.items())), 'time=%.1f' % np.mean(times))


if __name__ == '__main__':
    tag = sys.argv[1]
    res = run(tag, save='--save' in sys.argv)
    summary(res, tag)

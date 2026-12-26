"""Процедурные текстуры: кровь (брызги, лужи, потёки, след волочения, ладони), предупреждающий знак, шум, семейное фото, экран навигатора.
R = толщина, A = маска. usage: build_decals.py OUT"""
import sys, os, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
from scipy.ndimage import gaussian_filter as G, distance_transform_edt as E, map_coordinates
OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True); R = np.random.default_rng(5); N = 512
def fbm(n, o=5, p=.55, base=4, tile=True):
    y = np.zeros((n, n)); a = 1.
    for k in range(o):
        m = base * 2 ** k
        if m >= n: break
        g = R.random((m, m)); c = np.linspace(0, m, n, endpoint=False); i = c.astype(int); f = c - i; f = f * f * (3 - 2 * f); j = (i + 1) % m
        A = g[np.ix_(i, i)] * (1 - f)[None] + g[np.ix_(i, j)] * f[None]; B = g[np.ix_(j, i)] * (1 - f)[None] + g[np.ix_(j, j)] * f[None]; y += a * (A * (1 - f)[:, None] + B * f[:, None]); a *= p
    y -= y.min(); return y / y.max()
def warp(a, s): w1, w2 = fbm(N, 5) - .5, fbm(N, 5) - .5; y, x = np.mgrid[0:N, 0:N].astype(float); return map_coordinates(a, [y + w1 * s, x + w2 * s], order=1, mode="constant")
def out(name, a, soft=1.1):
    a = np.clip(G(a.astype(float), soft), 0, 1); m = a > .5; t = np.clip(E(m) / 22, 0, 1) ** .6; t = np.clip(t * .8 + fbm(N) * .3 * m, 0, 1); al = np.clip((a - .32) * 3.2, 0, 1); al *= .72 + .28 * np.clip(t * 2.2, 0, 1); al[:3] = al[-3:] = 0; al[:, :3] = al[:, -3:] = 0
    Image.fromarray((np.dstack([t, t, t, al]) * 255).astype(np.uint8), "RGBA").save(f"{OUT}/{name}.png", optimize=True)
def blob(a, x, y, r, e=1., ang=0.):
    x0, x1, y0, y1 = [int(np.clip(v, 0, N)) for v in (x - r * e - 2, x + r * e + 2, y - r * e - 2, y + r * e + 2)]
    if x1 <= x0 or y1 <= y0: return
    Y, X = np.mgrid[y0:y1, x0:x1]; dx, dy = X - x, Y - y; u = dx * np.cos(ang) + dy * np.sin(ang); v = -dx * np.sin(ang) + dy * np.cos(ang); a[y0:y1, x0:x1] = np.maximum(a[y0:y1, x0:x1], ((u / e) ** 2 + v ** 2) < r * r)
for i in range(3):  # веер брызг
    a = np.zeros((N, N)); cx, cy = N * (.5 + (R.random() - .5) * .2), N * (.5 + (R.random() - .5) * .2)
    for _ in range(9): blob(a, cx + R.normal() * 26, cy + R.normal() * 26, 14 + R.random() * 34)
    for _ in range(420):
        an = R.random() * 6.283 if i < 2 else R.normal(-.5, .5); d = abs(R.normal()) * 105 + 30; r = max(.9, 9 * np.exp(-d / 95) * R.random() ** 1.4 + .8); blob(a, cx + np.cos(an) * d, cy + np.sin(an) * d, r, 1 + R.random() * d / 60, an)
    out(f"blood_splat_{i+1}", warp(a, 16))
for i in range(2):  # лужа
    y, x = np.mgrid[0:N, 0:N] / N - .5; d = np.hypot(x, y * (1.25 if i else 1.)); out(f"blood_pool_{i+1}", (d < .26 + (fbm(N, 4) - .5) * .3) * 1., 2)
for i in range(2):  # потёки по стене
    a = np.zeros((N, N))
    for _ in range(60): blob(a, N * .5 + R.normal() * 95, 80 + abs(R.normal()) * 50, 4 + R.random() * 20)
    for _ in range(26):
        x, y, w, L = N * .5 + R.normal() * 95, 100., 1.6 + R.random() * 3.4, 60 + R.random() * 320
        while L > 0: blob(a, x, y, w); y += 2; L -= 2; x += R.normal() * .22; w = max(1.2, w * .999)
        blob(a, x, y, w * 1.7, 1.3, 1.57)
    out(f"blood_drip_{i+1}", warp(a, 9))
a = np.zeros((N, N))  # след волочения (вдоль V)
for _ in range(90):
    x = N * .5 + R.normal() * 58; y0 = R.random() * N * .55; L = 120 + R.random() * 380; w = 1.5 + R.random() * 6; k = R.normal() * .05
    for t in np.arange(0, L, 2.): blob(a, x + k * t + np.sin(t * .02) * 7, y0 + t, w * (1 - t / L * .7) * (.6 + .6 * R.random()))
out("blood_drag", warp(a, 12), 1.4)
for i in range(2):  # ладонь
    a = np.zeros((N, N)); blob(a, 256, 330, 74, 1.08, 1.4)
    for x, ln, an in ((176, 150, -.32), (226, 190, -.1), (276, 200, .05), (324, 170, .2)):
        for t in np.linspace(.35, 1, 40): blob(a, x + np.sin(an) * ln * t * .7, 300 - np.cos(an) * ln * t, 19 - 3 * t)
    for t in np.linspace(0, 1, 30): blob(a, 320 + 78 * t, 360 - 62 * t, 21 - 4 * t)
    if i:
        s = a.copy()
        for k in range(1, 130): s = np.maximum(s, np.roll(a, k, 0) * (R.random((1, N)) > k / 170))
        a = s
    a *= G(fbm(N, 6, .7, 16), 1) > .36; out(f"blood_hand_{i+1}", warp(a, 5), 1.5)
n = np.dstack([fbm(512, 6, .55, 4), fbm(512, 6, .6, 6), fbm(512, 5, .5, 5)]); Image.fromarray((n * 255).astype(np.uint8)).save(f"{OUT}/noise.png")
# --- знак: три языка, жёлтый щит, ржавчина и следы дроби ---
F = os.environ.get("SIGN_FONT"); W, H = 1024, 768; im = Image.new("RGB", (W, H), (214, 158, 30)); d = ImageDraw.Draw(im); d.rounded_rectangle((20, 20, W - 20, H - 20), 34, outline=(18, 16, 12), width=16)
d.polygon([(190, 90), (330, 330), (50, 330)], fill=(18, 16, 12)); d.polygon([(190, 146), (283, 306), (97, 306)], fill=(214, 158, 30)); d.rounded_rectangle((180, 190, 200, 258), 8, fill=(18, 16, 12)); d.ellipse((179, 268, 201, 290), fill=(18, 16, 12))
def fit(s, w, h):
    z = 300
    while True:
        f = ImageFont.truetype(F, z); b = d.textbbox((0, 0), s, font=f)
        if b[2] - b[0] <= w and b[3] - b[1] <= h: return f, b
        z -= 4
for s, x, y, w, h in (("ОПАСНО", 360, 110, 600, 200), ("XAVFLI", 70, 370, 430, 150), ("DANGER", 540, 370, 420, 150)): f, b = fit(s, w, h); d.text((x - b[0], y - b[1] + (h - b[3] + b[1]) / 2), s, font=f, fill=(18, 16, 12))
f, b = fit("ПРОЕЗДА НЕТ  ·  YO'L YOPIQ  ·  NO ENTRY", 880, 60); d.text(((W - b[2]) / 2, 610), "ПРОЕЗДА НЕТ  ·  YO'L YOPIQ  ·  NO ENTRY", font=f, fill=(18, 16, 12))
a = np.asarray(im).astype(float) / 255; big = lambda o, b: np.asarray(Image.fromarray((fbm(512, o, .6, b) * 255).astype(np.uint8)).resize((W, H), Image.BICUBIC)) / 255.
r1, r2 = big(6, 4), big(6, 9); y, x = np.mgrid[0:H, 0:W]; ed = np.minimum.reduce([x, y, W - x, H - y]) / 90.; rust = np.clip((r1 * .75 + r2 * .5 - .74 - np.clip(ed, 0, 1) * .12) * 7, 0, 1); rough = .42 + rust * .5
for _ in range(15):
    hx, hy, hr = R.integers(60, W - 60), R.integers(60, H - 60), R.integers(6, 13); q = np.hypot(x - hx, y - hy); rust = np.maximum(rust, np.clip(1.6 - q / (hr * 2.1), 0, 1)); a[q < hr] = .02
    st = (np.abs(x - hx + np.sin(y * .05) * 3) < 3.5) & (y > hy) & (y < hy + 120 + R.integers(120)); rust = np.maximum(rust, G(st * .8, 2))
a = a * (1 - rust[..., None]) + np.dstack([.23 + r2 * .1, .105 + r2 * .04, .05 + r2 * .02]) * rust[..., None]; a *= (.78 + .3 * r1)[..., None]; gr = np.clip((r2 - .5) * 2, 0, 1) * np.clip(y / H * 1.3 - .3, 0, 1); a = a * (1 - gr[..., None] * .6) + np.array([.05, .06, .03]) * gr[..., None] * .6
Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/sign_diff.jpg", quality=92); Image.fromarray((np.dstack([np.ones_like(rough), rough, .5 * (1 - rust)]) * 255).astype(np.uint8)).save(f"{OUT}/sign_arm.jpg", quality=88)
# --- экраны навигатора ---
def nav(name, col, arrow, sub):
    w, h = 512, 320; im = Image.new("RGB", (w, h), (9, 13, 18)); d = ImageDraw.Draw(im)
    for k in range(14): p = R.integers(-80, 600, 4); d.line(tuple(int(v) for v in p), fill=(24, 32, 42), width=5)
    pts = [(300, 330), (300, 190)] + ([(300, 170), (285, 155), (90, 150)] if arrow == "left" else [(312, 110), (300, -10)]); d.line(pts, fill=col, width=20, joint="curve"); d.polygon([(300, 236), (324, 292), (300, 278), (276, 292)], fill=(240, 236, 222))
    d.rectangle((0, 0, w, 74), fill=(16, 60, 44) if arrow != "left" else (92, 60, 8)); f, b = fit(sub, 340, 40); d.text((110, 18), sub, font=f, fill=(240, 236, 222))
    if arrow == "left": d.line([(70, 58), (70, 34), (30, 34)], fill=(240, 236, 222), width=9); d.polygon([(14, 34), (38, 16), (38, 52)], fill=(240, 236, 222))
    else: d.line([(50, 62), (50, 28)], fill=(240, 236, 222), width=9); d.polygon([(50, 8), (30, 34), (70, 34)], fill=(240, 236, 222))
    im.save(f"{OUT}/{name}.png")
nav("nav_straight", (62, 142, 208), "up", "12 km"); nav("nav_left", (226, 162, 28), "left", "500 m"); nav("nav_left_near", (226, 162, 28), "left", "200 m"); nav("nav_arrived", (179, 38, 30), "up", "0 m")
# --- старое семейное фото: силуэты, лица выцарапаны ---
w, h = 512, 384; g = np.asarray(Image.fromarray((fbm(512, 6, .6, 5) * 255).astype(np.uint8)).resize((w, h))) / 255.; im = Image.fromarray(((.42 + g * .22) * 255).astype(np.uint8)); d = ImageDraw.Draw(im); d.rectangle((0, 250, w, h), fill=92); d.polygon([(60, 250), (60, 120), (250, 60), (450, 120), (450, 250)], fill=70); d.rectangle((210, 160, 270, 250), fill=28)
for x, s in ((130, 1.), (205, .92), (300, .62), (355, .5), (410, .7)): b = 340; d.ellipse((x - 17 * s, b - 190 * s, x + 17 * s, b - 150 * s), fill=178); d.rounded_rectangle((x - 34 * s, b - 148 * s, x + 34 * s, b), int(14 * s), fill=int(48 + 60 * R.random()))
im = im.filter(ImageFilter.GaussianBlur(1.6)); d = ImageDraw.Draw(im)
for x, s in ((130, 1.), (205, .92), (300, .62), (355, .5), (410, .7)):
    for _ in range(17): q = [x + R.normal() * 13 * s, 340 - 170 * s + R.normal() * 15 * s, x + R.normal() * 13 * s, 340 - 170 * s + R.normal() * 15 * s]; d.line(q, fill=228, width=2)
q = np.asarray(im).astype(float) / 255; q = np.dstack([q * 1.0, q * .84, q * .6]) * (.7 + g[..., None] * .5); Image.fromarray((np.clip(q, 0, 1) * 255).astype(np.uint8)).save(f"{OUT}/family_photo.jpg", quality=88); print(sorted(os.listdir(OUT)))

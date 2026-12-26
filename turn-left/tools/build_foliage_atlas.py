"""Атласы карточек: еловые/сосновые лапы из отсканированных веточек Poly Haven, сухие ветки, трава, папоротник. usage: RAW_TREE_DIR OUT_DIR"""
import sys, math, numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
RAW, OUT = sys.argv[1:3]; rng = np.random.default_rng(4)
def sprites(t, box, minpx):
    d = Image.open(f"{RAW}/{t}/textures/{t}_twig_diff_1k.png").convert("RGB"); a = Image.open(f"{RAW}/{t}/textures/{t}_twig_alpha_1k.png").convert("L")
    A = np.asarray(a).copy(); m = np.zeros_like(A); x0, y0, x1, y1 = box; m[y0:y1, x0:x1] = A[y0:y1, x0:x1]
    lab, n = nd.label(nd.binary_dilation(m > 90, iterations=3)); out = []
    for i, s in enumerate(nd.find_objects(lab)):
        k = (lab[s] == i + 1); 
        if (k & (m[s] > 90)).sum() < minpx: continue
        im = np.dstack([np.asarray(d)[s], np.where(k, m[s], 0)]); out.append(Image.fromarray(im.astype(np.uint8)))
    return out
def tone(im, mul, sat):
    a = np.asarray(im).astype(float); l = a[..., :3].mean(2, keepdims=True); a[..., :3] = np.clip((l + (a[..., :3] - l) * sat) * np.array(mul), 0, 255); return Image.fromarray(a.astype(np.uint8))
def put(cv, sp, x, y, ang, ln, shade=1.0):   # sp растёт вверх, основание внизу по центру; ang — направление роста (0 = вверх, + = вправо)
    s = ln / sp.height; im = sp.resize((max(2, int(sp.width * s)), max(2, int(ln))), Image.LANCZOS)
    if rng.random() < .5: im = im.transpose(Image.FLIP_LEFT_RIGHT)
    if shade != 1: im = tone(im, (shade,) * 3, 1)
    R = int(math.hypot(im.width, im.height)) + 2; c = Image.new("RGBA", (2 * R, 2 * R)); c.paste(im, (R - im.width // 2, R - im.height)); c = c.rotate(-ang, Image.BICUBIC)
    cv.alpha_composite(c, (int(x) - R, int(y) - R)) if 0 <= int(x) - R and 0 <= int(y) - R else cv.paste(Image.alpha_composite(cv.crop((int(x) - R, int(y) - R, int(x) + R, int(y) + R)), c), (int(x) - R, int(y) - R))
def stem(cv, pts, w0, w1, col=(62, 46, 34)):
    d = ImageDraw.Draw(cv); n = len(pts) - 1
    for i in range(n): d.line([pts[i], pts[i + 1]], fill=col + (255,), width=max(1, int(w0 + (w1 - w0) * i / n)))
W, H = 512, 1024
def bough(fir, seed):
    global rng; rng = np.random.default_rng(seed); P = 200; cv = Image.new("RGBA", (W + 2 * P, H + 2 * P)); cx = W / 2 + P; y0, y1 = H + P - 4, P + 14
    X = lambda t: cx + 14 * math.sin(t * 3 + seed); Y = lambda t: y0 + (y1 - y0) * t
    stem(cv, [(X(t), Y(t)) for t in np.linspace(0, .97, 14)], 13, 3)
    if fir:
        for t in np.linspace(.10, .95, 17):
            for sd in (-1, 1):
                L = 235 * min(1, .55 + t * 1.3) * (1 - t) ** .62 + 34; a = sd * (62 - 22 * t + rng.normal(0, 5)); r = math.radians(a); bx, by = X(t), Y(t) + rng.uniform(-14, 14)
                stem(cv, [(bx + math.sin(r) * L * k, by - math.cos(r) * L * k) for k in (0, .4, .8)], 5, 2)
                for k in np.linspace(.12, .86, max(2, int(L / 42))): put(cv, FIR[rng.integers(len(FIR))], bx + math.sin(r) * L * k, by - math.cos(r) * L * k, a + rng.normal(0, 26), 92 * rng.uniform(.8, 1.15), .62 + .3 * k + .12 * t)
                put(cv, FIR[-1], bx + math.sin(r) * L * .7, by - math.cos(r) * L * .7, a, 105, 1.0)
        put(cv, FIR[-1], X(.9), Y(.9), 0, 130, 1.05)
    else:
        for t in np.linspace(.30, .93, 8):
            for sd in (-1, 1):
                L = 190 * (1 - t) ** .45 + 40; a = sd * (48 + rng.normal(0, 9)); r = math.radians(a); bx, by = X(t), Y(t) + rng.uniform(-22, 22)
                stem(cv, [(bx, by), (bx + math.sin(r) * L * .8, by - math.cos(r) * L * .8)], 6, 3)
                for k in (.45, .7, .95):
                    for j in (-46, -15, 18, 48): put(cv, PINE[rng.integers(len(PINE))], bx + math.sin(r) * L * k, by - math.cos(r) * L * k, a + j + rng.normal(0, 8), 118 * rng.uniform(.8, 1.1), .60 + .42 * k)
        for j in (-50, -22, 0, 24, 52): put(cv, PINE[0], X(.92), Y(.92), j, 135, 1)
    return cv.crop((P, P, P + W, P + H))
def dead(seed):
    global rng; rng = np.random.default_rng(seed); cv = Image.new("RGBA", (W, H))
    def br(x, y, a, L, w, d):
        pts = [(x, y)]; 
        for i in range(7): a += rng.normal(0, 8); x += math.sin(math.radians(a)) * L / 7; y -= math.cos(math.radians(a)) * L / 7; pts.append((x, y))
        c = int(rng.uniform(58, 92)); stem(cv, pts, w, max(1, w * .3), (c, int(c * .86), int(c * .74)))
        if d:
            for i in range(1, 7):
                if rng.random() < .85: br(*pts[i], a + rng.choice((-1, 1)) * rng.uniform(28, 62), L * rng.uniform(.25, .5) * (1.15 - i / 8), w * .5, d - 1)
    br(W / 2, H - 2, 0, 900, 13, 3); return cv
def grass(seed, dry):
    global rng; rng = np.random.default_rng(seed); S = 2; cv = Image.new("RGBA", (W * S, 512 * S)); d = ImageDraw.Draw(cv)
    for i in range(150):
        x = W * S * (.5 + rng.normal(0, .13)); h = 512 * S * rng.uniform(.35, .97) * (1 - abs(x / (W * S) - .5) * .9); lean = rng.normal(0, .30) + (x / (W * S) - .5) * 1.1; w = rng.uniform(5, 11); q = rng.random()
        c = np.array((92, 84, 52) if q < dry else (54, 66, 34)) * rng.uniform(.6, 1.15); L, R = [], []
        for t in np.linspace(0, 1, 10):
            px = x + lean * h * t ** 1.8; py = 512 * S - h * (t - .12 * abs(lean) * t * t); ww = w * (1 - t) ** .7; L.append((px - ww, py)); R.append((px + ww, py))
        d.polygon(L + R[::-1], fill=tuple(int(v) for v in c) + (255,))
    return cv.resize((W, 512), Image.LANCZOS)
def bleed(im):   # заливаем цвет под прозрачностью, чтобы не было светлых каёмок в мипах
    a = np.asarray(im).copy(); m = a[..., 3] > 40; i = nd.distance_transform_edt(~m, return_distances=False, return_indices=True); a[..., :3] = a[..., :3][i[0], i[1]]; return Image.fromarray(a)
FIR = sorted(sprites("fir_tree_01", (190, 0, 1024, 840), 1500), key=lambda s: s.height); FIR = [tone(s, (.62, .66, .56), .62) for s in FIR if s.height > 100 and s.width > 60]
PINE = [tone(s, (.85, .95, .72), .8) for s in sorted(sprites("pine_tree_01", (20, 20, 235, 460), 3000), key=lambda s: -(np.asarray(s)[..., 3] > 90).mean() * 0 - s.height)[:1]]
print("sprites", len(FIR), len(PINE))
A = Image.new("RGBA", (2048, 1024)); [A.paste(b, (i * 512, 0)) for i, b in enumerate((bough(1, 1), bough(1, 2), bough(0, 3), bough(0, 5)))]
B = Image.new("RGBA", (2048, 1024)); B.paste(dead(3), (0, 0)); B.paste(dead(14), (512, 0)); B.paste(grass(1, .75), (1024, 0)); B.paste(grass(2, .35), (1024, 512)); B.paste(grass(5, 1.0), (1536, 0)); B.paste(grass(9, .5), (1536, 512))
bleed(A).save(f"{OUT}/conifer_atlas.png"); bleed(B).save(f"{OUT}/undergrowth_atlas.png")

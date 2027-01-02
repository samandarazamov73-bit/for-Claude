"""Packs CC0 ambientCG materials into texture arrays and makes generated textures (leaf clusters, water, noise)."""
import sys, io, os, json, zipfile, urllib.request, numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage as nd
T, OUT = sys.argv[1:3]; N = 1024; rng = np.random.default_rng(5)
def need(n):
    if os.path.exists(f"{T}/{n}/Color.jpg"): return
    z = zipfile.ZipFile(io.BytesIO(urllib.request.urlopen(urllib.request.Request(f"https://ambientcg.com/get?file={n}_1K-JPG.zip", headers={"User-Agent": "curl/8"}), timeout=60).read())); os.makedirs(f"{T}/{n}", exist_ok=True)
    for m in z.namelist():
        if m.endswith(".jpg") and "/" not in m: open(f"{T}/{n}/{m.split('_1K-JPG_')[-1]}", "wb").write(z.read(m))
def load(n, k): need(n); return np.array(Image.open(f"{T}/{n}/{k}.jpg").convert("RGB").resize((N, N), Image.LANCZOS)).astype(float)
def norm(a, sat, mean=150, con=1.0):
    """neutralise so vertex tint controls the hue: keep local contrast, remove most of the base colour"""
    l = a.mean(-1, keepdims=True); m = a.mean((0, 1), keepdims=True); d = (a-l)-(m-m.mean()); lo = nd.gaussian_filter(l[..., 0], 170, mode="wrap")[..., None]
    return np.clip(mean+(l-.75*lo-.25*l.mean())*con*mean/max(l.mean(), 30)+d*sat, 0, 255)
def rough(n):
    try: return load(n, "Roughness").mean(-1)
    except Exception: return np.full((N, N), 200.)
def strip(name, L):
    A, Q = [], []
    for n, sat, mean, con in L:
        if n is None: A.append(np.full((N, N, 3), float(mean))+nd.gaussian_filter(rng.normal(size=(N, N)), 30, mode="wrap")[..., None]*120); Q.append(np.dstack([np.full((N, N), 128.), np.full((N, N), 128.), np.full((N, N), 120.)])); continue
        A.append(norm(load(n, "Color"), sat, mean, con)); g = load(n, "NormalGL"); Q.append(np.dstack([g[..., 0], g[..., 1], rough(n)]))
    Image.fromarray(np.clip(np.vstack(A), 0, 255).astype("u1")).save(f"{OUT}/{name}_albedo.jpg", quality=90); Image.fromarray(np.clip(np.vstack(Q), 0, 255).astype("u1")).save(f"{OUT}/{name}_nr.jpg", quality=90)
    for s in ("albedo", "nr"):
        open(f"{OUT}/{name}_{s}.jpg.import", "w").write(f'''[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"

[deps]

source_file="res://assets/textures/{name}_{s}.jpg"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=1
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=1
slices/vertical={len(L)}
''')
W = [("Bricks085", .5, 162, .8), ("Bricks097", .35, 164, .55), ("Concrete046", .3, 176, 1.1), ("Concrete034", .3, 176, 1.3), ("Concrete048", .4, 170, 1.0), ("PaintedPlaster017", .2, 182, 1.5), ("CorrugatedSteel005", .2, 176, .8), ("Gravel022", .8, 176, .8), ("RoofingTiles013A", .3, 150, 1.6), ("Planks012", .6, 160, 1.0), (None, 0, 185, 0)]
G = [("Asphalt031", .2, 150, .9), ("Concrete034", .2, 172, 1.4), ("Grass001", 1.0, 150, 1.0), ("PavingStones128", .6, 168, .9), ("Concrete042A", .3, 160, 1.0), ("Planks012", .6, 160, 1.0), ("Ground037", 1.0, 150, .8), ("Asphalt025C", .2, 150, 1.0)]
strip("walls", W); strip("ground", G)
# leaf-cluster atlas: 4 clusters (2x2 cards laid in a 4x1 strip)
need("LeafSet014"); need("LeafSet023"); S = 512; atlas = Image.new("RGBA", (S*4, S), (72, 96, 40, 0)); leaves = []
for n in ("LeafSet014", "LeafSet023"):
    c = Image.open(f"{T}/{n}/Color.jpg").convert("RGB"); o = Image.open(f"{T}/{n}/Opacity.jpg").convert("L"); c.putalpha(o); w, h = c.size
    lab, k = nd.label(np.array(o) > 128)
    for sl in nd.find_objects(lab):
        if (sl[0].stop-sl[0].start) > h*.12: leaves.append(c.crop((sl[1].start, sl[0].start, sl[1].stop, sl[0].stop)))
for q in range(4):
    cl = Image.new("RGBA", (S, S), (72, 96, 40, 0))
    for i in range(150):
        l = leaves[rng.integers(len(leaves))]; s = rng.uniform(46, 84)/max(l.size); l = l.resize((max(2, int(l.width*s)), max(2, int(l.height*s))), Image.LANCZOS).rotate(rng.uniform(0, 360), expand=True); f = .42+.5*i/150
        a = np.array(l).astype(float); a[..., :3] *= np.array([.62, .72, .5])*f*rng.uniform(.8, 1.15); l = Image.fromarray(np.clip(a, 0, 255).astype("u1")); r = S*.42*rng.uniform(0, 1)**.6; t = rng.uniform(0, 6.28); cl.alpha_composite(l, (int(np.clip(S/2+r*np.cos(t)-l.width/2, 0, S-l.width)), int(np.clip(S/2+r*np.sin(t)-l.height/2, 0, S-l.height))))
    atlas.paste(cl, (q*S, 0))
a = np.array(atlas); m = a[..., 3] < 20; a[m, :3] = (52, 68, 30); Image.fromarray(a).save(f"{OUT}/leaves.png")
# distant trees: each crown photographed from 22 degrees above; RG = normal, B = brightness, A = coverage
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from common import crown, crown_sample
K = 256; sheet = np.zeros((K, K*2, 4)); yy, xx = np.mgrid[0:K, 0:K]; cs, sn = np.cos(np.radians(22)), np.sin(np.radians(22))
for v_, seed in enumerate((1, 9)):
    r = np.random.default_rng(seed+50); L = crown(seed); pts = []
    for _ in range(11000):
        p, n, ex = crown_sample(L, r, .86, 1.07); o = p-np.array([0, 5.7, 0]); o /= np.linalg.norm(o)+1e-6; m = n*.62+o*.38+r.normal(size=3)*.26; m /= np.linalg.norm(m); q = p-np.array([0, 6.0, 0])
        pts.append((q[2]*cs+q[1]*sn, q[0], q[1]*cs-q[2]*sn, m[0], m[1]*cs-m[2]*sn, m[2]*cs+m[1]*sn, (.30+.70*ex)*r.uniform(.72, 1.2)))
    T_ = sheet[:, v_*K:(v_+1)*K]; T_[int(K*.62):int(K*.985), int(K*.49):int(K*.515)] = (.5, .5, .22, 1)
    for d_, x, y, nx, ny, nz, b in sorted(pts):
        cx, cy_ = (x+5.2)/10.4*K, (4.8-.4-y)/10.4*K; a = r.uniform(0, 3.14); rx, ry = r.uniform(2.6, 5.0), r.uniform(1.4, 2.6); x0, x1, y0, y1 = int(max(0, cx-6)), int(min(K, cx+7)), int(max(0, cy_-6)), int(min(K, cy_+7))
        if x1 <= x0 or y1 <= y0: continue
        X, Y_ = xx[y0:y1, x0:x1]-cx, yy[y0:y1, x0:x1]-cy_; u, w = X*np.cos(a)+Y_*np.sin(a), -X*np.sin(a)+Y_*np.cos(a); T_[y0:y1, x0:x1][(u/rx)**2+(w/ry)**2 < 1] = (nx*.5+.5, ny*.5+.5, np.clip(b*.8, 0, 1), 1)
m = sheet[..., 3] < .5; fill = np.stack([nd.gaussian_filter(sheet[..., c_]*~m, 9)/np.maximum(nd.gaussian_filter((~m).astype(float), 9), 1e-3) for c_ in range(3)], -1); sheet[m, :3] = np.clip(fill[m], 0, 1)
Image.fromarray((sheet*255).astype("u1")).save(f"{OUT}/crowns.png"); print("crown coverage", 1-m.mean())
# tileable water normals: sum of directional sines + filtered noise
M = 512; yy, xx = np.mgrid[0:M, 0:M]/M; h = np.zeros((M, M))
for _ in range(90):
    k = rng.integers(3, 34); t = rng.normal(.6, .75); kx, ky = round(k*np.cos(t)), round(k*np.sin(t)); kk = max(1, np.hypot(kx, ky)); h += np.sin(2*np.pi*(kx*xx+ky*yy)+rng.uniform(0, 6.28))/kk**1.15
h -= .35*np.abs(h); gx = np.roll(h, -1, 1)-np.roll(h, 1, 1); gy = np.roll(h, -1, 0)-np.roll(h, 1, 0); s = 9; n = np.dstack([-gx*s, gy*s, np.ones_like(h)]); n /= np.linalg.norm(n, axis=-1, keepdims=True)
Image.fromarray(((n*.5+.5)*255).astype("u1")).save(f"{OUT}/water_n.png")
f = np.fft.fftfreq(M)*M; r = np.hypot(*np.meshgrid(f, f)); ch = []
for e, lo in ((1.7, 2), (2.0, 1), (1.3, 6), (1.0, 12)):
    w = np.fft.fft2(rng.normal(size=(M, M)))*np.where(r >= lo, 1/np.maximum(r, 1)**e, 0); q = np.real(np.fft.ifft2(w)); q = (q-q.mean())/q.std(); ch.append(np.clip(128+q*48, 0, 255))
Image.fromarray(np.dstack(ch).astype("u1")).save(f"{OUT}/noise.png")
print(len(leaves), "leaves;", {x: os.path.getsize(f"{OUT}/{x}")//1024 for x in os.listdir(OUT)})

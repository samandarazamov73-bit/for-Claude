"""Turns the Meshy GLB models of the asset pack into game data: cleaned textures, repaint masks, a sedan derived from the taxi, baked walk/run frames.
usage: python tools/pipeline/meshy_import.py <folder with the original GLB files> <out_dir> [<folder for cleaned GLB copies>]"""
import sys, os, json, struct, io, math, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
SRC, OUT = sys.argv[1:3]; CLEAN = sys.argv[3] if len(sys.argv) > 3 else None; TEX = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../assets/textures/hero"); [os.makedirs(d, exist_ok=True) for d in (OUT, CLEAN) if d]; os.makedirs(TEX, exist_ok=True)
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"; N = 2048
lin = lambda c: np.where(c < .04045, c/12.92, ((c+.055)/1.055)**2.4); lum = lambda c: lin(c) @ np.array([.2126, .7152, .0722])
def hsv(c): mx, mn = c.max(-1), c.min(-1); d = np.maximum(mx-mn, 1e-6); r, g, b = c[..., 0], c[..., 1], c[..., 2]; h = np.where(mx == r, ((g-b)/d) % 6, np.where(mx == g, (b-r)/d+2, (r-g)/d+4))*60; return h, (mx-mn)/np.maximum(mx, 1e-6), mx
class Glb:
    def __init__(s, f):
        b = open(f, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; s.j = json.loads(b[20:20+n]); s.b = b[28+n:]; p = s.j["meshes"][0]["primitives"][0]; a = p["attributes"]
        s.p, s.n, s.uv, s.ix = s.acc(a["POSITION"]).astype("f8"), s.acc(a["NORMAL"]).astype("f8"), s.acc(a["TEXCOORD_0"]).astype("f8"), s.acc(p["indices"]).astype("i8").reshape(-1, 3); s.a = a
        m = s.j["materials"][0]["pbrMetallicRoughness"]; im = lambda t: s.j["textures"][t["index"]]["source"]; s.ci = im(m["baseColorTexture"]); s.mi = im(m["metallicRoughnessTexture"]); s.ni = im(s.j["materials"][0]["normalTexture"]) if "normalTexture" in s.j["materials"][0] else -1; s.flat = np.zeros((N, N), bool); s.col, s.mr = [np.array(Image.open(io.BytesIO(s.view(s.j["images"][i]["bufferView"]))).convert("RGB").resize((N, N)))/255. for i in (s.ci, im(m["metallicRoughnessTexture"]))]
    def view(s, i): v = s.j["bufferViews"][i]; o = v.get("byteOffset", 0); return s.b[o:o+v["byteLength"]]
    def acc(s, i):
        A = s.j["accessors"][i]; t = {5126: "<f4", 5125: "<u4", 5123: "<u2", 5121: "u1"}[A["componentType"]]; w = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[A["type"]]; v = s.j["bufferViews"][A["bufferView"]]; z = np.dtype(t).itemsize*w; st = v.get("byteStride", z); d = s.view(A["bufferView"])[A.get("byteOffset", 0):]
        q = np.frombuffer(d[:st*(A["count"]-1)+z], "u1"); q = np.concatenate([q, np.zeros(st-z, "u1")]).reshape(-1, st)[:, :z].tobytes(); r = np.frombuffer(q, t).reshape(-1, w); return r[:, 0] if w == 1 else r
    def save_clean(s, f):                                      # colour, roughness and relief without the badges
        new = {}; out = bytearray()
        def put(i, a): b = io.BytesIO(); Image.fromarray((np.clip(a, 0, 1)*255+.5).astype("u1")).save(b, "JPEG", quality=94, subsampling=0); new[s.j["images"][i]["bufferView"]] = b.getvalue(); s.j["images"][i]["mimeType"] = "image/jpeg"
        if s.ni >= 0: nm = np.array(Image.open(io.BytesIO(s.view(s.j["images"][s.ni]["bufferView"]))).convert("RGB").resize((N, N)))/255.; nm[s.flat] = [.502, .502, 1]; put(s.ni, nm)
        put(s.ci, s.col); put(s.mi, s.mr)
        for i, v in enumerate(s.j["bufferViews"]):
            d = new.get(i) or s.view(i)
            while len(out) % 4: out.append(0)
            v["byteOffset"] = len(out); v["byteLength"] = len(d); out += d
        while len(out) % 4: out.append(0)
        s.j["buffers"][0]["byteLength"] = len(out); h = json.dumps(s.j, separators=(",", ":")).encode(); h += b" "*(-len(h) % 4)
        open(f, "wb").write(struct.pack("<4sII", b"glTF", 2, 28+len(h)+len(out))+struct.pack("<I4s", len(h), b"JSON")+h+struct.pack("<I4s", len(out), b"BIN\0")+bytes(out))
    def texels(s, *val):                                       # per-texel interpolation of vertex values
        out = [np.full((N, N, v.shape[1]), np.nan, "f4") for v in val]
        for t in s.ix:
            q = s.uv[t]*N-.5; lo = np.maximum(np.floor(q.min(0)).astype(int)-1, 0); hi = np.minimum(np.ceil(q.max(0)).astype(int)+2, N); d = (q[1, 0]-q[0, 0])*(q[2, 1]-q[0, 1])-(q[2, 0]-q[0, 0])*(q[1, 1]-q[0, 1])
            if abs(d) < 1e-9 or (hi <= lo).any(): continue
            x, y = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1])); a = ((x-q[0, 0])*(q[2, 1]-q[0, 1])-(q[2, 0]-q[0, 0])*(y-q[0, 1]))/d; b = ((q[1, 0]-q[0, 0])*(y-q[0, 1])-(x-q[0, 0])*(q[1, 1]-q[0, 1]))/d; k = (a > -.08) & (b > -.08) & (a+b < 1.08)
            for o, v in zip(out, val): o[y[k], x[k]] = v[t[0]]+a[k][:, None]*(v[t[1]]-v[t[0]])+b[k][:, None]*(v[t[2]]-v[t[0]])
        return out
def blur(m, r=1.2): return np.array(Image.fromarray((np.clip(m, 0, 1)*255).astype("u1")).filter(ImageFilter.GaussianBlur(r)))/255.
def image(a, f, n=1024, **k): b = (np.clip(a, 0, 1)*255+.5).astype("u1"); Image.merge("RGBA"[:b.shape[2]], [Image.fromarray(b[..., i]).resize((n, n), Image.LANCZOS) for i in range(b.shape[2])]).save(f"{TEX}/{f}", **k)      # channel by channel: a joint resize would multiply by alpha
def mesh(name, p, n, uv, uv2, ix): open(f"{OUT}/{name}.bin", "wb").write(struct.pack("<II", len(p), ix.size)+p.astype("<f4").tobytes()+n.astype("<f4").tobytes()+uv.astype("<f4").tobytes()+uv2.astype("<f4").tobytes()+ix.astype("<i4").tobytes())
META = {}
# --- vehicles: marks are (face, cx, cy, rx, ry) in hundredths of the vehicle width, seen from that side, origin at the centre of the bounding box
CAR = dict(
  taxi=dict(len=4.8, head=(30, 4, 13, 8), badges=[("f", -.5, -6, 7, 4.6), ("r", 0, 8.2, 5, 2.2), ("r", -23, 9, 9, 1.8), ("r", 23, 9, 9, 1.8), ("r", -21.5, -2, 7, 3)]),
  suv=dict(len=4.9, head=(33.5, 1, 8, 7), badges=[("f", 0, 5.2, 6, 4.5), ("r", 2, 12, 13, 3.6), ("r", -27, -.8, 7, 2.4), ("r", -28, 4, 6, 2), ("r", 27, 3, 7.5, 5)]),
  van=dict(len=5.9, head=(29.5, -7.8, 8, 7), badges=[("f", 0, -14.3, 6.6, 3.8)]),
  truck=dict(len=7.6, head=(30.5, -20.5, 8, 7), badges=[("f", 0, -17.8, 3.4, 4)]),
  bus=dict(len=12.2, head=(33, -25.5, 11, 7), badges=[("f", 30.5, -19, 7, 2.6), ("r", -32, -16.3, 6.5, 2.4)]))
def vehicle(name, c):
    g = Glb(f"{SRC}/{name}.glb"); lo, hi = g.p.min(0), g.p.max(0); mid = (lo+hi)/2; W = hi[2]-lo[2]; L = hi[0]-lo[0]; P, NR = g.texels(g.p, g.n); P = np.nan_to_num(P, nan=99.); NR = np.nan_to_num(NR); q = (P-mid)/W*100; hx = L/W*50
    face = lambda f: (NR[..., 0] < -.25) & (q[..., 0] < -hx*.55) & (q[..., 0] > -999) if f == "f" else (NR[..., 0] > .25) & (q[..., 0] > hx*.55) & (q[..., 0] < 999)
    def inside(f, cx, cy, rx, ry, k=1.): sx = q[..., 2] if f == "f" else -q[..., 2]; return face(f) & (((sx-cx)/rx)**2+((q[..., 1]-cy)/ry)**2 < k)
    for f, cx, cy, rx, ry in c["badges"]:                      # row by row, a badge takes the colour found to its left and right
        sx = q[..., 2] if f == "f" else -q[..., 2]; m = inside(f, cx, cy, rx, ry); g.flat |= m; side = face(f) & (abs(sx-cx) > rx) & (abs(sx-cx) < rx*1.5+1) & (abs(q[..., 1]-cy) < ry+1); ys, yr = q[..., 1][m], q[..., 1][side]; src = [t[side] for t in (g.col, g.mr)]
        if side.sum() < 50: continue
        grid = np.linspace(cy-ry, cy+ry, 15); near = [abs(yr-y) < max(.5, ry/8) for y in grid]; ok = [k for k, n_ in enumerate(near) if n_.sum() > 8]
        for t, v in zip((g.col, g.mr), src): row = np.array([np.median(v[near[k]], axis=0) for k in ok]); t[m] = np.column_stack([np.interp(ys, grid[ok], row[:, a]) for a in range(3)])
    def write(f, text, cx, cy, rx, ry, fg, bg, glow=None):
        sx = q[..., 2] if f == "f" else -q[..., 2]; m = face(f) & (abs(sx-cx) < rx) & (abs(q[..., 1]-cy) < ry); im = Image.new("L", (1024, int(1024*ry/rx)), 0)
        if text: d = ImageDraw.Draw(im); fnt = ImageFont.truetype(FONT, int(im.height*.72)); w = d.textlength(text, font=fnt); fnt = ImageFont.truetype(FONT, int(im.height*.72*min(1, 940/w))); d.text((512, im.height/2), text, font=fnt, fill=255, anchor="mm")
        a = np.array(im)/255.; u = np.clip(((sx[m]-cx)/rx*.5+.5)*1023, 0, 1023).astype(int); v = np.clip((.5-(q[..., 1][m]-cy)/ry*.5)*(im.height-1), 0, im.height-1).astype(int); t = a[v, u][:, None]; g.col[m] = np.array(bg)*(1-t)+np.array(fg)*t; g.mr[m] = [0, .5, 0]; g.flat |= m; return m
    sign = np.zeros((N, N), bool)
    if name == "bus": sign |= write("f", "DOWNTOWN", 0, 32, 33, 5.6, (1, .62, .12), (.02, .02, .025)); write("r", "", 0, 32, 31, 5.6, (0, 0, 0), (.02, .02, .025))
    vs = np.zeros(len(g.p)); top = None
    if name == "taxi":                                          # roof light: everything above a smooth surface fitted to the roof around it
        v = (g.p-mid)/W*100; r = (g.n[:, 1] > .8) & (v[:, 1] > 25) & (abs(v[:, 2]) > 20) & (abs(v[:, 2]) < 30) & (abs(v[:, 0]) < 45); f = lambda x: np.column_stack([np.ones(len(x)), x[:, 0], x[:, 0]**2, x[:, 2]**2]); k = np.linalg.lstsq(f(v[r]), v[r, 1], rcond=None)[0]; top = f(v) @ k; box = (abs(v[:, 2]) < 19.5) & (abs(v[:, 0]) < 30) & (v[:, 1] > 25); vs = (box & (v[:, 1] > top+1.0)).astype(float)
        sv = v[vs > 0]; cy = (sv[:, 1].max()+top[vs > 0].mean())/2; print("  roof light", sv.min(0).round(1), sv.max(0).round(1), "roof", top[vs > 0].mean().round(1)); S = P[..., 1]*0; qv = q.reshape(-1, 3); S = (q[..., 1] > (f(qv) @ k).reshape(N, N)+1.) & (abs(q[..., 2]) < 19.5) & (abs(q[..., 0]) < 30); foot = ~S & (NR[..., 1] > .2) & (abs(q[..., 2]) < 23) & (q[..., 0] > sv[:, 0].min()-5) & (q[..., 0] < sv[:, 0].max()+5) & (q[..., 1] > 25) & (q[..., 1] < 60); clear = (NR[..., 1] > .9) & (abs(q[..., 2]) > 24) & (abs(q[..., 2]) < 28) & (abs(q[..., 0]) < 14) & (q[..., 1] > 25) & (q[..., 1] < 60); g.col[foot] = np.median(g.col[clear], axis=0); g.mr[foot] = np.median(g.mr[clear], axis=0); g.col[S] = .93; g.mr[S] = [0, .4, 0]; g.flat |= S | foot; h = (sv[:, 1].max()-sv[:, 1].min())/2
        for fc in "fr":
            sx = q[..., 2] if fc == "f" else -q[..., 2]; m = S & ((NR[..., 0] < -.3) if fc == "f" else (NR[..., 0] > .3)); im = Image.new("L", (1024, 300), 0); ImageDraw.Draw(im).text((512, 150), "TAXI", font=ImageFont.truetype(FONT, 250), fill=255, anchor="mm"); a = np.array(im)/255.; hw = h*.72*1024/300; u = (sx[m]/hw*.5+.5)*1023; w = (.5-(q[..., 1][m]-cy)/(h*.72)*.5)*299; ok = (u > 0) & (u < 1023) & (w > 0) & (w < 299); t = np.zeros(len(u)); t[ok] = a[w[ok].astype(int), u[ok].astype(int)]; g.col[m] = .93*(1-t[:, None])+.03*t[:, None]
    hx_, hy, hrx, hry = c["head"]; head = inside("f", hx_, hy, hrx, hry) | inside("f", -hx_, hy, hrx, hry)
    if name == "bus": tail = inside("r", hx_, hy, hrx, hry) | inside("r", -hx_, hy, hrx, hry); l = g.col[tail].mean(-1, keepdims=True); g.col[tail] = l*[1.0, .10, .07]
    H, Sa, V = hsv(g.col); red = (Sa > .6) & ((H < 14) | (H > 345)) & (V > .3) & (q[..., 0] > hx*.55) & (q[..., 0] < 999); light = np.where(head, np.clip((V-.35)/.45, 0, 1)*.9, 0)+np.where(red, 1., 0)+np.where(sign, V, 0)
    yv = (g.p[:, 1]-lo[1])/W*100; low = g.p[yv < 1.2, 0]; wh = []                      # wheels stand on the ground: keep their rims out of the paint
    for x in np.sort(low):
        if not wh or x-wh[-1][-1] > .06*W: wh.append([x])
        else: wh[-1].append(x)
    R = {"taxi": 20, "suv": 24, "van": 19, "truck": 22, "bus": 20}[name]; wheel = np.zeros((N, N), bool)
    for w in wh: cx = (np.mean([min(w), max(w)])-mid[0])/W*100; cy = (lo[1]-mid[1])/W*100+R*.92; wheel |= ((q[..., 0]-cx)**2+(q[..., 1]-cy)**2 < (R*.74)**2)
    paint = (H > 32) & (H < 62) & (Sa > .5) & (V > .2) if name == "taxi" else (Sa < .16) & (V > .62) & ~wheel & ~head if name != "bus" else np.zeros((N, N), bool)
    if name == "taxi": yel = (H > 22) & (H < 70); light = np.where(yel & (Sa > .35), 0, light)
    elif name != "bus": paint |= (blur(paint, 4) > .2) & (V > .3) & (Sa < .25) & ~wheel & ~head      # soft edges of panel gaps
    if name == "truck": paint &= q[..., 0] < (-hx+.285*2*hx)
    if name != "bus": paint &= q[..., 1] > -500; ref = float(np.median(lum(g.col[paint])))
    else: ref = 1.
    image(g.col, f"{name}_c.jpg", quality=90); image(np.dstack([g.mr[..., 1], g.mr[..., 2], blur(light, .8), np.where(yel, np.clip((Sa-.05)/.2, 0, 1), 0) if name == "taxi" else blur(paint)]), f"{name}_m.png", optimize=True)
    if CLEAN: g.save_clean(f"{CLEAN}/{name}.glb")
    s = c["len"]/L; T = lambda a: np.column_stack([-a[:, 2], a[:, 1], a[:, 0]]); p = T((g.p-[mid[0], lo[1], mid[2]])*s); n = T(g.n); mesh(name, p, n, g.uv, np.column_stack([vs, vs*0]), g.ix); META[name] = dict(gain=1/max(ref, .05), size=np.ptp(p, axis=0).round(2).tolist())
    if name == "taxi":                                          # the same car without its roof light: flatten it onto the fitted roof and give it clean paint
        v = (g.p-mid)/W*100; v[vs > 0, 1] = top[vs > 0]; gp = v/100*W+mid; t = (vs[g.ix] > 0).any(1); roof = np.flatnonzero((g.n[:, 1] > .9) & (abs(v[:, 2]) > 21) & (abs(v[:, 2]) < 27) & (abs(v[:, 0]) < 12) & (vs == 0)); at = g.uv[roof[np.argmin(np.hypot(v[roof, 0], abs(v[roof, 2])-24))]]
        ex = g.ix[t].ravel(); ix = np.vstack([g.ix[~t], np.arange(len(ex)).reshape(-1, 3)+len(gp)]); gn = np.column_stack([-(k[1]+2*k[2]*v[:, 0]), np.ones(len(v)), -2*k[3]*v[:, 2]]); gn /= np.linalg.norm(gn, axis=1, keepdims=True); en = np.where(vs[ex, None] > 0, gn[ex], g.n[ex])
        mesh("sedan", np.vstack([p, T((gp[ex]-[mid[0], lo[1], mid[2]])*s)]), np.vstack([n, T(en)]), np.vstack([g.uv, np.tile(at, (len(ex), 1))]), np.zeros((len(gp)+len(ex), 2)), ix); META["sedan"] = META["taxi"]
    print(name, META[name], "wheels", len(wh), "paint %.3f light %.4f" % (paint.mean(), (light > .2).mean()))
# --- people
def quat(q): x, y, z, w = q.T; return np.stack([1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w), 2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w), 2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)], -1).reshape(-1, 3, 3)
def clip(g, names):                                            # joint name -> {path: samples}
    out = {}; a = g.j["animations"][0]
    for c in a["channels"]: out.setdefault(g.j["nodes"][c["target"]["node"]]["name"], {})[c["target"]["path"]] = g.acc(a["samplers"][c["sampler"]]["output"]).astype("f8")
    return out
class Anim(Glb):
    def __init__(s, f): b = open(f, "rb").read(); n = struct.unpack("<I", b[12:16])[0]; s.j = json.loads(b[20:20+n]); s.b = b[28+n:]
def person(name, rule):
    g = Glb(f"{SRC}/{name}_walk.glb"); nodes = g.j["nodes"]; sk = g.j["skins"][0]; J = sk["joints"]; ib = g.acc(sk["inverseBindMatrices"]).reshape(-1, 4, 4).transpose(0, 2, 1).astype("f8"); jn = [nodes[i]["name"] for i in J]; par = {c: i for i, x in enumerate(nodes) for c in x.get("children", [])}; jw = g.acc(g.a["JOINTS_0"]).astype(int); w = g.acc(g.a["WEIGHTS_0"]).astype("f8"); w = w/255 if w.max() > 1.5 else w; w /= w.sum(1, keepdims=True)
    def pose(tr):
        M = {}
        def world(i):
            if i in M: return M[i]
            x = nodes[i]; d = tr.get(x["name"], {}); t = d.get("translation", np.array(x.get("translation", [0, 0, 0]), float)); r = d.get("rotation", np.array(x.get("rotation", [0, 0, 0, 1]), float)); z = d.get("scale", np.array(x.get("scale", [1, 1, 1]), float)); m = np.eye(4); m[:3, :3] = quat((r/np.linalg.norm(r))[None])[0]*z; m[:3, 3] = t
            M[i] = world(par[i]) @ m if i in par else m; return M[i]
        return np.stack([world(i) for i in J])
    kids = {i: [] for i in range(len(nodes))}
    for c_, p_ in par.items(): kids[p_].append(c_)
    def below(n): i = next(k for k, x in enumerate(nodes) if x["name"] == n); q = [i]; out = []; [(out.append(a), q.extend(kids[a])) for a in iter(lambda: q.pop() if q else None, None)]; return [J.index(a) for a in out if a in J]
    ARM = {"Left": below("LeftArm"), "Right": below("RightArm")}; FORE = {"Left": below("LeftForeArm"), "Right": below("RightForeArm")}
    def relax(G):                                              # the generated clip holds the arms away from the body: swing them in about the walking axis
        G = G.copy()
        for side, sg in (("Left", 1), ("Right", -1)):
            for grp_, a_, b_, lim in ((ARM, "Arm", "ForeArm", 9.), (FORE, "ForeArm", "Hand", 4.)):
                A = G[jn.index(side+a_)][:3, 3].copy(); d = G[jn.index(side+b_)][:3, 3]-A; now = math.degrees(math.atan2(sg*d[0], -d[1])); t = math.radians(max(0., now-lim))*-sg; R_ = np.eye(4); R_[:2, :2] = [[math.cos(t), -math.sin(t)], [math.sin(t), math.cos(t)]]; M_ = np.eye(4); M_[:3, 3] = A; I_ = np.eye(4); I_[:3, 3] = -A; X = M_ @ R_ @ I_
                for i_ in grp_[side]: G[i_] = X @ G[i_]
        return G
    def skin(tr):
        G = relax(pose(tr)); K = G @ ib; B = (K[jw]*w[..., None, None]).sum(1); p = np.einsum("nij,nj->ni", B[:, :3, :3], g.p)+B[:, :3, 3]; n = np.einsum("nij,nj->ni", B[:, :3, :3], g.n); return p, n/np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9), G
    frames = []; stride = []; flip = np.array([-1, 1, -1.])
    for src, cnt in ((g, 16), (Anim(f"{SRC}/{name}_run_anim.glb"), 10)):
        c = clip(src, jn); nk = max(len(v) for d in c.values() for v in d.values()); toe = []
        for i in range(nk): toe.append([pose({a: {k: v[min(i, len(v)-1)] for k, v in d.items()} for a, d in c.items()})[jn.index(x)][:3, 3] for x in ("LeftToeBase", "RightToeBase")])
        toe = np.array(toe); dt = 1/30; vz = -np.gradient(toe[..., 2], axis=0)/dt; yy = toe[..., 1]; down = yy < yy.min(0)+.02; stride.append(float(np.median(vz[down]))*nk*dt)
        for i in np.arange(cnt)*nk//cnt: frames.append(skin({a: {k: v[min(i, len(v)-1)] for k, v in d.items()} for a, d in c.items()})[:2])
        if cnt == 16:                                          # standing pose: the mean of the walk cycle, arms hanging and feet together
            mean = {a: {k: (lambda q: q.sum(0)/np.linalg.norm(q.sum(0)))(v*np.sign((v*v[:1]).sum(1, keepdims=True))) if k == "rotation" else v.mean(0) for k, v in d.items()} for a, d in c.items()}; idle = skin(mean)[:2]
    frames.append((idle[0]-[0, idle[0][:, 1].min(), 0], idle[1])); A = np.stack([np.stack([f[0]*flip for f in frames]), np.stack([f[1]*flip for f in frames])]); A.reshape(-1, len(g.p), 3).astype("<f4").tofile(f"{OUT}/{name}_anim.f32")
    dom = np.array([jn[jw[i, np.argmax(w[i])]] for i in range(len(w))]); grp = np.array([0 if d in ("Head", "neck", "head_end", "headfront") or "Hand" in d or "Foot" in d or "Toe" in d else 2 if "Leg" in d else 1 for d in dom])
    P, GR = g.texels(g.p, np.eye(3)[grp]); P = np.nan_to_num(P, nan=-1.); GR = np.nan_to_num(GR); G = np.argmax(GR, -1); G[GR.sum(-1) == 0] = 0; y = P[..., 1]/g.p[:, 1].max(); H, Sa, V = hsv(g.col); a, b = rule(G, y, H, Sa, V); a, b = blur(a, 4) > .45, blur(b, 4) > .45; cl = ~skin_tone(H, Sa, V) & (G > 0); a, b = (a | (blur(a, 9) > .4) & cl & ~b), (b | (blur(b, 9) > .4) & cl & ~a); L = lum(g.col); sh = np.zeros((N, N))
    for m in (a, b): sh = np.where(m, L/max(float(np.median(L[m])) if m.any() else 1, .01), sh)
    image(g.col, f"{name}_c.jpg", quality=90); image(np.dstack([blur(a), blur(b), np.clip(sh/3, 0, 1)]), f"{name}_m.png", optimize=True); n = len(g.p); mesh(name, frames[-1][0]*flip, frames[-1][1]*flip, g.uv, np.column_stack([np.arange(n), np.zeros(n)]), g.ix)
    META[name] = dict(verts=n, walk=16, run=10, stride=[round(x, 3) for x in stride]); print(name, META[name], "height %.2f top %.3f bottom %.3f" % (frames[-1][0][:, 1].max(), a.mean(), b.mean()))
skin_tone = lambda H, S, V: (H > 8) & (H < 32) & (S > .28) & (V > .25)
blue = lambda H, S, V: (H > 185) & (H < 255) & (S > .12)
PEOPLE = dict(man=lambda G, y, H, S, V: ((G == 1) & blue(H, S, V) & (V < .55) & (y > .5), (G == 2) & blue(H, S, V) & (y > .08) & (y < .56)),
  woman=lambda G, y, H, S, V: ((G > 0) & (H > 10) & (H < 45) & (S > .08) & (S < .62) & (V > .3) & (y > .34) & (y < .87), (G == 2) & (V < .35) & (y > .14) & (y < .5)),
  suit=lambda G, y, H, S, V: ((G == 1) & (S < .35) & (V < .55) & (y > .44), (G == 2) & (S < .35) & (V < .55) & (y > .07)),
  girl=lambda G, y, H, S, V: ((G == 1) & (S < .24) & (V > .2) & (y > .52), (G == 2) & blue(H, S, V) & (y > .07)))
def job(k): vehicle(k, CAR[k]) if k in CAR else person(k, PEOPLE[k]); return META
if __name__ == "__main__":
    import concurrent.futures as cf
    with cf.ProcessPoolExecutor(3) as ex:
        for m in ex.map(job, [*CAR, *PEOPLE]): META.update(m)
    json.dump(META, open(f"{OUT}/meta.json", "w"))

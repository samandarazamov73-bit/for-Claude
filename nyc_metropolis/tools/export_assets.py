"""Exports the project's own models, textures and sounds as an engine-neutral pack (GLB, PNG/JPG, OGG).
usage: python tools/export_assets.py <pipeline_out_dir> <target_dir>"""
import sys, os, json, struct, io, re, shutil, math, numpy as np
from PIL import Image
SRC, DST = sys.argv[1:3]; HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); pal = open(f"{HERE}/shaders/palette.gdshaderinc").read()
P = {m[1]: np.array([[float(x) for x in v.split(",")] for v in re.findall(r"vec3\(([\d.,]+)\)", m[2])]) for m in re.finditer(r"const vec3 (\w+)\[\d+\] = vec3\[\]\((.*?)\);", pal, re.S)}
SET = dict(
  vehicles=dict(sedan="sedan", suv="suv", van="van", taxi="taxi", truck="truck", bus="bus", ambulance="ambulance", firetruck="firetruck", mixer="concrete_mixer", dump="dump_truck", cyclist="cyclist", sedan_l="sedan_lod", suv_l="suv_lod", van_l="van_lod", taxi_l="taxi_lod"),
  boats_and_air=dict(ferry_big="ferry_large", ferry="ferry_small", cargo="cargo_ship", tug="tugboat", barge="barge", speedboat="speedboat", sailboat="sailboat", helicopter="helicopter"),
  people_and_animals=dict(ped0="person_a", ped1="person_b", ped2="person_c", ped3="person_d", worker="construction_worker", sitter="person_sitting", ped_l="person_lod", dog="dog", gull="gull"),
  nature=dict(tree0="tree_a", treeb0="tree_b", tree1="tree_a_lod", treeb1="tree_b_lod", bush="bush"),
  street=dict(lamp="street_lamp", signal="traffic_signal", hydrant="fire_hydrant", bench="bench", bin="litter_bin", mailbox="mailbox", bikerack="bike_rack", fountain="drinking_fountain", busstop="bus_stop", subway="subway_entrance", vendor="food_cart", flag="flagpole", billboard="billboard"),
  rooftops=dict(tank="water_tank", ac="air_conditioner", vent="vent", duct="duct", antenna="antenna", fire_escape="fire_escape_floor"),
  construction=dict(crane="tower_crane", excavator="excavator", barrier="barrier", scaffold="scaffold", materials="material_stack"),
  landmarks=dict(lm_owtc="one_world_trade_center", lm_brooklyn="brooklyn_bridge", lm_manhattan="manhattan_bridge", lm_williamsburg="williamsburg_bridge", lm_queensboro="queensboro_bridge"))
PAINT = dict(taxi=0, taxi_l=0, sedan=6, suv=4, van=1, truck=1, dump=17, mixer=13, cyclist=14, dog=9)
SHIRT = dict(ped0=14, ped1=13, ped2=18, ped3=12, worker=17, sitter=22, ped_l=14)
def enc(c): c = np.clip(c, 0, 1); return np.where(c < .0031308, c*12.92, 1.055*np.power(c, 1/2.4)-.055)
def dec(c): return np.where(c < .04045, c/12.92, ((c+.055)/1.055)**2.4)
def png(a): b = io.BytesIO(); Image.fromarray((np.clip(a, 0, 1)*255+.5).astype("u1")).save(b, "PNG", optimize=True); return b.getvalue()
lf = np.array(Image.open(f"{HERE}/assets/textures/leaves.png").resize((1024, 256), Image.LANCZOS))/255.; lum = dec(lf[..., :3]).sum(-1, keepdims=True)*2.6+.35
LEAF = png(np.dstack([enc(np.array([.050, .078, .019])*1.5*lum), lf[..., 3:]]))
rg = np.random.default_rng(2); w = np.zeros((128, 128, 3))
for i in range(4):
    for j in range(4): x, y = i*32, j*32; w[y:y+32, x:x+32] = .62; w[y:y+8, x:x+32] = .42; w[y+8:y+31, x+1:x+31] = np.array([.30, .38, .46])*rg.uniform(.8, 1.25)
WIN = png(w)
def read(f):
    b = open(f, "rb").read(); nv, ni = struct.unpack("<II", b[4:12]); o = 24; g = lambda t, n, s: np.frombuffer(b, t, n, s)
    p = g("<f4", nv*3, o).reshape(-1, 3); o += nv*12; n = g("<f4", nv*3, o).reshape(-1, 3); o += nv*12; u = g("<f4", nv*2, o).reshape(-1, 2); o += nv*8; c = g("u1", nv*4, o).reshape(-1, 4); o += nv*4; k = g("u1", nv*4, o).reshape(-1, 4); o += nv*4
    return p, n, u, c, k, g("<u4", ni, o).reshape(-1, 3)
class Glb:
    def __init__(s): s.b = bytearray(); s.j = dict(asset=dict(version="2.0", generator="nyc_metropolis asset export"), scene=0, scenes=[dict(nodes=[0])], nodes=[], meshes=[], materials=[], accessors=[], bufferViews=[], buffers=[])
    def view(s, d, target=None):
        while len(s.b) % 4: s.b.append(0)
        v = dict(buffer=0, byteOffset=len(s.b), byteLength=len(d)); s.b += d; v.update({"target": target} if target else {}); s.j["bufferViews"].append(v); return len(s.j["bufferViews"])-1
    def acc(s, a, ty, ct, target=None, mm=False, norm=False):
        d = dict(bufferView=s.view(a.tobytes(), target), componentType=ct, count=len(a), type=ty); d.update(dict(min=np.atleast_1d(a.min(0)).tolist(), max=np.atleast_1d(a.max(0)).tolist()) if mm else {}); d.update(dict(normalized=True) if norm else {}); s.j["accessors"].append(d); return len(s.j["accessors"])-1
    def image(s, d): s.j.setdefault("images", []).append(dict(bufferView=s.view(d), mimeType="image/png")); s.j.setdefault("samplers", [{}]); s.j.setdefault("textures", []).append(dict(source=len(s.j["images"])-1, sampler=0)); return len(s.j["textures"])-1
    def save(s, path):
        while len(s.b) % 4: s.b.append(0)
        s.j["buffers"] = [dict(byteLength=len(s.b))]; h = json.dumps(s.j, separators=(",", ":")).encode(); h += b" "*(-len(h) % 4)
        open(path, "wb").write(struct.pack("<4sII", b"glTF", 2, 28+len(h)+len(s.b))+struct.pack("<I4s", len(h), b"JSON")+h+struct.pack("<I4s", len(s.b), b"BIN\0")+bytes(s.b))
def export(src, name, path):
    p, n, u, c, k, ix = read(f"{SRC}/mesh/{src if src.startswith('lm') else 'm_'+src}.bin"); lm = src.startswith("lm"); person = src in SHIRT; G = Glb(); tex = {}; col = (c[:, :3]/255.)**2; A = c[:, 3]; part = k[:, 3].astype(int); em = k[:, 2].astype(int); n = n/np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)
    def image(key, d):
        if key not in tex: tex[key] = G.image(d)
        return tex[key]
    def material(i):
        q = dict(pbrMetallicRoughness=dict(roughnessFactor=round(max(k[i, 0], 13)/255, 3), metallicFactor=round(k[i, 1]/255, 3))); r = q["pbrMetallicRoughness"]; f = lambda v: [round(float(x), 4) for x in v]+[1]
        if lm:
            lay, sty = part[i] >> 4, part[i] & 15; r.update(roughnessFactor=.25 if lay == 10 else .45 if lay == 6 else .9, metallicFactor=.4 if lay == 10 else .3 if lay == 6 else 0); q["name"] = ["brick", "brick", "stone", "concrete", "board", "plaster", "metal", "roof", "roof", "wood", "glass"][lay]
            if sty != 15: q["name"] += "_windows"; r["baseColorTexture"] = dict(index=image("win", WIN))
            return q, False
        if part[i] == 8: return dict(name="leaves", doubleSided=True, alphaMode="MASK", alphaCutoff=.4, pbrMetallicRoughness=dict(roughnessFactor=.9, metallicFactor=0, baseColorTexture=dict(index=image("leaf", LEAF)))), False
        if em[i] == 40: return dict(name="glass", pbrMetallicRoughness=dict(baseColorFactor=[.012, .016, .02, 1], roughnessFactor=.06, metallicFactor=.35)), True
        if A[i] < 20: q["name"] = "clothes_top" if person else "paint"; r["baseColorFactor"] = f(P["PAINT"][SHIRT[src] if person else PAINT.get(src, 1)]); return q, True
        if A[i] < 90: q["name"] = "clothes_bottom" if person else "paint_2"; r["baseColorFactor"] = f(P["CLOTH"][SHIRT[src] % 8] if person else P["PAINT"][1]); return q, True
        if A[i] < 160: q["name"] = "skin"; r["baseColorFactor"] = f(P["SKINS"][SHIRT.get(src, 0) % 4]); return q, True
        q["name"] = "body"
        if em[i] > 60 and em[i] < 250: q["name"] = f"light_{em[i]//10*10}"; q["emissiveFactor"] = [round(float(x), 3) for x in col[i]*.6]
        return q, False
    sel = part if not lm else np.zeros(len(p), int); move = [v for v in sorted(set(sel)) if (v in (1, 2, 3, 4)) or v == 9 and src == "helicopter"] if not lm else []; nodes = G.j["nodes"]; nodes.append(dict(name=name, children=[])); t3 = part[ix[:, 0]] if not lm else np.zeros(len(ix), int); names = {1: "leg_a", 2: "leg_b", 3: "arm_a", 4: "arm_b", 9: "rotor"} ; chans = []
    for g in [None]+move:
        m = ~np.isin(t3, move) if g is None else t3 == g
        if not m.any(): continue
        prims = []; T = ix[m]; key = np.array([hash((int(k[i, 0]), int(k[i, 1]), int(em[i]), int(A[i])//45 if A[i] < 255 else 9, int(part[i]) if lm or part[i] in (6, 8) else 0)) for i in T[:, 0]]); piv = np.zeros(3) if g is None or g == 9 else np.array([0, float(np.median(u[T.ravel(), 1])), 0])
        for q in dict.fromkeys(key.tolist()):
            F = T[key == q]; v, inv = np.unique(F.ravel(), return_inverse=True); mat, plain = material(F[0, 0])
            if mat not in G.j["materials"]: G.j["materials"].append(mat)
            cc = np.ones((len(v), 4)); uv = u[v].copy()
            if not plain: cc[:, :3] = col[v]
            if mat["name"] == "leaves": i_ = np.floor(uv[:, 0]*.5+.001)-1; i_ = np.minimum(i_, 3); base = np.array([np.floor(u[F.ravel()[np.flatnonzero(inv == a)[0]//3*3], 0]*.5+.001)-1 for a in range(len(v))]); uv[:, 0] = (base+np.clip(uv[:, 0]-2-base*2, .01, .99))*.25; cc[:, :3] = np.maximum(c[v, :1]/255., .3)
            if mat["name"].endswith("_windows"): uv = uv*[.25, -.25]; cc[:, :3] = np.clip(cc[:, :3]*2.2, 0, 1)
            at = dict(POSITION=G.acc((p[v]-piv).astype("<f4"), "VEC3", 5126, 34962, mm=True), NORMAL=G.acc(n[v].astype("<f4"), "VEC3", 5126, 34962), TEXCOORD_0=G.acc(uv.astype("<f4"), "VEC2", 5126, 34962)); at.update(dict(COLOR_0=G.acc((cc*65535).astype("<u2"), "VEC4", 5123, 34962, norm=True)) if not plain else {})
            # source triangles are clockwise-front, glTF wants counter-clockwise
            prims.append(dict(attributes=at, indices=G.acc(inv.reshape(-1, 3)[:, ::-1].ravel().astype("<u4"), "SCALAR", 5125, 34963), material=G.j["materials"].index(mat)))
        nm = "body" if g is None else names[g]; G.j["meshes"].append(dict(name=nm, primitives=prims)); nodes.append(dict(name=nm, mesh=len(G.j["meshes"])-1, translation=piv.round(4).tolist())); nodes[0]["children"].append(len(nodes)-1)
        if g: chans.append((g, len(nodes)-1))
    if chans:
        rot = chans[0][0] == 9; dur = .5 if rot else (.55 if src == "dog" else 2*math.pi/(1.35*3.9)); t = np.linspace(0, dur, 17).astype("<f4"); ti = G.acc(t, "SCALAR", 5126, mm=True); an = dict(name="spin" if rot else "walk", samplers=[], channels=[])
        for g, nd in chans:
            a = t/dur*2*math.pi if rot else np.sin(t/dur*2*math.pi)*(1 if g in (1, 4) else -1)*.54*(.8 if g > 2 else 1); z = np.zeros_like(a); q = np.column_stack([z, np.sin(a/2), z, np.cos(a/2)] if rot else [np.sin(a/2), z, z, np.cos(a/2)]).astype("<f4")
            an["samplers"].append(dict(input=ti, output=G.acc(q, "VEC4", 5126), interpolation="LINEAR")); an["channels"].append(dict(sampler=len(an["samplers"])-1, target=dict(node=nd, path="rotation")))
        G.j["animations"] = [an]
    G.save(path); s_ = np.ptp(p, axis=0); return [name, len(ix), [round(float(x), 1) for x in s_], "walk" if chans and chans[0][0] != 9 else "spin" if chans else ""]
rows = []
for cat, d in SET.items():
    os.makedirs(f"{DST}/models/{cat}", exist_ok=True)
    for src, name in d.items(): rows.append([cat]+export(src, name, f"{DST}/models/{cat}/{name}.glb"))
for sub, files in dict(textures=["water_n.png", "noise.png", "crowns.png"], textures_from_ambientcg_cc0=["walls_albedo.jpg", "walls_nr.jpg", "ground_albedo.jpg", "ground_nr.jpg", "leaves.png"]).items():
    os.makedirs(f"{DST}/{sub}", exist_ok=True); [shutil.copy(f"{HERE}/assets/textures/{f}", f"{DST}/{sub}/") for f in files]
os.makedirs(f"{DST}/sounds", exist_ok=True); [shutil.copy(f"{HERE}/assets/audio/{f}", f"{DST}/sounds/") for f in os.listdir(f"{HERE}/assets/audio") if f.endswith(".ogg")]
json.dump(rows, open(f"{DST}/models/index.json", "w"), indent=0); print(len(rows), "models")

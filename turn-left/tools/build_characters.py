"""Rocketbox (MIT) FBX -> glTF: общий риг, 1k-текстуры, мутанты (деформация + перерисовка), отрубленные головы.
usage: build_characters.py ROCKETBOX_ASSETS OUT_DIR name"""
import bpy, sys, os, math, bmesh, numpy as np
from mathutils import Vector, Matrix, noise
from PIL import Image, ImageFilter, ImageDraw
SRC, OUT, NAME = sys.argv[1:4]
CAST = {"saman": ("Adults/Male_Adult_07", None), "jasur": ("Adults/Male_Adult_10", None),
        "sabina": ("Adults/Female_Adult_14", None), "anora": ("Adults/Female_Adult_05", None),
        "mutant_a": ("Professions/Gardener_Male_01", 1), "mutant_b": ("Professions/Construction_Male_04", 2),
        "mutant_c": ("Adults/Male_Adult_18", 3)}
path, mut = CAST[NAME]
d = f"{SRC}/Avatars/{path}"; base = os.path.basename(path); od = f"{OUT}/{NAME}"; os.makedirs(od, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.fbx_import(filepath=f"{d}/Export/{base}.fbx")
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE"); meshes = [o for o in bpy.data.objects if o.type == "MESH"]
for o in list(bpy.data.objects):
    if o.type == "EMPTY": bpy.data.objects.remove(o)
for a in list(bpy.data.actions): bpy.data.actions.remove(a)
arm.animation_data_clear()
me = meshes[0]
for m in meshes[1:]: bpy.data.objects.remove(m)
bpy.context.view_layer.update()
# --- применяем трансформы: метры, без поворотов
mw = me.matrix_world.copy(); me.parent = None; me.matrix_world = mw
for o in (arm, me):
    bpy.ops.object.select_all(action="DESELECT"); o.select_set(True); bpy.context.view_layer.objects.active = o
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
me.parent = arm
for md in me.modifiers:
    if md.type == "ARMATURE": md.object = arm
arm.name = "Rig"; arm.data.name = "Rig"; me.name = "Body"; me.data.name = NAME
rng = np.random.default_rng((mut or 0) + 7)
HB = arm.data.bones["Bip01 Head"].head_local.copy(); NB = arm.data.bones["Bip01 Neck"].head_local.copy()
eyeL = arm.data.bones["Bip01 LEye"].head_local.copy(); eyeR = arm.data.bones["Bip01 REye"].head_local.copy()
fwd = ((eyeL + eyeR) / 2 - HB); fwd.z = 0; fwd.normalize(); side = Vector((0, 0, 1)).cross(fwd)
vg = {g.index: g.name for g in me.vertex_groups}
head_bones = {b.name for b in arm.data.bones["Bip01 Head"].children_recursive} | {"Bip01 Head"}
def hw(v): return sum(g.weight for g in v.groups if vg[g.group] in head_bones)
ORIG = [v.co.copy() for v in me.data.vertices]
def nbone_(v):
    i = min(range(len(ORIG)), key=lambda i: (ORIG[i] - v).length); return v + (me.data.vertices[i].co - ORIG[i])
def bp(n): return arm.data.bones["Bip01 " + n].head_local.copy()
NOSE, MCL, MCR = bp("MNose"), bp("LMouthCorner"), bp("RMouthCorner"); MOUTH = (MCL + MCR) / 2
if mut:   # --- уродуем череп: опухоли, перекос, отвисшая челюсть, провалившийся нос, тяжёлые надбровья
    s = (1 if mut != 2 else -1); K = {1: 1.0, 2: 1.35, 3: 1.15}[mut]
    for v in me.data.vertices:
        w = hw(v)
        if w <= 0: continue
        p = v.co - HB; f, x, z = p.dot(fwd), p.dot(side), p.z
        off = Vector((p.x, p.y, max(p.z, 0.02))).normalized() * K * (0.022 * noise.noise(p * 15 + Vector((mut * 9, 0, 0))) + 0.010 * noise.noise(p * 38 + Vector((0, mut * 5, 0))))
        if z < 0.075 and f > 0.0:
            k = min(1, (0.075 - z) / 0.09); off += fwd * 0.012 * k + Vector((0, 0, -0.034 * k * K)) + side * s * 0.024 * k
        for (bx, bz, bf, r, am) in ((s * .055, .155, .03, .0016, .042), (-s * .06, .12, -.05, .0022, .030), (s * .03, .19, -.02, .0014, .028)):
            g = math.exp(-((x - bx) ** 2 + (z - bz) ** 2 + (f - bf) ** 2) / r); off += p.normalized() * am * K * g
        nd = (v.co - NOSE).length; off -= fwd * 0.022 * math.exp(-(nd / .017) ** 2)                               # нос
        if f > .05: off += fwd * .013 * math.exp(-((z - (eyeL.z - HB.z) - .028) / .014) ** 2)                       # надбровья
        if f > .02: off += Vector((0, 0, -.018 * K * s * (x / .045) * math.exp(-((z - (eyeL.z - HB.z)) / .04) ** 2)))   # глаза на разной высоте
        v.co += off * w
    for v in me.data.vertices:   # горб
        w = sum(g.weight for g in v.groups if vg[g.group] in ("Bip01 Spine2", "Bip01 Spine1", "Bip01 L Clavicle", "Bip01 R Clavicle"))
        if w > 0:
            p = v.co - NB; b = max(0, -p.dot(fwd)); v.co += (-fwd * 0.34 + Vector((0, 0, .2))) * b * w * (0.8 + .5 * s * (p.dot(side) * 4))
if mut: eyeL, eyeR, MOUTH = nbone_(eyeL), nbone_(eyeR), nbone_(MOUTH)
# --- текстуры
def find(n):
    fs = sorted(os.listdir(f"{d}/Textures"), key=len)
    for f in fs:
        if f.lower().endswith(".tga") and n in f.lower() and "wrinkle" not in f and "- wr" not in f: return f"{d}/Textures/{f}"
    part = n.split("_")[0]
    for f in fs:   # у части аватаров нет отдельной карты — берём ближайшую по части тела
        if f.lower().endswith(".tga") and part in f.lower(): print("fallback", n, f); return f"{d}/Textures/{f}"
def fbm(sz, o=5, seed=0):
    r = np.random.default_rng(seed); a = np.zeros((sz, sz))
    for i in range(o):
        n = 4 * 2 ** i; t = Image.fromarray((r.random((n, n)) * 255).astype(np.uint8)).resize((sz, sz), Image.BICUBIC); a += np.asarray(t) / 255 / 2 ** (i + 1)
    a -= a.min(); return a / a.max()
def smooth(x, a, b): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def posmap(part, sz):   # 3D-позиция каждой точки текстуры: позволяет рисовать на лице в мировых координатах
    P = np.full((sz, sz, 3), np.nan); uv = me.data.uv_layers.active.data; idx = [i for i, m in enumerate(me.data.materials) if m.name.split("_")[-1] == part]
    me.data.calc_loop_triangles()
    for t in me.data.loop_triangles:
        if t.material_index not in idx: continue
        U = np.array([[uv[l].uv[0] % 1.0001 * sz, (1 - uv[l].uv[1] % 1.0001) * sz] for l in t.loops]); V = np.array([me.data.vertices[i].co for i in t.vertices])
        x0, y0 = np.floor(U.min(0)).astype(int) - 1; x1, y1 = np.ceil(U.max(0)).astype(int) + 1
        x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, sz), min(y1, sz)
        if x1 <= x0 or y1 <= y0: continue
        X, Y = np.meshgrid(np.arange(x0, x1) + .5, np.arange(y0, y1) + .5); den = (U[1, 1] - U[2, 1]) * (U[0, 0] - U[2, 0]) + (U[2, 0] - U[1, 0]) * (U[0, 1] - U[2, 1])
        if abs(den) < 1e-9: continue
        a = ((U[1, 1] - U[2, 1]) * (X - U[2, 0]) + (U[2, 0] - U[1, 0]) * (Y - U[2, 1])) / den; b = ((U[2, 1] - U[0, 1]) * (X - U[2, 0]) + (U[0, 0] - U[2, 0]) * (Y - U[2, 1])) / den; c = 1 - a - b
        k = (a > -.06) & (b > -.06) & (c > -.06); P[y0:y1, x0:x1][k] = (a[..., None] * V[0] + b[..., None] * V[1] + c[..., None] * V[2])[k]
    return P
def dist(P, c): return np.nan_to_num(np.linalg.norm(P - np.array(c), axis=2), nan=9)
def grime(im, part):
    a = np.asarray(im.convert("RGB")).astype(float) / 255; sz = a.shape[0]; lum = a.mean(2)
    skin = np.ones((sz, sz)) if part else smooth(Image_blur(((a[..., 0] > a[..., 2] * 1.18) & (a[..., 0] > .42)).astype(float), sz), .3, .7)
    n1, n2, n3 = fbm(sz, 6, mut * 3 + part), fbm(sz, 6, mut * 5 + part + 40), fbm(sz, 7, mut * 7 + part + 90)
    cloth = (a * .16 + lum[..., None] * .84) * np.array({1: (.30, .26, .20), 2: (.33, .32, .28), 3: (.27, .26, .24)}[mut]) * 1.9
    det = np.clip(lum / np.maximum(Gauss(lum, sz / 24), .04), .35, 1.7)[..., None]   # рельеф кожи без исходного тона
    tone = np.array({1: (.47, .40, .31), 2: (.60, .55, .47), 3: (.43, .43, .37)}[mut]); sk = tone * (det * .75 + .25) * (.8 + .4 * n3[..., None])
    k = skin[..., None]; o = cloth * (1 - k) + sk * k
    sore = smooth(n3 * .6 + n1 * .4, .56, .66)[..., None] * k; o = o * (1 - .75 * sore) + np.array((.24, .07, .05)) * det * .75 * sore        # язвы
    vein = smooth(1 - np.abs(n1 - .5) * 22, .1, 1)[..., None] * k; o = o * (1 - .4 * vein) + np.array((.17, .10, .14)) * .4 * vein
    o *= (1 - .6 * smooth(n1, .5, .78))[..., None]
    if part:
        P = posmap("head", sz); s_ = 1 if mut != 2 else -1; bl = np.array((.10, .012, .010))
        for j, e in enumerate((eyeL, eyeR)):
            d_ = dist(P, e + fwd * .008); m = np.exp(-(d_ / .021) ** 2)[..., None]; o = o * (1 - .88 * m) + np.array((.07, .025, .03)) * .88 * m      # провал глазниц
            ey = smooth(-dist(P, e), -.0165, -.0125)[..., None]; white = (j + mut) % 2
            o = o * (1 - ey) + (np.array((.74, .73, .66)) if white else np.array((.30, .035, .02))) * (.8 + .3 * n3[..., None]) * ey
        q = np.nan_to_num(P - np.array(MOUTH), nan=9); qx, qz, qf = q @ np.array(side), q[..., 2], q @ np.array(fwd)
        lim = .062; along = np.clip(qx * s_, -.028, lim); mid = np.where(along > .022, (along - .022) * .55, 0)      # рот разорван к уху
        gash = smooth(-np.abs(qz - mid) + (.0085 - .05 * np.clip(-along - .015, 0, 1)) * (1 + .5 * (n3 - .5)), -.002, .002) * (np.abs(qx * s_ - along) < .002) * (qf > -.055)
        teeth = (np.abs(((along * 1000) % 7.5) - 3.75) < 2.9) & (np.abs(qz - mid) < .0052) & (np.abs(qz - mid) > .0009)
        halo = np.exp(-((np.abs(qz - mid) + np.abs(qx * s_ - along)) / .011) ** 2)[..., None] * (qf > -.055)[..., None]
        o = o * (1 - .8 * halo) + bl * 1.6 * .8 * halo; g = gash[..., None]; o = o * (1 - g) + (np.array((.045, .008, .008)) * (1 - teeth[..., None]) + np.array((.50, .43, .27)) * (.7 + .5 * n2[..., None]) * teeth[..., None]) * g
        drip = smooth(-np.abs(np.sin(qx * 260 + n2 * 9)) + .75 * smooth(qz, -.085, -.01), 0, .3) * (qz < -.004) * (np.abs(qx) < .045) * (qf > -.03); o = o * (1 - .7 * drip[..., None]) + bl * .7 * drip[..., None]
    b = smooth(n2, .60, .70)[..., None] * (.9 if part == 0 else .35)
    return Image.fromarray((np.clip(o * (1 - b) + np.array((.115, .018, .012)) * b, 0, 1) * 255).astype(np.uint8))
def Gauss(x, r): return np.asarray(Image.fromarray((np.clip(x, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r))) / 255
def Image_blur(x, sz): return np.asarray(Image.fromarray((x * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(sz / 200))) / 255
def save(im, n, sz, q=90): p = f"{od}/{NAME}_{n}"; im.resize((sz, sz), Image.LANCZOS).save(p, quality=q); return p
TX = {}
for i, part in enumerate(("body", "head")):
    c = Image.open(find(f"{part}_color")).convert("RGB").resize((1024, 1024), Image.LANCZOS)
    if mut: c = grime(c, i)
    TX[part, "diff"] = save(c, f"{part}_diff.jpg", 1024)
    n = Image.open(find(f"{part}_normal")).convert("RGB").resize((1024, 1024), Image.LANCZOS)
    if mut:   # рубцы
        h = fbm(1024, 7, mut + i); gy, gx = np.gradient(h * 26); a = np.asarray(n).astype(float); a[..., 0] -= gx * 70; a[..., 1] += gy * 70; n = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    TX[part, "nor"] = save(n, f"{part}_nor.jpg", 1024)
    s = np.asarray(Image.open(find(f"{part}_specular")).convert("L").resize((512, 512))).astype(float) / 255
    r = np.clip((.80 if part == "body" else .66) - s * .55, .30, .95)
    TX[part, "rough"] = save(Image.fromarray(np.dstack([np.full_like(r, 255), r * 255, r * 0]).astype(np.uint8)), f"{part}_orm.jpg", 512)
opf = find("opacity_color")
op = Image.open(opf).convert("RGBA").resize((1024, 1024), Image.LANCZOS) if opf else None
if mut and op: g = np.asarray(op).astype(float); g[..., :3] *= .45; op = Image.fromarray(g.astype(np.uint8))
if op: TX["opacity", "diff"] = save(op, "hair.png", 1024)
if mut == 2:   # каску и пояс с инструментами снимаем
    bm = bmesh.new(); bm.from_mesh(me.data); bad = [i for i, m in enumerate(me.data.materials) if m.name.split("_")[-1] in ("helmet", "tools")]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in bad], context="FACES")
    bnd = [e for e in bm.edges if e.is_boundary and all((v.co - HB).z > .05 for v in e.verts)]; print("crown boundary", len(bnd))
    bm.to_mesh(me.data); bm.free()
def mat(m, part):
    m.node_tree.nodes.clear(); t = m.node_tree; b = t.nodes.new("ShaderNodeBsdfPrincipled"); o = t.nodes.new("ShaderNodeOutputMaterial"); t.links.new(b.outputs[0], o.inputs[0])
    def tex(p, nc=False):
        n = t.nodes.new("ShaderNodeTexImage"); n.image = bpy.data.images.load(p); n.image.colorspace_settings.name = "Non-Color" if nc else "sRGB"; return n
    c = tex(TX[part, "diff"]); t.links.new(c.outputs[0], b.inputs["Base Color"]); m.name = f"{NAME}_{part}"
    if part == "opacity":
        t.links.new(c.outputs[1], b.inputs["Alpha"]); b.inputs["Roughness"].default_value = .55; return
    nm = t.nodes.new("ShaderNodeNormalMap"); t.links.new(tex(TX[part, "nor"], True).outputs[0], nm.inputs["Color"]); t.links.new(nm.outputs[0], b.inputs["Normal"])
    sp = t.nodes.new("ShaderNodeSeparateColor"); t.links.new(tex(TX[part, "rough"], True).outputs[0], sp.inputs[0]); t.links.new(sp.outputs[1], b.inputs["Roughness"]); t.links.new(sp.outputs[2], b.inputs["Metallic"])
for m in me.data.materials:
    if m.name.split("_")[-1] in ("body", "head", "opacity"): mat(m, m.name.split("_")[-1])
def export(objs, fn):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=f"{od}/{fn}.gltf", export_format="GLTF_SEPARATE", use_selection=True, export_animations=False, export_keep_originals=True, export_yup=True, export_skins=True, export_def_bones=False, export_all_influences=False)
export([arm, me], NAME)
# --- отрубленная голова + тело без головы (культя)
if NAME in ("jasur", "anora", "sabina"):
    hd = me.copy(); hd.data = me.data.copy(); bpy.context.collection.objects.link(hd); hd.modifiers.clear(); hd.parent = None; hd.name = "Head"
    cut = NB.lerp(HB, .55); nrm = Vector((0, 0, 1))
    bm = bmesh.new(); bm.from_mesh(hd.data)
    r = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=cut, plane_no=nrm, clear_inner=True)
    keep = set(); L = bm.verts.layers.deform.active; ids = {g.index for g in me.vertex_groups if g.name in head_bones or g.name == "Bip01 Neck"}
    bm.verts.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[v for v in bm.verts if sum(w for i, w in v[L].items() if i in ids) < .35], context="VERTS")
    ed = [e for e in bm.edges if e.is_boundary and all(abs(v.co.z - cut.z) < .012 for v in e.verts)]
    gore = bpy.data.materials.new("gore"); gore.use_nodes = True; gb = gore.node_tree.nodes["Principled BSDF"]; gb.inputs["Base Color"].default_value = (.10, .006, .004, 1); gb.inputs["Roughness"].default_value = .22
    hd.data.materials.append(gore); gi = len(hd.data.materials) - 1
    ring = []; [ring.append(v) for e in ed for v in e.verts if v not in ring]
    if ring:   # рваная воронка из мяса
        c = sum((v.co for v in ring), Vector()) / len(ring); cv = bm.verts.new(c + Vector((0, 0, -.018)))
        for e in ed:
            a, b = e.verts; m1 = bm.verts.new((a.co * .55 + c * .45) + Vector((0, 0, -.022 - .02 * rng.random()))); m2 = bm.verts.new((b.co * .55 + c * .45) + Vector((0, 0, -.022 - .02 * rng.random())))
            for fv in ((a, b, m2, m1), (m1, m2, cv)):
                f = bm.faces.new(fv); f.material_index = gi; f.smooth = True
    bmesh.ops.translate(bm, verts=bm.verts, vec=-cut); bmesh.ops.recalc_face_normals(bm, faces=[f for f in bm.faces if f.material_index == gi])
    bm.to_mesh(hd.data); bm.free(); hd.vertex_groups.clear()
    a = np.asarray(Image.open(f"{od}/{NAME}_head_diff.jpg")).astype(float) / 255; lum = a.mean(2, keepdims=True); P = posmap("head", 1024); n = fbm(1024, 7, 5); n2 = fbm(1024, 6, 11)
    dz = np.nan_to_num(P[..., 2] - cut.z, nan=0); o = (a * .45 + lum * .55) * np.array((.86, .88, .84)); eb = sum(np.exp(-(dist(P, e) / .022) ** 2) for e in (eyeL, eyeR))[..., None]
    o = o * (1 - .55 * np.clip(eb, 0, 1)) + np.array((.12, .05, .07)) * .55 * np.clip(eb, 0, 1)
    b = np.clip(smooth(-dz + .07 * n, -.03, .02) + smooth(n2, .55, .63) * .9, 0, 1)[..., None]; o = o * (1 - .9 * b) + np.array((.13, .012, .010)) * (.6 + .8 * n[..., None]) * .9 * b
    save(Image.fromarray((np.clip(o, 0, 1) * 255).astype(np.uint8)), "head_dead_diff.jpg", 1024)
    for i, m in enumerate(hd.data.materials):
        if m.name.startswith(NAME + "_head"):
            nm_ = m.copy(); nm_.name = NAME + "_head_dead"; hd.data.materials[i] = nm_
            for n_ in nm_.node_tree.nodes:
                if n_.type == "TEX_IMAGE" and "head_diff" in n_.image.filepath: n_.image = bpy.data.images.load(f"{od}/{NAME}_head_dead_diff.jpg")
    export([hd], NAME + "_head")
print("OK", NAME, "tris", sum(len(p.vertices) - 2 for p in me.data.polygons), "hip", round(arm.data.bones["Bip01 Pelvis"].head_local.z, 3), "fwd", [round(x, 2) for x in fwd], "eyes", [round(x, 3) for x in (eyeL + eyeR) / 2])

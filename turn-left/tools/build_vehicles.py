"""Машины (CC-BY, Daniel Zhabotinsky / randombug): метры, перёд = -Z, раздельные двери/руль/колёса, текстуры 1k. usage: IN.glb OUT_DIR NAME length yaw"""
import bpy, sys, os, math, numpy as np
from mathutils import Vector, Matrix
SRC, OUT, NAME, LEN, YAW = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4]), math.radians(float(sys.argv[5])); od = f"{OUT}/{NAME}"; os.makedirs(od, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=SRC); sc = bpy.context.scene
ms = [o for o in sc.objects if o.type == "MESH"]; bpy.context.view_layer.update()
for o in ms: w = o.matrix_world.copy(); o.parent = None; o.data = o.data.copy(); o.data.transform(w); o.matrix_world = Matrix()
for o in list(sc.objects):
    if o.type != "MESH": bpy.data.objects.remove(o)
def bb(os_): P = np.array([v.co for o in os_ for v in o.data.vertices]); return P.min(0), P.max(0)
if NAME == "truck":   # скан стоит под углом — выравниваем по главной оси
    P = np.array([v.co[:2] for o in ms for v in o.data.vertices]); P -= P.mean(0); w_, V_ = np.linalg.eigh(np.cov(P.T)); d_ = V_[:, 1]; d_ = d_ if d_ @ np.array((-.77, -.64)) > 0 else -d_
    for o in ms: o.data.transform(Matrix.Rotation(math.pi / 2 - math.atan2(d_[1], d_[0]), 4, "Z"))
body = [o for o in ms if not any(k in o.name.lower() for k in ("plane", "ground", "shadow"))]; lo, hi = bb(body); s = LEN / max(hi[0] - lo[0], hi[1] - lo[1]); c = (lo + hi) / 2
T = Matrix.Rotation(YAW, 4, "Z") @ Matrix.Scale(s, 4) @ Matrix.Translation((-c[0], -c[1], -lo[2]))
for o in ms: o.data.transform(T)
if NAME != "wagon":   # тяжёлая грязь, без шильдиков
    for o in list(ms):
        if any(k in o.name.lower() for k in ("badge", "plane")): ms.remove(o); bpy.data.objects.remove(o)
G = {}
def key(n):
    n = n.lower()
    for a in ("fl", "fr", "rl", "rr"):
        if f"wheel_{a}" in n: return "wheel_" + a
        if f"door_{a}" in n or f"door_glass_{a}" in n or f"doorcard_{a}" in n: return "door_" + a
    if "trunkdoor" in n or "numberplate_rear" in n: return "tailgate"
    if "steering" in n: return "steering"
    return "body"
for o in ms: G.setdefault(key(o.name) if NAME != "truck" else "body", []).append(o)
for k, os_ in G.items():
    bpy.ops.object.select_all(action="DESELECT"); [o.select_set(True) for o in os_]; bpy.context.view_layer.objects.active = os_[0]
    if len(os_) > 1: bpy.ops.object.join()
    o = os_[0]; o.name = o.data.name = k; a, b = bb([o])
    piv = Vector((0, 0, 0))
    if k.startswith("wheel"): piv = Vector((a + b) / 2)
    elif k == "steering": piv = Vector((a + b) / 2)
    elif k.startswith("door"): piv = Vector(((a[0] if abs(a[0]) > abs(b[0]) else b[0]) * .97, b[1], (a[2] + b[2]) / 2))   # петли спереди
    elif k == "tailgate": piv = Vector((0, b[1], b[2]))
    o.data.transform(Matrix.Translation(-piv)); o.location = piv
imgs = {}
from PIL import Image
for im in list(bpy.data.images):
    if im.size[0] == 0: continue
    use = "d"
    for m in bpy.data.materials:
        if not m.node_tree: continue
        for l in m.node_tree.links:
            n = l.from_node
            if n.type == "TEX_IMAGE" and n.image == im: use = "n" if l.to_node.type == "NORMAL_MAP" else ("o" if l.to_node.type in ("SEPARATE_COLOR", "SEPRGB") else use)
    px = np.empty(im.size[0] * im.size[1] * 4, np.float32); im.pixels.foreach_get(px); a = px.reshape(im.size[1], im.size[0], 4)[::-1]
    alpha = a[..., 3].min() < .98 and use == "d"; pim = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)); sz = 512 if use == "o" or max(im.size) <= 512 else 1024; pim = pim.resize((min(sz, im.size[0]), min(sz, im.size[1])), Image.LANCZOS)
    fn = f"{od}/{NAME}_{''.join(ch if ch.isalnum() else '_' for ch in im.name)[:28]}_{'nor' if use == 'n' else 'orm' if use == 'o' else 'diff'}." + ("png" if alpha else "jpg"); pim = pim if alpha else pim.convert("RGB"); pim.save(fn, quality=90)
    im2 = bpy.data.images.load(fn); im2.colorspace_settings.name = im.colorspace_settings.name; imgs[im.name] = im2
for m in bpy.data.materials:
    if m.node_tree:
        for n in m.node_tree.nodes:
            if n.type == "TEX_IMAGE" and n.image and n.image.name in imgs: n.image = imgs[n.image.name]
bpy.ops.object.select_all(action="SELECT"); bpy.ops.export_scene.gltf(filepath=f"{od}/{NAME}.gltf", export_format="GLTF_SEPARATE", export_keep_originals=True, export_animations=False)
for o in sorted(sc.objects, key=lambda o: o.name): print("OK", NAME, o.name, [round(x, 2) for x in o.location], [round(x, 2) for x in o.dimensions], len(o.data.polygons), [m.name for m in o.data.materials])

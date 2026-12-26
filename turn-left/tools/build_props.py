"""Poly Haven / Objaverse -> игровые пропсы: децимация до бюджета, 1k/512 JPG. usage: build_props.py IN OUT_DIR name budget texsize [keep] [scale]"""
import bpy, sys, os, numpy as np
from PIL import Image
from mathutils import Matrix, Vector, noise
src, out, name, bud, tex = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5]); keep = "keep" in sys.argv; tent = name.startswith("tent"); od = f"{out}/{name}"; os.makedirs(od, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=src); sc = bpy.context.scene; bpy.context.view_layer.update()
ms = [o for o in sc.objects if o.type == "MESH"]
for o in ms: w = o.matrix_world.copy(); o.parent = None; o.data = o.data.copy(); o.data.transform(w); o.matrix_world = Matrix()
for o in list(sc.objects):
    if o.type != "MESH": bpy.data.objects.remove(o)
def bb(L): P = np.array([v.co for o in L for v in o.data.vertices]); return P.min(0), P.max(0)
if keep:   # набор вариантов: каждый в свой ноль
    for i, o in enumerate(sorted(ms, key=lambda o: o.name)): a, b = bb([o]); o.data.transform(Matrix.Translation((-(a[0] + b[0]) / 2, -(a[1] + b[1]) / 2, -a[2]))); o.name = o.data.name = f"{name}_{i}"
else:
    bpy.ops.object.select_all(action="SELECT"); bpy.context.view_layer.objects.active = ms[0]
    if len(ms) > 1: bpy.ops.object.join()
    ms = [ms[0]]; o = ms[0]; o.name = o.data.name = name; a, b = bb(ms); o.data.transform(Matrix.Translation((-(a[0] + b[0]) / 2, -(a[1] + b[1]) / 2, -a[2])))
    if tent: o.data.transform(Matrix.Scale(float(sys.argv[6]) / max(b[0] - a[0], b[1] - a[1]), 4))
for o in ms:
    n = sum(len(p.vertices) - 2 for p in o.data.polygons); B = bud // len(ms)
    if n > B: m = o.modifiers.new("d", "DECIMATE"); m.ratio = B / n; bpy.context.view_layer.objects.active = o; bpy.ops.object.modifier_apply(modifier="d")
if tent:   # вторая сетка — сорванная палатка
    o = ms[0]; c = o.copy(); c.data = o.data.copy(); sc.collection.objects.link(c); c.name = c.data.name = name + "_collapsed"
    for v in c.data.vertices:
        p = v.co; n = noise.noise(p * 2.3); n2 = noise.noise(p * 6 + Vector((9, 0, 0))); h = p.z; v.co = Vector((p.x * 1.08 + n * .22 * h + .25 * h, p.y * 1.05 + n2 * .25 * h, h * .13 + abs(n) * .20 * min(1, h) + .012 + .05 * abs(n2)))
imgs = {}
for im in list(bpy.data.images):
    if im.size[0] == 0: continue
    use = "diff"
    for m in bpy.data.materials:
        for l in (m.node_tree.links if m.node_tree else ()):
            if l.from_node.type == "TEX_IMAGE" and l.from_node.image == im: use = "nor" if l.to_node.type == "NORMAL_MAP" else "orm" if l.to_node.type in ("SEPARATE_COLOR", "SEPRGB") else use
    px = np.empty(im.size[0] * im.size[1] * 4, np.float32); im.pixels.foreach_get(px); a = px.reshape(im.size[1], im.size[0], 4)[::-1]; al = use == "diff" and a[..., 3].min() < .9
    p = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)); s = tex if use != "orm" else tex // 2; p = p.resize((min(s, im.size[0]), min(s, im.size[1])), Image.LANCZOS); base = "".join(ch if ch.isalnum() else "_" for ch in im.name.replace(name, ""))[:18].strip("_"); fn = f"{od}/{name}_{len(imgs)}_{use}." + ("png" if al else "jpg")
    (p if al else p.convert("RGB")).save(fn, quality=88); i2 = bpy.data.images.load(fn); i2.colorspace_settings.name = im.colorspace_settings.name; imgs[im.name] = i2
for m in bpy.data.materials:
    for n in (m.node_tree.nodes if m.node_tree else ()):
        if n.type == "TEX_IMAGE" and n.image and n.image.name in imgs: n.image = imgs[n.image.name]
bpy.ops.object.select_all(action="SELECT"); bpy.ops.export_scene.gltf(filepath=f"{od}/{name}.gltf", export_format="GLTF_SEPARATE", export_keep_originals=True, export_animations=False)
a, b = bb([o for o in sc.objects if "collapsed" not in o.name]); print("OK", name, "objs", len(sc.objects), "tris", sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in sc.objects), "dims", [round(float(x), 2) for x in b - a])

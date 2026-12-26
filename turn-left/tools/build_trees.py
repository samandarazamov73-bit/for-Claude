"""Генератор деревьев (ствол + карточки лап) и склейка атласа импосторов. usage: build_trees.py OUT_DIR IMPOSTOR_DIR"""
import bpy, sys, math, numpy as np
from PIL import Image
OUT, IMP = sys.argv[1:3]
class M:
    def __init__(s): s.v, s.n, s.uv, s.c, s.f, s.m = [], [], [], [], [], []
    def quad(s, P, N, UV, C, mat):
        b = len(s.v); s.v += P; s.n += N; s.uv += UV; s.c += C; s.f.append((b, b + 1, b + 2, b + 3)); s.m.append(mat)
def nz(v): v = np.array(v, float); return v / (np.linalg.norm(v) + 1e-9)
def trunk(m, H, r0, sides, rings, bend, rng, flare=.35, tile=1.6, top=.04):
    ph = rng.uniform(0, 6.28); ax = lambda t: np.array([bend * math.sin(t * 2.2 + ph) * t, bend * math.cos(t * 1.7 + ph) * t, H * t])
    ts = np.concatenate([[-.01, .012, .04], np.linspace(.09, 1, rings)]); R = lambda t, a: (r0 * (1 - t) ** .85 + top * r0) * (1 + (flare * math.exp(-max(t, 0) * 60) * (1 + .5 * math.sin(a * 5 + ph)) if t < .1 else 0))
    for i in range(len(ts) - 1):
        for k in range(sides):
            q = [(ts[i], k), (ts[i], k + 1), (ts[i + 1], k + 1), (ts[i + 1], k)]; P, N, U, C = [], [], [], []
            for t, kk in q:
                a = 2 * math.pi * kk / sides; d = np.array([math.cos(a), math.sin(a), 0]); P.append(ax(t) + d * R(t, a)); N.append(d); U.append((kk / sides * max(1, round(2 * math.pi * r0 / .5)), H * t / tile)); C.append((t * .25, .55 + .45 * min(1, t * 8), 0, 1))
            m.quad(P, N, U, C, 0)
    return ax, R
def bough(m, base, az, el0, el1, L, W, cell, seg, cross, rng, tr, Hh, cells=4, rows=(0, 1), mat=1):
    u0, u1 = cell / cells, (cell + 1) / cells; p = np.array(base, float); pts = [p.copy()]; dirs = []
    for i in range(seg):
        e = math.radians(el0 + (el1 - el0) * (i + .5) / seg); d = np.array([math.cos(az) * math.cos(e), math.sin(az) * math.cos(e), math.sin(e)]); dirs.append(d); p = p + d * L / seg; pts.append(p.copy())
    s = np.array([-math.sin(az), math.cos(az), 0]); roll = rng.normal(0, .22)
    for ci in range(1 + cross):
        for i in range(seg):
            up = np.cross(dirs[i], s) * -1; up = up if up[2] > 0 else -up; ang = roll + ci * 1.35; sd = nz(s * math.cos(ang) + up * math.sin(ang)); w = W * (1 if ci == 0 else .55); P, N, U, C = [], [], [], []
            for (j, sg) in ((i, -1), (i, 1), (i + 1, 1), (i + 1, -1)):
                q = pts[j] + sd * sg * w / 2; P.append(q); N.append(nz(nz((q[0], q[1], 0)) * .75 + np.array([0, 0, .55]) + up * .35)); t = j / seg
                U.append((u0 if sg < 0 else u1, rows[0] + (rows[1] - rows[0]) * t)); C.append((min(1, .25 * base[2] / Hh + .75 * t), .35 + .65 * t, tr, 1))
            m.quad(P, N, U, C, mat)
def fir(seed, H, r0, first, lmax, whorl, lod):
    rng = np.random.default_rng(seed); m = M(); ax, R = trunk(m, H, r0, (7, 4)[lod], (4, 2)[lod], .25, rng); z = first; k = 0
    while z < H * .985:
        t = (z - first) / (H - first); L = lmax * (1 - t) ** .78 * (.55 + .45 * min(1, t * 5 + .3)) + .22; n = whorl if t < .75 else 4
        for i in range(n):
            if lod and (i + k) % 2: continue
            a = 2 * math.pi * (i / n) + k * 1.9 + rng.normal(0, .22); l = L * rng.uniform(.78, 1.12); e = -24 + 62 * t + rng.normal(0, 6)
            bough(m, ax(z / H) * [1, 1, 0] + [0, 0, z + rng.uniform(-.12, .12)], a, e + 10, e - 14 + 20 * t, l, l * (.72, .95)[lod] + .12, rng.integers(2), 2 if not lod and t < .55 else 1, 1, rng, rng.random(), H)
        z += (.34 + .16 * (1 - t)) * (1.3, 1.7)[lod] * H / 13; k += 1
    if first > 1 and not lod:
        for i in range(8):
            z = rng.uniform(.7, first + .8); bough(m, ax(z / H) * [1, 1, 0] + [0, 0, z], rng.uniform(0, 6.28), rng.uniform(-28, 12), -20, rng.uniform(.6, 1.5), .75, rng.integers(2), 1, 0, rng, 0, H, mat=2)
    return m
def pine(seed, H, r0, first, lmax, lod):
    rng = np.random.default_rng(seed); m = M(); ax, R = trunk(m, H, r0, (7, 4)[lod], (5, 2)[lod], .5, rng, tile=2.0); n = (38, 20)[lod]
    for i in range(n):
        t = i / n; z = first + (H - first) * t ** .9; L = lmax * (1 - t) ** .5 * rng.uniform(.7, 1.15) + .5; bough(m, ax(z / H) * [1, 1, 0] + [0, 0, z], i * 2.4 + rng.normal(0, .3), rng.uniform(5, 28) + 25 * t, rng.uniform(5, 30) + 20 * t, L, L * (.76, .98)[lod], 2 + rng.integers(2), 2 if not lod and i % 2 else 1, 1, rng, rng.random(), H)
    if not lod:
        for i in range(10):
            z = rng.uniform(1.6, first + 1); bough(m, ax(z / H) * [1, 1, 0] + [0, 0, z], rng.uniform(0, 6.28), rng.uniform(-20, 25), -5, rng.uniform(.5, 1.7), .8, rng.integers(2), 1, 0, rng, 0, H, mat=2)
    return m
def bare(seed, H, r0, lod):   # лиственное без листвы — смешанный лес поздней осенью
    rng = np.random.default_rng(seed); m = M(); ax, R = trunk(m, H, r0, (7, 4)[lod], (6, 3)[lod], .9, rng, tile=1.4, top=.10); n = (32, 16)[lod]
    for i in range(n):
        t = i / n; z = H * (.26 + .72 * t); L = 3.4 * (1 - t) ** .55 * rng.uniform(.7, 1.1) + .6; bough(m, ax(z / H) * [1, 1, 0] + [0, 0, z], i * 2.4 + rng.normal(0, .4), rng.uniform(25, 50), rng.uniform(40, 65), L, L * .72, rng.integers(2), 2 if not lod and i % 2 else 1, 1, rng, 0, H, mat=2)
    return m
def emit(name, m):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(p) for p in m.v], [], m.f); uv = me.uv_layers.new(name="UVMap"); col = me.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    uv.data.foreach_set("uv", np.array([m.uv[i] for f in m.f for i in f], np.float32).ravel()); col.data.foreach_set("color", np.array(m.c, np.float32).ravel())
    for n in ("bark", "needles", "deadwood"): me.materials.append(bpy.data.materials.get(n) or bpy.data.materials.new(n))
    me.polygons.foreach_set("material_index", m.m); me.polygons.foreach_set("use_smooth", [True] * len(m.f)); me.normals_split_custom_set_from_vertices([tuple(n) for n in m.n]); me.update()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o); print("OK", name, len(m.f) * 2, "tris"); return o
bpy.ops.wm.read_factory_settings(use_empty=True)
SP = {"fir_a": lambda l: fir(1, 15.5, .21, 2.7, 2.5, 5, l), "fir_b": lambda l: fir(2, 12.5, .17, 1.9, 2.3, 5, l), "fir_young": lambda l: fir(3, 3.4, .045, .15, 1.15, 5, l), "pine_a": lambda l: pine(4, 18.5, .24, 8.5, 3.0, l), "pine_b": lambda l: pine(5, 16.0, .19, 7.0, 2.7, l), "bare_a": lambda l: bare(6, 13.0, .15, l)}
for n, f in SP.items(): emit(n + "_lod0", f(0)); emit(n + "_lod1", f(1))
bpy.ops.export_scene.gltf(filepath=f"{OUT}/trees.glb", export_format="GLB", export_vertex_color="ACTIVE", export_all_vertex_colors=True, export_materials="EXPORT", export_yup=True)
# атлас импосторов: 4 ели/сосны со сканов + молодая ель и голое дерево добавит Godot-рендер не нужен — берём те же карточки
A = Image.new("RGBA", (2048, 1024)); from scipy import ndimage as nd
for i, n in enumerate(("fir_tree_01_a_LOD2", "fir_tree_01_b_LOD2", "pine_tree_01_a_LOD2", "pine_tree_01_c_LOD2")):
    a = np.asarray(Image.open(f"{IMP}/{n}.png").convert("RGBA")).astype(float); g = a[..., :3].mean(2, keepdims=True); a[..., :3] = (g + (a[..., :3] - g) * .7) * .8; A.paste(Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)), (i * 512, 0))
a = np.asarray(A).copy(); i = nd.distance_transform_edt(a[..., 3] < 60, return_distances=False, return_indices=True); a[..., :3] = a[..., :3][i[0], i[1]]; Image.fromarray(a).save(f"{OUT}/impostor_atlas.png")

"""Упрощение моделей glTF до низкополигональных: треугольников меньше, UV, скиннинг и морфы сохраняются.
Повторно модель не режется: готовые помечены в asset.extras.lowpoly. Нужны numpy и meshoptimizer.
usage: lowpoly.py [--dry] [файл.gltf ...]"""
import ctypes, glob, json, os, re, sys
import numpy as np, meshoptimizer as mo

# у обёртки не описаны типы аргументов — без них размеры передаются 32-битными и вызов падает
_F, _U, _Z = ctypes.POINTER(ctypes.c_float), ctypes.POINTER(ctypes.c_uint), ctypes.c_size_t
_fn = mo.simplifier.lib.meshopt_simplifyWithAttributes
_fn.argtypes = [_U, _U, _Z, _F, _Z, _Z, _F, _Z, _F, _Z, ctypes.POINTER(ctypes.c_ubyte), _Z, ctypes.c_float, ctypes.c_uint, _F]; _fn.restype = _Z

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
# путь -> доля треугольников, которая остаётся (первое совпадение)
KEEP = [(r"characters/.*_head", .50), (r"characters/", .42), (r"vehicles/", .40),
        (r"props/dead_tree_trunk(_02)?/", .14), (r"props/tree_stump", .18), (r"props/rock_moss", .28),
        (r"props/(fern_02|shrub_03)", .42), (r"props/shrub_04", .30), (r"props/dry_branches", .34),
        (r"props/(hatchet|machete|sledgehammer)", .45), (r"props/tent_", .45), (r"props/", .36)]
FLOOR = 120   # мельче этого части не трогаем


def read(g, blob, i):
    a = g["accessors"][i]; n, dt = NC[a["type"]], np.dtype(CT[a["componentType"]])
    assert "sparse" not in a
    v = g["bufferViews"][a["bufferView"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0); st = v.get("byteStride", 0) or n * dt.itemsize
    if st == n * dt.itemsize:
        return np.frombuffer(blob, dt, a["count"] * n, o).reshape(-1, n).copy()
    return np.stack([np.frombuffer(blob, dt, n, o + k * st) for k in range(a["count"])])


def weld(at):
    """Склейка вершин, различающихся только нормалью: иначе «гранёная» модель не упрощается."""
    key = np.concatenate([np.round(at[k].astype(np.float64), 5) for k in at if k not in ("NORMAL", "TANGENT")], 1)
    _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.ravel()
    out = {k: v[first].copy() for k, v in at.items()}
    n = np.zeros((len(first), 3)); np.add.at(n, inv, at["NORMAL"]); out["NORMAL"] = (n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-9)).astype(np.float32)
    return out, inv


def simplify(at, idx, goal):
    pos = np.ascontiguousarray(at["POSITION"], np.float32); at_ = [at["NORMAL"].astype(np.float32) * 1.0]; w = [.35] * 3
    if "TEXCOORD_0" in at:
        at_.append(at["TEXCOORD_0"].astype(np.float32)); w += [.8] * 2
    dst = np.zeros(len(idx), np.uint32)
    n = mo.simplify_with_attributes(dst, np.ascontiguousarray(idx, np.uint32), pos, np.ascontiguousarray(np.concatenate(at_, 1), np.float32), np.array(w, np.float32), target_index_count=goal, target_error=.12)
    return dst[:n]


def run(path, dry):
    g = json.load(open(path)); rel = os.path.relpath(path, ROOT)
    if g["asset"].get("extras", {}).get("lowpoly"):
        return None
    keep = next(k for r, k in KEEP if re.search(r, rel)); d = os.path.dirname(path); blob = open(os.path.join(d, g["buffers"][0]["uri"]), "rb").read()
    acc, views, out = [], [], bytearray(); before = after = 0; cache = {}

    def add(arr, src, target=None):
        while len(out) % 4: out.append(0)
        views.append({"buffer": 0, "byteOffset": len(out), "byteLength": arr.nbytes, **({"target": target} if target else {})}); out.extend(arr.tobytes())
        a = {k: v for k, v in src.items() if k in ("type", "normalized", "name")}; a.update(bufferView=len(views) - 1, componentType=next(c for c, t in CT.items() if np.dtype(t) == arr.dtype), count=len(arr))
        if arr.shape[1] == 3 and arr.dtype == np.float32: a.update(min=arr.min(0).tolist(), max=arr.max(0).tolist())
        acc.append(a); return len(acc) - 1

    for m in g["meshes"]:
        for p in m["primitives"]:
            at = {k: read(g, blob, i) for k, i in p["attributes"].items()}; src = {k: g["accessors"][i] for k, i in p["attributes"].items()}
            for j, t in enumerate(p.get("targets", [])):
                for k, i in t.items(): at[f"{j}/{k}"] = read(g, blob, i); src[f"{j}/{k}"] = g["accessors"][i]
            idx = read(g, blob, p["indices"]).ravel().astype(np.uint32); t0 = len(idx) // 3; before += t0
            if t0 > FLOOR:
                goal = max(FLOOR, int(t0 * keep)) * 3; new = simplify(at, idx, goal)
                if len(new) > goal * 1.35:
                    a2, inv = weld(at); n2 = simplify(a2, inv[idx].astype(np.uint32), goal)
                    if len(n2) < len(new) * .85: at, new = a2, n2
                idx = new
            use, idx = np.unique(idx, return_inverse=True); idx = idx.ravel(); after += len(idx) // 3
            at = {k: v[use] for k, v in at.items()}
            p["attributes"] = {k: add(v, src[k], 34962) for k, v in at.items() if "/" not in k}
            if "targets" in p: p["targets"] = [{k: add(at[f"{j}/{k}"], src[f"{j}/{k}"], 34962) for k in t} for j, t in enumerate(p["targets"])]
            p["indices"] = add(idx.astype(np.uint16 if len(use) < 65535 else np.uint32).reshape(-1, 1), {"type": "SCALAR"}, 34963)
    for s in g.get("skins", []):
        if "inverseBindMatrices" in s: s["inverseBindMatrices"] = add(read(g, blob, s["inverseBindMatrices"]), {"type": "MAT4"})
    assert not g.get("animations") and all("bufferView" not in i for i in g.get("images", []))
    if not dry:
        g["accessors"], g["bufferViews"] = acc, views; g["buffers"][0]["byteLength"] = len(out); g["asset"].setdefault("extras", {})["lowpoly"] = keep
        open(os.path.join(d, g["buffers"][0]["uri"]), "wb").write(out); json.dump(g, open(path, "w"), ensure_ascii=False, separators=(",", ":"))
    return rel, before, after


args = [a for a in sys.argv[1:] if a != "--dry"]; tb = ta = 0
for f in args or sorted(glob.glob(ROOT + "/assets/**/*.gltf", recursive=True)):
    r = run(os.path.abspath(f), "--dry" in sys.argv)
    if r: print(f"{r[1]:6d} -> {r[2]:6d}  {r[2] / r[1]:.2f}  {r[0]}"); tb += r[1]; ta += r[2]
print("всего", tb, "->", ta)

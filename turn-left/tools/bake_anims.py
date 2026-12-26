"""Rocketbox FBX-анимации -> assets/anim/src/*.bin (локальные кватернионы костей, 15 к/с). usage: bake_anims.py ASSETS OUT clip=dir/file ..."""
import bpy, sys, os, json, struct, numpy as np
from mathutils import Matrix, Quaternion
SRC, OUT = sys.argv[1:3]; os.makedirs(OUT, exist_ok=True)
SKIP = ("Nub", "Brow", "Eye", "Lip", "Mouth", "Masseter", "Caninus", "Cheek", "Nose", "Tongue", "Jaw", "Footsteps")
YUP = Matrix(((1, 0, 0, 0), (0, 0, 1, 0), (0, -1, 0, 0), (0, 0, 0, 1)))
for a in sys.argv[3:]:
    clip, f = a.split("="); bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.fbx_import(filepath=f"{SRC}/Animations/all_animations_max_{f}.max.fbx")
    sc = bpy.context.scene; arm = next(o for o in bpy.data.objects if o.type == "ARMATURE"); hp = bpy.data.objects.get("MotionExtractionHelper")
    f0, f1 = map(int, bpy.data.actions[0].frame_range); names = [b.name for b in arm.data.bones if not any(s in b.name for s in SKIP)]
    fr = list(range(f0, f1 + 1, 2)); Q = np.zeros((len(fr), len(names), 4), np.float32); T = np.zeros((len(fr), 3), np.float32); M = np.zeros((len(fr), 3), np.float32)
    for i, n in enumerate(fr):
        sc.frame_set(n); w = arm.matrix_world; h = hp.matrix_world.copy() if hp else Matrix()
        ht = Matrix.Translation(h.translation); M[i] = (YUP @ ht).translation
        for j, b in enumerate(names):
            pb = arm.pose.bones[b]
            m = (YUP @ ht.inverted() @ w @ pb.matrix) if pb.parent is None else pb.parent.matrix.inverted() @ pb.matrix
            l, q, s = m.decompose(); q.normalize()
            if i and Quaternion(Q[i - 1, j].tolist()).dot(q) < 0: q = -q
            Q[i, j] = (q.w, q.x, q.y, q.z)
            if pb.parent is None: T[i] = l
    hd = json.dumps({"clip": clip, "bones": names, "frames": len(fr), "fps": 15, "speed": float(np.linalg.norm((M[-1] - M[0])[[0, 2]]) / max(1e-3, (len(fr) - 1) / 15))}).encode()
    open(f"{OUT}/{clip}.bin", "wb").write(struct.pack("<I", len(hd)) + hd + Q.astype("<f4").tobytes() + T.astype("<f4").tobytes())
    print("OK", clip, len(fr), "hip", T.mean(0).round(3), "speed", json.loads(hd)["speed"])

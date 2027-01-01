"""Recover the reference photograph's camera from landmark correspondences (pixel positions read off the image)."""
from common import *
from scipy.optimize import least_squares
W, H = 1672, 941; w = lambda lat, lon, y: (ll(lon, lat)[0], y, ll(lon, lat)[1])
P = [("1WTC spire", (26, 541, -1055), (565, 115), 2), ("1WTC roof", (26, 418, -1055), (567, 197), 2), ("BkBr W tower top", (1282, 84, -419), (1243, 608), 2), ("BkBr W tower water", (1282, 0, -419), (1237, 708), 2),
     ("BkBr E tower top", (1618, 84, -67), (1660, 674), 1), ("MhBr W tower top", (1860, 102, -590), (1417, 350), 1.5), ("MhBr W water", (1860, 0, -590), (1405, 436), 1.5), ("MhBr E tower", (2034, 102, -180), (1657, 432), 1),
     ("Empire State", w(40.7484, -73.9857, 443), (997, 68), 1), ("Battery south tip", w(40.7008, -74.0150, 2), (600, 836), 1), ("Pier A", w(40.7043, -74.0180, 2), (172, 652), 1), ("Central Park S edge", w(40.7670, -73.9790, 2), (1090, 135), .6)]
X = np.array([p[1] for p in P], float); U = np.array([p[2] for p in P], float); S = np.array([p[3] for p in P])
def proj(q, X):
    x, y, z, yaw, pit, fov = q; f = np.array([math.sin(yaw)*math.cos(pit), math.sin(pit), -math.cos(yaw)*math.cos(pit)]); r = np.array([math.cos(yaw), 0, math.sin(yaw)]); u = np.cross(r, f); d = X-np.array([x, y, z]); c = d @ f; k = (H/2)/math.tan(fov/2); return np.column_stack([W/2+k*(d @ r)/c, H/2-k*(d @ u)/c]), c
best = None
for x0 in (-600, 0, 500):
    for z0 in (900, 1600):
        for a in (.1, .4):
            r = least_squares(lambda q: ((proj(q, X)[0]-U)*S[:, None]).ravel(), [x0, 900, z0, a, -.35, .7], loss="soft_l1", f_scale=25, bounds=([-4000, 150, -200, -1, -1.2, .3], [4000, 3000, 6000, 1.5, .1, 1.3]))
            if best is None or r.cost < best.cost: best = r
q = best.x; print("pos %.0f %.0f %.0f yaw %.2f pitch %.2f vfov %.2f" % (*q[:3], *np.degrees(q[3:])))
for p, a in zip(P, proj(q, X)[0]): print(f"{p[0]:20s} photo {p[2]} model {a.round().astype(int)}")

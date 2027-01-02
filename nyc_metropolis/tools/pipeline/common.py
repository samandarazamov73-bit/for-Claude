"""Shared helpers: projection, district bounds, mesh builder, binary mesh export.

World space: metres, +X east, +Y up, -Z north, origin at The Battery.
"""
import json, math, os, struct
import numpy as np, shapely, shapely.affinity, shapely.ops, pyarrow.parquet as pq
from shapely.geometry import Polygon, MultiPolygon, LineString, box
from pyproj import Transformer
import mapbox_earcut as earcut

LAT0, LON0 = 40.7035, -74.0135
_tr = Transformer.from_crs("EPSG:4326", f"+proj=tmerc +lat_0={LAT0} +lon_0={LON0} +k=1 +x_0=0 +y_0=0 +ellps=WGS84 +units=m", always_xy=True)
STREET_Y = 2.6          # street level above mean water
CURB = 0.15
CHUNK = 256.0
SUN_AZ, SUN_EL = 238.0, 24.0     # golden hour, degrees (azimuth clockwise from north)

def ll(lon, lat):
    x, n = _tr.transform(lon, lat); return x, -n

def _f(c):
    x, n = _tr.transform(c[:, 0], c[:, 1]); return np.column_stack([x, -np.asarray(n)])

def load(data, name, columns=None):
    return pq.read_table(f"{data}/{name}.parquet", columns=columns).to_pylist()

def geoms(rows):
    g = shapely.from_wkb([r["geometry"] for r in rows])
    return shapely.transform(g, _f)

def name_of(r):
    return (r.get("names") or {}).get("primary") or ""

# ---- detailed area: Manhattan from The Battery to Central Park, with the facing Brooklyn and Queens shore --------
DIST = (-1024.0, -7680.0, 4864.0, 1792.0)          # whole chunks
TILE = 1536.0           # 6 x 6 chunks: merged, light version of the detailed area seen from afar
DBOX = box(*DIST)
_c0 = ll(-74.0650, 40.8600); _c1 = ll(-73.8950, 40.6700)
CTX = (_c0[0] + 80, _c0[1] + 80, _c1[0] - 80, _c1[1] - 80)
CBOX = box(*CTX)

def polys(g):
    if g is None or g.is_empty: return []
    if g.geom_type == "Polygon": return [g]
    if hasattr(g, "geoms"): return [q for p in g.geoms for q in polys(p)]
    return []

def lines(g):
    if g is None or g.is_empty: return []
    if g.geom_type == "LineString": return [g]
    if hasattr(g, "geoms"): return [q for p in g.geoms for q in lines(p)]
    return []

def rings(p):
    """Outer ring CCW-in-(x,z) normalised so that outward normal is consistent, holes reversed."""
    p = shapely.geometry.polygon.orient(p, 1.0)
    return [np.asarray(p.exterior.coords)[:-1, :2]] + [np.asarray(h.coords)[:-1, :2] for h in p.interiors]

def triangulate(p):
    rs = rings(p); v = np.vstack(rs).astype(np.float64)
    ends = np.cumsum([len(r) for r in rs]).astype(np.uint32)
    t = earcut.triangulate_float64(v, ends).reshape(-1, 3)
    if len(t):
        a, b, c = v[t[:, 0]], v[t[:, 1]], v[t[:, 2]]
        s = (b[:, 0]-a[:, 0])*(c[:, 1]-a[:, 1]) - (b[:, 1]-a[:, 1])*(c[:, 0]-a[:, 0])
        t[s < 0] = t[s < 0][:, ::-1]
    return v, t      # triangles have positive (x,z) area

class MB:
    """Mesh builder. Godot front faces are clockwise; we wind every triangle from its normal on export."""
    def __init__(s): s.p, s.n, s.uv, s.c, s.k, s.i, s.nv = [], [], [], [], [], [], 0
    def add(s, pos, nrm, uv, col, cus, idx):
        m = len(pos)
        if m == 0 or len(idx) == 0: return
        pos = np.asarray(pos, np.float64)
        def bc(a, w, t): 
            a = np.asarray(a, t); return np.broadcast_to(a, (m, w)) if a.ndim < 2 else a
        s.p.append(pos); s.n.append(bc(nrm, 3, np.float32)); s.uv.append(bc(uv, 2, np.float32))
        s.c.append(bc(np.clip(col, 0, 255), 4, np.uint8)); s.k.append(bc(np.clip(cus, 0, 255), 4, np.uint8))
        s.i.append(np.asarray(idx, np.int64).reshape(-1, 3) + s.nv); s.nv += m
    def cap(s, poly, y, col, cus, up=1.0):
        try: v, t = triangulate(poly)
        except Exception: return
        if len(t) == 0: return
        s.add(np.column_stack([v[:, 0], np.full(len(v), y), v[:, 1]]), (0, up, 0), v, col, cus, t)
    def quad(s, a, b, c, d, col, cus, uv=None):
        a, b, c, d = [np.asarray(q, float) for q in (a, b, c, d)]
        n = np.cross(b - a, d - a); l = np.linalg.norm(n)
        if l < 1e-9: n = np.cross(c - b, d - b); l = np.linalg.norm(n) + 1e-12
        if uv is None:
            w, h = np.linalg.norm(b - a), np.linalg.norm(d - a); uv = [(0, 0), (w, 0), (w, h), (0, h)]
        s.add([a, b, c, d], n / l, uv, col, cus, [[0, 1, 2], [0, 2, 3]])
    def box(s, c, size, col, cus, yaw=0.0, bottom=False, M=None):
        x, y, z = [q / 2 for q in size]
        P = np.array([[-x,-y,-z],[x,-y,-z],[x,-y,z],[-x,-y,z],[-x,y,-z],[x,y,-z],[x,y,z],[-x,y,z]])
        if M is not None: P = P @ np.asarray(M).T
        elif yaw: 
            cs, sn = math.cos(yaw), math.sin(yaw); P = P @ np.array([[cs,0,-sn],[0,1,0],[sn,0,cs]])
        P = P + np.asarray(c, float)
        F = [(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7),(4,5,6,7)] + ([(3,2,1,0)] if bottom else [])
        ctr = P.mean(0)
        for f in F:
            q = P[list(f)]; n = np.cross(q[1]-q[0], q[3]-q[0]); n /= np.linalg.norm(n) + 1e-12
            if np.dot(n, q.mean(0)-ctr) < 0: n = -n
            w, h = np.linalg.norm(q[1]-q[0]), np.linalg.norm(q[3]-q[0])
            s.add(q, n, [(0,0),(w,0),(w,h),(0,h)], col, cus, [[0,1,2],[0,2,3]])
    def beam(s, a, b, w, h, col, cus):
        a, b = np.asarray(a, float), np.asarray(b, float); d = b - a; L = np.linalg.norm(d)
        if L < 1e-6: return
        d /= L; up = np.array([0, 1., 0]) if abs(d[1]) < .95 else np.array([1., 0, 0])
        r = np.cross(d, up); r /= np.linalg.norm(r); u = np.cross(r, d)
        s.box((a + b) / 2, (w, h, L), col, cus, M=np.column_stack([r, u, d]), bottom=True)
    def tube(s, pts, r, seg, col, cus, closed=False):
        """Swept tube through pts with radius r (scalar or per-point)."""
        pts = np.asarray(pts, float); n = len(pts); r = np.broadcast_to(np.asarray(r, float), (n,))
        T = np.gradient(pts, axis=0); T /= np.linalg.norm(T, axis=1)[:, None] + 1e-12
        ref = np.array([0, 1., 0]) if np.abs(T[:, 1]).max() < .97 else np.array([1., 0, .01])
        R = np.cross(T, ref); R /= np.linalg.norm(R, axis=1)[:, None] + 1e-12; U = np.cross(R, T)
        a = np.linspace(0, 2*math.pi, seg, endpoint=False)
        N = R[:, None] * np.cos(a)[None, :, None] + U[:, None] * np.sin(a)[None, :, None]
        V = pts[:, None] + N * r[:, None, None]
        i, j = np.meshgrid(np.arange(n-1), np.arange(seg), indexing="ij"); j2 = (j+1) % seg
        A, B, C, D = i*seg+j, i*seg+j2, (i+1)*seg+j2, (i+1)*seg+j
        s.add(V.reshape(-1, 3), N.reshape(-1, 3), np.zeros((n*seg, 2)), col, cus, np.concatenate([np.stack([A,B,C], -1).reshape(-1,3), np.stack([A,C,D], -1).reshape(-1,3)]))
    def lathe(s, c, prof, seg, col, cus, yaw=0.0, flat=False):
        """prof: [(radius, y)...] bottom to top."""
        c = np.asarray(c, float); a = np.linspace(0, 2*math.pi, seg+1) + yaw
        for (r0, y0), (r1, y1) in zip(prof[:-1], prof[1:]):
            dy, dr = y1-y0, r1-r0; l = math.hypot(dy, dr) + 1e-9
            for k in range(seg) if flat else [None]:
                aa = a if k is None else a[k:k+2]; an = aa if k is None else np.full(2, a[k:k+2].mean())
                ca, sa = np.cos(aa), np.sin(aa)
                P0 = np.column_stack([ca*r0, np.full_like(ca, y0), sa*r0]) + c; P1 = np.column_stack([ca*r1, np.full_like(ca, y1), sa*r1]) + c
                N = np.column_stack([np.cos(an)*dy/l, np.full_like(ca, -dr/l), np.sin(an)*dy/l]); m = len(aa)
                i = np.arange(m-1); uv0 = np.column_stack([aa*max(r0, r1), np.full(m, y0)]); uv1 = np.column_stack([aa*max(r0, r1), np.full(m, y1)])
                s.add(np.vstack([P0, P1]), np.vstack([N, N]), np.vstack([uv0, uv1]), col, cus, np.concatenate([np.stack([i, i+1, i+m+1], -1), np.stack([i, i+m+1, i+m], -1)]))
    def sphere(s, c, r, seg, rng, col, cus, sq=(1, 1, 1)):
        th = np.linspace(-math.pi/2, math.pi/2, rng+1); a = np.linspace(0, 2*math.pi, seg+1)
        T, A = np.meshgrid(th, a, indexing="ij"); N = np.stack([np.cos(T)*np.cos(A), np.sin(T), np.cos(T)*np.sin(A)], -1).reshape(-1, 3)
        q = np.asarray(sq, float); V = N*q*r + np.asarray(c, float); Nn = N/q; Nn /= np.linalg.norm(Nn, axis=1)[:, None]
        i, j = np.meshgrid(np.arange(rng), np.arange(seg), indexing="ij"); w = seg+1; A0 = i*w+j
        s.add(V, Nn, np.zeros((len(V), 2)), col, cus, np.concatenate([np.stack([A0, A0+1, A0+w+1], -1).reshape(-1,3), np.stack([A0, A0+w+1, A0+w], -1).reshape(-1,3)]))
    def merge(s, o, M=None, t=(0, 0, 0)):
        if o.nv == 0: return
        p, n, uv, c, k, i = o.arrays(); M = np.eye(3) if M is None else np.asarray(M)
        s.add(p @ M.T + np.asarray(t, float), n @ M.T, uv, c, k, i)
    def arrays(s):
        return [np.concatenate(a) for a in (s.p, s.n, s.uv, s.c, s.k, s.i)]
    def tris(s): return sum(len(i) for i in s.i)
    def save(s, path, origin=(0, 0, 0)):
        """'NYCM' v1: u32 nv, u32 ni, 3f32 origin, pos f32x3, nrm f32x3, uv f32x2, col u8x4, custom u8x4, idx u32."""
        if s.nv == 0: return 0
        p, n, uv, c, k, i = s.arrays()
        p = (p - np.asarray(origin, float)).astype(np.float32)
        g = np.cross(p[i[:, 1]] - p[i[:, 0]], p[i[:, 2]] - p[i[:, 0]]); area = np.einsum("ij,ij->i", g, g) > 1e-12
        flip = np.einsum("ij,ij->i", g, n[i[:, 0]] + n[i[:, 1]] + n[i[:, 2]]) > 0      # clockwise front
        i[flip] = i[flip][:, ::-1]; i = i[area]
        if len(i) == 0: return 0
        with open(path, "wb") as f:
            f.write(b"NYCM" + struct.pack("<II3f", len(p), i.size, *origin))
            for a, t in ((p, "<f4"), (n, "<f4"), (uv, "<f4"), (c, "u1"), (k, "u1"), (i, "<u4")): f.write(np.ascontiguousarray(a).astype(t).tobytes())
        return len(i)

def cus(layer, style=15, bay=0, flr=0, seed=0):
    """CUSTOM0: r=bay width*16, g=floor height*32, b=seed, a=layer<<4|style"""
    return (min(255, int(bay*16)), min(255, int(flr*32)), int(seed) & 255, (layer << 4) | style)

# wall / structure texture array layers
BRICK, BROWN, STONE, CONCRETE, BOARD, PLASTER, METAL, ROOF_LIGHT, ROOF_DARK, WOOD, GLASS = range(11)
def chunk_of(x, z): return int(math.floor(x / CHUNK)), int(math.floor(z / CHUNK))
def sun_dir():
    a, e = math.radians(SUN_AZ), math.radians(SUN_EL)
    return np.array([math.sin(a)*math.cos(e), math.sin(e), -math.cos(a)*math.cos(e)])      # towards the sun

# ---- bridges: real tower positions (OSM) + deck profile; knots = (s along axis from Manhattan tower, y above water)
class Bridge:
    def __init__(s, name, A, B, knots, width):
        from scipy.interpolate import PchipInterpolator
        s.name, s.A, s.B, s.w = name, np.array(A, float), np.array(B, float), width; d = s.B-s.A; s.L = float(np.hypot(*d)); s.d = d/s.L; s.n = np.array([-s.d[1], s.d[0]])
        k = np.array(knots, float); s.s0, s.s1 = k[0, 0], k[-1, 0]; s.f = PchipInterpolator(k[:, 0], k[:, 1])
    def xz(s, t, o=0.0): return s.A + s.d*t + s.n*o
    def P(s, t, o, y): q = s.xz(t, o); return np.array([q[0], y, q[1]])
    def y(s, t): return float(s.f(min(s.s1, max(s.s0, t))))
    def locate(s, p): q = np.asarray(p)-s.A; return float(q @ s.d), float(q @ s.n)
BROOKLYN = Bridge("Brooklyn Bridge", (1282, -419), (1618, -67), [(-641, STREET_Y+.1), (-283, 27), (0, 36.5), (243, 41), (486.6, 36.5), (770, 27), (985, STREET_Y+.1)], 26)
MANHATTAN = Bridge("Manhattan Bridge", (1860, -590), (2034, -180), [(-835, STREET_Y+.1), (-250, 31), (0, 38), (222, 41.5), (445.4, 38), (695, 31), (1138, STREET_Y+.1)], 36)
WILLIAMSBURG = Bridge("Williamsburg Bridge", (3268, -1211), (3721, -1029), [(-880, STREET_Y+.1), (-182, 34), (0, 38), (244, 42), (488, 38), (670, 34), (1180, STREET_Y+.1)], 36)

QUEENSBORO = Bridge("Queensboro Bridge", (4591, -6151), (5332, -5729), [(-430, STREET_Y+.1), (-150, 31), (0, 41), (426, 43), (853, 41), (1400, 25), (1790, STREET_Y+.1)], 26)
BRIDGES = {b.name: b for b in (BROOKLYN, MANHATTAN, WILLIAMSBURG, QUEENSBORO)}

def cells(g, size=CHUNK):
    """{(i, j): part of g inside that grid cell}; halving with the fast rectangle clipper keeps it cheap even for a polygon as big as the city"""
    out = {}; A = 0.0
    def go(g, i0, j0, i1, j1):
        if g.is_empty: return
        if i1-i0 == 1 and j1-j0 == 1: out[i0, j0] = g if g.is_valid else shapely.make_valid(g); return
        if i1-i0 >= j1-j0: m = (i0+i1)//2; a, b = (i0, j0, m, j1), (m, j0, i1, j1)
        else: m = (j0+j1)//2; a, b = (i0, j0, i1, m), (i0, m, i1, j1)
        for q in (a, b): go(shapely.clip_by_rect(g, q[0]*size, q[1]*size, q[2]*size, q[3]*size), *q)
    for p in polys(g):
        x0, z0, x1, z1 = p.bounds; mine, out = out, {}; go(p, int(math.floor(x0/size)), int(math.floor(z0/size)), int(math.floor(x1/size))+1, int(math.floor(z1/size))+1)
        if abs(sum(c.area for c in out.values())-p.area) > .002*p.area+.5: print("  exact cut needed", round(p.area)); out = {k: shapely.make_valid(p.intersection(box(k[0]*size, k[1]*size, (k[0]+1)*size, (k[1]+1)*size))) for k in out}
        for k, c in out.items(): mine.setdefault(k, []).append(c)
        out = mine
    return {k: shapely.geometry.GeometryCollection(v) for k, v in out.items()}

def autosmooth(v, t, ang=38):
    """Unshare triangle soup, average normals under a crease angle."""
    v = np.asarray(v, float); t = np.asarray(t); p = v[t]; fn = np.cross(p[:, 1]-p[:, 0], p[:, 2]-p[:, 0]); l = np.linalg.norm(fn, axis=1); k = l > 1e-9; t, p, fn = t[k], p[k], fn[k]; un = fn/l[k][:, None]
    key = np.round(p.reshape(-1, 3), 4); _, inv = np.unique(key, axis=0, return_inverse=True); inv = inv.ravel(); N = np.zeros((len(inv), 3)); c = math.cos(math.radians(ang)); by = {}
    for i, q in enumerate(inv): by.setdefault(q, []).append(i//3)
    for i, q in enumerate(inv):
        f = np.array(by[q]); m = un[f] @ un[i//3] > c; n = fn[f][m].sum(0); N[i] = n/(np.linalg.norm(n)+1e-12)
    return p.reshape(-1, 3), N, np.arange(len(inv)).reshape(-1, 3)

def crown(seed, R=(3.7, 3.3, 3.7), cy=6.7):
    """Foliage masses of a broadleaf tree: [(centre, radius)], shared by the mesh and its distant picture."""
    r = np.random.default_rng(seed); L = [(np.array([0, cy, 0]), 2.5)]; n = 11
    for i in range(n):
        y = 1-2*(i+.5)/n; a = i*2.39996+r.uniform(-.35, .35); h = math.sqrt(max(0, 1-y*y)); y = y if y > 0 else y*.62
        L.append((np.array([math.cos(a)*h*R[0]*.66, cy+y*R[1]*.66, math.sin(a)*h*R[2]*.66])+r.normal(size=3)*.22, r.uniform(1.25, 1.95)))
    return L
def crown_sample(L, r, lo, hi, cy=6.7):
    """random leaf position: point, outward normal of its mass, how exposed it is (0 inside/below .. 1 outside/top)"""
    w = np.array([q*q for _, q in L]); c, q = L[r.choice(len(L), p=w/w.sum())]; v = r.normal(size=3); v /= np.linalg.norm(v); p = c+v*q*r.uniform(lo, hi)
    d = np.array([(np.linalg.norm(p-c2)/q2) for c2, q2 in L]); out = np.linalg.norm((p-[0, cy, 0])/[3.9, 3.5, 3.9]); ex = np.clip(out*.75+.35*v[1]*.5+.12, 0, 1)*np.clip((np.sort(d)[1]-.45)*1.5, .35, 1)
    return p, v, float(np.clip(ex, 0, 1))

"""Baked city-wide maps: R = sun-shadow height, G = blurred city height (sky occlusion); far ground albedo."""
import sys, pickle
from common import *
from PIL import Image, ImageDraw
from scipy import ndimage as nd
OUT = sys.argv[1]; geo = pickle.load(open(f"{OUT}/geo.pkl", "rb")); vol = pickle.load(open(f"{OUT}/vol.pkl", "rb")); cv = pickle.load(open(f"{OUT}/ctxvol.pkl", "rb")); sun = sun_dir(); Y = STREET_Y
def raster(items, B, px):
    W, H = round((B[2]-B[0])/px), round((B[3]-B[1])/px); im = Image.new("F", (W, H), 0.0); d = ImageDraw.Draw(im)
    for h, g in sorted(items, key=lambda a: a[0]):
        for p in polys(g): d.polygon([((x-B[0])/px, (z-B[1])/px) for x, z in p.exterior.coords], fill=float(h))
    return np.array(im)
def shadow(H, px):
    """max over t of H(p + t*sun) - t*tan(el), by doubling"""
    hl = math.hypot(sun[0], sun[2]); d = np.array([sun[0], sun[2]])/hl; tan = sun[1]/hl; S = np.zeros_like(H); q = nd.shift(H, (-d[1], -d[0]), order=1, mode="constant")-px*tan; S = np.maximum(q, 0); n = 1
    while n*px*tan < 560: s = nd.shift(S, (-d[1]*n, -d[0]*n), order=1, mode="constant")-n*px*tan; S = np.maximum(S, s); n *= 2
    return S
def bake(name, items, B, px, blur):
    H = raster(items, B, px); S = shadow(H, px); A = nd.gaussian_filter(H, blur/px); o = (S+Y if name == "sun_near" else np.stack([S+Y, A+Y], -1)).astype("<f2"); o.tofile(f"{OUT}/{name}.rgh"); print(name, H.shape, S.max()); return dict(name=name, w=H.shape[1], h=H.shape[0], bounds=list(B)), S
near = [(b, g) for g, a, b in vol if a < 8 or b > 60]; near += [(417 if r < 16 else 300, shapely.Point(26, -1055).buffer(r)) for r in (30, 24)]
for br in BRIDGES.values(): near += [(84, LineString([br.xz(t, -19), br.xz(t, 19)]).buffer(6)) for t in (0, br.L)]
m = []
m.append(bake("sun_near", near, DIST, 1.5, 20)[0])
d, Sc = bake("sun_far", near+[(h, g) for g, h in cv], CTX, 8.0, 26); m.append(d)
# tree canopies cast their own, separately faded shadow: height in 1/10 m, 2.5 m/px
tr_ = [(p[1]+10.2*p[4]-Y, shapely.Point(p[0], p[2]).buffer(3.5*p[4], quad_segs=2)) for p in json.load(open(f"{OUT}/props.json"))["tree"]]
Ht = raster(tr_, DIST, 2.5); St = shadow(Ht, 2.5); np.clip(nd.gaussian_filter(St, .6)*10, 0, 255).astype("u1").tofile(f"{OUT}/tree_sun.r8"); tm = dict(w=St.shape[1], h=St.shape[0])
# camera collision height, 2.5 m/px, u16 centimetres*10
Hc = raster([(h, g) for h, g in near if h > 2], DIST, 2.5); (np.clip(Hc, 0, 6000)*10).astype("<u2").tofile(f"{OUT}/height.u16"); hm = dict(w=Hc.shape[1], h=Hc.shape[0], px=2.5, bounds=list(DIST))
Lm = raster([(1, shapely.union_all([geo['land'], geo['pier']]).intersection(CBOX))], CTX, 16.0); (Lm > .5).astype('u1').tofile(f'{OUT}/land.u8'); lm = dict(w=Lm.shape[1], h=Lm.shape[0], px=16.0, bounds=list(CTX))
# occluders: inset prisms of the larger buildings
import collections
oc = collections.defaultdict(MB)
for g, a, b in vol:
    if a < 1 and b > 22 and g.area > 260:
        q = g.simplify(1.5).buffer(-1.0, join_style="mitre")
        for p in polys(q):
            if p.area < 150 or len(p.exterior.coords) > 14: continue
            r = rings(p)[0]; c = p.centroid; M = oc[chunk_of(c.x, c.y)]
            for u, v in zip(r, np.roll(r, -1, 0)): d = v-u; l = np.hypot(*d); l > .5 and M.add([(u[0], Y, u[1]), (v[0], Y, v[1]), (v[0], Y+b-1, v[1]), (u[0], Y+b-1, u[1])], (d[1]/l, 0, -d[0]/l), (0, 0), (0, 0, 0, 0), (0, 0, 0, 0), [[0, 1, 2], [0, 2, 3]])
print("occluder tris", sum(M.save(f"{OUT}/mesh/occ_{i}_{j}.bin", ((i+.5)*CHUNK, 0, (j+.5)*CHUNK)) for (i, j), M in oc.items()))
# --- far ground albedo, 5 m/px ---------------------------------------------------------
px = 5.0; W, H = round((CTX[2]-CTX[0])/px), round((CTX[3]-CTX[1])/px); im = Image.new("RGB", (W, H), (112, 108, 102)); dr = ImageDraw.Draw(im); T = lambda c: [((x-CTX[0])/px, (z-CTX[1])/px) for x, z in c]; rg = np.random.default_rng(1)
for g in geo["parks"]:
    for p in polys(g): dr.polygon(T(p.exterior.coords), fill=(64, 84, 42))
for c, g in sorted(geo["ctxroads"], key=lambda a: a[0] in ("motorway", "trunk", "primary")):
    if c != "service": dr.line(T(g.coords), fill=(70, 70, 73), width={"motorway": 5, "trunk": 5, "primary": 4, "secondary": 3}.get(c, 2))
a = np.array(im).astype(float); n = nd.gaussian_filter(rg.normal(size=(H, W)), 1.2)*14+nd.gaussian_filter(rg.normal(size=(H, W)), 8)*60; gmask = (a[..., 1] > a[..., 0]+8)[..., None]; a += n[..., None]*np.where(gmask, [.9, 1.1, .7], [1, .97, .92])
Image.fromarray(np.clip(a, 0, 255).astype("u1")).save(f"{OUT}/ground_far.png"); json.dump(dict(maps=m, ground=dict(bounds=CTX), height=hm, land=lm, trees=tm), open(f"{OUT}/maps.json", "w"))
# --- coarse land (everything outside the district) + seawalls ---------------------------
M = MB(); land = geo["land"]; far = shapely.union_all([land, geo["pier"]]).difference(DBOX)
# beyond the mapped region the shore is simply continued outwards (to the haze) so the horizon is land where it should be
x0, z0, x1, z1 = CTX; FAR = 30000
for line, out in ((LineString([(x0+60, z0), (x0+60, z1)]), (-FAR, 0)), (LineString([(x1-60, z0), (x1-60, z1)]), (FAR, 0)), (LineString([(x0, z0+60), (x1, z0+60)]), (FAR*.36, -FAR))):
    g = line.intersection(land.buffer(0)); g = g.buffer(250, cap_style="flat").buffer(-.01) if g.is_empty else shapely.union_all([LineString([s.interpolate(0), s.interpolate(s.length)]).buffer(260, cap_style="square") for s in getattr(g, "geoms", [g]) if s.length > 30]).buffer(-130).intersection(line)
    for s in getattr(g, "geoms", [g]):
        a, b = np.array(s.coords[0]), np.array(s.coords[-1]); o = np.array(out, float); q = Polygon([a, b, b+o, a+o]); q = q if q.exterior.is_ccw else shapely.geometry.polygon.orient(q); M.cap(q, Y-.3, (255, 255, 255, 255), (20, 0, 0, 0)); print("horizon land", [round(v) for v in (*a, *b)])
if True:      # the corners between the continued edges
    for q in (box(x0-FAR, z0-FAR, x0, z0), box(x1, z0-FAR, x1+FAR, z0)): M.cap(q, Y-.4, (255, 255, 255, 255), (20, 0, 0, 0))
for t in [(i, j) for i in range(-2, 12) for j in range(-14, 6)]:
    bx = box(t[0]*3072-9216, t[1]*3072, t[0]*3072-6144, t[1]*3072+3072)
    for p in polys(far.intersection(bx)):
        q = p.simplify(3); 
        if q.geom_type == "Polygon" and q.area > 200: M.cap(q, Y, (255, 255, 255, 255), (20, 0, 0, 0))
CB = CBOX.buffer(-50); DB = DBOX.buffer(1)
for p in polys(far.simplify(3)):
    for r in rings(p):
        for u, v in zip(r, np.roll(r, -1, 0)):
            q = (u+v)/2; l = np.hypot(*(v-u))
            if l < .5 or not CB.contains(shapely.Point(*q)) or DB.contains(shapely.Point(*q)): continue
            M.add([(u[0], -2, u[1]), (v[0], -2, v[1]), (v[0], Y, v[1]), (u[0], Y, u[1])], ((v-u)[1]/l, 0, -(v-u)[0]/l), (0, 0), (255, 255, 255, 255), (4, 0, 0, 0), [[0, 1, 2], [0, 2, 3]])
# --- ring around the detailed area: real streets, sidewalks, parks and yards as plain meshes, so nothing ends at its border
WD = dict(motorway=8.5, trunk=8, primary=7.5, secondary=7, tertiary=5.5, residential=4.6, unclassified=4.4, living_street=3, service=2.2); RING = DBOX.buffer(2600, join_style="mitre").intersection(CBOX); RL = land.intersection(RING).difference(DBOX)
rd = shapely.union_all([g.buffer(WD.get(c, 4), quad_segs=2, cap_style="flat") for c, g in geo["ctxroads"] if c != "service" and g.intersects(RING)]).buffer(1.5, quad_segs=2).buffer(-1.5, quad_segs=2).intersection(RL)
pk = shapely.union_all([g for g in geo["parks"] if g.intersects(RING)]).intersection(RL).difference(rd); blk = RL.difference(rd).difference(pk); yd = shapely.union_all([p for q in polys(blk) if 2500 < q.area < 60000 and int(q.area) % 10 < 7 for p in polys(q.buffer(-17)) if p.area > 120])
GC = collections.defaultdict(MB)
for g, y, sid, tol in ((RL, Y+.06, 1, 1.0), (rd, Y+.2, 0, .5), (pk, Y+.2, 2, 1.0), (yd, Y+.2, 2, 1.2)):
    for (i, j), c in cells(g, TILE).items():
        for p in polys(c):
            p = p.simplify(tol)
            if p.geom_type == "Polygon" and p.area > 30: GC[i, j].cap(p, y, (255, 255, 255, 255), (sid, 0, 0, 0))
rt = []; rg3 = np.random.default_rng(4); tp = [np.array(g.coords[0]) for g in geoms([q for q in load(sys.argv[2], "land", ["class", "geometry"]) if q["class"] == "tree"]) if RING.contains(g) and not DBOX.contains(g)] if len(sys.argv) > 2 else []
for p in tp: rt.append((*p, rg3.uniform(.7, 1.2)))
for g, per in ((pk, 210), (yd, 330)):
    for c in cells(g, 512).values():
        for p in polys(c):
            n = int(p.area/per+rg3.random()); q = rg3.uniform(p.bounds[:2], p.bounds[2:], (n*3, 2)); shapely.prepare(p); q = q[shapely.contains_xy(p, q[:, 0], q[:, 1])][:n]; k = np.sin(q[:, 0]*.019+1)*np.sin(q[:, 1]*.023+2) < .3
            rt += [(x, z, rg3.uniform(.9, 1.6) if per < 300 else rg3.uniform(.6, 1.0)) for x, z in (q[k] if per < 300 else q)]
json.dump(dict(tree_far=[[round(float(x), 1), Y, round(float(z), 1), round(float(rg3.uniform(0, 6.28)), 2), round(float(s), 2)] for x, z, s in rt]), open(f"{OUT}/ringprops.json", "w")); print("ring trees", len(rt), "mapped", len(tp))
print("ring tris", sum(m.save(f"{OUT}/mesh/groundc_{i}_{j}.bin", ((i+.5)*TILE, 0, (j+.5)*TILE)) for (i, j), m in GC.items()))
print("far land tris", M.save(f"{OUT}/mesh/farland.bin"))
# --- ferry-navigable water mask (16 m) for boats, wind audio --------------------------

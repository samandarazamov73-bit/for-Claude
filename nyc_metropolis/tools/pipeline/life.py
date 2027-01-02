"""Activity placement: vessel routes (validated against the coast), construction sites, flags, vendors, billboards, bench sitters."""
import sys, pickle
from common import *
from place import Clear, foot
OUT = sys.argv[1]; geo = pickle.load(open(f"{OUT}/geo.pkl", "rb")); vol = pickle.load(open(f"{OUT}/vol.pkl", "rb")); props = json.load(open(f"{OUT}/props.json")); rng = np.random.default_rng(21); YC = STREET_Y+CURB
solid = shapely.union_all([geo["land"], geo["pier"]]+[shapely.Point(*b.xz(t)).buffer(24) for b in BRIDGES.values() for t in (0, b.L)]); near = solid.intersection(box(-4000, -11000, 9000, 5500)); shapely.prepare(near)
walk = geo["walk"]; road = geo["road"]
R = lambda *p: [ll(lo, la) for la, lo in p]
cand = dict(
 staten=("ferry_big", 7.5, 1, R((40.6995, -74.0128), (40.6950, -74.0160), (40.6900, -74.0240), (40.6780, -74.0350), (40.6650, -74.0450))),
 staten2=("ferry_big", 7.2, 1, R((40.6640, -74.0480), (40.6790, -74.0385), (40.6910, -74.0270), (40.6960, -74.0180), (40.6995, -74.0142))),
 hudson_up=("cargo", 5.0, 1, R((40.6800, -74.0330), (40.6980, -74.0270), (40.7150, -74.0235), (40.7350, -74.0190), (40.7600, -74.0080))),
 hudson_dn=("barge", 3.2, 1, R((40.7600, -74.0110), (40.7350, -74.0220), (40.7150, -74.0262), (40.6980, -74.0300), (40.6820, -74.0365))),
 hudson_f=("ferry", 10.5, 1, R((40.7135, -74.0185), (40.7137, -74.0230), (40.7145, -74.0310))),
 hudson_f2=("ferry", 11, 1, R((40.7290, -74.0160), (40.7200, -74.0195), (40.7060, -74.0210), (40.6985, -74.0178), (40.7000, -74.0085), (40.7030, -74.0035))),
 er_ferry=("ferry", 10, 1, R((40.7020, -74.0040), (40.7040, -73.9990), (40.7063, -73.9940), (40.7077, -73.9880), (40.7095, -73.9790), (40.7120, -73.9725))),
 er_ferry2=("ferry", 9, 1, R((40.7105, -73.9755), (40.7080, -73.9860), (40.7058, -73.9945), (40.7020, -74.0015), (40.6970, -74.0060), (40.6900, -74.0100))),
 er_tug=("tug", 4.5, 1, R((40.6880, -74.0110), (40.6975, -74.0055), (40.7035, -73.9995), (40.7068, -73.9925), (40.7085, -73.9830), (40.7110, -73.9740))),
 speed1=("speedboat", 15, 1, R((40.6990, -74.0210), (40.7080, -74.0215), (40.7200, -74.0190), (40.7300, -74.0170), (40.7200, -74.0225), (40.7080, -74.0240), (40.6990, -74.0210))),
 speed2=("speedboat", 13, 1, R((40.6975, -74.0140), (40.6985, -74.0080), (40.7015, -74.0030), (40.6985, -74.0055), (40.6960, -74.0110), (40.6975, -74.0140))),
 sail1=("sailboat", 2.4, 1, R((40.6950, -74.0250), (40.7020, -74.0235), (40.7100, -74.0230), (40.7030, -74.0260), (40.6950, -74.0250))),
 sail2=("sailboat", 2.1, 1, R((40.6935, -74.0200), (40.6975, -74.0185), (40.6960, -74.0230), (40.6935, -74.0200))),
 er_north=("ferry", 10, 1, R((40.7105, -73.9735), (40.7200, -73.9705), (40.7330, -73.9690), (40.7440, -73.9660), (40.7530, -73.9595), (40.7600, -73.9530))),
 er_south=("ferry", 9, 1, R((40.7590, -73.9555), (40.7520, -73.9620), (40.7430, -73.9690), (40.7320, -73.9715), (40.7200, -73.9725), (40.7110, -73.9750))),
 er_barge=("barge", 3, 1, R((40.7450, -73.9635), (40.7330, -73.9665), (40.7210, -73.9680), (40.7120, -73.9710))),
 hudson_f3=("ferry", 10, 1, R((40.7615, -74.0045), (40.7620, -74.0120), (40.7650, -74.0190))),
 hudson_n=("speedboat", 13, 1, R((40.7420, -74.0135), (40.7560, -74.0100), (40.7700, -74.0010), (40.7560, -74.0125), (40.7420, -74.0165), (40.7420, -74.0135))),
 tug2=("tug", 4, 1, R((40.7250, -74.0205), (40.7100, -74.0245), (40.6960, -74.0285), (40.6850, -74.0330))))
routes = []
for n, (kind, sp, _, p) in cand.items():
    l = LineString(p); from_ = l.length; l = shapely.ops.substring(l, 0, 1, normalized=True)
    for _ in range(3): l = l if len(l.coords) > 200 else LineString([q for a, b in zip(l.coords[:-1], l.coords[1:]) for q in ((a[0]*.75+b[0]*.25, a[1]*.75+b[1]*.25), (a[0]*.25+b[0]*.75, a[1]*.25+b[1]*.75))])
    clear = dict(ferry_big=14, cargo=18, barge=12).get(kind, 7); hit = l.buffer(clear).intersection(near).area
    if hit > 0:      # shift sideways off the shore, else trim
        ok = [(abs(d), dx, dz) for d in range(-240, 241, 20) for dx, dz in ((d, 0), (0, d)) if not shapely.affinity.translate(l, dx, dz).buffer(clear).intersects(near)]
        if ok: _, dx, dz = min(ok); l = shapely.affinity.translate(l, dx, dz)
        else:
            free = max(lines(l.difference(near.buffer(clear))), key=lambda q: q.length); l = free
    routes.append(dict(name=n, kind=kind, speed=sp, loop=l.coords[0] == l.coords[-1], p=[round(v, 1) for q in l.coords for v in q])); print(n, round(from_), "->", round(l.length), "blocked" if l.buffer(clear*.9).intersects(near) else "clear")
P = {k: [] for k in ("crane", "excavator", "barrier", "materials", "scaffold", "worker", "vendor", "flag", "billboard", "sitter", "stander", "mixer_p", "dump_p")}
shapely.prepare(road); shapely.prepare(walk); C = Clear([g for g, a, b in vol if a < 3], geo["road"], shapely.union_all([geo["land"], geo["pier"]]).intersection(DBOX), geo["corridors"], geo["placed"])
def put(kind, x, z, yaw, s=1.0, y=YC):
    """only where nothing else stands and nobody walks"""
    if not C.put(kind, (x, z), yaw, s): return False
    P[kind].append([float(x), float(z), float(yaw), s, y]); return True
vt = shapely.STRtree([g for g, a, b in vol if a < 3]); vg = vt.geometries
def clear_of(g, r): return g.difference(shapely.union_all([vg[i].buffer(r) for i in vt.query(g.buffer(r))]+[road.intersection(g.envelope.buffer(r+1)).buffer(r)]))
sites = sorted([clear_of(shapely.make_valid(g), 1) for g in geo["construct"] if near.contains(g)], key=lambda g: -g.area); used = []
for g in sites:
    g = max(polys(g), key=lambda q: q.area, default=None)
    if g is None or g.area < 500 or len(used) >= 34: continue
    c = np.array(g.buffer(-4).representative_point().coords[0]) if not g.buffer(-4).is_empty else None
    if c is None or any(np.hypot(*(c-u)) < 150 for u in used): continue
    used.append(c); shapely.prepare(g); g.area > 900 and put("crane", *c, rng.uniform(0, 6.28))
    for k, n in (("excavator", 1+int(g.area > 2500)), ("materials", 3), ("dump_p", 1), ("mixer_p", 1), ("worker", 9)):
        for _ in range(n):
            for _ in range(20):
                q = rng.uniform(g.bounds[:2], g.bounds[2:]); w = rng.uniform(0, 6.28)
                if g.contains(foot(k, q, w)) and put(k, *q, w): break
    e = g.buffer(-.4); L = e.exterior if e.geom_type == "Polygon" and not e.is_empty else g.exterior
    for s in np.arange(0, min(L.length, 600), 2.6): a, b = np.array(L.interpolate(s).coords[0]), np.array(L.interpolate(min(L.length, s+2.4)).coords[0]); d = b-a; m = (a+b)/2; put("barrier", *m, math.atan2(-d[1], d[0]))
big = sorted([(g, a, b) for g, a, b in vol if a < 1 and 18 < b and g.area > 350], key=lambda v: -v[0].area); ct = C.ct
def posts(q, w): c, s = math.cos(w), math.sin(w); return shapely.union_all([shapely.Point(q[0]+x*c+z*s, q[1]-x*s+z*c).buffer(.09) for x in (-1.5, 1.5) for z in (-1, 1)])
for i in rng.permutation(len(big)):                            # sidewalk sheds and flags on street fronts
    if len(P["scaffold"]) > 900 and len(P["flag"]) > 320: break
    g, a, b = big[i]; r = rings(g)[0]; d = np.roll(r, -1, 0)-r; k = int(np.argmax(np.hypot(*d.T))); l = np.hypot(*d[k])
    if l < 10: continue
    n = np.array([d[k][1], -d[k][0]])/l; m = r[k]+d[k]/2
    if not road.intersects(LineString([m, m+n*12])): continue
    if len(P["scaffold"]) < 900 and rng.random() < .5:          # the walking line must fit between the posts
        yaw = math.atan2(n[0], n[1])+math.pi; Q = [r[k]+d[k]/l*(2+j*3)+n*1.45 for j in range(int((l-1)/3))]; ok = [not len(vt.query(shapely.Point(*q).buffer(.5), predicate="intersects")) and not len(ct.query(posts(q, yaw), predicate="intersects")) and not road.intersects(shapely.Point(*q).buffer(1.1)) and not any(o.intersects(foot("scaffold", q, yaw)) for c_ in C._cells(foot("scaffold", q, yaw)) for o in C.grid.get(c_, ())) for q in Q]
        if sum(ok) >= 3 and sum(ok) > .7*len(ok):
            for q, o in zip(Q, ok):
                if o: P["scaffold"].append([*q, yaw, 1, YC]); C._add("scaffold", foot("scaffold", q, yaw))
    elif len(P["flag"]) < 330: put("flag", *(m+n*.7), math.atan2(-d[k][1], d[k][0]))
for g, a, b in big[100:6000:9]:
    if 24 < b < 70 and len(P["billboard"]) < 60 and a == 0:
        c = g.representative_point()
        if g.buffer(-6).contains(c): P["billboard"].append([c.x, c.y, rng.choice([0, 1.57, 3.14, 2.3]), 1, STREET_Y+b])
walkp = [p for p in polys(walk) if p.area > 250]; pz = [p for p in polys(geo["plaza"]) if p.area > 250]
def group(c, m, r=.55):
    t0 = rng.uniform(0, 6.28)
    for t in t0+np.arange(m)*6.28/max(m, 1): put("stander", c[0]+r*math.cos(t), c[1]+r*math.sin(t), math.atan2(math.cos(t), math.sin(t)))
for src, k, n in ((pz, "vendor", 110), (walkp, "vendor", 110), (pz, "stander", 420), (walkp, "stander", 520)):
    ar = np.array([p.area for p in src]); ar = np.minimum(ar, 9000); done = 0
    for _ in range(n*30):
        if done >= n: break
        g = src[rng.choice(len(src), p=ar/ar.sum())]; q = rng.uniform(g.bounds[:2], g.bounds[2:])
        if not g.contains(shapely.Point(*q)): continue
        if k == "vendor":
            w = rng.uniform(0, 6.28)
            if src is walkp:                                    # along the kerb, facing the sidewalk
                e = shapely.ops.nearest_points(road, shapely.Point(*q))[0]; d = q-np.array([e.x, e.y]); l = np.hypot(*d)
                if l > 12 or l < .1: continue
                q = np.array([e.x, e.y])+d/l*1.0; w = math.atan2(d[0], d[1])
            if put(k, *q, w): done += 1; [put("stander", q[0]+1.75*math.cos(t), q[1]+1.75*math.sin(t), math.atan2(math.cos(t), math.sin(t))) for t in rng.uniform(0, 6.28, 2)]
        else:
            m0 = len(P["stander"]); group(q, rng.integers(1, 5)); done += len(P["stander"]) > m0
for b in props["bench"]:
    if rng.random() < .22: x = rng.uniform(-.6, .6); P["sitter"].append([b[0]+x*math.cos(b[3]), b[2]-x*math.sin(b[3]), b[3], 1, b[1]])
for b in props["busstop"]:                                      # waiting under the roof and beside the pole
    c, s = math.cos(b[3]), math.sin(b[3])
    for _ in range(rng.integers(0, 5)):
        x, z = rng.uniform(-1.7, 1.7), rng.uniform(-.35, .1); q = (b[0]+x*c+z*s, b[2]-x*s+z*c)
        if all(math.hypot(q[0]-o[0], q[1]-o[1]) > .6 for o in P["stander"][-5:]): P["stander"].append([*q, b[3]+rng.uniform(-.6, .6), 1, b[1]])
# what stands under a canopy or an overhanging storey, and sidewalks that the map runs through a wall, go
ot = shapely.STRtree([g for g, a, b in vol if b > 5])
for k in ("tree", "bush", "lamp"):
    q = props[k]; i, _ = ot.query(shapely.points([(p[0], p[2]) for p in q]), predicate="intersects"); bad = set(i.tolist()) | set(vt.query(shapely.points([(p[0], p[2]) for p in q]), predicate="intersects")[0].tolist()); props[k] = [p for j, p in enumerate(q) if j not in bad]; print(k, "under roofs", len(bad))
json.dump(props, open(f"{OUT}/props.json", "w"), separators=(",", ":"))
net = json.load(open(f"{OUT}/network.json")); keep = []; L = [LineString(np.array(e[5]).reshape(-1, 2)) for e in net["ped_edges"]]; hit = [[] for _ in L]
for i, j in zip(*vt.query(np.array(L, object), predicate="intersects")): hit[i].append(vg[j].buffer(-.6))
for e, l, h in zip(net["ped_edges"], L, hit):
    if e[2] == 1 or not h or l.intersection(shapely.union_all(h)).length < min(1.5, .2*l.length): keep.append(e)
print("sidewalk edges", len(net["ped_edges"]), "kept", len(keep)); net["ped_edges"] = keep; json.dump(net, open(f"{OUT}/network.json", "w"), separators=(",", ":"))
json.dump(dict(routes=routes, props=P), open(f"{OUT}/life.json", "w"), default=lambda v: v.item()); print({k: len(v) for k, v in P.items()})

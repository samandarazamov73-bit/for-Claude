"""Activity placement: vessel routes (validated against the coast), construction sites, flags, vendors, billboards, bench sitters."""
import sys, pickle
from common import *
OUT = sys.argv[1]; geo = pickle.load(open(f"{OUT}/geo.pkl", "rb")); vol = pickle.load(open(f"{OUT}/vol.pkl", "rb")); props = json.load(open(f"{OUT}/props.json")); rng = np.random.default_rng(21); YC = STREET_Y+CURB
solid = shapely.union_all([geo["land"], geo["pier"]]); near = solid.intersection(box(-4000, -6000, 6000, 5500)); shapely.prepare(near)
bu = shapely.union_all([shapely.make_valid(g) for g, a, b in vol if a < 3]); walk = geo["walk"].buffer(-.9); road = geo["road"]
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
free = lambda p, r=1.0: not bu.intersects(shapely.Point(*p).buffer(r)) and not road.intersects(shapely.Point(*p).buffer(r)); shapely.prepare(bu); shapely.prepare(road); shapely.prepare(walk)
sites = sorted([g.difference(bu.buffer(1)) for g in geo["construct"] if near.contains(g)], key=lambda g: -g.area); used = []
for g in sites:
    g = max(polys(g), key=lambda q: q.area, default=None)
    if g is None or g.area < 500 or len(used) >= 9: continue
    c = np.array(g.buffer(-4).representative_point().coords[0]) if not g.buffer(-4).is_empty else None
    if c is None or any(np.hypot(*(c-u)) < 150 for u in used): continue
    used.append(c); P["crane"].append([*c, rng.uniform(0, 6.28), 1, YC]) if g.area > 900 else None
    for k, n in (("excavator", 1+int(g.area > 2500)), ("materials", 3), ("worker", 9), ("dump_p", 1), ("mixer_p", 1)):
        for _ in range(n):
            for _ in range(12):
                q = rng.uniform(g.bounds[:2], g.bounds[2:])
                if g.buffer(-2).contains(shapely.Point(*q)) and np.hypot(*(q-c)) > 4: P[k].append([*q, rng.uniform(0, 6.28), 1, YC]); break
    L = g.buffer(-.4).exterior if g.buffer(-.4).geom_type == "Polygon" else g.exterior
    for s in np.arange(0, min(L.length, 320), 2.6): a, b = np.array(L.interpolate(s).coords[0]), np.array(L.interpolate(s+1).coords[0]); d = b-a; P["barrier"].append([*a, math.atan2(-d[1], d[0]), 1, YC])
big = sorted([(g, a, b) for g, a, b in vol if a < 1 and 18 < b and g.area > 350], key=lambda v: -v[0].area)
for g, a, b in [big[i] for i in rng.permutation(min(len(big), 1500))[:90]]:         # sidewalk sheds and flags on street fronts
    r = rings(g)[0]; d = np.roll(r, -1, 0)-r; k = int(np.argmax(np.hypot(*d.T))); l = np.hypot(*d[k])
    if l < 10: continue
    n = np.array([d[k][1], -d[k][0]])/l; m = r[k]+d[k]/2
    if not road.intersects(LineString([m, m+n*12])): continue
    if len(P["scaffold"]) < 190 and rng.random() < .5:
        for i in range(int((l-1)/3)): q = r[k]+d[k]/l*(2+i*3)+n*1.45; (not road.intersects(shapely.Point(*q).buffer(.9))) and P["scaffold"].append([*q, math.atan2(n[0], n[1])+math.pi, 1, YC])
    else: P["flag"].append([*(m+n*1.0), math.atan2(-d[k][1], d[k][0]), 1, YC]) if free(m+n*1.0, .3) else None
for g, a, b in big[100:900:9]:
    if 24 < b < 70 and len(P["billboard"]) < 16 and a == 0:
        c = g.representative_point(); 
        if g.buffer(-6).contains(c): P["billboard"].append([c.x, c.y, rng.choice([0, 1.57, 3.14, 2.3]), 1, STREET_Y+b])
walkp = [p for p in polys(walk) if p.area > 250]; pz = [p for p in polys(geo["plaza"]) if p.area > 250]
for src, k, n in ((pz, "vendor", 26), (walkp, "vendor", 22), (pz, "stander", 240), (walkp, "stander", 160)):
    ar = np.array([p.area for p in src]); 
    for _ in range(n*6):
        if sum(1 for q in P[k]) >= dict(vendor=48, stander=400)[k]: break
        g = src[rng.choice(len(src), p=ar/ar.sum())]; q = rng.uniform(g.bounds[:2], g.bounds[2:])
        if g.contains(shapely.Point(*q)) and free(q, 1.4):
            if k == "vendor": P[k].append([*q, rng.uniform(0, 6.28), 1, YC]); [P["stander"].append([q[0]+1.3*math.cos(t), q[1]+1.3*math.sin(t), math.atan2(math.cos(t), math.sin(t)), 1, YC]) for t in rng.uniform(0, 6.28, 2)]
            else:
                m = rng.integers(1, 5); t0 = rng.uniform(0, 6.28); [P[k].append([q[0]+.55*math.cos(t), q[1]+.55*math.sin(t), math.atan2(math.cos(t), math.sin(t)), 1, YC]) for t in t0+np.arange(m)*6.28/max(m, 1)]
for b in props["bench"]:
    if rng.random() < .22: x = rng.uniform(-.6, .6); P["sitter"].append([b[0]+x*math.cos(b[3]), b[2]-x*math.sin(b[3]), b[3], 1, b[1]])
for b in props["busstop"]:
    for _ in range(rng.integers(0, 5)): x, z = rng.uniform(-2, 1.8), rng.uniform(-.9, .2); c, s = math.cos(b[3]), math.sin(b[3]); P["stander"].append([b[0]+x*c+z*s, b[2]-x*s+z*c, b[3]+rng.uniform(-.6, .6), 1, b[1]])
json.dump(dict(routes=routes, props=P), open(f"{OUT}/life.json", "w"), default=lambda v: v.item()); print({k: len(v) for k, v in P.items()})
# --- sidewalk graph: drop stretches that the map runs through a building ----------------
net = json.load(open(f"{OUT}/network.json")); solid = [v[0] for v in vol if v[1] < 3 and v[2] > 3.5]; st = shapely.STRtree(solid); keep = []
for e in net["ped_edges"]:
    l = LineString(np.array(e[5]).reshape(-1, 2)); near = [solid[i].buffer(-.9) for i in st.query(l)]; deep = l.intersection(shapely.union_all(near)).length if near else 0
    if e[2] == 1 or deep < min(2.5, .2*l.length): keep.append(e)
print("sidewalk edges", len(net["ped_edges"]), "kept", len(keep)); net["ped_edges"] = keep; json.dump(net, open(f"{OUT}/network.json", "w"), separators=(",", ":"))

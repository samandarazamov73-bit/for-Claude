"""Coast, piers, parks, real street grid -> ground meshes, markings, road network."""
import sys, json, math, collections, pickle, os
from common import *
from shapely import STRtree
from shapely.ops import unary_union, substring
DATA, OUT = sys.argv[1:3]
os.makedirs(f"{OUT}/mesh", exist_ok=True)
ASPH, WALK, GRASS, PAVE, CONC, WHITE, YELLOW, DECK, DIRT, GREEN = range(10)    # ground surface ids
rng = np.random.default_rng(7)

# ---- land ----------------------------------------------------------------------------
def has(r, f): return any(f in (q["values"] or []) for q in (r["road_flags"] or []))
def level(r): return max([q["value"] or 0 for q in (r["level_rules"] or [])] + [0]), min([q["value"] or 0 for q in (r["level_rules"] or [])] + [0])
import time; _t0 = time.time()
def _T(m): print(f'[{time.time()-_t0:.0f}s] {m}', flush=True)
DB2 = DBOX.buffer(-4)
CACHE = f'{OUT}/stage1.pkl'
NAMES = 'L LG I IG S SG landD pierD land pier water_in bu drive ground roadpoly park pg plaza plz walk pitch parksAll construct paths ctxroads CAP'.split()
if os.path.exists(CACHE): globals().update(pickle.load(open(CACHE, 'rb')))
else:
    L = load(DATA, "land"); LG = geoms(L)
    big = CBOX.buffer(6000)
    land = unary_union([shapely.make_valid(g).intersection(big) for r, g in zip(L, LG) if r["class"] in ("land", "island", "islet") and g.geom_type.endswith("Polygon")])
    # the tile boundary at lon -74.0 leaves hairline seams
    land = land.buffer(1.0, join_style="mitre").buffer(-1.0, join_style="mitre")
    W = load(DATA, "water"); WG = geoms(W)
    water_in = unary_union([shapely.make_valid(g).intersection(big) for r, g in zip(W, WG) if g.geom_type.endswith("Polygon") and r["class"] in ("water", "pond", "lake", "reservoir", "basin", "dock", "canal") and g.area > 600])
    I = load(DATA, "infrastructure"); IG = geoms(I)
    pier = []
    for r, g in zip(I, IG):
        if r["class"] in ("pier", "quay", "breakwater"):
            if g.geom_type.endswith("Polygon"): pier.append(shapely.make_valid(g))
            elif g.geom_type == "LineString": pier.append(g.buffer(2.2, cap_style="flat"))
    pier = unary_union(pier).difference(land.buffer(0.3)).buffer(0)
    land = land.difference(water_in)
    landD, pierD = land.intersection(DBOX), pier.intersection(DBOX)
    print("land km2", land.intersection(CBOX).area/1e6, "district land", landD.area/1e6, "piers", pierD.area/1e6)

    # ---- buildings footprint (for road clearance) ----------------------------------------
    B = load(DATA, "building", ["geometry", "is_underground", "class", "height", "bbox"]); BG = geoms(B)
    solid = [g for r, g in zip(B, BG) if not r["is_underground"] and r["class"] not in ("roof", "bridge_structure") and g.intersects(DBOX)]
    btree = STRtree(solid); bu = unary_union([shapely.make_valid(g) for g in solid])
    print("district footprints", len(solid))

    # ---- roads ---------------------------------------------------------------------------
    S = [r for r in load(DATA, "segment") if r["subtype"] == "road"]; SG = geoms(S)
    CAP = dict(motorway=7.5, trunk=7.5, primary=7.5, secondary=7.0, tertiary=5.6, residential=5.0, unclassified=4.5, living_street=3.2, service=2.6)
    MINH = dict(motorway=5.2, trunk=5.2, primary=4.2, secondary=3.8, tertiary=3.4, residential=3.0, unclassified=2.8, living_street=2.4, service=1.9)
    def has(r, f): return any(f in (q["values"] or []) for q in (r["road_flags"] or []))
    def level(r): return max([q["value"] or 0 for q in (r["level_rules"] or [])] + [0]), min([q["value"] or 0 for q in (r["level_rules"] or [])] + [0])
    def oneway(r):
        f = b = False
        for a in r["access_restrictions"] or []:
            w = a["when"] or {}
            if a["access_type"] == "denied" and not w.get("mode") and not w.get("using") and not w.get("during"):
                if w.get("heading") == "backward": b = True
                if w.get("heading") == "forward": f = True
        return 1 if b and not f else -1 if f and not b else 0
    DB2 = DBOX.buffer(-4)
    drive, ctxroads = [], []
    for r, g in zip(S, SG):
        c = r["class"]
        if c not in CAP or g.geom_type != "LineString": continue
        hi, lo = level(r)
        if has(r, "is_tunnel") or lo < 0 or has(r, "is_indoor") : continue
        nm = name_of(r)
        if g.intersects(CBOX): ctxroads.append((c, g))
        if not g.intersects(DB2): continue
        if nm in ("Brooklyn Bridge", "Manhattan Bridge") and not landD.buffer(-5).contains(g): hi = 2
        drive.append(dict(c=c, g=g, nm=nm, lv=hi, ow=oneway(r), con=[(q["connector_id"], q["at"]) for q in r["connectors"]], link=has(r, "is_link")))
    print("drivable segments", len(drive))
    ground = [d for d in drive if d["lv"] == 0]; gl = [d["g"] for d in ground]; gt = STRtree(gl)
    def ray(p, n, own, tang, L=34.0):
        ln = LineString([p, p + n*L]); best = L
        for k in btree.query(ln):
            q = ln.intersection(solid[k].boundary)
            if not q.is_empty: best = min(best, q.distance(shapely.Point(p)))
        for k in gt.query(ln):
            if k == own: continue
            o = gl[k]; q = ln.intersection(o)
            if q.is_empty: continue
            dd = q.distance(shapely.Point(p)); s = o.project(shapely.Point(p + n*dd)); a, b = np.array(o.interpolate(s-1).coords[0]), np.array(o.interpolate(s+1).coords[0]); t = b - a
            if abs(np.dot(t, tang)) > .9*np.linalg.norm(t) and dd > 3 and ground[k]["c"] != "service": best = min(best, dd/2 + 0.6)
        return best
    for k, d in enumerate(ground):
        g = d["g"]; Ln = g.length; dl, dr = [], []
        for s in (np.linspace(.2, .8, max(2, min(9, int(Ln/14)))) * Ln):
            a, b = np.array(g.interpolate(max(0, s-1)).coords[0]), np.array(g.interpolate(min(Ln, s+1)).coords[0]); t = b - a; t /= np.linalg.norm(t) + 1e-9
            n = np.array([-t[1], t[0]]); p = (a + b)/2; dl.append(ray(p, n, k, t)); dr.append(ray(p, -n, k, t))
        row = min(np.percentile(dl, 40), np.percentile(dr, 40))
        d["hw"] = float(np.clip(row*.60, MINH[d["c"]], CAP[d["c"]])) if d["c"] != "service" else float(np.clip(row*.5, 1.7, 2.6))
        d["row"] = float(row)
    for d in drive:
        if "hw" not in d: d["hw"] = 3.9 if d["link"] else dict(motorway=5.4, trunk=5.4, primary=5.0).get(d["c"], 3.6); d["row"] = 99
    byname = collections.defaultdict(list)
    for d in ground: byname[(d["nm"], d["c"])].append(d["hw"])
    for d in ground:                                  # keep one street visually continuous
        if d["nm"]: d["hw"] = .35*d["hw"] + .65*float(np.median(byname[(d["nm"], d["c"])])) if d["c"] != "service" else d["hw"]
        d["hw"] = min(d["hw"], max(MINH[d["c"]]*.8, d["row"]*.72))
    roadpoly = unary_union([d["g"].buffer(d["hw"], cap_style="round", quad_segs=3) for d in ground])
    roadpoly = roadpoly.buffer(2.0, quad_segs=3).buffer(-2.0, quad_segs=3)              # rounded curb returns
    roadpoly = roadpoly.difference(bu.buffer(0.9, join_style="mitre")).intersection(landD.buffer(-0.8)).buffer(-0.3).buffer(0.3)
    roadpoly = unary_union([p for p in polys(roadpoly) if p.area > 25])
    print("road area km2", roadpoly.area/1e6)

    # ---- parks, plazas -------------------------------------------------------------------
    U = load(DATA, "land_use"); UG = geoms(U)
    def sel(cl, mn=40): return [shapely.make_valid(g) for r, g in zip(U, UG) if r["class"] in cl and g.geom_type.endswith("Polygon") and g.area > mn]
    parksAll = sel(("park", "garden", "cemetery", "nature_reserve", "golf_course", "recreation_ground", "dog_park", "grass"), 120)
    green = unary_union([g for g in sel(("garden", "grass", "flowerbed", "cemetery")) if g.intersects(DBOX)] + [shapely.make_valid(g) for r, g in zip(L, LG) if r["subtype"] in ("grass", "forest", "shrub") and g.geom_type.endswith("Polygon") and g.intersects(DBOX)])
    park = unary_union([g for g in sel(("park", "recreation_ground", "dog_park", "nature_reserve")) if g.intersects(DBOX)])
    pitch = unary_union([g for g in sel(("pitch", "playground", "track")) if g.intersects(DBOX)])
    plaza = unary_union([g for g in sel(("pedestrian", "plaza")) if g.intersects(DBOX)])
    paths = unary_union([g.buffer(1.7) for r, g in zip(S, SG) if r["class"] in ("footway", "path", "pedestrian", "cycleway") and g.intersects(DBOX) and not has(r, "is_tunnel")])
    block = landD.difference(roadpoly).difference(bu.buffer(-0.4))
    pitch = pitch.intersection(block); rest = block.difference(pitch)
    pg = unary_union([green, park.buffer(-2.0)]).difference(paths).difference(plaza).intersection(rest).buffer(-.25).buffer(.25)
    rest = rest.difference(pg); plz = unary_union([plaza, park, paths.intersection(park)]).intersection(rest); walk = rest.difference(plz)
    construct = [g for r, g in zip(U, UG) if r["class"] in ("construction", "brownfield", "greenfield") and g.geom_type == "Polygon" and g.within(DBOX) and g.area > 400]
    pickle.dump({n: globals()[n] for n in NAMES}, open(CACHE, 'wb'))

# ---- ground chunk meshes -------------------------------------------------------------
G = collections.defaultdict(MB)
def tiles(g, size=CHUNK):
    x0, z0, x1, z1 = g.bounds
    for i in range(int(math.floor(x0/size)), int(math.floor(x1/size))+1):
        for j in range(int(math.floor(z0/size)), int(math.floor(z1/size))+1):
            yield i, j, box(i*size, j*size, (i+1)*size, (j+1)*size)
def paint(layer, y, sid, col=(255, 255, 255)):
    ps = polys(layer); tr = STRtree(ps)
    for i, j, bx in tiles(layer):
        q = [ps[k].intersection(bx) for k in tr.query(bx)]
        for p in (w for g in q for w in polys(g)):
            if p.area > .05: G[i, j].cap(p.simplify(.04), y, (*col, 255), (sid, 0, 0, 0))
def skirt(g, y0, y1, sid, col=(255, 255, 255), flip=False, step=0):
    for p in polys(g):
        for rg in rings(p):
            a, b = rg, np.roll(rg, -1, 0)
            for u, v in zip(a, b):
                m = (u+v)/2
                if not (DIST[0] < m[0] < DIST[2] and DIST[1] < m[1] < DIST[3]): continue
                if np.hypot(*(v-u)) < .02: continue
                q = [(v[0], y0, v[1]), (u[0], y0, u[1]), (u[0], y1, u[1]), (v[0], y1, v[1])]
                G[chunk_of(*m)].quad(*(q if not flip else q[::-1]), (*col, 255), (sid, 0, 0, 0))
Y, YC = STREET_Y, STREET_Y + CURB
paint(roadpoly, Y, ASPH); paint(walk, YC, WALK); paint(pg, YC, GRASS); paint(plz, YC, PAVE); paint(pitch, YC, GREEN)
paint(pierD, Y-.2, DECK)
# footprints whose mapped parts leave openings at street level (arcades, courts, setbacks): pave them, or the water plane shows through
_b = load(DATA, "building", ["id", "has_parts", "geometry"]); _hp = [(r["id"], g) for r, g in zip(_b, geoms(_b)) if r["has_parts"] and g.intersects(DBOX)]; _p = load(DATA, "building_part", ["geometry", "min_height", "is_underground"])
_low = unary_union([shapely.make_valid(g) for r, g in zip(_p, geoms(_p)) if not r["is_underground"] and (r["min_height"] or 0) < 3 and g.intersects(DBOX)])
court = unary_union([shapely.make_valid(g) for _, g in _hp]).buffer(.45).difference(_low.buffer(-.1)).difference(block_all := unary_union([walk, plz, pg, pitch, roadpoly])).intersection(landD); court = unary_union([p for p in polys(court) if p.area > .8]); print("paved openings m2", round(court.area)); paint(court.buffer(.1), YC-.006, PAVE)
def orient_skirt(g, y0, y1, sid, inward, GG=None):
    """Vertical faces along polygon g's boundary. inward=True faces into g (curb seen from the road)."""
    for p in polys(g):
        for rg in rings(p):           # positive orientation in (x,z): outward normal = (dz,-dx)
            for u, v in zip(rg, np.roll(rg, -1, 0)):
                m = (u+v)/2; d = v-u; l = math.hypot(*d)
                if l < .03 or not (DIST[0]+.1 < m[0] < DIST[2]-.1 and DIST[1]+.1 < m[1] < DIST[3]-.1): continue
                n = np.array([d[1], 0, -d[0]])/l*(-1 if inward else 1)
                (G if GG is None else GG)[chunk_of(*m)].add([(u[0], y0, u[1]), (v[0], y0, v[1]), (v[0], y1, v[1]), (u[0], y1, u[1])], n, [(0, y0), (l, y0), (l, y1), (0, y1)], (255, 255, 255, 255), (sid, 0, 0, 0), [[0, 1, 2], [0, 2, 3]])
# far ground: same layout without lot holes or curbs
GF = collections.defaultdict(MB)
def paint2(layer, y, sid, tol):
    ps = [p for p in polys(layer) if p.area > 30]; tr = STRtree(ps)
    for i, j, bx in tiles(layer):
        for p in (w for k in tr.query(bx) for w in polys(ps[k].intersection(bx))):
            p = p.simplify(tol); p = Polygon(p.exterior, [h for h in p.interiors if Polygon(h).area > 60]) if p.geom_type == "Polygon" else p
            if p.area > 8: GF[i, j].cap(p, y, (255, 255, 255, 255), (sid, 0, 0, 0))
paint2(landD, YC-.12, WALK, .5); paint2(roadpoly, YC, ASPH, .5); paint2(pg, YC, GRASS, .8); paint2(plz, YC-.02, PAVE, .8); paint2(pitch, YC+.05, GREEN, .5); paint2(pierD, Y-.2, DECK, .3)
orient_skirt(roadpoly.simplify(.04), Y, YC, CONC, True)
orient_skirt(landD, -3.0, YC, CONC, False); orient_skirt(pierD, .9, Y-.2, DECK, False)

LANDROWS, LANDG, INF, INFG = list(L), LG, I, IG
_T('graph')
orient_skirt(landD.simplify(.4), -3.0, YC-.12, CONC, False, GF); orient_skirt(pierD.simplify(.3), .9, Y-.2, DECK, False, GF)
# ---- graph -------------------------------------------------------------------------
sig = [np.array(g.coords[0]) for r, g in zip(INF, INFG) if r["class"] == "traffic_signals" and g.geom_type == "Point" and g.within(DBOX)]
sigt = STRtree([shapely.Point(*p) for p in sig])
nodes, nid, edges = [], {}, []
def node(cid, p):
    if cid not in nid: nid[cid] = len(nodes); nodes.append([float(p[0]), float(p[1])])
    return nid[cid]
deg = collections.Counter(c for d in drive for c, _ in d["con"])
for d in drive:
    g = d["g"]; cuts = sorted([(at, c) for c, at in d["con"] if deg[c] > 1 or at in (0.0, 1.0)])
    for (a0, c0), (a1, c1) in zip(cuts[:-1], cuts[1:]):
        if a1 - a0 < 1e-6: continue
        q = substring(g, a0, a1, normalized=True)
        if q.geom_type != "LineString" or q.length < .8: continue
        xy = np.array(q.simplify(.15).coords)
        edges.append(dict(a=node(c0, xy[0]), b=node(c1, xy[-1]), xy=xy, hw=d["hw"], row=d["row"], c=d["c"], lv=d["lv"], ow=d["ow"], nm=d["nm"]))
# node heights: fixed 0 at ground junctions, lifted on viaducts, then slope-relaxed
adj = collections.defaultdict(list)
for k, e in enumerate(edges): adj[e["a"]].append(k); adj[e["b"]].append(k); e["L"] = float(np.hypot(*np.diff(e["xy"], axis=0).T).sum())
def bridge_h(p):
    """deck elevation above the street for the two East River bridges"""
    for br in (BROOKLYN, MANHATTAN):
        t, o = br.locate(p)
        if abs(o) < 24 and br.s0 <= t <= br.s1: return br.y(t)-Y
    return None
nh = np.zeros(len(nodes)); fixed = np.zeros(len(nodes), bool); isbr = lambda e: "Brooklyn Bridge" == e["nm"] or "Manhattan Bridge" == e["nm"]
for n in range(len(nodes)):
    es = [edges[k] for k in adj[n]]
    if any(e["lv"] == 0 and not isbr(e) for e in es): fixed[n] = True; continue
    b = [e for e in es if isbr(e)]; h = bridge_h(np.array(nodes[n])) if b else None
    nh[n] = h if h is not None else 6.6*max(e["lv"] for e in es)
    if h is not None: fixed[n] = True
for _ in range(60):
    for e in edges:
        a, b = e["a"], e["b"]; mx = .085*e["L"]; d = nh[b]-nh[a]
        if abs(d) > mx:
            o = (abs(d)-mx)*math.copysign(1, d)
            if not fixed[a] and not fixed[b]: nh[a] += o/2; nh[b] -= o/2
            elif not fixed[a]: nh[a] += o
            elif not fixed[b]: nh[b] -= o
def heights(e):
    xy = e["xy"]; s = np.r_[0, np.cumsum(np.hypot(*np.diff(xy, axis=0).T))]; t = s/s[-1]
    h = nh[e["a"]]*(1-t) + nh[e["b"]]*t
    if isbr(e):
        for i, p in enumerate(xy):
            b = bridge_h(p)
            if b is not None: h[i] = b if 0 < i < len(xy)-1 else h[i]
    return h
# elevated decks: FDR viaduct, ramps and approaches
xy_mid = lambda e: LineString(e["xy"]).interpolate(.5, normalized=True).coords[0]
E3 = MB(); ecount = 0; elev = collections.defaultdict(MB); coltype = cus(CONCRETE); stl = cus(METAL)
for e in edges:
    if isbr(e):       # densify so the curved profile shows
        q = LineString(e["xy"]); m = max(2, int(q.length/18)); e["xy"] = np.array([q.interpolate(s, normalized=True).coords[0] for s in np.linspace(0, 1, m+1)])
    h = heights(e); e["y"] = h
    if h.max() < .25 or (isbr(e) and bridge_h(xy_mid(e)) is not None): continue
    ecount += 1; xy = e["xy"]; hw = e["hw"]
    t = np.gradient(xy, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]+1e-9; n = np.column_stack([-t[:, 1], t[:, 0]])
    acc = 9.0
    for i in range(len(xy)-1):
        a, b = xy[i], xy[i+1]; M = elev[chunk_of(*((a+b)/2))]; ya, yb = Y+h[i], Y+h[i+1]; l = np.hypot(*(b-a))
        P = lambda q, nn, o, y: (q[0]+nn[0]*o, y, q[1]+nn[1]*o)
        A = (52, 52, 55, 255); Cc = (168, 164, 156, 255)
        M.quad(P(a, n[i], -hw, ya), P(b, n[i+1], -hw, yb), P(b, n[i+1], hw, yb), P(a, n[i], hw, ya), A, cus(CONCRETE)) if False else None
        for (o0, o1, y0, y1, c, up) in ((-hw, hw, 0, 0, A, 1), (hw, -hw, -1.3, -1.3, Cc, -1)):
            q = [P(a, n[i], o0, ya+y0), P(b, n[i+1], o0, yb+y0), P(b, n[i+1], o1, yb+y1), P(a, n[i], o1, ya+y1)]
            M.add(q, (0, up, 0), [(0, 0), (l, 0), (l, 2*hw), (0, 2*hw)], c, cus(ROOF_DARK if up > 0 else CONCRETE), [[0, 1, 2], [0, 2, 3]])
        for sd in (-1, 1):
            o = hw*sd; nn = np.array([n[i][0], 0, n[i][1]])*sd
            M.add([P(a, n[i], o+.3*sd, ya-1.3), P(b, n[i+1], o+.3*sd, yb-1.3), P(b, n[i+1], o+.3*sd, yb+.9), P(a, n[i], o+.3*sd, ya+.9)], nn, [(0, 0), (l, 0), (l, 2.2), (0, 2.2)], Cc, coltype, [[0, 1, 2], [0, 2, 3]])
            M.add([P(a, n[i], o, ya), P(b, n[i+1], o, yb), P(b, n[i+1], o, yb+.9), P(a, n[i], o, ya+.9)], -nn, [(0, 0), (l, 0), (l, .9), (0, .9)], Cc, coltype, [[0, 1, 2], [0, 2, 3]])
            M.add([P(a, n[i], o, ya+.9), P(b, n[i+1], o, yb+.9), P(b, n[i+1], o+.3*sd, yb+.9), P(a, n[i], o+.3*sd, ya+.9)], (0, 1, 0), (0, 0), Cc, coltype, [[0, 1, 2], [0, 2, 3]])
        while acc < l:
            f = acc/l; c = a+(b-a)*f; yy = ya+(yb-ya)*f
            if yy-Y > 3.2 and not roadpoly.contains(shapely.Point(c)) and landD.contains(shapely.Point(c)) or (yy-Y > 3.2 and e["c"] == "motorway"):
                for sd in (-.62, .62):
                    M.box((c[0]+n[i][0]*hw*sd, (Y+yy-1.3)/2, c[1]+n[i][1]*hw*sd), (1.0, yy-1.3-Y, 1.0), (126, 128, 126, 255), coltype)
                M.box((c[0], yy-1.9, c[1]), (1.3, 1.2, 2*hw), (130, 131, 128, 255), coltype, yaw=-math.atan2(t[i][1], t[i][0]), bottom=True)
            acc += 22.0
        acc -= l
print("elevated edges", ecount, "max", nh.max())

_T('# junctions: t')
# junctions: trims, signals
ne = [[] for _ in nodes]
for k, e in enumerate(edges):
    if e["lv"] == 0 and not isbr(e): ne[e["a"]].append((k, 0)); ne[e["b"]].append((k, 1))
def outdir(k, end):
    xy = edges[k]["xy"]; q = LineString(xy); s = min(8, q.length*.6)
    p = np.array((q.interpolate(s) if end == 0 else q.interpolate(q.length-s)).coords[0]); o = xy[0] if end == 0 else xy[-1]; d = p-o; return math.atan2(d[1], d[0])
MAJ = ("residential", "secondary", "primary", "tertiary", "trunk", "unclassified", "living_street", "motorway")
for e in edges: e["trim"] = [0.0, 0.0]
junc = {}
for n, es in enumerate(ne):
    m = [(k, en, outdir(k, en)) for k, en in es if edges[k]["c"] in MAJ]
    if len(m) < 3: continue
    junc[n] = m
    for k, en, a in m:
        t = 0
        for k2, en2, a2 in m:
            if k2 == k and en2 == en: continue
            s = abs(math.sin(a2-a))
            if s > .35: t = max(t, edges[k2]["hw"]/max(s, .5) + edges[k]["hw"]*abs(math.cos(a2-a))*.25)
        edges[k]["trim"][en] = min(t + .8, edges[k]["L"]*.42)
sgn = {}
for n, m in junc.items():
    near = [i for i in sigt.query(shapely.Point(nodes[n]).buffer(20))]
    mj = sum(edges[k]["c"] in ("primary", "secondary", "trunk", "tertiary") for k, _, _ in m)
    if near or mj >= 3: sgn[n] = None
par = {n: n for n in sgn}
def find(x):
    while par[x] != x: x = par[x]
    return x
sl = list(sgn); st = STRtree([shapely.Point(*nodes[n]) for n in sl])
for n in sl:
    for j in st.query(shapely.Point(*nodes[n]).buffer(24)): par[find(sl[j])] = find(n)
groups = collections.defaultdict(list)
for n in sl: groups[find(n)].append(n)
sigs = []
for gi, (root, ns) in enumerate(groups.items()):
    ax = max((edges[k]["hw"], a) for n in ns for k, _, a in junc[n])[1]; c = np.mean([nodes[n] for n in ns], 0)
    off = float((c[0]*.35-c[1])*.085 % 64)
    for n in ns:
        sgn[n] = gi
        for k, en, a in junc[n]: edges[k].setdefault("ph", [-1, -1])[en] = 0 if abs(math.cos(a-ax)) > .707 else 1
    sigs.append(round(off, 1))
print("nodes", len(nodes), "edges", len(edges), "signal groups", len(sigs))

_T('# ---- marking')
# ---- markings, crosswalks, lanes ------------------------------------------------------
MK = collections.defaultdict(MB); MY = Y + .018
def strip(M, a, b, w, sid, y=MY):
    d = b-a; l = np.hypot(*d)
    if l < .05: return
    n = np.array([-d[1], d[0]])/l*w/2; q = [a-n, b-n, b+n, a+n]
    M.add([(p[0], y, p[1]) for p in q], (0, 1, 0), (0, 0), (255, 255, 255, 255), (sid, 0, 0, 0), [[0, 1, 2], [0, 2, 3]])
roadprep = roadpoly.buffer(.05); shapely.prepare(roadprep)
solid_ = polys(bu); stree = STRtree(solid_); LW = 3.15; cross = []; heads = []
for k, e in enumerate(edges):
    W2 = e["hw"]*2; cl = e["c"]; big2 = cl in ("motorway", "trunk", "primary")
    pkw = 2.1 if (cl in ("residential", "tertiary", "secondary", "unclassified") and W2 > 7.4 and e["lv"] == 0) else 0
    pk = [0, 0]
    if pkw: pk = [1, 1] if W2 > 9.2 else [1, 0]
    drivew = W2 - sum(pk)*pkw; 
    if e["ow"]: nl = [max(1, min(4, round(drivew/LW-.15))), 0]
    else: m = max(1, min(3, round(drivew/2/LW-.15))); nl = [m, m]
    lw = drivew/max(1, sum(nl)); base = -e["hw"] + pk[0]*pkw
    e["lanes"] = nl; e["lw"] = lw; e["pk"] = pk; e["base"] = base
    if e["lv"] or isbr(e): continue
    q = LineString(e["xy"]); L = q.length; t0 = e["trim"][0]+(3.8 if e["trim"][0] else 0); t1 = L-e["trim"][1]-(3.8 if e["trim"][1] else 0)
    if L-sum(e["trim"]) > 3:                          # the carriageway itself: one ribbon per block carrying its own age and lane layout
        ss = [e["trim"][0]]+[q.project(shapely.Point(*w)) for w in e["xy"][1:-1]]+[L-e["trim"][1]]; ss = sorted({round(v, 2) for v in ss if e["trim"][0] <= v <= L-e["trim"][1]}); pp = [np.array(q.interpolate(v).coords[0]) for v in ss]
        dd = [(b-a)/(np.hypot(*(b-a))+1e-9) for a, b in zip(pp[:-1], pp[1:])]; nv = [np.array([-d[1], d[0]]) for d in dd]; nv = [nv[0]]+[(a+b)/max(.5, 1+a @ b) for a, b in zip(nv[:-1], nv[1:])]+[nv[-1]]; hw = e["hw"]; yy = Y+.005+(k % 5)*.002
        cu = (10, int(rng.integers(256)), min(255, int(lw*16)), pk[0]+2*pk[1]+4*(cl == "service")+8*min(15, sum(nl)))
        for a, b, na, nb, sa, sb in zip(pp[:-1], pp[1:], nv[:-1], nv[1:], ss[:-1], ss[1:]):
            m_ = (a+b)/2; MK[chunk_of(*m_)].add([(a[0]-na[0]*hw, yy, a[1]-na[1]*hw), (b[0]-nb[0]*hw, yy, b[1]-nb[1]*hw), (b[0]+nb[0]*hw, yy, b[1]+nb[1]*hw), (a[0]+na[0]*hw, yy, a[1]+na[1]*hw)], (0, 1, 0), [(0, sa), (0, sb), (2*hw, sb), (2*hw, sa)], (255, 255, 255, 255), cu, [[0, 1, 2], [0, 2, 3]])
    if t1-t0 > 6 and cl != "service":
        offs = []
        n = sum(nl)
        for i in range(1, n):
            o = base+lw*i; mid = (not e["ow"]) and i == nl[0]
            offs.append((o, "c" if mid else "d"))
        for o, kind in offs:
            s = t0
            while s < t1-.5:
                s2 = min(t1, s+(9 if kind == "c" else 3)); a, b = np.array(q.interpolate(s).coords[0]), np.array(q.interpolate(s2).coords[0]); d = b-a; l = np.hypot(*d)
                if l > .1:
                    nn = np.array([-d[1], d[0]])/l
                    if roadprep.contains(shapely.Point(*((a+b)/2+nn*o))):
                        M = MK[chunk_of(*a)]
                        if kind == "c": strip(M, a+nn*(o-.14), b+nn*(o-.14), .11, YELLOW); strip(M, a+nn*(o+.14), b+nn*(o+.14), .11, YELLOW)
                        else: strip(M, a+nn*o, b+nn*o, .13, WHITE)
                s = s2 + (0 if kind == "c" else 6)
    for en in (0, 1):
        nd = e["a"] if en == 0 else e["b"]
        if nd in junc and cl in MAJ and cl != "motorway" and L > 14:
            s = e["trim"][en] + 1.9; s = s if en == 0 else L-s
            p = np.array(q.interpolate(s).coords[0]); p2 = np.array(q.interpolate(s+(1 if en == 0 else -1)).coords[0]); d = p2-p; d /= np.hypot(*d)+1e-9; nn = np.array([-d[1], d[0]])
            M = MK[chunk_of(*p)]; w = e["hw"]-.5; x = -w
            while x < w:
                c = p+nn*(x+.3)
                if roadprep.contains(shapely.Point(*c)): strip(M, c-d*1.5, c+d*1.5, .55, WHITE)
                x += 1.15
            c = p+d*2.6; lo, hi = (-w, w) if e["ow"] else ((0, w) if en == 0 else (-w, 0))
            inbound = (e["ow"] >= 0 and en == 1) or (e["ow"] <= 0 and en == 0)
            if inbound and sum(nl) > 1 and t1-t0 > 30:          # lane arrows ahead of the stop line
                n_, b_, sg = (nl[0], base, 1) if en == 1 else (nl[0] if e["ow"] else nl[1], base if e["ow"] else base+lw*nl[0], -1)
                for li in range(n_):
                    c2 = p+d*9+nn*(b_+lw*(li+.5))*sg
                    if roadprep.contains(shapely.Point(*c2)): strip(M, c2+d*1.5, c2-d*.3, .16, WHITE); M.add([(w_[0], MY, w_[1]) for w_ in (c2-d*1.5, c2-d*.2+nn*.42, c2-d*.2-nn*.42)], (0, 1, 0), (0, 0), (255, 255, 255, 255), (WHITE, 0, 0, 0), [[0, 1, 2]])
            if inbound: strip(M, c+nn*lo*(1 if en else -1)*(-1 if en == 0 else 1), c+nn*hi*(1 if en else -1)*(-1 if en == 0 else 1), .45, WHITE)
            if nd in sgn and inbound:          # far-right corner from the driver's view, else the near-right one
                for along in (2*e["trim"][en]+2.6, -1.0):
                    w2 = p-d*along-nn*(e["hw"]+.9)
                    if not roadprep.contains(shapely.Point(*w2)) and not any(solid_[q].contains(shapely.Point(*w2)) for q in stree.query(shapely.Point(*w2))): heads.append((float(w2[0]), float(w2[1]), math.atan2(d[1], d[0]), sgn[nd], e["ph"][en], float(e["hw"]))); break

_T('# ---- pedestr')
# ---- pedestrian graph: both sidewalks + crossings ------------------------------------
pn, pe = [], []      # nodes [x,z]; edges [a,b,kind,signal,phase,pts...] kind 0 walk 1 crossing 2 waterfront/park
def addn(p): pn.append([float(p[0]), float(p[1])]); return len(pn)-1
bb = bu.buffer(-.05); side = {}; shapely.prepare(bb); ld = landD.buffer(-.5); shapely.prepare(ld)
for k, e in enumerate(edges):
    if e["lv"] or isbr(e) or e["c"] not in MAJ or e["c"] == "motorway": continue
    q = LineString(e["xy"]); L = q.length; s0 = e["trim"][0]+1.9 if e["trim"][0] else 0; s1 = L-(e["trim"][1]+1.9 if e["trim"][1] else 0)
    if s1-s0 < 3: continue
    c = substring(q, s0, s1)
    for sd in (-1, 1):
        for o in (1.9, 1.2, .7):
            try: l2 = c.offset_curve((e["hw"]+o)*sd)
            except Exception: continue
            if l2.geom_type == "LineString" and l2.length > 2 and not bb.intersects(l2) and ld.contains(l2):
                xy = np.array(l2.simplify(.2).coords)
                if np.hypot(*(xy[0]-np.array(c.coords[0]))) > np.hypot(*(xy[-1]-np.array(c.coords[0]))): xy = xy[::-1]
                a, b = addn(xy[0]), addn(xy[-1]); pe.append([a, b, 0, -1, 0, xy]); side[k, sd] = (a, b); break
    for en in (0, 1):
        nd = e["a"] if en == 0 else e["b"]
        if nd in junc and (k, 1) in side and (k, -1) in side:
            a, b = side[k, 1][en], side[k, -1][en]; pe.append([a, b, 1, sgn.get(nd) if sgn.get(nd) is not None else -1, e.get("ph", [0, 0])[en], np.array([pn[a], pn[b]])])
for n, es in enumerate(ne):
    m = sorted([(outdir(k, en), k, en) for k, en in es if (k, 1) in side or (k, -1) in side])
    if len(m) < 2: continue
    for i, (a, k, en) in enumerate(m):
        a2, k2, en2 = m[(i+1) % len(m)]
        # offset_curve(+) is the left side for increasing s, i.e. the (−dz,dx) normal
        s1 = 1 if en == 0 else -1; s2 = -1 if en2 == 0 else 1
        if (k, s1) in side and (k2, s2) in side and (k, en) != (k2, en2):
            u, v = side[k, s1][en], side[k2, s2][en2]; ln = np.array([pn[u], pn[v]])
            if 0.05 < np.hypot(*(ln[1]-ln[0])) < 40 and not bb.intersects(LineString(ln)): pe.append([u, v, 0, -1, 0, ln])
pkb = unary_union([park.buffer(3), plaza.buffer(1)]); shapely.prepare(pkb); shapely.prepare(roadpoly); _T('ped1')
for r, g in zip(S, SG):                 # park paths and esplanades
    if r["class"] in ("footway", "pedestrian", "path") and g.geom_type == "LineString" and g.within(DB2) and g.length > 18 and not level(r)[0] and level(r)[1] == 0 and not has(r, "is_tunnel") and not has(r, "is_indoor"):
        if pkb.contains(g) and ld.contains(g) and not bb.intersects(g) and not roadpoly.intersects(g):
            xy = np.array(g.simplify(.2).coords); pe.append([addn(xy[0]), addn(xy[-1]), 2, -1, 0, xy])
print("ped edges", len(pe), collections.Counter(p[2] for p in pe))

_T('# ---- props')
# ---- props ---------------------------------------------------------------------------
props = collections.defaultdict(list); rb = roadpoly.buffer(.35); shapely.prepare(rb); bb1 = bu.buffer(.3); shapely.prepare(bb1); ldp = unary_union([landD, pierD]).buffer(-.4); shapely.prepare(ldp)
etree = STRtree([LineString(e["xy"]) for e in edges]); 
def facing(p):
    """yaw so that local -Z looks at the nearest street"""
    k = etree.nearest(shapely.Point(*p)); l = LineString(edges[k]["xy"]); c = np.array(l.interpolate(l.project(shapely.Point(*p))).coords[0]); d = c-p; return math.atan2(-d[0], -d[1]), k, c
def put(kind, p, yaw=None, s=1.0, y=YC, chk=True):
    pt = shapely.Point(*p)
    if chk and (bb1.contains(pt) or not ldp.contains(pt)): return False
    if chk and rb.contains(pt):
        _, k, c = facing(p); d = np.asarray(p)-c; l = np.hypot(*d); d = d/l if l > .01 else np.array([1, 0]); p = c+d*(edges[k]["hw"]+.8)
        if rb.contains(shapely.Point(*p)) or bb1.contains(shapely.Point(*p)): return False
    props[kind].append((float(p[0]), y, float(p[1]), float(facing(p)[0] if yaw is None else yaw), float(s))); return True
T = lambda *c: [np.array(g.coords[0]) if g.geom_type == "Point" else np.array(g.centroid.coords[0]) for r, g in zip(INF, INFG) if r["class"] in c and g.intersects(DB2)]
pgp = pg.buffer(3); shapely.prepare(pgp)
for r, g in zip(LANDROWS, LANDG):
    if r["class"] == "tree" and g.within(DB2): put("tree", np.array(g.coords[0]), rng.uniform(0, 6.28), rng.uniform(1.0, 1.5) if pgp.contains(g) else rng.uniform(.75, 1.15))
ntree = len(props["tree"]); tt = STRtree([shapely.Point(p[0], p[2]) for p in props["tree"]])
for p in polys(unary_union([pg])):                  # fill under-mapped parks (The Battery is a dense grove)
    if p.area < 150: continue
    x0, z0, x1, z1 = p.bounds; c = (x0+x1)/2, (z0+z1)/2; bat = c[1] > -120 and c[0] < 260 and c[0] > -420 
    m = int(p.area/(46 if bat else 95)); q = rng.uniform((x0, z0), (x1, z1), (m*5, 2)); n = 0; new = np.zeros((0, 2))
    for w in q:
        if n >= m: break
        pt = shapely.Point(*w); gap = 5.6 if bat else 7.0
        if math.sin(w[0]*.037+1.0)*math.sin(w[1]*.043+2.0) > (.62 if bat else .35): continue                        # lawns between the groves
        if p.contains(pt) and len(tt.query(pt.buffer(gap-.8))) == 0 and (len(new) == 0 or np.hypot(*(new-w).T).min() > gap): put("tree", w, rng.uniform(0, 6.28), rng.uniform(1.0, 1.65)); new = np.vstack([new, w]); n += 1
    for rg in rings(p.buffer(-.9)) if p.buffer(-.9).geom_type == "Polygon" and not p.buffer(-.9).is_empty else []:   # shrub borders in broken runs
        l = LineString(np.vstack([rg, rg[:1]])); s = rng.uniform(0, 9)
        while s < l.length:
            run = s+rng.uniform(5, 16)
            while s < min(run, l.length): a = np.array(l.interpolate(s).coords[0]); put("bush", a+rng.normal(size=2)*.16, rng.uniform(0, 6.28), rng.uniform(.75, 1.35)); s += rng.uniform(1.0, 1.35)
            s += rng.uniform(8, 38)
for e in edges:                                      # street trees and lamps where OSM has none
    if e["lv"] or isbr(e) or e["c"] not in MAJ or e["c"] == "motorway": continue
    q = LineString(e["xy"])
    for sd in (-1, 1):
        s = e["trim"][0]+7+rng.uniform(0, 6)
        while s < q.length-e["trim"][1]-6:
            a, b = np.array(q.interpolate(s).coords[0]), np.array(q.interpolate(s+.5).coords[0]); d = b-a; d /= np.hypot(*d)+1e-9; w = a+np.array([-d[1], d[0]])*sd*(e["hw"]+.95); pt = shapely.Point(*w)
            if e["row"] > 8.5 and len(tt.query(pt.buffer(7))) == 0 and rng.random() < .42: put("tree", w, rng.uniform(0, 6.28), rng.uniform(.62, .98))
            s += rng.uniform(8, 13)
        s = e["trim"][0]+4
        while s < q.length-e["trim"][1]-3:
            a, b = np.array(q.interpolate(s).coords[0]), np.array(q.interpolate(s+.5).coords[0]); d = b-a; d /= np.hypot(*d)+1e-9
            if int(s/30)%2 == (sd > 0) or e["hw"] > 6: put("lamp", a+np.array([-d[1], d[0]])*sd*(e["hw"]+.55))
            s += 30
for c, k in (("fire_hydrant", "hydrant"), ("bench", "bench"), ("waste_basket", "bin"), ("post_box", "mailbox"), ("bicycle_parking", "bikerack"), ("drinking_water", "fountain")):
    for p in T(c): put(k, p)
bus = []
for p in T("bus_stop"):
    yaw, k, c = facing(p)
    if edges[k]["lv"] == 0 and np.hypot(*(c-p)) < 20 and put("busstop", p): 
        l = LineString(edges[k]["xy"]); bus.append([k, float(l.project(shapely.Point(*c)))])
tp = collections.Counter((r["subtype"], r["class"]) for r in INF if r["subtype"] in ("transit",)); 
for r, g in zip(INF, INFG):
    if r["class"] in ("subway_entrance", "railway_station", "subway_station") and g.geom_type == "Point" and g.within(DB2): put("subway", np.array(g.coords[0]))
if len(props["subway"]) < 12:      # entrances appear in the source as steps leading below grade
    seen = []
    for r, g in zip(S, SG):
        if r["class"] == "steps" and level(r)[1] < 0 and g.geom_type == "LineString" and g.within(DB2):
            p = np.array(g.coords[0])
            if all(np.hypot(*(p-q)) > 18 for q in seen) and put("subway", p): seen.append(p)
for h in heads: props["signal"].append((h[0], YC, h[1], h[2], h[5], h[3], h[4]))
print({k: len(v) for k, v in props.items()}, "bus stops", len(bus))

_T('# ---- save')
# ---- save ----------------------------------------------------------------------------
tot = 0
for (i, j), m in G.items(): tot += m.save(f"{OUT}/mesh/ground_{i}_{j}.bin", ((i+.5)*CHUNK, 0, (j+.5)*CHUNK))
nf = sum(m.save(f"{OUT}/mesh/groundf_{i}_{j}.bin", ((i+.5)*CHUNK, 0, (j+.5)*CHUNK)) for (i, j), m in GF.items()); print("far ground", nf)
for (i, j), m in MK.items(): tot += m.save(f"{OUT}/mesh/marks_{i}_{j}.bin", ((i+.5)*CHUNK, 0, (j+.5)*CHUNK))
for (i, j), m in elev.items(): tot += m.save(f"{OUT}/mesh/elev_{i}_{j}.bin", ((i+.5)*CHUNK, 0, (j+.5)*CHUNK))
print("ground tris", tot)
r2 = lambda a: [round(float(v), 2) for v in np.asarray(a).ravel()]
net = dict(nodes=[r2(n) for n in nodes], signals=sigs, bus=bus,
  node_signal=[sgn.get(n, -1) if sgn.get(n) is not None else -1 for n in range(len(nodes))], node_junction=[int(n in junc) for n in range(len(nodes))],
  edges=[dict(a=e["a"], b=e["b"], p=r2(np.column_stack([e["xy"][:, 0], Y+e["y"], e["xy"][:, 1]])), ow=e["ow"], n=e["lanes"], w=round(e["lw"], 2), o=round(e["base"], 2), t=r2(e["trim"]), ph=e.get("ph", [-1, -1]), c=list(CAP).index(e["c"]), pk=e["pk"], lv=int(e["lv"] > 0 or isbr(e)), hw=round(e["hw"], 2)) for e in edges],
  ped_nodes=[r2(p) for p in pn], ped_edges=[[p[0], p[1], p[2], p[3], p[4], r2(p[5])] for p in pe])
json.dump(net, open(f"{OUT}/network.json", "w"), separators=(",", ":"), default=lambda v: v.item())
json.dump({k: [[round(x, 2) for x in q] for q in v] for k, v in props.items()}, open(f"{OUT}/props.json", "w"), separators=(",", ":"), default=lambda v: v.item())
pickle.dump(dict(land=land, pier=pier, road=roadpoly, green=pg, parks=parksAll, ctxroads=ctxroads, water=water_in, construct=construct, paths=paths, plaza=plz, walk=walk), open(f"{OUT}/geo.pkl", "wb"))
json.dump(dict(dist=DIST, ctx=CTX, chunk=CHUNK), open(f"{OUT}/bounds.json", "w"))

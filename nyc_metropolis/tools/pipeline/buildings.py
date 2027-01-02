"""Real footprints + building parts -> chunked building meshes (LOD0/LOD1), far-city tiles, rooftop props."""
import sys, json, math, collections, pickle, re, hashlib
from common import *
from shapely import STRtree
from multiprocessing import Pool
DATA, OUT = sys.argv[1:3]
geo = pickle.load(open(f"{OUT}/geo.pkl", "rb"))
COL = ["id", "names", "height", "min_height", "is_underground", "num_floors", "subtype", "class", "facade_color", "facade_material", "roof_shape", "roof_height", "geometry", "has_parts"]
B = load(DATA, "building", COL); BG = geoms(B)
PC = [c for c in COL if c not in ("subtype", "class", "has_parts")] + ["building_id"]
Pp = load(DATA, "building_part", PC); PG = geoms(Pp)
parts = collections.defaultdict(list)
for r, g in zip(Pp, PG):
    if not r["is_underground"]: parts[r["building_id"]].append((r, g))

PAL = dict(
  red=[(128, 82, 66), (112, 70, 58), (142, 96, 78), (104, 68, 58), (150, 108, 90), (124, 86, 72)],
  tan=[(196, 168, 130), (184, 154, 118), (206, 182, 148), (172, 140, 106), (190, 160, 128), (160, 126, 96)],
  lime=[(214, 200, 172), (204, 188, 160), (222, 210, 186), (196, 184, 160), (210, 192, 158), (188, 172, 146)],
  conc=[(186, 180, 168), (168, 164, 156), (198, 192, 180), (150, 148, 144), (206, 198, 182)],
  paint=[(210, 202, 188), (168, 156, 144), (130, 128, 128), (196, 176, 156), (112, 92, 84), (182, 190, 192)],
  glass=[(96, 124, 148), (74, 98, 122), (116, 142, 152), (62, 80, 98), (88, 116, 118), (136, 156, 170), (104, 130, 158), (70, 72, 78), (118, 104, 86)],
  dark=[(46, 46, 50), (58, 54, 52), (38, 42, 48), (70, 60, 54)])
def hx(c):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", c or ""); 
    if not m: return None
    v = m.group(1); c = [int(v[i:i+2], 16) for i in (0, 2, 4)]; l = sum(c)/3; sat = (max(c)-min(c))/max(max(c), 1)
    k = min(1, .27/max(sat, .01)); return tuple(int(l+(x-l)*k) for x in c)        # map tags use primaries; real facades do not
PUNCH, PIER, CURTAIN, RIBBON, GRID, BLANK, STEEL = range(7)
OVR = {   # recognisable towers of the photographed skyline: (style, layer, tint, bay, floor)
 "One New York Plaza": (GRID, CONCRETE, (196, 178, 150), 3.1, 3.9), "55 Water Street": (GRID, CONCRETE, (196, 190, 178), 3.0, 3.8),
 "One Liberty Plaza": (RIBBON, METAL, (34, 34, 38), 4.5, 4.1), "28 Liberty Street": (PIER, METAL, (170, 172, 172), 2.9, 3.9),
 "28 Liberty": (PIER, METAL, (170, 172, 172), 2.9, 3.9), "17 State Street": (CURTAIN, GLASS, (150, 172, 182), 1.6, 3.8),
 "8 Spruce Street": (RIBBON, METAL, (172, 174, 178), 2.4, 3.3), "Woolworth Building": (PIER, STONE, (222, 212, 188), 1.9, 3.9),
 "3 World Trade Center": (CURTAIN, GLASS, (122, 146, 162), 1.6, 4.1), "4 World Trade Center": (CURTAIN, GLASS, (146, 166, 180), 1.6, 4.1),
 "7 World Trade Center": (CURTAIN, GLASS, (132, 156, 176), 1.6, 4.0), "60 Wall Street": (PIER, STONE, (196, 184, 170), 2.4, 3.9),
 "One World Trade Center": (CURTAIN, GLASS, (118, 146, 168), 1.5, 4.1), "2 World Trade Center": (CURTAIN, GLASS, (120, 144, 164), 1.6, 4.1), "50 West Street": (CURTAIN, GLASS, (98, 120, 136), 1.7, 3.6), "19 Dutch": (CURTAIN, GLASS, (104, 126, 142), 1.6, 3.4),
 "161 Maiden Lane": (CURTAIN, GLASS, (132, 156, 172), 1.7, 3.4), "180 Maiden Lane": (CURTAIN, GLASS, (82, 116, 108), 1.6, 3.9), "One State Street Plaza": (CURTAIN, GLASS, (54, 62, 72), 1.6, 3.8), "Broad Financial Center": (CURTAIN, GLASS, (78, 104, 134), 1.6, 3.8),
 "100 Wall Street": (CURTAIN, GLASS, (78, 92, 104), 1.6, 3.7), "111 Wall Street": (CURTAIN, GLASS, (84, 102, 112), 1.7, 3.8), "Jenga Building": (CURTAIN, GLASS, (132, 148, 158), 2.0, 4.0), "M Social Hotel New York Downtown": (CURTAIN, GLASS, (44, 48, 56), 1.6, 3.3),
 "Link Apartments 8 Carlisle": (CURTAIN, GLASS, (112, 134, 150), 1.7, 3.2), "Millennium Point": (CURTAIN, GLASS, (104, 116, 122), 1.7, 3.5), "Barclay Tower": (GRID, BRICK, (176, 142, 112), 2.8, 3.2), "77 Water Street": (RIBBON, METAL, (150, 156, 158), 3.0, 3.8),
 "Marine Midland Building": (STEEL, METAL, (30, 30, 34), 2.7, 4.1), "125 Broad Street": (GRID, CONCRETE, (184, 176, 160), 2.9, 3.8), "Goldman Sachs Building": (GRID, CONCRETE, (142, 112, 88), 3.0, 4.0), "33 Thomas Street": (BLANK, STONE, (162, 134, 118), 6.0, 5.5),
 "The Trump Building": (PIER, STONE, (206, 192, 164), 2.1, 3.8), "American International Building": (PIER, BROWN, (176, 146, 112), 2.0, 3.7), "375 Pearl": (RIBBON, CONCRETE, (206, 200, 186), 3.0, 4.6), "Wall Street Plaza": (RIBBON, METAL, (190, 194, 196), 3.0, 3.9),
 "Tribeca Tower": (CURTAIN, GLASS, (76, 92, 108), 1.7, 3.1), "DoubleTree by Hilton": (CURTAIN, GLASS, (110, 130, 142), 1.7, 3.1), "The Visionaire": (CURTAIN, GLASS, (108, 130, 126), 1.7, 3.2), "185 Broadway": (CURTAIN, GLASS, (70, 84, 96), 1.6, 3.4),
 "Empire State Building": (PIER, STONE, (198, 188, 168), 2.0, 3.8), "Chrysler Building": (PIER, BRICK, (196, 192, 184), 2.1, 3.7), "MetLife Building": (GRID, CONCRETE, (186, 176, 158), 2.6, 3.9), "Seagram Building": (STEEL, METAL, (52, 38, 26), 1.5, 3.9), "Lever House": (CURTAIN, GLASS, (96, 142, 132), 1.5, 3.8),
 "432 Park Avenue": (GRID, CONCRETE, (216, 212, 204), 4.7, 4.7), "One Vanderbilt": (CURTAIN, GLASS, (150, 166, 174), 1.6, 4.4), "Bank of America Tower": (CURTAIN, GLASS, (136, 160, 172), 1.5, 4.2), "Central Park Tower": (CURTAIN, GLASS, (132, 152, 168), 1.5, 4.2), "One57": (CURTAIN, GLASS, (76, 108, 148), 1.5, 3.9), "111 West 57th Street": (PIER, STONE, (190, 176, 150), 1.8, 4.2),
 "Citigroup Center": (RIBBON, METAL, (198, 202, 206), 3.0, 3.9), "601 Lexington Avenue": (RIBBON, METAL, (198, 202, 206), 3.0, 3.9), "30 Rockefeller Plaza": (PIER, STONE, (204, 192, 168), 2.2, 3.8), "Comcast Building": (PIER, STONE, (204, 192, 168), 2.2, 3.8), "Flatiron Building": (PUNCH, STONE, (196, 180, 152), 2.2, 3.9), "Hearst Tower": (CURTAIN, GLASS, (118, 136, 146), 3.0, 4.0),
 "The New York Times Building": (RIBBON, METAL, (196, 198, 196), 1.5, 4.0), "United Nations Secretariat Building": (CURTAIN, GLASS, (96, 134, 132), 1.3, 3.7), "Metropolitan Life Insurance Company Tower": (PUNCH, STONE, (222, 214, 196), 2.4, 3.9), "One Penn Plaza": (STEEL, METAL, (38, 38, 42), 1.6, 3.9), "Madison Square Garden": (PIER, CONCRETE, (178, 160, 134), 6.0, 6.0),
 "One Battery Park Plaza": (GRID, CONCRETE, (150, 128, 108), 2.6, 3.8), "200 Water Street": (RIBBON, BRICK, (150, 92, 70), 2.6, 3.0)}
WFC = re.compile(r"(Brookfield Place|World Financial Center|200 Liberty|225 Liberty|200 Vesey|250 Vesey)", re.I)

def style_of(r, h, area, seed, pos):
    """-> style, layer, tint, bay, floor, is_masonry"""
    rg = np.random.default_rng(seed); nm = name_of(r); mat = r["facade_material"]; c = hx(r["facade_color"])
    if nm in OVR: return (*OVR[nm], OVR[nm][1] in (BRICK, BROWN, STONE))
    if WFC.search(nm): return PUNCH, STONE, (176, 148, 120), 2.2, 3.9, False
    u = rg.random(); pick = lambda k: PAL[k][rg.integers(len(PAL[k]))]
    if mat == "glass": s = (CURTAIN, GLASS, pick("glass"), 1.6, 3.8, False)
    elif mat == "metal": s = (RIBBON, METAL, pick("dark"), 2.4, 3.8, False)
    elif mat == "brick": s = (PUNCH, BRICK, pick("red") if u < .42 else pick("tan") if u < .85 else pick("lime"), 2.7, 3.2, True)
    elif mat in ("stone",): s = (PIER if h > 60 else PUNCH, STONE, pick("lime"), 2.4, 3.7, True)
    elif mat in ("concrete", "plaster"): s = (GRID, CONCRETE, pick("conc"), 2.9, 3.5, False)
    elif pos is not None and pos[0] < -900 and h > 60 and u < .62: s = (CURTAIN, GLASS, pick("glass"), 1.7, 3.8, False)          # the Jersey waterfront is mostly glass
    elif h < 26:
        s = (PUNCH, BRICK, pick("red"), 2.5, 3.3, True) if u < .46 else (PUNCH, BROWN, pick("tan"), 2.5, 3.3, True) if u < .66 else (PUNCH, STONE, pick("lime"), 2.5, 3.5, True) if u < .8 else (PUNCH, PLASTER, pick("paint"), 2.6, 3.4, True) if u < .95 else (CURTAIN, GLASS, pick("glass"), 1.8, 3.8, False)
        if area > 1600 and u > .6: s = (GRID, CONCRETE, pick("conc"), 4.2, 4.2, False)
    elif h < 75:
        s = (PUNCH, BRICK, pick("red"), 2.8, 3.1, True) if u < .34 else (PUNCH, BROWN, pick("tan"), 2.7, 3.2, True) if u < .56 else (PUNCH, STONE, pick("lime"), 2.6, 3.6, True) if u < .72 else (GRID, CONCRETE, pick("conc"), 3.0, 3.4, False) if u < .82 else (CURTAIN, GLASS, pick("glass"), 1.7, 3.7, False)
    elif h < 165:
        s = (PIER, STONE, pick("lime"), 2.3, 3.7, True) if u < .22 else (PIER, BROWN, pick("tan"), 2.4, 3.6, True) if u < .36 else (PUNCH, BRICK, pick("red"), 2.7, 3.1, True) if u < .48 else (GRID, CONCRETE, pick("conc"), 3.0, 3.7, False) if u < .58 else (RIBBON, CONCRETE, pick("conc"), 3.2, 3.8, False) if u < .64 else (STEEL, METAL, pick("dark"), 2.6, 3.9, False) if u < .72 else (CURTAIN, GLASS, pick("glass"), 1.6, 3.8, False)
    else:
        s = (PIER, STONE, pick("lime"), 2.2, 3.8, True) if u < .24 else (GRID, CONCRETE, pick("conc"), 2.9, 3.8, False) if u < .34 else (STEEL, METAL, pick("dark"), 2.4, 3.9, False) if u < .46 else (CURTAIN, GLASS, pick("glass"), 1.6, 3.9, False)
    if c and max(c) > 30:
        c = tuple(int(.8*v+.2*w) for v, w in zip(c, s[2])); s = s[:2] + (c,) + s[3:]
    f = rg.uniform(.93, 1.06); return s[:2] + (tuple(int(min(255, v*f)) for v in s[2]), s[3]*rg.uniform(.92, 1.12), s[4]*rg.uniform(.96, 1.06), s[5])

def height_of(r, g):
    if r["height"]: return float(r["height"])
    if r["num_floors"]: return r["num_floors"]*3.4 + 1
    return None

def volumes(i, near):
    """Explode one building into prisms: (poly, y0, y1, roof_shape, roof_h, row, is_top)"""
    r, g = B[i], BG[i]; h = height_of(r, g); out = []
    ps = parts.get(r["id"]) if r["has_parts"] else None
    if ps:
        cov = 0
        for pr, pg in ps:
            ph = height_of(pr, pg) or h or 12; mh = float(pr["min_height"] or 0)
            if ph - mh < .4: continue
            rh = pr["roof_height"]; rs = pr["roof_shape"] or "flat"
            if not pr["facade_color"]: pr = dict(pr, facade_color=r["facade_color"])
            if not pr["facade_material"]: pr = dict(pr, facade_material=r["facade_material"])
            for q in polys(shapely.make_valid(pg)):
                if q.area > 1.5: out.append((q, mh, ph, rs, rh, dict(pr, names=r["names"])))
                if mh < 3: cov += q.area
        if cov < .5*g.area and h is None: h = 10
        if cov < .5*g.area and out: out += [(q, 0, min(h or 10, min(v[1] for v in out if v[1] > 3) if any(v[1] > 3 for v in out) else (h or 10)), "flat", None, r) for q in polys(shapely.make_valid(g))]
        if out: return out
    if h is None: h = 4.0 if g.area < 60 else 9.5
    return [(q, float(r["min_height"] or 0) if (r["min_height"] or 0) < h-1 else 0, h, r["roof_shape"] or "flat", r["roof_height"], r) for q in polys(shapely.make_valid(g)) if q.area > 6]

LEAN = .0
def walls(M, poly, y0, y1, st, seed, tree=None, vol=None, me=-1, blank_only=False, base=0.0, min_len=.25):
    """Extruded facade; walls hidden against a neighbour are dropped or turned into blank lot-line walls."""
    sty, lay, tint, bay, flr, _ = st; col = (*tint, 255); H = y1-y0
    if H < .05: return
    nf = max(1, round((y1-base)/flr)); fh = (y1-base)/nf; fh = min(fh, 7.9)
    for rg in rings(poly):
        a = rg; b = np.roll(rg, -1, 0); d = b-a; L = np.hypot(d[:, 0], d[:, 1])
        for k in range(len(a)):
            l = L[k]
            if l < min_len: continue
            n = np.array([d[k][1], -d[k][0]])/l; lo = y0; s = sty
            if tree is not None and l > 1.2:
                m = (a[k]+b[k])/2 + n*.9; pt = shapely.Point(*m); nb = 0
                for j in tree.query(pt):
                    if j != me and vol[j][1] <= y0+.5 and vol[j][0].contains(pt): nb = max(nb, vol[j][2])
                pi = shapely.Point(*((a[k]+b[k])/2 - n*.9)); pa, pb = shapely.Point(*a[k]), shapely.Point(*b[k])
                for j in tree.query(pi):                                   # overlapping map parts sharing this very wall: keep one copy
                    o = vol[j]
                    if j != me and o[1] <= y0+.5 and (o[2] > y1 or (o[2] == y1 and j < me) or o[2] > y0+1 and j < me) and o[0].contains(pi) and o[0].exterior.distance(pa) < .12 and o[0].exterior.distance(pb) < .12 and o[0].exterior.distance(shapely.Point(*m)) > .7: lo = max(lo, o[2])
                if lo >= y1-.3: continue
                if nb >= y1-.3: continue
                if nb > lo+1: lo = nb; s = BLANK if y1-nb < 13 and nb > 5 else sty          # only the strip just above a neighbour is a blind lot-line wall
            nb_ = max(1, round(l/bay)) if s in (CURTAIN, STEEL) or l > bay*.5 else 0
            if nb_ == 0 and s != CURTAIN: s = BLANK; nb_ = 1
            v0, v1 = (lo-base)/fh, (y1-base)/fh
            M.add([(a[k][0], STREET_Y+lo, a[k][1]), (b[k][0], STREET_Y+lo, b[k][1]), (b[k][0], STREET_Y+y1, b[k][1]), (a[k][0], STREET_Y+y1, a[k][1])],
                  (n[0], 0, n[1]), [(0, v0), (nb_, v0), (nb_, v1), (0, v1)], col, cus(lay, s, min(15.9, l/nb_), fh, seed), [[0, 1, 2], [0, 2, 3]])

def ring_strip(M, r0, y0, r1, y1, col, cu):
    """Connect two rings with equal vertex count."""
    for k in range(len(r0)):
        j = (k+1) % len(r0)
        if np.hypot(*(r0[j]-r0[k])) < .05 and np.hypot(*(r1[j]-r1[k])) < .05: continue
        q = np.array([(r0[k][0], y0, r0[k][1]), (r0[j][0], y0, r0[j][1]), (r1[j][0], y1, r1[j][1]), (r1[k][0], y1, r1[k][1])])
        n = np.cross(q[1]-q[0], q[3]-q[0]); n2 = np.cross(q[2]-q[1], q[3]-q[1]); n = n if np.dot(n, n) > np.dot(n2, n2) else n2; l = np.linalg.norm(n)
        if l < 1e-6: continue
        n = n/l; o = np.array([r0[j][1]-r0[k][1], 0, -(r0[j][0]-r0[k][0])]); t = np.linalg.norm(q[1]-q[0])
        if np.dot(n, o) < -1e-6 or (abs(np.dot(n, o)) < 1e-6 and n[1] < 0): n = -n
        M.add(q, n, [(0, 0), (t, 0), (t, abs(y1-y0)+.01), (0, abs(y1-y0)+.01)], col, cu, [[0, 1, 2], [0, 2, 3]])

ROOFC = {"pyramidal": (104, 142, 128), "dome": (112, 148, 134), "onion": (110, 142, 130)}
def shaped_roof(M, poly, y0, rh, shape, tint, lay, seed):
    r = rings(poly)[0]; c = np.array(poly.centroid.coords[0]); cu = cus(METAL, 15, 0, 0, seed); col = (*(ROOFC.get(shape, tint)), 255)
    prof = dict(pyramidal=[(0, 1), (1, .001)], dome=[(math.sin(t), max(.001, math.cos(t))) for t in np.linspace(0, math.pi/2, 7)], round=[(math.sin(t), max(.05, math.cos(t))) for t in np.linspace(0, math.pi/2, 6)],
                onion=[(0, 1), (.15, 1.12), (.35, 1.0), (.55, .62), (.75, .25), (1, .001)], mansard=[(0, 1), (.85, .84), (1, .5)], gambrel=[(0, 1), (.6, .7), (1, .1)]).get(shape, [(0, 1), (1, .08)])
    for (h0, s0), (h1, s1) in zip(prof[:-1], prof[1:]): ring_strip(M, c+(r-c)*s0, y0+h0*rh, c+(r-c)*s1, y0+h1*rh, col, cu)
    if prof[-1][1] > .02: M.cap(Polygon(c+(r-c)*prof[-1][1]), y0+prof[-1][0]*rh, col, cu)

def inset(p, d):
    q = p.buffer(-d, join_style="mitre", mitre_limit=2.5); q = max(polys(q), key=lambda a: a.area, default=None); return q if q is not None and q.area > 12 else None

def emit(vol, k, tree, M0, M1, props, lod1_tol=.5):
    poly, y0, y1, rs, rh, r, seed, st, top = vol[k]; sty, lay, tint, bay, flr, mason = st; area = poly.area; rg = np.random.default_rng(seed+k)
    shaped = rs not in ("flat", None) and (rs in ("pyramidal", "dome", "onion", "round", "mansard", "gambrel", "hipped", "gabled"))
    if shaped: rh = float(rh) if rh else min((y1-y0)*.6, math.sqrt(area)*.5); rh = min(rh, y1-y0); yw = y1-rh
    else: yw = y1
    wcol = (*tint, 255); base = 0.0 if y0 < 3 else 0.0
    if y0 > 2.5 and area > 6:                                                          # underside of whatever floats: arcades, archways, overhangs
        c = poly.representative_point()
        if not any(j != k and vol[j][1] < y0-.5 and vol[j][2] >= y0-.3 and vol[j][0].buffer(.3).contains(c) for j in tree.query(c)):
            for M in (M0, M1): M.cap(poly, STREET_Y+y0, (int(tint[0]*.8), int(tint[1]*.8), int(tint[2]*.8), 255), cus(CONCRETE, 15, 0, 0, seed), up=-1.0)
    tiers = [(poly, y0, yw)]
    if not r.get("building_id") and mason and yw > 62 and area > 320 and not shaped:      # 1916-zoning style setbacks
        p1 = inset(poly, math.sqrt(area)*.10)
        if p1 is not None:
            a = yw*rg.uniform(.52, .7); tiers = [(poly, y0, a)]; p2 = inset(p1, math.sqrt(area)*.11); b = yw*rg.uniform(.82, .92)
            if p2 is not None and yw > 95: tiers += [(p1, a, b), (p2, b, yw)]
            else: tiers += [(p1, a, yw)]
    roof_lay = (ROOF_LIGHT if rg.random() < .4 else ROOF_DARK); g = int(rg.uniform(120, 200)) if roof_lay == ROOF_LIGHT else int(rg.uniform(90, 150))
    rc = (g, int(g*.97), int(g*.93), 255); rcu = cus(roof_lay, 15, 0, 0, seed)
    for ti, (p, a, b) in enumerate(tiers):
        last = ti == len(tiers)-1; Y = STREET_Y+b
        walls(M0, p, a, b, st, seed, tree if ti == 0 else None, vol, k, base=base); walls(M1, p.simplify(lod1_tol), a, b, st, seed, tree if ti == 0 else None, vol, k, base=base, min_len=.6)
        if last and shaped:
            shaped_roof(M0, p, Y, rh, rs, tint, lay, seed); shaped_roof(M1, p.simplify(.6), Y, rh, rs, tint, lay, seed); continue
        M1.cap(p.simplify(lod1_tol), Y, rc, rcu)
        pi = inset(p, .35) if b > 5 and p.area > 30 else None
        ph = 1.0 if mason else .7
        if pi is not None and not p.interiors and b-a > 2.5:
            o = rings(p)[0]; i = rings(pi)[0]; cw = cus(lay if lay != GLASS else METAL, 15, 0, 0, seed)
            for q in [o]:
                for u, v in zip(q, np.roll(q, -1, 0)):
                    d = v-u; l = np.hypot(*d)
                    if l < .1: continue
                    M0.add([(u[0], Y, u[1]), (v[0], Y, v[1]), (v[0], Y+ph, v[1]), (u[0], Y+ph, u[1])], (d[1]/l, 0, -d[0]/l), [(0, 0), (l, 0), (l, ph), (0, ph)], wcol, cw, [[0, 1, 2], [0, 2, 3]])
            for u, v in zip(i, np.roll(i, -1, 0)):
                d = v-u; l = np.hypot(*d)
                if l < .1: continue
                M0.add([(u[0], Y, u[1]), (v[0], Y, v[1]), (v[0], Y+ph, v[1]), (u[0], Y+ph, u[1])], (-d[1]/l, 0, d[0]/l), [(0, 0), (l, 0), (l, ph), (0, ph)], wcol, cw, [[0, 1, 2], [0, 2, 3]])
            M0.cap(Polygon(o, [i]), Y+ph, wcol, cw); M0.cap(pi, Y, rc, rcu)
            if mason and b < 130 and p.area < 4000 and len(o) < 40:            # projecting cornice
                e = p.buffer(.55, join_style="mitre", mitre_limit=2)
                if e.geom_type == "Polygon" and not e.interiors:
                    eo = rings(e)[0]; cc = tuple(int(x*.92) for x in tint) + (255,)
                    for u, v in zip(eo, np.roll(eo, -1, 0)):
                        d = v-u; l = np.hypot(*d)
                        if l < 1.5: continue
                        n = np.array([d[1], -d[0]])/l; m = (u+v)/2+n*.6
                        if tree is not None and any(j != k and vol[j][2] > b-.5 and vol[j][0].contains(shapely.Point(*m)) for j in tree.query(shapely.Point(*m))): continue
                        M0.add([(u[0], Y-.1, u[1]), (v[0], Y-.1, v[1]), (v[0], Y+.45, v[1]), (u[0], Y+.45, u[1])], (n[0], 0, n[1]), [(0, 0), (l, 0), (l, .5), (0, .5)], cc, cw, [[0, 1, 2], [0, 2, 3]])
                        iu, iv = u-n*.55, v-n*.55
                        M0.add([(iu[0], Y+.45, iu[1]), (iv[0], Y+.45, iv[1]), (v[0], Y+.45, v[1]), (u[0], Y+.45, u[1])], (0, 1, 0), (0, 0), cc, cw, [[0, 1, 2], [0, 2, 3]])
                        M0.add([(iu[0], Y-.5, iu[1]), (iv[0], Y-.5, iv[1]), (v[0], Y-.1, v[1]), (u[0], Y-.1, u[1])], (n[0]*.6, -.8, n[1]*.6), (0, 0), cc, cw, [[0, 1, 2], [0, 2, 3]])
        else: M0.cap(p, Y, rc, rcu)
        if not last or not top: continue
        # ---- rooftop life
        ins = inset(p, 2.2)
        if ins is None or y1-y0 < 4: continue
        rr = ins.minimum_rotated_rectangle; co = np.array(rr.exterior.coords)[:4] if rr.geom_type == "Polygon" else None
        if co is None: continue
        ax = co[1]-co[0]; yaw = -math.atan2(ax[1], ax[0]); u = ax/(np.hypot(*ax)+1e-9); v = np.array([-u[1], u[0]]); c = np.array(ins.representative_point().coords[0])
        def rnd(pad):
            for _ in range(8):
                x0, z0, x1, z1 = ins.bounds; w = np.array([rg.uniform(x0, x1), rg.uniform(z0, z1)])
                if ins.contains(shapely.Point(*w).buffer(pad)): return w
        if b > 48 and area > 380:                                               # mechanical penthouse
            s = math.sqrt(area); w, d = s*rg.uniform(.34, .5), s*rg.uniform(.22, .36); hh = rg.uniform(4, 8.5); ctr = ins.centroid; c0 = np.array(ctr.coords[0])
            bx = shapely.affinity.rotate(shapely.box(c0[0]-w/2, c0[1]-d/2, c0[0]+w/2, c0[1]+d/2), -math.degrees(yaw), origin=ctr)
            if ins.buffer(1).contains(bx):
                mt = (BLANK, lay if lay != GLASS else METAL, tuple(int(x*.86) for x in tint), 3, 3.5, False)
                for M in (M0, M1): walls(M, bx, b, b+hh, mt, seed); M.cap(bx, Y+hh, rc, rcu)
                for _ in range(rg.integers(1, 4)):
                    w2 = c0+u*rg.uniform(-w*.35, w*.35)+v*rg.uniform(-d*.3, d*.3); props["ac"].append((w2[0], Y+hh, w2[1], yaw, rg.uniform(1, 1.7)))
                if b > 130 and rg.random() < .6: props["antenna"].append((c0[0], Y+hh, c0[1], yaw, rg.uniform(.7, 1.6)))
        elif area > 70:                                                         # stair bulkhead
            w2 = rnd(1.8)
            if w2 is not None: M0.box((w2[0], Y+1.35, w2[1]), (3.0, 2.7, 2.4), tuple(int(x*.95) for x in tint)+(255,), cus(lay if lay != GLASS else CONCRETE, 15, 0, 0, seed), yaw=yaw)
        if mason and 17 < b < 150 and area > 130 and rg.random() < .46:
            w2 = rnd(2.4)
            if w2 is not None: props["tank"].append((w2[0], Y, w2[1], rg.uniform(0, 6), rg.uniform(.85, 1.25)))
        for _ in range(int(min(9, area/170*rg.uniform(.4, 1.3)))):
            w2 = rnd(1.5)
            if w2 is not None: props["ac" if rg.random() < .55 else "vent" if rg.random() < .7 else "duct"].append((w2[0], Y, w2[1], yaw+(math.pi/2 if rg.random() < .5 else 0), rg.uniform(.7, 1.25)))
    # fire escapes on walk-up tenements
    if mason and sty == PUNCH and 11 < y1 < 27 and y0 < 1 and 60 < area < 700 and poly.centroid.x > -400:
        rs_ = rings(poly)[0]; d = np.roll(rs_, -1, 0)-rs_; L = np.hypot(d[:, 0], d[:, 1])
        for q in np.argsort(-L)[:4]:
            l = L[q]; n = np.array([d[q][1], -d[q][0]])/l; m = rs_[q]+d[q]/2
            if 5 < l < 14 and road.intersects(shapely.LineString([m, m+n*9])) and rg.random() < .7:
                nf = max(1, round(y1/flr)); props["fire_escape"].append((m[0]+n[0]*.02, STREET_Y, m[1]+n[1]*.02, math.atan2(-n[0], -n[1]), y1/nf, nf)); break

road = geo["road"]; THRU = geo["through"]; shapely.prepare(THRU)
def seed_of(s): return int(hashlib.md5(s.encode()).hexdigest()[:7], 16)
SKIP_NAMES = ("One World Trade Center", "Brooklyn Bridge", "Manhattan Bridge")
DRY = shapely.union_all([geo["land"], geo["pier"]]).buffer(2); shapely.prepare(DRY)
def prepare():
    dv, cv = [], []
    for i, r in enumerate(B):
        if r["is_underground"] or r["class"] in ("bridge_structure",) or name_of(r) in SKIP_NAMES: continue
        g = BG[i]; c = g.centroid
        if not (CTX[0] < c.x < CTX[2] and CTX[1] < c.y < CTX[3]): continue
        if not DRY.intersects(g): continue                                       # mapped over open water
        (dv if DIST[0] < c.x < DIST[2] and DIST[1] < c.y < DIST[3] else cv).append(i)
    return dv, cv

def district(dv):
    vol = []
    for i in dv:
        vs = volumes(i, True)
        if not vs: continue
        r = B[i]; area = BG[i].area; mh = max(v[2] for v in vs); sd = seed_of(r["id"]); tops = max(v[2] for v in vs)
        st0 = style_of(r, mh, area, sd, None)
        for (p, a, b, rs, rh, rr) in vs:
            st = style_of(rr, mh, area, sd, None) if rr["facade_color"] or rr["facade_material"] else st0
            if r["class"] == "roof": a = max(a, b-.6)
            top = b > .55*tops and (len(vs) < 3 or p.area > 90)
            if a < 5 and THRU.intersects(p):                                          # the street passes through: an archway with the building on top
                lo, hi = p.difference(THRU).buffer(0), p.intersection(THRU).buffer(0); k0 = len(vol)
                vol += [(q, a, b, rs if len(polys(lo)) == 1 else "flat", rh, rr, sd, st, top) for q in polys(lo) if q.area > 3]
                if b > 7.5: vol += [(q, 5.6, b, "flat", None, rr, sd, st, False) for q in polys(hi) if q.area > 1]
                continue
            vol.append((p, a, b, rs, rh, rr, sd, st, top))
    return vol

VOL = TREE = None
def job(a):
    (ci, cj), ks = a; M0, M1, pr = MB(), MB(), collections.defaultdict(list)
    for k in ks:
        try: emit(VOL, k, TREE, M0, M1, pr)
        except (ValueError, shapely.errors.GEOSException, IndexError) as e: print("skip", k, e)
    o = ((ci+.5)*CHUNK, 0, (cj+.5)*CHUNK)
    return ci, cj, M0.save(f"{OUT}/mesh/bld0_{ci}_{cj}.bin", o), M1.save(f"{OUT}/mesh/bld1_{ci}_{cj}.bin", o), {k: [[round(float(x), 2) for x in q] for q in v] for k, v in pr.items()}

CT = TILE; DIN = box(*DIST)
def inside(c): return min(max(c.x, DIST[0]+1), DIST[2]-1), min(max(c.y, DIST[1]+1), DIST[3]-1)          # a building across the edge belongs to the last block of the district
def ctxjob(a):
    (ci, cj, near), ids = a; M = MB(); vol = []
    for i in ids:
        r, g = B[i], BG[i]; c = np.array(g.centroid.coords[0]); dist = 3400.0 if near else 1500+g.distance(DIN); sd = seed_of(r["id"])
        h = max([height_of(pr, pg) or 0 for pr, pg in parts.get(r["id"], ())] if r["has_parts"] else [0]) or height_of(r, g) or 9.0; st = style_of(r, h, g.area, sd, None if near else c)
        tall = h > (42 if near else 60 if dist < 4500 else 90) and dist < 11500
        if not tall and (g.area < 45 + max(0, dist-4000)*.035 or (h < 7 and dist > 5000)): continue
        if tall:
            vs = volumes(i, False)
            for (p, a, b, rs, rh, rr) in vs:
                if p.area < 20 and b < 200: continue
                s2 = style_of(rr, h, g.area, sd, None) if rr["facade_color"] or rr["facade_material"] else st; q = p.simplify(1.0)
                sh = rs in ("pyramidal", "dome", "onion", "round"); rh = (float(rh) if rh else min((b-a)*.6, math.sqrt(p.area)*.5)) if sh else 0; rh = min(rh, b-a)
                if not r["has_parts"] and s2[5] and h > 100:
                    p1 = inset(q, math.sqrt(q.area)*.12)
                    if p1 is not None: walls(M, q, a, b*.62, s2, sd); M.cap(q, STREET_Y+b*.62, (130, 126, 120, 255), cus(ROOF_LIGHT, 15, 0, 0, sd)); walls(M, p1, b*.62, b, s2, sd); M.cap(p1, STREET_Y+b, (130, 126, 120, 255), cus(ROOF_LIGHT, 15, 0, 0, sd)); continue
                walls(M, q, a, b-rh, s2, sd)
                if sh: shaped_roof(M, q, STREET_Y+b-rh, rh, rs, s2[2], s2[1], sd)
                else: M.cap(q, STREET_Y+b, (130, 126, 120, 255), cus(ROOF_LIGHT, 15, 0, 0, sd))
            continue
        vol.append([g, h, st, sd, dist])
    # merge adjoining low buildings of similar height into terraces: far fewer walls, same skyline
    if vol:
        t = STRtree([v[0] for v in vol]); used = [False]*len(vol)
        for k in np.argsort([-v[0].area for v in vol]):
            if used[k]: continue
            g, h, st, sd, dist = vol[k]; used[k] = True; hs = [h*g.area]; ar = g.area
            if dist > 3200:
                lim = 700 if dist < 6500 else 2200
                grp = [g]
                for j in t.query(g.buffer(1.0)):
                    if not used[j] and abs(vol[j][1]-h) < (2.5 if dist < 6500 else 5) and ar < lim and vol[j][0].distance(g) < .8: used[j] = True; grp.append(vol[j][0]); ar += vol[j][0].area; hs.append(vol[j][1]*vol[j][0].area)
                if len(grp) > 1: g = shapely.unary_union([x.buffer(.5, join_style="mitre") for x in grp]); h = sum(hs)/ar
            for p in polys(g):
                if dist > 6500: q = p.minimum_rotated_rectangle; f = math.sqrt(max(.3, min(1, p.area/max(1, q.area)))); q = shapely.affinity.scale(q, f, f)
                else: q = p.simplify(1.2 if dist < 4000 else 2.5)
                if q.geom_type != "Polygon" or q.area < 20: continue
                q = Polygon(q.exterior) if dist > 4500 else q
                walls(M, q, 0, h, st, sd, min_len=1.0); gg = 105+sd % 75; M.cap(q, STREET_Y+h, (gg, int(gg*.96), int(gg*.91), 255), cus(ROOF_LIGHT if sd & 1 else ROOF_DARK, 15, 0, 0, sd))
    return ci, cj, M.save(f"{OUT}/mesh/{'bldt' if near else 'far'}_{ci}_{cj}.bin", ((ci+.5)*CT, 0, (cj+.5)*CT))

if __name__ == "__main__":
    import glob, os
    for f in glob.glob(f"{OUT}/mesh/bld*") + glob.glob(f"{OUT}/mesh/far_*"): os.remove(f)
    dv, cv = prepare(); VOL = district(dv); TREE = STRtree([v[0] for v in VOL]); by = collections.defaultdict(list)
    for k, v in enumerate(VOL): c = v[0].centroid; by[chunk_of(*inside(c))].append(k)
    ct = collections.defaultdict(list)
    for i in cv: c = BG[i].centroid; ct[int(c.x//CT), int(c.y//CT), 0].append(i)
    for i in dv: x, y = inside(BG[i].centroid); ct[int(x//CT), int(y//CT), 1].append(i)
    print("district buildings", len(dv), "volumes", len(VOL), "context", len(cv), "tiles", len(ct), flush=True)
    props = collections.defaultdict(list); n0 = n1 = nf = 0
    with Pool(4) as p:
        R2 = p.imap_unordered(ctxjob, sorted(ct.items(), key=lambda a: -len(a[1]))); 
        for ci, cj, a, b, pr in p.imap_unordered(job, sorted(by.items(), key=lambda a: -len(a[1]))):
            n0 += a; n1 += b
            for k, v in pr.items(): props[k] += v
        for ci, cj, a in R2: nf += a
    json.dump(props, open(f"{OUT}/roofprops.json", "w"), separators=(",", ":"), default=lambda v: v.item())
    pickle.dump([(v[0], v[1], v[2]) for v in VOL], open(f"{OUT}/vol.pkl", "wb"))
    pickle.dump([(BG[i], height_of(B[i], BG[i]) or 9.0) for i in cv], open(f"{OUT}/ctxvol.pkl", "wb"))
    print("tris LOD0", n0, "LOD1", n1, "far", nf, {k: len(v) for k, v in props.items()})

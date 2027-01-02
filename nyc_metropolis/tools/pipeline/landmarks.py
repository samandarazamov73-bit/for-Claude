"""Dedicated geometry: One WTC, the East River suspension bridges, Queensboro, construction sites."""
import sys, pickle
from common import *
OUT = sys.argv[1]; geo = pickle.load(open(f"{OUT}/geo.pkl", "rb")); road = geo["road"].buffer(1.5); shapely.prepare(road); land = geo["land"]; shapely.prepare(land)
Y = STREET_Y; GRANITE = (186, 168, 142, 255); CABLE = (122, 118, 110, 255); BLUE = (98, 122, 138, 255); CU_ST = cus(STONE); CU_M = cus(METAL); CU_C = cus(CONCRETE)

def one_wtc():
    M = MB(); R = np.array([[70.3, -1068.7], [12.0, -1098.8], [-17.8, -1041.0], [40.5, -1011.0]]); c = R.mean(0); e = (R[0]-R[1]); e /= np.hypot(*e); s = 61.5/2; n = np.array([-e[1], e[0]])
    base = [c+e*a*s+n*b*s for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]; mid = [(base[i]+base[(i+1) % 4])/2 for i in range(4)]
    P = lambda q, y: np.array([q[0], Y+y, q[1]]); G = (132, 158, 178, 255); gc = lambda sd: cus(GLASS, 2, 1.52, 4.1, sd); H0, H1 = 56.0, 417.0
    def face(q, col, cu, bay, fl):
        q = np.array(q); n_ = np.cross(q[1]-q[0], q[-1]-q[0]); n_ /= np.linalg.norm(n_); m = q.mean(0)-np.array([c[0], q.mean(0)[1], c[1]]); n_ = n_ if n_ @ m > 0 else -n_
        u = np.cross([0, 1, 0], n_); u /= np.linalg.norm(u); uv = np.column_stack([(q-q[0]) @ u/bay, (q[:, 1]-Y)/fl]); M.add(q, n_, uv, col, cu, [[0, 1, 2]] if len(q) == 3 else [[0, 1, 2], [0, 2, 3]])
    for i in range(4):
        j = (i+1) % 4
        face([P(base[i], 0), P(base[j], 0), P(base[j], H0), P(base[i], H0)], (158, 172, 184, 255), cus(GLASS, 2, 1.0, 7.9, 40), 1.0, 7.9)
        face([P(base[i], H0), P(base[j], H0), P(mid[i], H1)], G, gc(41+i), 1.52, 4.1)
        face([P(mid[i], H1), P(mid[(i-1) % 4], H1), P(base[i], H0)], (118, 146, 168, 255), gc(51+i), 1.52, 4.1)
    top = Polygon(mid); M.cap(top, Y+H1-3, (120, 122, 126, 255), cus(ROOF_LIGHT))
    for i in range(4): a, b = mid[i], mid[(i+1) % 4]; M.beam(P(a, H1), P(b, H1), 1.0, 2.0, (196, 204, 210, 255), CU_M)
    C = (c[0], Y, c[1]); W = (206, 210, 214, 255)
    M.lathe(C, [(17, 414), (17, 421), (16, 421), (16, 424), (19, 424), (19, 428), (12, 428), (12, 433), (5, 433)], 32, (150, 156, 162, 255), CU_M)
    M.lathe(C, [(3.4, 430), (2.6, 470), (2.6, 472), (1.9, 472), (1.5, 505), (1.5, 507), (.9, 507), (.35, 541.3)], 10, W, CU_M)
    for y in range(440, 535, 9): M.lathe(C, [(3.6-(y-440)*.022, y), (3.9-(y-440)*.022, y+.6), (3.6-(y-440)*.022, y+1.2)], 10, (170, 176, 182, 255), CU_M)
    for k in range(8): a = k*math.pi/4; M.beam((C[0]+18*math.cos(a), Y+428, C[2]+18*math.sin(a)), (C[0]+2*math.cos(a), Y+468, C[2]+2*math.sin(a)), .28, .28, W, CU_M)
    M.save(f"{OUT}/mesh/lm_owtc.bin", (C[0], 0, C[2])); print("One WTC", M.tris())

def arch(w, y0, ys, yt, n=7):
    """pointed gothic opening: width w, sill y0, spring ys, apex yt"""
    L = [(-w/2*math.cos(a)**.9 if a < math.pi/2-1e-6 else 0, ys+(yt-ys)*math.sin(a)) for a in np.linspace(0, math.pi/2, n)]
    return [(-w/2, y0)]+L+[(-x, y) for x, y in L[-2::-1]]+[(w/2, y0)]

def extrude_face(M, B, t, poly, th, col, cu):
    """poly in (offset, y) plane, extruded +-th/2 along the bridge axis"""
    v, tr = triangulate(poly); ax = np.array([B.d[0], 0, B.d[1]])
    for sg in (-1, 1):
        p = np.array([B.P(t+sg*th/2, o, y) for o, y in v]); M.add(p, ax*sg, v, col, cu, tr)
    for rg in rings(poly):
        for u, w in zip(rg, np.roll(rg, -1, 0)):
            d = w-u; l = np.hypot(*d)
            if l < 1e-3: continue
            n = d[1]/l, -d[0]/l; nn = np.array([B.n[0]*n[0], n[1], B.n[1]*n[0]])
            M.add([B.P(t-th/2, *u), B.P(t-th/2, *w), B.P(t+th/2, *w), B.P(t+th/2, *u)], nn, [(0, 0), (l, 0), (l, th), (0, th)], col, cu, [[0, 1, 2], [0, 2, 3]])

def cable_y(B, t, top, sag, anchor):
    """main cable height along the bridge"""
    if 0 <= t <= B.L: u = 2*t/B.L-1; return sag+(top-sag)*u*u
    u = -t/anchor[0] if t < 0 else (t-B.L)/anchor[1]; ya = B.y(t if False else (-anchor[0] if t < 0 else B.L+anchor[1]))+1.0
    return top+(ya-top)*u-9.0*math.sin(math.pi*min(1, u))*.9

def deck(M, B, s0, s1, depth, col, cu, step=12.0, asphalt=(118, 116, 112, 255)):
    t = np.arange(s0, s1+step, step); t[-1] = s1; w = B.w/2
    for a, b in zip(t[:-1], t[1:]):
        ya, yb = B.y(a), B.y(b); L = b-a
        M.add([B.P(a, -w, ya), B.P(b, -w, yb), B.P(b, w, yb), B.P(a, w, ya)], (0, 1, 0), [(0, 0), (L, 0), (L, 2*w), (0, 2*w)], asphalt, cus(CONCRETE), [[0, 1, 2], [0, 2, 3]])
        M.add([B.P(a, -w, ya-depth), B.P(b, -w, yb-depth), B.P(b, w, yb-depth), B.P(a, w, ya-depth)], (0, -1, 0), [(0, 0), (L, 0), (L, 2*w), (0, 2*w)], col, cu, [[0, 1, 2], [0, 2, 3]])
        for sg in (-1, 1): M.add([B.P(a, sg*w, ya-depth), B.P(b, sg*w, yb-depth), B.P(b, sg*w, yb+.3), B.P(a, sg*w, ya+.3)], (B.n[0]*sg, 0, B.n[1]*sg), [(0, 0), (L, 0), (L, depth), (0, depth)], col, cu, [[0, 1, 2], [0, 2, 3]])

def truss(M, B, s0, s1, off, hb, ht, step, w, col):
    t = np.arange(s0, s1+.01, step)
    for i, (a, b) in enumerate(zip(t[:-1], t[1:])):
        ya, yb = B.y(a), B.y(b)
        for h in (hb, ht): M.beam(B.P(a, off, ya+h), B.P(b, off, yb+h), w, w, col, CU_M)
        M.beam(B.P(a, off, ya+hb), B.P(a, off, ya+ht), w*.7, w*.7, col, CU_M); M.beam(B.P(a, off, ya+(hb if i % 2 else ht)), B.P(b, off, yb+(ht if i % 2 else hb)), w*.6, w*.6, col, CU_M)

def approach(M, B, s0, s1, col, cu, arches=True):
    t = s0+10
    while t < s1-6:
        y = B.y(t); c = B.xz(t)
        if y-Y > 4.2:
            for o in np.linspace(-B.w/2+1.6, B.w/2-1.6, 4):
                q = B.xz(t, o)
                if not road.contains(shapely.Point(*q)) and land.contains(shapely.Point(*q)): M.box((q[0], (Y+y-1.6)/2, q[1]), (2.6, y-1.6-Y, 2.6), col, cu, yaw=-math.atan2(B.d[1], B.d[0]))
            if arches:
                for sg in (-1, 1):       # shallow masonry spandrel
                    P = [(t-9.5, y-1.6), (t+9.5, B.y(t+9.5)-1.6), (t+1.6, y-min(7, (y-Y)*.5)), (t-1.6, y-min(7, (y-Y)*.5))]; q = [B.P(a, sg*(B.w/2-.3), h) for a, h in P]
                    M.add(q, (B.n[0]*sg, 0, B.n[1]*sg), P, col, cu, [[0, 1, 2], [0, 2, 3]])
        t += 19
def save(M, name, B):
    c = B.xz(B.L/2); M.save(f"{OUT}/mesh/{name}.bin", (c[0], 0, c[1])); print(name, M.tris())

def brooklyn():
    B = BROOKLYN; M = MB(); D = MB(); top = 84.3; yaw = -math.atan2(B.d[1], B.d[0])
    for t in (0, B.L):
        yd = B.y(t); body = Polygon([(-21.5, -2), (21.5, -2), (20.6, yd-3), (18.6, yd-2), (18, 79), (-18, 79), (-18.6, yd-2), (-20.6, yd-3)], [[(x+c, y) for x, y in arch(10.2, yd-1.2, yd+19, yd+33.5)] for c in (-8.6, 8.6)])
        extrude_face(M, B, t, body, 13.5, GRANITE, CU_ST)
        q = B.P(t, 0, 0); M.box((q[0], 2, q[2]), (19, 9, 46), (150, 138, 122, 255), CU_ST, yaw=yaw)
        for o in (-17, 0, 17):                                       # buttresses
            for sg in (-1, 1): p = B.P(t+sg*7.4, o, 0); M.box((p[0], 39.5, p[2]), (1.9, 76, 3.4 if o else 4.4), GRANITE, CU_ST, yaw=yaw)
        for y, h, a, b in ((yd-3.2, 1.3, 15.5, 42), (77.4, 1.2, 15.4, 38), (79.4, 2.6, 16.6, 39.5), (82.4, 1.9, 14.6, 37.2)): M.box((q[0], y+h/2, q[2]), (a, h, b), (196, 178, 150, 255), CU_ST, yaw=yaw, bottom=True)
    deck(M, B, B.s0, B.s1, 1.5, (128, 104, 84, 255), CU_M)
    an = (283, 283); off = (-12.4, -4.2, 4.2, 12.4)
    for o in off:
        ts = np.concatenate([np.linspace(-an[0], 0, 14)[:-1], np.linspace(0, B.L, 33), np.linspace(B.L, B.L+an[1], 14)[1:]])
        M.tube([B.P(t, o, cable_y(B, t, top-1, B.y(B.L/2)+2.2, an)) for t in ts], .42, 6, CABLE, CU_M)
        for t in np.arange(-an[0]+12, B.L+an[1]-8, 9.0):
            y0, y1 = B.y(t)+.5, cable_y(B, t, top-1, B.y(B.L/2)+2.2, an)
            if y1-y0 > 1 and min(abs(t), abs(t-B.L)) > 8: D.beam(B.P(t, o, y0), B.P(t, o, y1), .11, .11, CABLE, CU_M)
        for T in (0, B.L):                                          # the signature diagonal stays
            for sg in (-1, 1):
                for k in range(1, 14): D.beam(B.P(T, o, top-2.5-k*.3), B.P(T+sg*k*9.0, o, B.y(T+sg*k*9.0)+.6), .11, .11, CABLE, CU_M)
    for o in (-13, -4.6, 4.6, 13): truss(D, B, -an[0], B.L+an[1], o, .2, 3.6, 9.0, .26, (132, 104, 80, 255))
    for a in np.arange(-an[0]-120, B.L+an[1]+60, 12.0):             # elevated wooden promenade
        M.add([B.P(a, -2.4, B.y(a)+4.2), B.P(a+12, -2.4, B.y(a+12)+4.2), B.P(a+12, 2.4, B.y(a+12)+4.2), B.P(a, 2.4, B.y(a)+4.2)], (0, 1, 0), [(0, 0), (12, 0), (12, 4.8), (0, 4.8)], (176, 142, 104, 255), cus(WOOD), [[0, 1, 2], [0, 2, 3]])
        for o in (-2.4, 2.4): D.beam(B.P(a, o, B.y(a)+5.3), B.P(a+12, o, B.y(a+12)+5.3), .08, .08, CABLE, CU_M); D.beam(B.P(a, o, B.y(a)), B.P(a, o, B.y(a)+5.3), .14, .14, CABLE, CU_M)
    for t in (-an[0], B.L+an[1]):
        q = B.P(t, 0, 0); h = B.y(t)-1.2; M.box((q[0], h/2, q[2]), (34, h, 36), GRANITE, CU_ST, yaw=yaw); M.box((q[0], h+.1, q[2]), (35, 1.2, 37), (196, 178, 150, 255), CU_ST, yaw=yaw, bottom=True)
    approach(M, B, B.s0, -an[0]-18, GRANITE, CU_ST); approach(M, B, B.L+an[1]+18, B.s1, GRANITE, CU_ST)
    save(M, "lm_brooklyn", B); save(D, "lmd_brooklyn", B)

def steel_bridge(B, name, top, sag_gap, an, col, leg, offs, dt, trh, arched, detail=True, tower_w=36):
    M = MB(); D = MB(); yaw = -math.atan2(B.d[1], B.d[0])
    for t in (0, B.L):
        yd = B.y(t); q = B.P(t, 0, 0); M.box((q[0], 3, q[2]), (20, 12, tower_w+8), (158, 148, 134, 255), CU_ST, yaw=yaw)
        for o in leg:
            for sg in (-1, 1): M.beam(B.P(t+sg*2.0, o, 8), B.P(t+sg*.9, o, top), 1.5, 2.0, col, CU_M)
            for y in np.arange(12, top-6, 7.0): M.beam(B.P(t-1.7, o, y), B.P(t+1.7, o, y+7), .5, .8, col, CU_M); M.beam(B.P(t+1.7, o, y), B.P(t-1.7, o, y+7), .5, .8, col, CU_M)
            p = B.P(t, o, top); M.lathe((p[0], 0, p[2]), [(1.9, top-1), (2.2, top+1), (1.6, top+2), (1.3, top+3.4), (.1, top+5)], 8, col, CU_M)
        lo, hi = min(leg), max(leg)
        for y in (yd-5, yd+trh+4, top-9, top-2): M.beam(B.P(t, lo, y), B.P(t, hi, y), 3.0, 2.2, col, CU_M)
        if arched: extrude_face(M, B, t, Polygon([(lo, top-22), (hi, top-22), (hi, top-8), (lo, top-8)]).difference(shapely.affinity.scale(shapely.Point(0, top-22).buffer(1, quad_segs=8), (hi-lo)/2-4.5, 11)), 2.2, col, CU_M)
        for u, v in zip(leg[:-1], leg[1:]):
            for a, b in ((u, v), (v, u)): M.beam(B.P(t, a, yd+trh+5), B.P(t, b, top-22), .7, .9, col, CU_M); M.beam(B.P(t, a, 10), B.P(t, b, yd-6), .7, .9, col, CU_M)
    deck(M, B, B.s0, B.s1, 2.2, col, CU_M)
    for o in offs:
        ts = np.concatenate([np.linspace(-an[0], 0, 12)[:-1], np.linspace(0, B.L, 33), np.linspace(B.L, B.L+an[1], 12)[1:]]); M.tube([B.P(t, o, cable_y(B, t, top, B.y(B.L/2)+sag_gap, an)) for t in ts], .5, 6, col, CU_M)
        for t in np.arange(-an[0]+10, B.L+an[1]-6, dt):
            y0, y1 = B.y(t), cable_y(B, t, top, B.y(B.L/2)+sag_gap, an)
            if y1-y0 > 1 and min(abs(t), abs(t-B.L)) > 4: D.beam(B.P(t, o, y0), B.P(t, o, y1), .17, .17, col, CU_M)
        truss(D, B, -an[0], B.L+an[1], o, -2, trh, dt, .5, col)
    for t in (-an[0]-14, B.L+an[1]+14):
        q = B.P(t, 0, 0); h = B.y(t)-1.5; M.box((q[0], h/2, q[2]), (52, h, B.w+4), (188, 172, 148, 255), CU_ST, yaw=yaw)
    approach(M, B, B.s0, -an[0]-40, (150, 146, 138, 255), CU_C, False); approach(M, B, B.L+an[1]+40, B.s1, (150, 146, 138, 255), CU_C, False)
    save(M, "lm_"+name, B); save(D, "lmd_"+name, B)

def queensboro():
    """cantilever truss bridge: four towers with finials, trusses deep over the towers and shallow between them"""
    B = QUEENSBORO; M = MB(); D = MB(); col = (146, 132, 112, 255); T = [0.0, 361.0, 553.0, B.L]; ends = [-143.0]+T+[B.L+140]; W = 13.5; yaw = -math.atan2(B.d[1], B.d[0])
    deck(M, B, B.s0, B.s1, 2.6, col, CU_M)
    def th(t):
        for a, b in zip(ends[:-1], ends[1:]):
            if a <= t <= b: u = (t-a)/(b-a); ha, hb = (11 if a == ends[0] else 38), (11 if b == ends[-1] else 38); m = 13; return m+(ha-m)*max(0, 1-2*u)**1.5+(hb-m)*max(0, 2*u-1)**1.5
        return 11
    for o in (-W, W):
        for a, b in zip(ends[:-1], ends[1:]):
            n = max(6, int(round((b-a)/17/2))*2); t = np.linspace(a, b, n+1)
            for i, (p, q) in enumerate(zip(t[:-1], t[1:])):
                yp, yq = B.y(p), B.y(q); M.beam(B.P(p, o, yp+th(p)), B.P(q, o, yq+th(q)), 1.2, 1.4, col, CU_M); M.beam(B.P(p, o, yp-4.5), B.P(q, o, yq-4.5), 1.1, 1.3, col, CU_M)
                D.beam(B.P(p, o, yp-4.5), B.P(p, o, yp+th(p)), .8, .8, col, CU_M)
                u, v = (B.P(p, o, yp-4.5), B.P(q, o, yq+th(q))) if i % 2 else (B.P(p, o, yp+th(p)), B.P(q, o, yq-4.5)); M.beam(u, v, .8, .8, col, CU_M)
    for t in T:
        y = B.y(t); q = B.P(t, 0, 0); M.box((q[0], 17, q[2]), (12, 34, 2*W+9), (176, 160, 134, 255), CU_ST, yaw=yaw)
        for o in (-W, W): M.beam(B.P(t, o, 30), B.P(t, o, y+42), 2.6, 3.0, col, CU_M); p = B.P(t, o, 0); M.lathe((p[0], 0, p[2]), [(1.7, y+42), (1.9, y+43), (1.0, y+45), (.7, y+50), (.1, y+54)], 8, col, CU_M)
        for h in (y+12, y+26, y+38): M.beam(B.P(t, -W, h), B.P(t, W, h), 1.6, 2.0, col, CU_M)
        for a, b in ((-W, W), (W, -W)): M.beam(B.P(t, a, y+12), B.P(t, b, y+38), .7, .9, col, CU_M)
    approach(M, B, B.s0, ends[0]-4, (170, 156, 132, 255), CU_ST); approach(M, B, ends[-1]+4, B.s1, (150, 146, 138, 255), CU_C, False)
    save(M, "lm_queensboro", B); save(D, "lmd_queensboro", B)

if __name__ == "__main__":
    one_wtc(); brooklyn()
    steel_bridge(MANHATTAN, "manhattan", 102, 3, (221, 221), BLUE, (-17.5, -6.5, 6.5, 17.5), (-17.5, -6.5, 6.5, 17.5), 9.5, 7.5, True)
    steel_bridge(WILLIAMSBURG, "williamsburg", 102, 4, (182, 182), (142, 142, 146, 255), (-17, 17), (-17, 17), 16, 12, False)
    queensboro()

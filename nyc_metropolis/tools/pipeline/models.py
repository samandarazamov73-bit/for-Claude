"""Original prop / vehicle / vessel / people / tree models. Local space: +Y up, forward = -Z.
COLOR.a: 255 fixed colour | 0 instance paint | 64 second instance colour | 128 skin.  CUSTOM0 = roughness, metallic, emission/glass code, anim part.
emission code: 0 none, 40 window glass, 80 headlight, 120 tail light, 160 warm lamp, 200/210/220 signal red/amber/green, 240 beacon."""
import sys
from common import *
OUT = sys.argv[1]; PAINT, P2, SKIN = (230, 230, 230, 0), (230, 230, 230, 64), (230, 230, 230, 128); rng = np.random.default_rng(3)
def k(rough=.6, metal=0., em=0, part=0): return (int(rough*255), int(metal*255), em, part)
BODY, GL, TIRE, CHROME, DARKP = k(.28, .15), k(.05, .0, 40), k(.9), k(.25, .9), k(.6)
TINT, RUB, BLK, SIL = (30, 36, 42, 255), (22, 22, 24, 255), (30, 30, 32, 255), (178, 180, 184, 255)
def put(M, v, t, col, cu, ang=38):
    p, n, i = autosmooth(v, t, ang); M.add(p, n, (0, 0), col, cu, i)
def grid(M, rows, col, cu, caps=True, ang=38, closed=True):
    R = np.array(rows, float); a, b = R.shape[:2]; V = R.reshape(-1, 3); T = []
    for i in range(a-1):
        for j in range(b if closed else b-1): q = (j+1) % b; T += [[i*b+j, i*b+q, (i+1)*b+q], [i*b+j, (i+1)*b+q, (i+1)*b+j]]
    if caps:
        for r, s in ((0, -1), (a-1, 1)): T += [[r*b, r*b+j+1, r*b+j] if s < 0 else [r*b, r*b+j, r*b+j+1] for j in range(1, b-1)]
    T = np.array(T); c = V.mean(0); p = V[T]; n = np.cross(p[:, 1]-p[:, 0], p[:, 2]-p[:, 0]); # orient via volume sign
    if np.einsum("ij,ij->", p[:, 0]-c, n) < 0: T = T[:, ::-1]
    put(M, V, T, col, cu, ang)
def rrect(hw, y0, y1, z, r=.12, n=3):
    r = min(r, hw*.9, (y1-y0)*.49); P = []
    for cx, cy, a0 in ((hw-r, y1-r, 0), (-hw+r, y1-r, 1), (-hw+r, y0+r, 2), (hw-r, y0+r, 3)):
        for a in np.linspace(0, 1, n): t = (a0+a)*math.pi/2; P.append((cx+r*math.cos(t), cy+r*math.sin(t), z))
    return P
def wheel(M, x, z, r, w):
    a = np.linspace(0, 2*math.pi, 13)[:-1]; s = 1 if x > 0 else -1
    grid(M, [[(x-w/2*s, r+r*math.sin(t), z+r*math.cos(t)) for t in a], [(x+w/2*s, r+r*math.sin(t), z+r*math.cos(t)) for t in a]], RUB, TIRE, ang=50)
    grid(M, [[(x+(w/2+.005)*s, r+r*.62*math.sin(t), z+r*.62*math.cos(t)) for t in a], [(x+(w/2+.03)*s, r+r*.2*math.sin(t), z+r*.2*math.cos(t)) for t in a]], SIL, CHROME)
def car(L, W, H, hood, kind, taxi=False, lod=0):
    """kind sedan|suv|van. Lofted body + greenhouse."""
    M = MB(); w = W/2; f = -L/2; b = L/2; belt = H*.60 if kind != "sedan" else H*.62; n = 3 if lod == 0 else 2; g = .22
    hd = belt-.06 if kind != "van" else belt
    st = [(f, .80, g+.14, hd-.28), (f+.10, .90, g+.03, hd-.16), (f+.45, .97, g, hd-.07), (f+hood, 1., g, belt), (b-.9, 1., g, belt+.02), (b-.25, .97, g, belt-.02), (b-.05, .90, g+.05, belt-.10), (b, .82, g+.15, belt-.2)]
    if lod: st = [st[0], st[3], st[5], st[7]]
    grid(M, [rrect(w*q, y0, y1, z, .17, n) for z, q, y0, y1 in st], PAINT, BODY)
    c0, c1, c2, c3 = dict(sedan=(f+hood-.05, f+hood+.80, b-1.35, b-.55), suv=(f+hood-.05, f+hood+.70, b-.50, b-.12), van=(f+.42, f+1.25, b-.10, b-.04))[kind]; tw = .78 if kind != "van" else .9
    lo, hi = belt-.03, H
    bot = [(-w*.95, lo, c0), (w*.95, lo, c0), (w*.95, lo, c3), (-w*.95, lo, c3)]; topv = [(-w*tw, hi-.06, c1), (w*tw, hi-.06, c1), (w*tw, hi-.06, c2), (-w*tw, hi-.06, c2)]
    grid(M, [bot, topv], TINT if kind != "van" else TINT, GL, ang=20)
    grid(M, [rrect(w*tw, hi-.10, hi, c1-.03, .05, 2), rrect(w*tw*1.01, hi-.08, hi+.02, (c1+c2)/2, .05, 2), rrect(w*tw, hi-.10, hi, c2+.03, .05, 2)], PAINT, BODY)
    if lod == 0:
        for sx in (-1, 1):
            i0, i1 = (0, 3) if sx < 0 else (1, 2); B0, B1, T0, T1 = [np.array(q) for q in (bot[i0], bot[i1], topv[i0], topv[i1])]
            for u in ((0, .42, 1) if kind != "sedan" else (0, .46, 1)):
                a, t = B0+(B1-B0)*(u if u in (0, 1) else u*.98+.02), T0+(T1-T0)*u; M.beam(a, t, .09, .07, PAINT, BODY)
            if kind == "van": p0, p1 = B0+(B1-B0)*.42, B1; q0, q1 = T0+(T1-T0)*.42, T1; o = np.array([.012*sx, 0, 0]); M.quad(*( [p0+o, p1+o, q1+o, q0+o] if sx > 0 else [p1+o, p0+o, q0+o, q1+o]), PAINT, BODY)
            M.box((sx*(w+.09), belt+.06, c0+.32), (.18, .13, .10), PAINT, BODY)
            M.box((sx*w*.66, hd-.24, f+.045), (w*.42, .13, .09), (250, 248, 238, 255), k(.1, 0, 80)); M.box((sx*w*.70, belt-.22, b-.03), (w*.36, .15, .08), (190, 24, 22, 255), k(.2, 0, 120))
            for z in (f+L*.19, b-L*.20): 
                a = np.linspace(0, 2*math.pi, 13)[:-1]; R = H*.245
                grid(M, [[(sx*(w-.02), R+R*math.sin(t), z+R*math.cos(t)) for t in a], [(sx*(w+.008), R+R*math.sin(t), z+R*math.cos(t)) for t in a]], BLK, DARKP)
        M.box((0, g+.20, f+.02), (W*.5, .18, .07), BLK, DARKP); M.box((0, g+.16, b), (W*.72, .14, .06), BLK, DARKP); M.box((0, belt-.3, b+.01), (.34, .12, .03), (236, 214, 120, 255), DARKP)
        M.box((0, .2, 0), (W*.86, .14, L*.9), BLK, DARKP)
    for z in (f+L*.19, b-L*.20):
        for sx in (-1, 1): wheel(M, sx*(w-.10), z, H*.225, .21) if lod == 0 else M.box((sx*(w-.08), H*.2, z), (.2, H*.4, H*.4), RUB, TIRE)
    if taxi: M.box((0, H+.11, (c1+c2)/2-.1), (.62, .17, .2), (250, 244, 214, 255), k(.4, 0, 160)); M.box((0, H+.02, (c1+c2)/2-.1), (.7, .05, .28), BLK, DARKP)
    return M
def bus(lod=0):
    M = MB(); L, W, H = 12.2, 2.55, 3.15; w = W/2
    grid(M, [rrect(w*.95, .42, H-.1, -L/2, .2), rrect(w, .32, H, -L/2+.15, .16), rrect(w, .32, H, L/2-.12, .16), rrect(w*.96, .42, H-.06, L/2, .2)], (214, 218, 222, 255), BODY)
    for sx in (-1, 1):
        for a in range(7): M.box((sx*(w+.005), 1.98, -L/2+1.55+a*1.55), (.03, .98, 1.42), TINT, GL)
        M.box((sx*(w+.008), 1.17, 0), (.03, .24, L-.5), (26, 72, 158, 255), BODY); M.box((sx*(w+.006), .92, 0), (.03, .12, L-.5), (236, 176, 34, 255), BODY)
        M.box((sx*.86, .78, -L/2-.01), (.36, .2, .06), (250, 248, 238, 255), k(.1, 0, 80)); M.box((sx*.98, 1.1, L/2+.01), (.2, .5, .05), (190, 24, 22, 255), k(.2, 0, 120))
        for z in (-3.55, 3.1): wheel(M, sx*(w-.12), z, .49, .3); M.box((sx*(w+.002), .58, z), (.02, 1.0, 1.25), BLK, DARKP)
    for z in (-4.95, .55): M.box((w+.012, 1.5, z), (.03, 2.2, 1.15), TINT, GL)
    M.box((0, 1.78, -L/2-.01), (2.25, 1.35, .05), TINT, GL); M.box((0, 2.78, -L/2-.02), (1.8, .3, .05), (255, 160, 40, 255), k(.4, 0, 160)); M.box((0, 2.0, L/2+.01), (1.9, .8, .04), TINT, GL)
    for z, l in ((-2, 2.6), (3.4, 2.2)): M.box((0, H+.14, z), (1.7, .3, l), (186, 190, 194, 255), DARKP)
    return M
def truck(kind):
    M = MB(); L = dict(box=7.6, dump=7.4, mixer=8.0, fire=10.2)[kind]; w = 1.22; f = -L/2; cc = PAINT if kind != "fire" else (176, 22, 20, 255)
    grid(M, [rrect(w*.94, .55, 1.5, f, .15), rrect(w, .5, 1.62, f+.15, .15), rrect(w, .5, 1.62, f+2.0, .1)], cc, BODY)
    grid(M, [[(-w*.97, 1.6, f+.1), (w*.97, 1.6, f+.1), (w*.97, 1.6, f+2), (-w*.97, 1.6, f+2)], [(-w*.9, 2.5, f+.45), (w*.9, 2.5, f+.45), (w*.9, 2.5, f+2), (-w*.9, 2.5, f+2)]], TINT, GL, ang=20); M.box((0, 2.56, f+1.25), (w*1.84, .14, 1.6), cc, BODY)
    M.box((0, .62, .6), (1.5, .3, L-1.6), BLK, DARKP)
    if kind == "box": M.box((0, 2.05, (f+2.15+L/2)/2), (2.46, 2.55, L-2.15), (226, 226, 222, 255), k(.5)); M.box((0, 2.05, L/2+.01), (2.2, 2.3, .03), (160, 162, 166, 255), k(.4, .4)); [M.box((s*1.235, 2.2, .9), (.015, .9, 3.2), P2, BODY) for s in (-1, 1)]
    if kind == "dump": grid(M, [[(-1.2, 1.1, f+2.3), (1.2, 1.1, f+2.3), (1.2, 1.1, L/2), (-1.2, 1.1, L/2)], [(-1.28, 2.5, f+2.1), (1.28, 2.5, f+2.1), (1.28, 2.5, L/2+.2), (-1.28, 2.5, L/2+.2)]], (196, 124, 34, 255), k(.6, .2))
    if kind == "mixer": grid(M, [[(r*math.cos(t), 2.15+r*math.sin(t)+.12*i, f+2.6+i*1.05) for t in np.linspace(0, 2*math.pi, 13)[:-1]] for i, r in enumerate((.55, 1.1, 1.22, 1.0, .5))], (212, 208, 198, 255), k(.5))
    if kind == "fire":
        M.box((0, 1.65, 1.2), (2.46, 2.1, L-2.6), cc, BODY); M.box((0, 1.25, 1.2), (2.5, .2, L-2.6), (236, 232, 222, 255), BODY); M.box((0, 2.95, .8), (.9, .22, L-1.5), SIL, CHROME); [M.box((s*1.235, 1.9, 1+i*1.7), (.02, .95, 1.5), SIL, CHROME) for s in (-1, 1) for i in (-1, 0, 1)]
    if kind == "fire": M.box((0, 2.74, f+.9), (1.7, .2, .3), (255, 40, 30, 255), k(.2, 0, 240))
    for s in (-1, 1): M.box((s*.9, .85, f-.02), (.34, .2, .06), (250, 248, 238, 255), k(.1, 0, 80)); M.box((s*1.0, .85, L/2+.03), (.24, .2, .06), (190, 24, 22, 255), k(.2, 0, 120))
    for z in (f+1.1, L/2-1.4) + ((L/2-2.6,) if kind != "box" else ()):
        for s in (-1, 1): wheel(M, s*(w-.13), z, .48, .3)
    return M
def ambulance():
    M = car(6.0, 2.1, 2.1, 1.2, "van"); M.box((0, 1.85, .95), (2.2, 1.9, 3.9), (238, 238, 234, 255), BODY); M.box((0, 1.35, .95), (2.23, .3, 3.92), (196, 30, 30, 255), BODY); M.box((0, 2.92, -.6), (1.9, .2, .35), (255, 40, 30, 255), k(.2, 0, 240)); return M
def bicycle(rider=True):
    M = MB(); a = np.linspace(0, 2*math.pi, 15)
    for z in (-.52, .52): M.tube([(0, .34+.33*math.sin(t), z+.33*math.cos(t)) for t in a], .022, 4, RUB, TIRE)
    for p, q in (((0, .34, .52), (0, .55, .1)), ((0, .55, .1), (0, .92, .2)), ((0, .3, .05), (0, .85, -.38)), ((0, .88, .18), (0, .88, -.38)), ((0, .3, .05), (0, .92, .2)), ((0, .34, -.52), (0, 1.02, -.36)), ((-.24, 1.04, -.34), (.24, 1.04, -.34)), ((0, .34, .52), (0, .3, .05))): M.beam(p, q, .035, .035, PAINT, BODY)
    M.box((0, .97, .22), (.14, .06, .24), BLK, DARKP)
    if rider:
        M.tube([(0, .98, .2), (0, 1.25, .05), (0, 1.48, -.12)], [.15, .19, .16], 7, P2, k(.9)); M.sphere((0, 1.72, -.2), .115, 8, 6, SKIN, k(.7)); M.sphere((0, 1.77, -.19), .135, 8, 5, BLK, k(.5), (1, .8, 1.2))
        for s in (-1, 1): M.tube([(s*.17, 1.44, -.1), (s*.24, 1.2, -.22), (s*.22, 1.06, -.34)], .045, 5, P2, k(.9)); M.tube([(s*.09, .96, .18), (s*.11, .78, -.14), (s*.11, .42, .02)], [.085, .07, .05], 6, (44, 48, 62, 255), k(.9))
    return M
# ---- vessels ------------------------------------------------------------------------
def hull(M, L, W, y0, y1, col, bow=.28, stern=.9, both=False):
    Z = np.linspace(-L/2, L/2, 15); rows = []
    for z in Z:
        u = (z+L/2)/L; h = math.sin(min(1, u/bow)*math.pi/2)**.8 if u < bow else (1-(1-stern)*((u-bow)/(1-bow))**2); h = (math.sin(min(1, (1-u)/bow)*math.pi/2)**.8 if both and u > 1-bow else h); h = max(h, .02)*W/2; sh = y1+(.12*(y1-y0)*(1-min(1, u/bow)))
        rows.append([(h, sh, z), (h*.94, (y0+y1)/2, z), (h*.66, y0, z), (-h*.66, y0, z), (-h*.94, (y0+y1)/2, z), (-h, sh, z)])
    grid(M, rows, col, k(.45)); return M
def strip_win(M, x, y, z0, z1, h, step, s): 
    n = max(1, int((z1-z0)/step)); d = (z1-z0)/n
    for i in range(n): M.box((x, y, z0+d*(i+.5)), (.06, h, d*.78), TINT, GL)
def ferry_big():      # large double-ended commuter ferry
    M = MB(); O = (214, 104, 34, 255); WH = (232, 226, 212, 255); hull(M, 94, 21, -1, 4.2, (38, 46, 66, 255), .2, 1, True); hull(M, 93, 21.2, 4.2, 6.2, O, .2, 1, True)
    for y, l, w, h in ((8.0, 82, 19.6, 3.4), (11.5, 74, 18.6, 3.2)):
        M.box((0, y, 0), (w, h, l), O, k(.5)); M.box((0, y+h/2+.1, 0), (w+.8, .25, l+2), WH, k(.6)); [strip_win(M, s*(w/2+.03), y+.2, -l/2+3, l/2-3, 1.5, 3.0, s) for s in (-1, 1)]; [M.box((0, y+.2, s*(l/2+.03)), (w*.8, 1.5, .06), TINT, GL) for s in (-1, 1)]
    for s in (-1, 1): M.box((0, 15, s*27), (8, 3, 5), WH, k(.5)); M.box((0, 15.4, s*29.6), (7, 1.3, .1), TINT, GL); M.beam((0, 16, s*24), (0, 24, s*24), .25, .25, WH, k(.5))
    for z in (-9, 9): M.lathe((0, 0, z), [(1.9, 13), (1.7, 19), (1.9, 19.1), (1.9, 20)], 14, O, k(.5)); M.lathe((0, 0, z), [(1.95, 18.6), (1.95, 20.2), (.2, 20.2)], 14, BLK, DARKP)
    return M
def ferry_small():
    M = MB(); WH = (236, 238, 238, 255); hull(M, 27, 8.2, -.6, 2.2, (40, 92, 148, 255), .36); M.box((0, 3.4, 2.2), (7.2, 2.5, 19.5), WH, k(.35)); M.box((0, 4.8, 2.6), (7.6, .18, 20), WH, k(.4)); M.box((0, 6.0, -2.6), (4.4, 2.1, 4.4), WH, k(.35)); M.box((0, 6.3, -4.84), (4, 1, .08), TINT, GL)
    for s in (-1, 1): strip_win(M, s*3.63, 3.6, -6.6, 11, 1.2, 2.2, s); M.box((s*2.24, 6.3, -2.6), (.06, 1, 3.6), TINT, GL); M.beam((s*3.6, 5.8, 1), (s*3.6, 5.8, 12), .06, .06, SIL, CHROME)
    M.box((0, 3.6, -7.58), (6, 1.3, .06), TINT, GL); M.beam((0, 7, -2), (0, 10.5, -1), .14, .14, SIL, CHROME); [M.box((x, 5.1, z), (2.4, .45, .6), (40, 92, 148, 255), DARKP) for x in (-1.7, 1.7) for z in np.arange(2, 12, 1.6)]
    return M
def cargo():
    M = MB(); hull(M, 168, 27, -1.5, 8.5, (64, 34, 32, 255), .13, .93); M.box((0, 8.3, 4), (24, .6, 146), (92, 70, 58, 255), k(.8)); C = [(150, 52, 40), (42, 84, 120), (188, 160, 110), (88, 104, 84), (196, 104, 44), (170, 172, 172)]
    for z in np.arange(-64, 44, 13.0):
        for x in np.arange(-10, 10.1, 2.52):
            for h in range(rng.integers(1, 5)): M.box((x, 9.9+h*2.6, z), (2.42, 2.55, 12.2), (*C[rng.integers(6)], 255), k(.6, .2))
    M.box((0, 17, 62), (24, 17, 12), (232, 228, 216, 255), k(.5)); M.box((0, 27, 60), (27, 3.2, 8), (232, 228, 216, 255), k(.5)); M.box((0, 27.3, 55.9), (25, 1.5, .1), TINT, GL); M.lathe((0, 0, 72), [(2.6, 8), (2.4, 27), (.3, 27)], 12, (150, 52, 40, 255), k(.5)); [M.box((0, 11+i*3, 55.9), (21, 1, .1), TINT, GL) for i in range(5)]; M.beam((0, 28, 60), (0, 38, 60), .4, .4, SIL, CHROME); M.beam((0, 9, -76), (0, 20, -76), .5, .5, SIL, CHROME)
    return M
def tug():
    M = MB(); hull(M, 29, 9, -.8, 2.8, (36, 36, 42, 255), .34); hull(M, 29.2, 9.2, 2.4, 3.0, (178, 60, 40, 255), .34); M.box((0, 4.4, 0), (6, 3, 11), (196, 84, 48, 255), k(.5)); M.box((0, 7, -2), (4.6, 2.6, 4.4), (236, 230, 214, 255), k(.5)); M.box((0, 7.4, -4.24), (4.2, 1.1, .08), TINT, GL); [M.box((s*2.33, 7.4, -2), (.06, 1.1, 3.8), TINT, GL) for s in (-1, 1)]; M.lathe((0, 0, 3.4), [(1, 5.5), (.95, 9.6), (.1, 9.6)], 10, BLK, DARKP); M.beam((0, 8, -2), (0, 13, -1.5), .16, .16, SIL, CHROME); return M
def barge():
    M = MB(); M.box((0, 1.6, 0), (15, 4, 62), (88, 62, 50, 255), k(.8), bottom=True); [M.sphere((0, 3.0, z), 6, 12, 5, (126, 112, 92, 255), k(1.), (1, .6, 1.4)) for z in (-20, 0, 20)]; return M
def speedboat():
    M = MB(); hull(M, 9.5, 2.9, -.3, 1.0, (240, 240, 238, 255), .5); grid(M, [[(-1.1, 1, -1.5), (1.1, 1, -1.5), (1.1, 1, 2.4), (-1.1, 1, 2.4)], [(-.85, 1.9, -.3), (.85, 1.9, -.3), (.85, 1.9, 2), (-.85, 1.9, 2)]], TINT, GL, ang=20); M.box((0, 1.95, .9), (1.9, .1, 2.6), (240, 240, 238, 255), k(.3)); return M
def sailboat():
    M = MB(); hull(M, 12, 3.4, -.4, 1.1, (238, 238, 234, 255), .5, .7); M.box((0, 1.35, .8), (1.8, .6, 4), (238, 236, 228, 255), k(.4)); M.beam((0, 1, -.8), (0, 16, -.8), .15, .15, SIL, CHROME); M.beam((0, 2, -.8), (0, 2, 4.8), .1, .1, SIL, CHROME); W = (244, 242, 232, 255)
    for s in (-1, 1): M.add([(0, 2.1, -.7), (.35, 2.1, 4.7), (.1, 15.6, -.7)], (s, 0, 0), (0, 0), W, k(.9), [[0, 1, 2]]); M.add([(0, 1.3, -5.6), (.4, 1.6, -1), (.05, 13.5, -.9)], (s, 0, 0), (0, 0), W, k(.9), [[0, 1, 2]])
    return M
def helicopter():
    M = MB(); grid(M, [rrect(r, 1.6-r*.9+o, 1.6+r+o, z, r*.8, 3) for z, r, o in ((-3.4, .25, -.1), (-2.7, .8, 0), (-1, 1.05, .1), (1, 1, .15), (2.2, .5, .4), (6.6, .16, .7))], (40, 64, 120, 255), BODY, ang=60); M.box((0, 2.0, -2.2), (1.72, .8, 1.5), TINT, GL); M.box((0, 3, 6.5), (.1, 1.7, .9), (40, 64, 120, 255), BODY); M.beam((0, 2.5, 0), (0, 3.2, 0), .2, .2, BLK, DARKP)
    for s in (-1, 1): M.beam((s, .1, -2.4), (s, .1, 1.8), .1, .1, SIL, CHROME); M.beam((s*.7, .9, -1), (s, .1, -1.1), .08, .08, SIL, CHROME); M.beam((s*.7, .9, .8), (s, .1, .9), .08, .08, SIL, CHROME)
    for a in range(4): c, s = math.cos(a*math.pi/2), math.sin(a*math.pi/2); M.beam((0, 3.2, 0), (5.4*c, 3.2, 5.4*s), .28, .04, BLK, k(.5, 0, 0, 9))
    return M
# ---- people: anim part 1/2 legs, 3/4 arms (swung by shader about pivot height in UV.y) ---------
def person(kind=0):
    M = MB(); fem = kind in (1, 3); sh = .185 if fem else .215; hip = .165 if fem else .15; PANT = P2; cloth = k(.92)
    def limb(pts, r, col, part, piv, seg=6):
        m = MB(); m.tube(pts, r, seg, col, k(.9, 0, 0, part)); p, n, uv, c, q, i = m.arrays(); uv[:, 1] = piv; M.add(p, n, uv, c, q, i)
    long = kind in (2, 3)
    M.tube([(0, .86 if not long else .62, .0), (0, 1.0, 0), (0, 1.22, 0), (0, 1.40, 0), (0, 1.49, 0)], [hip*(1.15 if long else 1), hip, sh*.84, sh, .07], 8, PAINT, cloth)
    M.sphere((0, 1.44, 0), .1, 8, 4, PAINT, cloth, (1.95, .55, .95)); M.tube([(0, 1.46, 0), (0, 1.56, -.01)], .05, 6, SKIN, cloth); M.sphere((0, 1.655, -.015), .1, 8, 6, SKIN, cloth, (.86, 1.15, 1)); hair = [(52, 36, 26), (92, 62, 36), (26, 24, 24), (122, 100, 74)][kind]; M.sphere((0, 1.69, .018), .108, 8, 5, (*hair, 255), cloth, (.95, 1, 1.02))
    if fem: M.sphere((0, 1.57, .07), .085, 6, 4, (*hair, 255), cloth, (1, 1.5, .6))
    for s, lp, ap in ((-1, 1, 3), (1, 2, 4)):
        x = s*.085; limb([(x, .9, 0), (x, .5, -.015), (x, .1, 0)], [.088, .062, .045], PANT, lp, .9); m = MB(); m.box((x, .045, -.055), (.085, .09, .25), BLK, k(.6, 0, 0, lp)); p, n, uv, c, q, i = m.arrays(); uv[:, 1] = .9; M.add(p, n, uv, c, q, i)
        limb([(s*(sh-.01), 1.42, 0), (s*(sh+.045), 1.14, .01), (s*(sh+.04), .92, -.05)], [.052, .042, .034], PAINT, ap, 1.42); limb([(s*(sh+.04), .92, -.05), (s*(sh+.035), .82, -.075)], [.03, .034], SKIN, ap, 1.42, 5)
    if kind == 0: M.box((0, 1.2, .2), (.28, .4, .15), (46, 52, 64, 255), cloth)        # backpack
    if kind == 1: M.box((.26, .88, .02), (.1, .24, .28), (112, 62, 40, 255), cloth)      # handbag
    return M
def person_lod():
    M = MB(); M.box((0, 1.16, 0), (.42, .66, .24), PAINT, k(.9)); M.box((0, .43, 0), (.28, .84, .24), P2, k(.9)); M.box((0, 1.63, 0), (.19, .26, .2), SKIN, k(.9)); return M
def worker():
    M = person(0); M.box((0, 1.22, 0), (.47, .5, .34), (238, 116, 24, 255), k(.8)); M.box((0, 1.2, 0), (.475, .06, .345), (232, 232, 196, 255), k(.5)); M.sphere((0, 1.73, 0), .135, 8, 5, (244, 214, 48, 255), k(.4), (1, .8, 1.1)); return M
def sitter():
    M = MB(); M.tube([(0, .46, .05), (0, .8, .1), (0, 1.02, .1)], [.16, .18, .07], 7, PAINT, k(.9)); M.sphere((0, 1.2, .08), .1, 8, 6, SKIN, k(.8), (.86, 1.15, 1)); M.sphere((0, 1.24, .11), .108, 8, 5, (60, 42, 30, 255), k(.9)); 
    for s in (-1, 1): M.tube([(s*.09, .5, .05), (s*.1, .5, -.36), (s*.1, .06, -.38)], [.085, .065, .045], 6, P2, k(.9)); M.tube([(s*.2, .96, .1), (s*.24, .72, .02), (s*.12, .6, -.22)], .042, 5, PAINT, k(.9))
    return M
def dog():           # alpha 180 = coat colour chosen by the shader
    M = MB(); c = (255, 255, 255, 180); d = (150, 150, 150, 180); N = (22, 20, 20, 255); f = k(.95)
    grid(M, [[(r*math.cos(t)*w, y+r*math.sin(t), z) for t in np.linspace(0, 2*math.pi, 9)[:-1]] for z, y, r, w in ((.34, .44, .05, .9), (.30, .44, .11, .85), (.14, .43, .125, .85), (-.06, .42, .135, .85), (-.22, .43, .155, .85), (-.30, .47, .14, .8), (-.37, .55, .095, .85), (-.41, .62, .075, .9))], c, f)
    grid(M, [[(r*math.cos(t)*w, y+r*math.sin(t), z) for t in np.linspace(0, 2*math.pi, 9)[:-1]] for z, y, r, w in ((-.36, .66, .05, 1), (-.39, .67, .085, 1), (-.46, .67, .09, 1), (-.52, .655, .07, .95), (-.55, .635, .048, .9), (-.64, .625, .038, .9), (-.66, .625, .02, 1))], c, f)
    M.sphere((0, .637, -.658), .016, 6, 4, N, f); M.beam((0, .47, .32), (0, .56, .46), .035, .035, c, f); M.beam((0, .56, .46), (0, .66, .50), .025, .025, d, f)
    M.beam((-.07, .5, -.345), (.07, .5, -.345), .03, .03, (150, 30, 30, 255), f)
    for s in (-1, 1):
        M.beam((s*.055, .74, -.42), (s*.088, .63, -.43), .045, .02, d, f); M.sphere((s*.042, .69, -.53), .011, 5, 3, N, f)
        for z, p, h in ((-.24, 1 if s < 0 else 2, .09), (.22, 2 if s < 0 else 1, .12)):
            m = MB(); m.beam((s*.075, .44, z), (s*.075, .2, z+(.03 if z > 0 else 0)), h*.8, h, c, k(.95, 0, 0, p)); m.beam((s*.075, .22, z+(.03 if z > 0 else 0)), (s*.075, .03, z), .045, .045, c, k(.95, 0, 0, p)); m.box((s*.075, .02, z-.02), (.055, .04, .09), d, k(.95, 0, 0, p)); a = m.arrays(); a[2][:, 1] = .42; M.add(*a)
    return M
# ---- trees ----------------------------------------------------------------------------
def leaf_cards(M, L, r, N, s0, cy=6.7):
    for i in range(N):
        p0, v, ex = crown_sample(L, r, .62, .98, cy); n = v*.8+r.normal(size=3)*.5; n /= np.linalg.norm(n); u = np.cross(n, r.normal(size=3)); u /= np.linalg.norm(u); w = np.cross(n, u); s = s0*r.uniform(.75, 1.2)
        q = [p0-u*s/2-w*s/2, p0+u*s/2-w*s/2, p0+u*s/2+w*s/2, p0-u*s/2+w*s/2]; o_ = p0-np.array([0, cy-1, 0]); o_ /= np.linalg.norm(o_)+1e-6; sm = v*.55+o_*.45; sm /= np.linalg.norm(sm); ao = int(255*(.34+.66*ex)); o = 2+(i % 4)*2
        p = MB(); p.add(q, [sm]*4, [(o, 0), (o+1, 0), (o+1, 1), (o, 1)], (ao, ao, ao, 255), k(.8, 0, 0, 8), [[0, 1, 2], [0, 2, 3]]); M.merge(p)
def tree(seed, lod):
    """lod0/1: trunk + leaf-cluster cards (UV.x>=2 flags foliage, CUSTOM part=8); lod2: one camera-facing card (part=9) with a picture of the same crown. ~10.5 m tall at scale 1."""
    r = np.random.default_rng(seed); M = MB(); BK = (98, 82, 64, 255); L = crown(seed)
    if lod == 2: o = 0 if seed == 1 else .5; M.add([(-5.2, -5.6, 0), (5.2, -5.6, 0), (5.2, 4.8, 0), (-5.2, 4.8, 0)], (0, 0, 1), [(o, 1), (o+.5, 1), (o+.5, 0), (o, 0)], (255, 255, 255, 255), k(1, 0, 0, 9), [[0, 1, 2], [0, 2, 3]]); return M
    M.tube([(0, -.2, 0), (.05, 1.6, 0), (.1, 3.6, .1), (0, 6, 0)], [.27, .2, .16, .07], 8 if lod == 0 else 4, BK, k(.95, 0, 0, 6))
    if lod == 0:
        for i, (c, q) in enumerate(L[1:]): y0 = 2.5+((i*5) % 11)*.3; M.tube([(.06, y0, .05), (c[0]*.45, max(y0+.7, 4.2+(c[1]-4.2)*.45), c[2]*.45), tuple(c)], [.085, .055, .018], 4, BK, k(.95, 0, 0, 6))
    leaf_cards(M, L, r, 128 if lod == 0 else 36, 1.6 if lod == 0 else 2.7); return M
def bush(seed):
    r = np.random.default_rng(seed); M = MB(); leaf_cards(M, [(np.array([x, .42, z]), .5) for x, z in ((-.45, .05), (.1, -.2), (.5, .15), (0, .3))], r, 20, .8, .4); return M
def tank():
    M = MB(); WD = (118, 88, 62, 255)
    for i in range(18):
        a0, a1 = i*math.pi/9, (i+1)*math.pi/9; c = tuple(int(v*rng.uniform(.82, 1.12)) for v in WD[:3])+(255,); n = (math.cos((a0+a1)/2), 0, math.sin((a0+a1)/2)); M.add([(1.75*math.cos(a), y, 1.75*math.sin(a)) for a, y in ((a0, 2.6), (a1, 2.6), (a1, 6.0), (a0, 6.0))], n, (0, 0), c, k(.9), [[0, 1, 2], [0, 2, 3]])
    M.lathe((0, 0, 0), [(1.95, 5.95), (.06, 7.35)], 18, (92, 84, 78, 255), k(.8)); M.lathe((0, 0, 0), [(0.1, 2.58), (1.8, 2.6)], 12, BLK, DARKP); [M.lathe((0, 0, 0), [(1.78, y), (1.79, y+.06)], 18, (64, 60, 58, 255), k(.6, .5)) for y in (2.9, 3.5, 4.2, 5.0, 5.7)]
    for x in (-1.1, 1.1):
        for z in (-1.1, 1.1): M.beam((x, 0, z), (x, 2.6, z), .16, .16, (82, 76, 72, 255), k(.6, .4))
        M.beam((x, .2, -1.1), (x, 2.4, 1.1), .07, .07, (82, 76, 72, 255), k(.6, .4)); M.beam((-1.1, .2, x), (1.1, 2.4, x), .07, .07, (82, 76, 72, 255), k(.6, .4))
    M.box((0, 2.5, 0), (2.9, .2, 2.9), (82, 70, 60, 255), DARKP); return M
def ac():
    M = MB(); G = (170, 172, 172, 255); M.box((0, .95, 0), (2.6, 1.5, 1.8), G, k(.5, .3)); M.box((0, .1, 0), (2.8, .2, 2), (110, 108, 104, 255), k(.9)); [M.lathe((x, 0, 0), [(.5, 1.7), (.5, 1.86), (.44, 1.86), (.42, 1.74), (.05, 1.74)], 10, (70, 72, 74, 255), k(.5, .5)) for x in (-.62, .62)]; [M.box((-.9+i*.45, .95, .91), (.3, 1.1, .03), (110, 114, 116, 255), k(.6, .3)) for i in range(5)]; return M
def vent(): M = MB(); M.lathe((0, 0, 0), [(.22, 0), (.22, 1.0), (.42, 1.05), (.42, 1.2), (.05, 1.42)], 8, (150, 152, 152, 255), k(.4, .6)); return M
def duct(): M = MB(); G = (178, 180, 180, 255); M.box((0, .75, 0), (.8, .7, 5), G, k(.4, .5)); M.box((1.1, .75, -2.1), (1.6, .7, .8), G, k(.4, .5)); M.box((0, 1.0, 2.6), (1.3, 1.9, .9), G, k(.4, .5)); [M.box((0, .2, z), (.7, .4, .1), (90, 90, 90, 255), DARKP) for z in (-1.5, 1)]; return M
def antenna(): M = MB(); M.beam((0, 0, 0), (0, 16, 0), .28, .28, (196, 196, 196, 255), CHROME); [M.beam((-.9, y, 0), (.9, y, 0), .07, .07, SIL, CHROME) for y in (9, 11, 13)]; [M.beam((1.6*math.cos(a), 0, 1.6*math.sin(a)), (0, 7, 0), .07, .07, SIL, CHROME) for a in (0, 2.1, 4.2)]; M.sphere((0, 16.1, 0), .22, 6, 4, (255, 40, 30, 255), k(.3, 0, 240)); return M
def lamp():
    M = MB(); G = (96, 100, 100, 255); M.lathe((0, 0, 0), [(.2, 0), (.19, .9), (.1, 1), (.07, 8.3)], 8, G, k(.45, .6)); M.tube([(0, 8.2, 0), (0, 8.9, -.5), (0, 9.05, -1.9)], .045, 5, G, k(.45, .6)); M.box((0, 9.02, -2.2), (.26, .13, .72), G, k(.45, .6)); M.box((0, 8.94, -2.2), (.2, .04, .56), (255, 226, 176, 255), k(.3, 0, 160)); return M
def signal():     # mast arm reaches over the road along -X; lamps face +Z (oncoming drivers)
    M = MB(); G = (82, 86, 84, 255); Yl = (210, 166, 36, 255); M.lathe((0, 0, 0), [(.16, 0), (.15, .7), (.09, .8), (.08, 5.9)], 8, G, k(.5, .5)); M.beam((0, 5.5, 0), (-4.4, 5.85, 0), .1, .1, G, k(.5, .5))
    for x, y in ((-4.2, 5.25), (-.02, 3.5)):
        M.box((x, y, .12), (.34, 1.06, .26), Yl, k(.5)); [M.lathe((0, 0, 0), [], 3, G, k()) for _ in ()]
        for i, (c, e) in enumerate((((255, 40, 30), 200), ((255, 180, 30), 210), ((40, 255, 130), 220))): M.box((x, y+.33-i*.33, .262), (.22, .22, .03), (*c, 255), k(.3, 0, e)); M.box((x, y+.46-i*.33, .33), (.26, .03, .2), BLK, DARKP)
    M.box((.2, 2.5, 0), (.12, .4, .36), BLK, DARKP); M.box((.265, 2.58, 0), (.02, .16, .16), (255, 120, 40, 255), k(.3, 0, 230)); return M
def hydrant(): M = MB(); C = (40, 44, 48, 255); M.lathe((0, 0, 0), [(.17, 0), (.17, .07), (.11, .1), (.11, .5), (.15, .52), (.13, .62), (.03, .72)], 10, C, k(.5, .2)); M.beam((-.2, .4, 0), (.2, .4, 0), .11, .11, SIL, CHROME); return M
def bench():
    M = MB(); W = (116, 84, 54, 255); [M.box((0, .45, z), (1.8, .04, .1), W, k(.8)) for z in (-.2, -.07, .06, .19)]; [M.box((0, y, .27), (1.8, .1, .03), W, k(.8)) for y in (.62, .76, .9)]
    for x in (-.8, 0, .8): M.box((x, .22, 0), (.06, .44, .46), BLK, k(.5, .5)); M.beam((x, .45, .24), (x, .95, .3), .05, .05, BLK, k(.5, .5))
    return M
def bin_(): M = MB(); M.lathe((0, 0, 0), [(.26, .02), (.3, .85), (.27, .85), (.24, .3)], 12, (44, 74, 54, 255), k(.6, .4)); return M
def mailbox(): M = MB(); C = (28, 58, 128, 255); M.box((0, .7, 0), (.5, .9, .5), C, k(.4, .2)); grid(M, [[(x, 1.14+.25*math.sin(t), .25*math.cos(t)) for t in np.linspace(0, math.pi, 7)] for x in (-.25, .25)], C, k(.4, .2)); return M
def bikerack():
    M = MB()
    for i in range(3): m = bicycle(False); M.merge(m, t=(i*.62-.6, 0, 0))
    p, n, uv, c, q, i = M.arrays(); c[c[:, 3] == 0] = (54, 88, 150, 255); N = MB(); N.add(p, n, uv, c, q, i); [N.tube([(x-.3, 0, 0), (x-.3, .8, 0), (x-.3, .8, .3), (x-.3, 0, .3)], .03, 5, SIL, CHROME) for x in (-.6, .02, .64)]; return N
def fountain(): M = MB(); M.lathe((0, 0, 0), [(.16, 0), (.12, .8), (.24, .92), (.2, .92), (.05, .86)], 10, (120, 126, 122, 255), k(.5, .4)); return M
def busstop():
    M = MB(); G = (70, 74, 78, 255)
    for x in (-2, 2): M.box((x, 1.25, .6), (.1, 2.5, .1), G, k(.4, .6)); M.box((x, 1.25, -.5), (.1, 2.5, .1), G, k(.4, .6))
    M.box((0, 2.52, 0), (4.5, .12, 1.7), G, k(.4, .6)); M.box((0, 1.3, .64), (3.9, 2.0, .03), (150, 176, 184, 255), GL); M.box((2, 1.3, .05), (.05, 1.8, 1.0), (236, 220, 190, 255), k(.4, 0, 160)); M.box((-.3, .45, .4), (2.6, .07, .36), (150, 120, 84, 255), k(.7)); M.beam((-3, 0, -.5), (-3, 3, -.5), .07, .07, G, k(.4, .6)); M.box((-3, 2.7, -.5), (.05, .55, .4), (28, 72, 158, 255), k(.5)); return M
def subway():
    M = MB(); G = (34, 84, 58, 255)
    for x in (-1.15, 1.15):
        for z in np.arange(-2.2, 2.3, .22): M.box((x, .55, z), (.03, 1.1, .03), G, k(.5, .3))
        M.box((x, 1.12, 0), (.07, .07, 4.6), G, k(.5, .3)); M.box((x, .12, 0), (.22, .24, 4.7), (150, 146, 138, 255), k(.9)); M.box((x, 1.3, -2.3), (.12, 2.6, .12), G, k(.5, .3)); M.sphere((x, 2.8, -2.3), .2, 10, 7, (60, 200, 110, 255), k(.3, 0, 160))
    for x in np.arange(-1.1, 1.15, .22): M.box((x, .55, 2.3), (.03, 1.1, .03), G, k(.5, .3))
    M.box((0, 1.12, 2.3), (2.3, .07, .07), G, k(.5, .3)); M.box((0, 2.3, -2.3), (2.4, .46, .08), (18, 18, 20, 255), k(.4)); [M.lathe((0, 0, 0), [], 3, G, k()) for _ in ()]
    for i, c in enumerate(((238, 52, 46), (0, 147, 60), (0, 57, 166))): M.box((-.5+i*.5, 2.3, -2.35), (.3, .3, .03), (*c, 255), k(.4, 0, 30))
    for i in range(7): M.box((0, .02-i*.0-.001+(.0), -2.0+i*.6), (2.1, .02, .3), (70-i*9, 68-i*9, 66-i*9, 255), k(.95))
    M.box((0, .012, .2), (2.1, .02, 4.3), (26, 26, 28, 255), k(1)); return M
def fire_escape():   # one storey, 3.3 m nominal
    M = MB(); C = (38, 38, 40, 255); q = k(.6, .5); M.box((0, 0, -.55), (3.6, .05, 1.1), C, q, bottom=True)
    for z, l in ((-1.1, 3.6),): M.box((0, .95, z), (l, .05, .05), C, q); M.box((0, .5, z), (l, .03, .03), C, q)
    for x in np.arange(-1.8, 1.81, .36): M.box((x, .48, -1.1), (.025, .95, .025), C, q)
    for x in (-1.8, 1.8): M.box((x, .95, -.55), (.05, .05, 1.1), C, q); M.box((x, .5, -.55), (.03, .03, 1.1), C, q)
    for z in (-.5, -.9): M.beam((-1.2, 0, z), (1.1, 3.3, z), .05, .09, C, q)
    for i in range(1, 9): M.box((-1.2+2.3*i/9, 3.3*i/9, -.7), (.22, .03, .42), C, q)
    return M
def crane():
    M = MB(); C = (226, 168, 32, 255); q = k(.5, .3); H = 62
    def lattice(a, b, s, n):
        a, b = np.array(a, float), np.array(b, float); d = (b-a)/np.linalg.norm(b-a); u = np.cross(d, [0, 1, 0] if abs(d[1]) < .9 else [1, 0, 0]); u /= np.linalg.norm(u); v = np.cross(d, u); c = [u*s+v*s, -u*s+v*s, -u*s-v*s, u*s-v*s]
        for e in c: M.beam(a+e, b+e, .17, .17, C, q)
        for i in range(n):
            p, r = a+(b-a)*i/n, a+(b-a)*(i+1)/n
            for j in range(4): M.beam(p+c[j], r+c[(j+1) % 4], .09, .09, C, q)
    lattice((0, 0, 0), (0, H, 0), .9, 20); lattice((0, H+1, 2), (0, H+1, -48), .7, 16); lattice((0, H+1, 2), (0, H+1, 15), .7, 4); lattice((0, H, 0), (0, H+9, 0), .5, 3)
    M.box((0, H-.3, 13), (2.6, 2.6, 3), (128, 126, 120, 255), k(.9)); M.box((1.5, H, -1.5), (1.5, 2, 1.8), (232, 232, 228, 255), k(.4)); M.beam((0, H+9, 0), (0, H+1.6, -32), .09, .09, BLK, q); M.beam((0, H+9, 0), (0, H+1.6, 13), .09, .09, BLK, q); M.beam((0, H, -27), (0, H-34, -27), .07, .07, BLK, q); M.box((0, H-35.5, -27), (5, .4, .5), (150, 92, 60, 255), q); return M
def excavator():
    M = MB(); C = (228, 160, 28, 255); [M.box((s*1.2, .5, 0), (.6, 1, 4), BLK, TIRE) for s in (-1, 1)]; M.box((0, 1.7, .4), (2.6, 1.3, 3.4), C, k(.5)); M.box((-.7, 2.8, -.5), (1.1, 1.4, 1.5), TINT, GL); M.beam((.5, 2, -1.2), (.5, 4.9, -4), .45, .55, C, k(.5)); M.beam((.5, 4.9, -4), (.5, 2.2, -6.2), .35, .45, C, k(.5)); M.box((.5, 1.7, -6.3), (1.1, .9, .9), (80, 78, 74, 255), k(.6, .5)); return M
def barrier(): M = MB(); M.box((0, .55, 0), (2.4, 1.0, .06), (224, 104, 30, 255), k(.7)); M.box((0, .7, .04), (2.3, .14, .02), (240, 240, 236, 255), k(.5)); [M.box((x, .3, 0), (.08, .6, .6), (224, 104, 30, 255), k(.7)) for x in (-1, 1)]; return M
def blade():         # street-name sign, text on both faces: uv.x runs along the blade, sheet position comes from the instance
    M = MB(); G = (20, 84, 52, 255); x, y, z = .46, .115, .008
    for s in (1, -1): M.add([(-x*s, -y, z*s), (x*s, -y, z*s), (x*s, y, z*s), (-x*s, y, z*s)], (0, 0, s), [(0, 1), (1, 1), (1, 0), (0, 0)], G, k(.5), [[0, 1, 2], [0, 2, 3]])
    for a, b, n in (((-x, y), (x, y), (0, 1, 0)), ((-x, -y), (x, -y), (0, -1, 0))): M.add([(a[0], a[1], -z), (b[0], b[1], -z), (b[0], b[1], z), (a[0], a[1], z)], n, (-1, -1), G, k(.5), [[0, 1, 2], [0, 2, 3]])
    return M
def scaffold():    # sidewalk shed bay 3 m
    M = MB(); G = (34, 72, 60, 255); q = k(.6, .4); [M.beam((x, 0, z), (x, 3.0, z), .09, .09, G, q) for x in (-1.5, 1.5) for z in (-1, 1)]; M.box((0, 3.1, 0), (3.1, .16, 2.5), (44, 92, 72, 255), k(.8), bottom=True); M.box((0, 3.65, -1.2), (3.1, 1.0, .06), (44, 92, 72, 255), k(.8)); M.beam((-1.5, .3, 1), (1.5, 2.9, 1), .05, .05, G, q); return M
def materials(): M = MB(); [M.box((rng.uniform(-.1, .1), .15+i*.22, 0), (1.2, .18, 4), (176, 140, 92, 255), k(.9)) for i in range(5)]; M.box((2.2, .5, .5), (1.4, 1, 1.4), (150, 82, 62, 255), k(.9)); [M.tube([(-2+i*.35, .18, -2), (-2+i*.35, .18, 2)], .16, 8, (130, 132, 136, 255), k(.5, .4)) for i in range(4)]; return M
def vendor():
    M = MB(); M.box((0, .85, 0), (2.2, 1.0, 1.0), SIL, k(.3, .8)); M.box((0, 1.4, 0), (2.25, .08, 1.05), (206, 206, 206, 255), k(.3, .8)); [wheel(M, s*.9, .3, .25, .1) for s in (-1, 1)]; M.beam((0, 1.4, 0), (0, 2.6, 0), .06, .06, SIL, CHROME)
    for i in range(8): a, b = i*math.pi/4, (i+1)*math.pi/4; n = np.array([math.cos((a+b)/2)*.5, .85, math.sin((a+b)/2)*.5]); M.add([(1.5*math.cos(a), 2.3, 1.5*math.sin(a)), (1.5*math.cos(b), 2.3, 1.5*math.sin(b)), (0, 2.85, 0)], n, (0, 0), (228, 180, 40, 255) if i % 2 else (40, 84, 168, 255), k(.9), [[0, 1, 2]]); M.add([(1.5*math.cos(a), 2.29, 1.5*math.sin(a)), (1.5*math.cos(b), 2.29, 1.5*math.sin(b)), (0, 2.84, 0)], -n, (0, 0), (160, 130, 60, 255), k(.9), [[0, 1, 2]])
    return M
def flag():
    M = MB(); M.beam((0, 0, 0), (0, 9, 0), .09, .09, SIL, CHROME); M.sphere((0, 9.1, 0), .13, 6, 4, (226, 190, 80, 255), CHROME)
    for i in range(13):
        c = (178, 34, 48, 255) if i % 2 == 0 else (240, 238, 232, 255); y0, y1 = 8.9-i*.145, 8.9-(i+1)*.145; st = 1.25 if i < 7 else 0; xs = np.linspace(st, 3.1, 9 if st else 13)
        for a, b in zip(xs[:-1], xs[1:]):
            for s in (-1, 1): M.add([(a, y1, 0), (b, y1, 0), (b, y0, 0), (a, y0, 0)], (0, 0, s), [(a/3.1, 0), (b/3.1, 0), (b/3.1, 0), (a/3.1, 0)], c, k(.9, 0, 0, 5), [[0, 1, 2], [0, 2, 3]])
    for a in np.linspace(0, 1.0, 5):
        for s in (-1, 1): M.add([(a, 8.9-7*.145, 0), (a+.25, 8.9-7*.145, 0), (a+.25, 8.9, 0), (a, 8.9, 0)], (0, 0, s), [(a/3.1, 0), ((a+.25)/3.1, 0), ((a+.25)/3.1, 0), (a/3.1, 0)], (40, 50, 104, 255), k(.9, 0, 0, 5), [[0, 1, 2], [0, 2, 3]])
    return M
def gull():
    M = MB(); W = (238, 238, 236, 255); M.sphere((0, 0, 0), .11, 6, 4, W, k(.9), (.8, .8, 2.3))
    for s in (-1, 1): [M.add([(0, .03, -.12), (s*.75, .03, -.02), (0, .03, .16)], (0, u, 0), (abs(s), 0), (210, 212, 216, 255), k(.9, 0, 0, 10), [[0, 1, 2]]) for u in (1, -1)]
    return M
def billboard(): M = MB(); M.box((0, 4, .1), (9, 5, .3), (50, 52, 56, 255), k(.6, .4)); M.add([(-4.3, 1.7, -.06), (4.3, 1.7, -.06), (4.3, 6.3, -.06), (-4.3, 6.3, -.06)], (0, 0, -1), [(0, 0), (1, 0), (1, 1), (0, 1)], (255, 255, 255, 255), k(.5, 0, 250, 11), [[0, 1, 2], [0, 2, 3]]); [M.beam((x, 0, .5), (x, 2, .1), .2, .2, BLK, DARKP) for x in (-3, 0, 3)]; return M
A = dict(sedan=car(4.75, 1.84, 1.46, 1.25, "sedan"), sedan_l=car(4.75, 1.84, 1.46, 1.25, "sedan", lod=1), taxi=car(4.8, 1.86, 1.52, 1.2, "sedan", taxi=True), taxi_l=car(4.8, 1.86, 1.52, 1.2, "sedan", taxi=True, lod=1),
  suv=car(4.9, 1.98, 1.80, 1.15, "suv"), suv_l=car(4.9, 1.98, 1.80, 1.15, "suv", lod=1), van=car(5.9, 2.05, 2.55, 1.0, "van"), van_l=car(5.9, 2.05, 2.55, 1.0, "van", lod=1), bus=bus(), truck=truck("box"), dump=truck("dump"), mixer=truck("mixer"), firetruck=truck("fire"), ambulance=ambulance(),
  cyclist=bicycle(True), ferry_big=ferry_big(), ferry=ferry_small(), cargo=cargo(), tug=tug(), barge=barge(), speedboat=speedboat(), sailboat=sailboat(), helicopter=helicopter(),
  ped0=person(0), ped1=person(1), ped2=person(2), ped3=person(3), ped_l=person_lod(), worker=worker(), sitter=sitter(), dog=dog(), bush=bush(4), tree0=tree(1, 0), tree1=tree(1, 1), tree2=tree(1, 2), treeb0=tree(9, 0), treeb1=tree(9, 1), treeb2=tree(9, 2),
  tank=tank(), ac=ac(), vent=vent(), duct=duct(), antenna=antenna(), lamp=lamp(), signal=signal(), hydrant=hydrant(), bench=bench(), bin=bin_(), mailbox=mailbox(), bikerack=bikerack(), fountain=fountain(), busstop=busstop(), subway=subway(), fire_escape=fire_escape(),
  crane=crane(), excavator=excavator(), barrier=barrier(), scaffold=scaffold(), blade=blade(), materials=materials(), vendor=vendor(), flag=flag(), gull=gull(), billboard=billboard())
for n, m in A.items(): m.save(f"{OUT}/mesh/m_{n}.bin")
print({n: m.tris() for n, m in A.items()})

"""Keeps solid things apart: walking strips, streets, buildings and furniture never share the same ground."""
import math, collections
import numpy as np, shapely
from shapely.geometry import Polygon
# half width, half depth, centre offset along local x
FOOT = dict(tree=(.30, .30, 0), lamp=(.14, .14, 0), hydrant=(.2, .2, 0), bench=(.95, .36, 0), bin=(.3, .3, 0), mailbox=(.27, .27, 0), bikerack=(1.0, .9, 0), fountain=(.25, .25, 0), busstop=(2.65, .8, -.45), subway=(1.3, 2.45, 0), signal=(.18, .18, 0), bush=(.55, .55, 0),
            vendor=(1.2, .6, 0), stander=(.28, .28, 0), flag=(.2, .2, 0), barrier=(1.2, .3, 0), worker=(.3, .3, 0), excavator=(2.0, 4.0, 0), materials=(2.2, 2.1, 0), crane=(1.5, 1.5, 0), mixer_p=(1.3, 4.1, 0), dump_p=(1.3, 4.1, 0), scaffold=(1.55, 1.05, 0))
ROUND = ("tree", "lamp", "hydrant", "bin", "fountain", "signal", "bush", "stander", "flag", "worker")
def foot(kind, p, yaw=0.0, s=1.0):
    a, b, o = (v*s for v in FOOT[kind])
    if kind in ROUND: yaw = 0.0
    c, q = math.cos(yaw), math.sin(yaw); return Polygon([(p[0]+x*c+z*q, p[1]-x*q+z*c) for x, z in ((o-a, -b), (o+a, -b), (o+a, b), (o-a, b))])
class Clear:
    def __init__(s, solids, road, land, corridors=None, placed=None):
        s.solids, s.road, s.land = solids, road, land; s.st = shapely.STRtree(solids); shapely.prepare(road); shapely.prepare(land); s.placed = []; s.grid = collections.defaultdict(list); s.by_kind = collections.defaultdict(list); s.corridors = []; s.ct = None
        if corridors is not None: s.corridors = corridors; s.ct = shapely.STRtree(corridors)
        for k, f in placed or []: s._add(k, f)
    def set_corridors(s, lines, widths):
        q = []
        for P, W in zip(lines, widths):
            l = np.hypot(*W.T)[:, None]+1e-9; V = W/l*(l+.28); q.append(np.stack([P[:-1]+V[:-1], P[:-1]-V[:-1], P[1:]-V[1:], P[1:]+V[1:]], 1))
        q = np.concatenate(q); s.corridors = list(shapely.convex_hull(shapely.multipoints(q))); s.ct = shapely.STRtree(s.corridors)
    def _cells(s, f): x0, z0, x1, z1 = f.bounds; return [(i, j) for i in range(int(x0//6), int(x1//6)+1) for j in range(int(z0//6), int(z1//6)+1)]
    def _add(s, kind, f):
        s.placed.append((kind, f)); s.by_kind[kind].append(f)
        for c in s._cells(f): s.grid[c].append(f)
    def on_land(s, p, land): shapely.prepare(land); return shapely.contains_xy(land, p[0], p[1])
    def to_building(s, p):
        i, d = s.st.query_nearest(shapely.Point(*p), return_distance=True, max_distance=12); return float(d[0]) if len(d) else 12.0
    def free(s, kind, f):
        if s.ct is not None and len(s.ct.query(f, predicate="intersects")): return False
        if not s.land.contains(f) or (kind != "barrier" and s.road.intersects(f)): return False
        if kind != "scaffold" and len(s.st.query(f, predicate="intersects")): return False
        return not any(o.intersects(f) for c in s._cells(f) for o in s.grid.get(c, ()))
    def put(s, kind, p, yaw=0.0, scale=1.0, force=False):
        f = foot(kind, p, yaw, scale)
        if not force and not s.free(kind, f): return False
        s._add(kind, f); return True

"""Exact geometric audit of a finished build against the real building footprints:  check.py <out>.  Exits 1 when something stands in a wall.
The game itself only knows a coarse height map, which cannot tell an arcade over a sidewalk from a wall across it."""
import sys, json, pickle, numpy as np, shapely
O = sys.argv[1]; vol = pickle.load(open(f"{O}/vol.pkl", "rb")); geo = pickle.load(open(f"{O}/geo.pkl", "rb")); bad = 0
g = [v[0] for v in vol if v[1] < 3]; t = shapely.STRtree(g); net = json.load(open(f"{O}/network.json")); road = shapely.make_valid(geo["road"]); shapely.prepare(road)
def say(ok, text):
    global bad; bad += not ok; print("PASS" if ok else "FAIL", text)
tot = inside = on_road = 0.0; worst = []
for e in net["ped_edges"]:
    if e[2] == 1: continue
    p = np.array(e[5]).reshape(-1, 2); h = np.array(e[6]).reshape(-1, 2)
    for u in (-1, 0, 1):
        l = shapely.LineString(p+h*u); tot += l.length; k = t.query(l, predicate="intersects"); x = sum(l.intersection(g[i].buffer(-.3)).length for i in k); inside += x
        if x > 2: worst.append((round(x), *p[0].round().tolist()))
        n = max(2, int(l.length)); q = shapely.get_coordinates(shapely.line_interpolate_point(l, np.linspace(0, l.length, n))); on_road += shapely.contains_xy(road, q[:, 0], q[:, 1]).mean()*l.length
say(inside < tot*2e-4, f"sidewalk strips inside walls: {inside:.0f} m of {tot/1000:.0f} km {sorted(worst, reverse=True)[:5]}")
say(on_road < tot*.004, f"sidewalk strips on a carriageway: {on_road:.0f} m of {tot/1000:.0f} km")
P = {k: [(q[0], q[2]) for q in v] for k, v in json.load(open(f"{O}/props.json")).items()} | {k: [(q[0], q[1]) for q in v] for k, v in json.load(open(f"{O}/life.json"))["props"].items()}
for k in ("tree", "bush", "lamp", "hydrant", "bench", "bin", "mailbox", "signal", "busstop", "subway", "bikerack", "blade", "scaffold", "stander", "sitter", "vendor", "worker", "materials"):
    a = np.array(P.get(k, [(0, 0)])); i = set(t.query(shapely.points(a), predicate="within")[0].tolist()); r = shapely.contains_xy(road, a[:, 0], a[:, 1]).sum() if k not in ("worker", "materials", "blade") else 0
    say(len(i) <= len(a)*.001 and r <= len(a)*.002, f"{k}: {len(a)}, in walls {len(i)}, on the road {r} {[tuple(a[z].round().tolist()) for z in list(i)[:3]]}")
sys.exit(bad > 0)

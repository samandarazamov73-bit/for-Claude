"""Regular forms for outlines that are fitted to the picture (``refine``).

A form rewrites a chain with a canonical set of nodes and says which of its
points depend on each other: ``tie`` is a matrix M with points = M @ values,
so a circle keeps three values, a mirror-symmetric outline one half. The
fit then moves the values, and the form stays exact."""
from __future__ import annotations

import math

import numpy as np

from geometry_engine.fitting import fit_cubics

KAPPA = 4.0 / 3.0 * math.tan(math.pi / 8)
_T = np.linspace(0, 1, 25)
_B = np.stack([(1 - _T) ** 3, 3 * (1 - _T) ** 2 * _T, 3 * (1 - _T) * _T * _T, _T**3], 1)


def sample(c, i: int) -> np.ndarray:
    a, h, b = c.seg(i)
    return np.array([a, b]) if h is None else _B @ np.array([a, h[0], h[1], b])


def outline(c) -> np.ndarray:
    return np.concatenate([sample(c, i)[:-1] for i in range(c.n_seg())])


def area(p: np.ndarray) -> float:
    q = np.roll(p, -1, 0)
    return 0.5 * float((p[:, 0] * q[:, 1] - q[:, 0] * p[:, 1]).sum())


def vector(c) -> np.ndarray:
    """Points of a closed chain in the order the solver numbers them."""
    return np.array(list(c.p) + [q for h in c.h if h is not None for q in h])


def distance(p: np.ndarray, c) -> np.ndarray:
    """Distance of points to the outline of ``c``."""
    a = outline(c)
    b = np.roll(a, -1, 0) if c.closed else np.concatenate([a[1:], [c.p[-1]]])
    d = b - a
    t = np.clip(((p[:, None] - a) * d).sum(-1) / np.maximum((d * d).sum(-1), 1e-12), 0, 1)
    return np.sqrt((((a + d * t[..., None]) - p[:, None]) ** 2).sum(-1)).min(1)


# ---------------------------------------------------------- nodes at extremes
def _extremes(c, i: int) -> list[float]:
    a, h, b = c.seg(i)
    p = np.array([a, h[0], h[1], b])
    d = 3 * np.diff(p, axis=0)
    out = []
    for k in (0, 1):
        q = [d[0, k] - 2 * d[1, k] + d[2, k], 2 * (d[1, k] - d[0, k]), d[0, k]]
        r = np.roots(q) if abs(q[0]) > 1e-9 else np.array([-q[2] / q[1]] if abs(q[1]) > 1e-9 else [])
        out += [float(x.real) for x in np.atleast_1d(r) if abs(x.imag) < 1e-9 and -0.02 <= x.real <= 1.02]
    return sorted(min(max(t, 0.0), 1.0) for t in out)


def canonical(c, tol: float):
    """The same outline with the nodes of its curves at the extreme points
    (and elsewhere only where the shape needs them)."""
    n = c.n_seg()
    hard = [i for i in range(len(c.p)) if not c.smooth[i] or c.h[i - 1] is None or c.h[i % n] is None]
    if not c.closed:
        hard = sorted(set(hard) | {0, n})
    if all(h is None for h in c.h):
        return c
    new_p, new_h, new_s = [], [], []

    def emit(nodes):  # [(first segment, count)] runs between hard nodes
        for s, m in nodes:
            if m == 1 and c.h[s % n] is None:
                new_p.append(c.p[s % n])
                new_h.append(None)
                new_s.append(c.smooth[s % n])
                continue
            run(s, m, c.smooth[s % n])

    def run(s, m, smooth0, loop=False):
        pts, tang, marks = [], [], []
        for j in range(m):
            q = sample(c, (s + j) % n)
            base = sum(len(x) for x in pts)
            marks += [(base + t * 24, 0) for t in _extremes(c, (s + j) % n)]
            pts.append(q if j == m - 1 else q[:-1])
        P = np.concatenate(pts)
        L = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P, axis=0).T))])
        gap = max(0.8, 0.1 * L[-1]) if L[-1] < 30 else 3.0
        at = [0]
        for x, _ in sorted(marks):
            k = int(round(x))
            if L[k] - L[at[-1]] >= gap and L[-1] - L[k] >= gap:
                at.append(k)
        at.append(len(P) - 1)
        flat = True
        while flat:  # the extreme point of an almost straight stretch means nothing
            flat = False
            for j in range(1, len(at) - 1):
                a, q, b = P[at[j - 1]], P[at[j]], P[at[j + 1]]
                ln = max(float(np.hypot(*(b - a))), 1e-9)
                if abs(float((b - a)[0] * (q - a)[1] - (b - a)[1] * (q - a)[0])) / ln < min(0.4, 0.06 * ln):
                    del at[j]
                    flat = True
                    break
        g = np.gradient(P, axis=0) if len(P) > 2 else np.repeat(P[1:] - P[:1], 2, 0)
        g = g / np.maximum(np.hypot(*g.T), 1e-12)[:, None]
        for k in at[1:-1]:  # exactly along the axis
            g[k] = np.sign(g[k]) * (np.abs(g[k]) == np.abs(g[k]).max())
        g[0], g[-1] = c.tangent(s % n, False), c.tangent((s + m - 1) % n, True)
        for a, b in zip(at[:-1], at[1:]):
            for k, q in enumerate(fit_cubics(P[a : b + 1], np.ones(b + 1 - a), tol, g[a], -g[b], 0, 2)):
                new_p.append(np.array(q[0], float))
                new_h.append(np.array([q[1], q[2]], float))
                new_s.append(smooth0 if a == 0 and k == 0 else True)

    if hard:
        seq = hard if not c.closed else hard + [hard[0] + n]
        emit([(a, b - a) for a, b in zip(seq[:-1], seq[1:])])
    else:  # a smooth loop: start at an extreme point
        from .refine import _split

        for i in range(n):
            t = _extremes(c, i)
            if t:
                break
        else:
            return c
        if 0.02 < t[0] < 0.98:
            c = _split(c, i, t[0])
            c.smooth[i + 1] = True
            i += 1
        elif t[0] >= 0.98:
            i += 1
        n = c.n_seg()
        q = c.copy()
        i %= n
        q.p, q.h, q.smooth = c.p[i:] + c.p[:i], c.h[i:] + c.h[:i], c.smooth[i:] + c.smooth[:i]
        c = q
        t0 = c.tangent(0, False)
        t0 = np.sign(t0) * (np.abs(t0) == np.abs(t0).max())
        old = c.tangent
        c.tangent = lambda i, e: t0 if (i % n, e) in ((0, False), (n - 1, True)) else old(i, e)  # type: ignore[method-assign]
        run(0, n, True)
        del c.tangent
    out = c.copy()
    if not c.closed:
        new_p.append(c.p[-1])
        new_s.append(False)
    out.p, out.h, out.smooth = new_p, new_h, new_s
    if len(new_p) < 2 or distance(outline(out), c).max() > 2.5 * tol:
        return c
    return out


def straighten(c, tol: float):
    """Curves and bends that stay within ``tol`` of a straight side become
    that side."""
    q = c.copy()
    for i in range(q.n_seg()):
        a, h, b = q.seg(i)
        ln = float(np.hypot(*(b - a)))
        if h is not None and ln > 3.0:
            d = np.abs((sample(q, i) - a) @ np.array([-(b - a)[1], (b - a)[0]])) / ln
            if d.max() <= min(tol, 0.03 * ln):
                q.h[i] = None
    i = 0
    while i < len(q.p):
        n = q.n_seg()
        inner = q.closed or 0 < i < len(q.p) - 1
        if inner and n > 3 and q.h[i - 1] is None and q.h[i % n] is None:
            a, m, b = q.p[i - 1], q.p[i], q.p[(i + 1) % len(q.p)]
            ln = float(np.hypot(*(b - a)))
            dev = abs(float((b - a)[0] * (m - a)[1] - (b - a)[1] * (m - a)[0])) / max(ln, 1e-9)
            if dev <= tol and float((m - a) @ (b - m)) > 0:
                del q.p[i], q.smooth[i], q.h[i]
                if i == 0:  # the side before the start now ends one node on
                    q.h[-1] = None
                i = max(0, i - 1)
                continue
            q.smooth[i] = False
        i += 1
    return q


# ---------------------------------------------------------- circles and boxes
def _template(kind: str, prm: dict):
    """Nodes and handles as rows of coefficients of the form's values, start
    values, and which segments are lines."""
    rot = float(prm.get("rotation", 0.0)) % (math.pi / 2)
    turned = int(round((float(prm.get("rotation", 0.0)) - rot) / (math.pi / 2))) % 2 == 1
    if min(rot, math.pi / 2 - rot) < math.radians(1.0):
        if rot > 1:
            turned = not turned
        rot = 0.0
    cs, sn = math.cos(rot), math.sin(rot)
    cx, cy = prm["cx"], prm["cy"]
    if kind in ("circle", "ellipse"):
        rx, ry = (prm["r"],) * 2 if kind == "circle" else (prm["rx"], prm["ry"])
        if turned:
            rx, ry = ry, rx
        round_ = kind == "circle"
        k = KAPPA
        uv = [(1, 0), (0, 1), (-1, 0), (0, -1)]
        hs = [(1, k), (k, 1), (-k, 1), (-1, k), (-1, -k), (-k, -1), (k, -1), (1, -k)]
        rows = [({"x": u}, {"y": v}) for u, v in uv + hs]
        names, vals = (["r"], [rx]) if round_ else (["x", "y"], [rx, ry])
        rows = [({names[0]: a["x"]}, {names[-1]: b["y"]}) for a, b in rows]
        lines = [False] * 4
    elif kind == "star":
        k = int(prm["points"])
        a = float(prm["rotation"]) + np.arange(2 * k) * math.pi / k
        rows = [({"o" if i % 2 == 0 else "i": math.cos(t)}, {"o" if i % 2 == 0 else "i": math.sin(t)}) for i, t in enumerate(a)]
        names, vals, lines = ["o", "i"], [prm["outer_radius"], prm["inner_radius"]], [True] * (2 * k)
        cs, sn, rot = 1.0, 0.0, float(prm["rotation"])
    else:
        w, h, r = prm["width"] / 2, prm["height"] / 2, prm["radius"]
        if turned:
            w, h = h, w
        pill = r > 0.9 * min(w, h)
        names, vals = ["w", "h", "r"], [w, h, r]
        q = 1 - KAPPA

        def sub(d):
            d = dict(d)
            if pill:
                s = "w" if w <= h else "h"
                d[s] = d.get(s, 0) + d.pop("r", 0)
            return {a: b for a, b in d.items() if abs(b) > 1e-12}

        nodes, hand, lines = [], [], []
        for sx, sy, first in ((1, -1, "x"), (1, 1, "y"), (-1, 1, "x"), (-1, -1, "y")):
            A = ({"w": sx, "r": -sx}, {"h": sy})  # on the horizontal side
            B = ({"w": sx}, {"h": sy, "r": -sy})  # on the vertical side
            Ha, Hb = ({"w": sx, "r": -sx * q}, {"h": sy}), ({"w": sx}, {"h": sy, "r": -sy * q})
            arc = (A, Ha, Hb, B) if first == "x" else (B, Hb, Ha, A)
            nodes += [arc[0], arc[3]]
            hand.append(arc[1:3])
        nodes = [(sub(a), sub(b)) for a, b in nodes]
        keep, lines, hs = [], [], []
        for i in range(8):
            if i % 2 == 0:
                keep.append(nodes[i])
                lines.append(False)
                hs += [(sub(a), sub(b)) for a, b in hand[i // 2]]
            elif nodes[i] != nodes[(i + 1) % 8]:
                keep.append(nodes[i])
                lines.append(True)
        rows = keep + hs
        if pill:
            names, vals = ["w", "h"], [w, h]
    M = np.zeros((2 * len(rows), 2 + len(names)))
    for i, (a, b) in enumerate(rows):
        M[2 * i, 0] = M[2 * i + 1, 1] = 1
        for j, nm in enumerate(names):
            u, v = a.get(nm, 0.0), b.get(nm, 0.0)
            M[2 * i, 2 + j] = cs * u - sn * v
            M[2 * i + 1, 2 + j] = sn * u + cs * v
    return M, np.array([cx, cy, *vals], float), lines, names, rot


def primitive(c, prim: dict):
    """(chain, tie, description) of a recognised circle, ellipse or rounded
    rectangle; None for other shapes."""
    if not c.closed or prim.get("type") not in ("circle", "ellipse", "rounded_rectangle", "star"):
        return None
    M, v, lines, names, rot = _template(prim["type"], prim)
    X = (M @ v).reshape(-1, 2)
    n = len(lines)
    nodes, hand = list(range(n)), []
    k = n
    for ln in lines:
        hand.append(None if ln else (k, k + 1))
        k += 0 if ln else 2
    if (area(X[:n]) > 0) != (area(outline(c)) > 0):  # same way round as the chain
        nodes = nodes[::-1]
        hand = [None if h is None else h[::-1] for h in hand[: n - 1][::-1]] + [None if hand[-1] is None else hand[-1][::-1]]
    perm = nodes + [q for h in hand if h is not None for q in h]
    ix = np.array([[2 * q, 2 * q + 1] for q in perm]).ravel()
    out = c.copy()
    out.p = [X[i].copy() for i in nodes]
    out.h = [None if h is None else X[list(h)].copy() for h in hand]
    out.smooth = [False] * n  # the form itself keeps the joints smooth
    return out, M[ix], (prim["type"], names, rot)


def primitive_json(desc, M: np.ndarray, x: np.ndarray) -> dict:
    kind, names, rot = desc
    v = np.linalg.lstsq(M, x.ravel(), rcond=None)[0]
    d = {"type": kind, "cx": float(v[0]), "cy": float(v[1])}
    val = dict(zip(names, map(float, v[2:])))
    if kind == "circle":
        d["r"] = val["r"]
    elif kind == "star":
        d.update(points=int(M.shape[0] // 4), outer_radius=val["o"], inner_radius=val["i"], rotation=rot)
    elif kind == "ellipse":
        d.update(rx=val["x"], ry=val["y"], rotation=rot)
    else:
        r = val.get("r", min(val["w"], val["h"]))
        d.update(width=2 * val["w"], height=2 * val["h"], radius=r, rotation=rot)
    return {k: round(q, 6 if k == "rotation" else 4) if isinstance(q, float) else q for k, q in d.items()}


# ---------------------------------------------------------- mirror symmetry
def _axis(c, k: int, tol: float) -> float | None:
    """Coordinate of a mirror axis across coordinate ``k``, if the outline
    agrees with its mirror image within ``tol``."""
    p = outline(c)
    dense = []
    for i in range(c.n_seg()):
        a, h, b = c.seg(i)
        m = max(2, int(np.hypot(*(b - a)) / 1.0))
        t = np.linspace(0, 1, m + 1)[:-1, None]
        dense.append(a + (b - a) * t if h is None else sample(c, i)[:-1:2])
    q = np.concatenate(dense)
    a = 0.5 * (p[:, k].min() + p[:, k].max())
    for _ in range(3):
        r = q.copy()
        r[:, k] = 2 * a - r[:, k]
        d = distance(r, c)
        if d.max() > 4 * tol:
            return None
        best = min((distance(_moved(r, k, 2 * s), c).mean(), abs(s), s) for s in (-0.2, -0.1, -0.05, -0.02, 0.0, 0.02, 0.05, 0.1, 0.2))
        if best[2] == 0.0:
            break
        a += best[2]
    r = q.copy()
    r[:, k] = 2 * a - r[:, k]
    return a if distance(r, c).max() <= tol else None


def _moved(r, k, s):
    r = r.copy()
    r[:, k] += s
    return r


def mirrored(c, k: int, a: float, upper: bool):
    """Chain rebuilt from the half of ``c`` on one side of coordinate
    ``k`` = ``a``."""
    from .refine import _split

    q = c.copy()
    i = 0
    while i < q.n_seg():  # a node wherever the outline meets the axis
        p = sample(q, i)[:, k] - a
        s = np.nonzero(p[:-1] * p[1:] < 0)[0]
        if len(s) and abs(p[0]) > 0.3 and abs(p[-1]) > 0.3:
            if q.h[i] is None:
                t = float(p[0] / (p[0] - p[-1]))
            else:
                j = int(s[0])
                t = float((j + p[j] / (p[j] - p[j + 1])) / 24)
            line = q.h[i] is None
            q = _split(q, i, t)
            q.smooth[i + 1] = not line
            i += 1
        i += 1
    on = [i for i in range(len(q.p)) if abs(q.p[i][k] - a) <= 0.3]
    if len(on) != 2:
        return None
    n = len(q.p)
    side = np.mean([q.p[i % n][k] for i in range(on[0], on[1] + 1)] + [s[k] for i in range(on[0], on[1]) for s in sample(q, i)[1:-1]])
    i0, i1 = (on[0], on[1]) if (side > a) == upper else (on[1], on[0] + n)
    hp = [q.p[i % n].copy() for i in range(i0, i1 + 1)]
    hh = [None if q.h[i % n] is None else q.h[i % n].copy() for i in range(i0, i1)]
    hs = [q.smooth[i % n] for i in range(i0, i1 + 1)]
    for e, j in ((0, 0), (-1, 1)):
        hp[e][k] = a
        if hh and hh[e] is not None and hs[e]:
            hh[e][j][1 - k] = hp[e][1 - k]

    def mir(v):
        v = v.copy()
        v[..., k] = 2 * a - v[..., k]
        return v

    p = hp + [mir(v) for v in hp[-2:0:-1]]
    h = hh + [None if v is None else mir(v[::-1]) for v in hh[::-1]]
    s = hs + hs[-2:0:-1]
    out = c.copy()
    # a line running straight across the axis needs no node there
    for e in (len(hp) - 1, 0):
        u = h[e - 1] is None and h[e % len(h)] is None
        if u and abs(hp[-1 if e else 0][1 - k] - p[e - 1][1 - k]) < 1e-6 + 0.25 * 0:
            del p[e], s[e], h[e]
    out.p, out.h, out.smooth = p, h, s
    return out if len(p) >= 3 else None


def symmetry_tie(c, axes) -> np.ndarray | None:
    """Points that are mirror images of each other, as a tie matrix."""
    X = vector(c)
    n = len(X)
    E = []
    for m, (k, a) in enumerate(axes):
        R = X.copy()
        R[:, k] = 2 * a - R[:, k]
        d = np.hypot(X[:, None, 0] - R[None, :, 0], X[:, None, 1] - R[None, :, 1])
        j = d.argmin(0)
        if d[j, np.arange(n)].max() > 1e-3:
            return None
        for i in range(n):
            e = np.zeros(2 * n + len(axes))
            e[2 * i + k] += 1
            e[2 * j[i] + k] += 1
            e[2 * n + m] = -2
            E.append(e)
            if j[i] != i:
                e = np.zeros(2 * n + len(axes))
                e[2 * i + 1 - k], e[2 * j[i] + 1 - k] = 1, -1
                E.append(e)
    u, s, vt = np.linalg.svd(np.array(E), full_matrices=True)
    null = vt[int((s > 1e-9).sum()) :].T
    M = null[: 2 * n]
    q, s, _ = np.linalg.svd(M, full_matrices=False)
    return q[:, s > 1e-9]


def symmetric(c, tol: float):
    """(chain, tie) for outlines that are mirror-symmetric about a vertical
    or horizontal axis within ``tol``; None otherwise."""
    axes, cur = [], c
    for k in (0, 1):
        a = _axis(cur, k, tol)
        if a is None:
            continue
        best = None
        for up in (False, True):
            m = mirrored(cur, k, a, up)
            if m is None:
                continue
            e = float(distance(outline(m), c).mean()) + 0.01 * len(m.p)
            if distance(outline(m), c).max() <= 1.5 * tol and (best is None or e < best[0]):
                best = (e, m)
        if best:
            test = axes + [(k, a)]
            if symmetry_tie(best[1], test) is not None:
                axes, cur = test, best[1]
    if not axes:
        return None
    return cur, symmetry_tie(cur, axes), axes


# ---------------------------------------------------------- rounded corners
def round_corners(c, tol: float) -> bool:
    """Curves between two straight sides that are arcs of a circle within
    ``tol`` become exactly so, in one piece; equal radii become equal."""
    n = c.n_seg()
    found = []
    for l in range(n if c.closed else 0):
        if c.h[l] is not None:
            continue
        m = 1
        while m <= 4 and c.h[(l + m) % n] is not None:
            m += 1
        r = (l + m) % n
        if not 2 <= m <= 4 or r == l or c.h[r] is not None or n - (m - 1) < 3:
            continue
        joints = [(l + j) % n for j in range(1, m + 1)]
        if not all(c.smooth[j] for j in joints):
            continue
        u, v = c.tangent(l, True), c.tangent(r, False)
        a, b = c.p[joints[0]], c.p[joints[-1]]
        w = b - a
        cr = u[0] * v[1] - u[1] * v[0]
        if abs(cr) < 0.2:
            continue
        t0, t1 = (w[0] * v[1] - w[1] * v[0]) / cr, (u[0] * w[1] - u[1] * w[0]) / cr
        phi = abs(math.atan2(cr, float(u @ v)))
        T = 0.5 * (t0 + t1)
        if t0 <= 0 or t1 <= 0 or abs(t0 - t1) > max(4 * tol, 0.3 * T):
            continue
        f = 4 / 3 * math.tan(phi / 4) / math.tan(phi / 2)
        X = a + u * t0
        curve = np.concatenate([sample(c, j) for j in joints[:-1]])
        # the radius that suits the whole curve: its middle is at
        # T (1/cos(phi/2) - 1) / tan(phi/2) from the corner
        k = (1 / math.cos(phi / 2) - 1) / math.tan(phi / 2)
        bis = v - u
        bis = bis / np.hypot(*bis)
        mid = curve[np.abs((curve - X) @ np.array([-bis[1], bis[0]])).argmin()]
        T = 0.5 * (T + float((mid - X) @ bis) / max(k, 1e-6))
        room = [np.hypot(*(c.p[j] - X)) for j in (l, (r + 1) % n)]
        if T <= 0 or T > 0.98 * min(room):
            continue
        new = _B @ np.array([X - u * T, X - u * T * (1 - f), X + v * T * (1 - f), X + v * T])
        gap = np.sqrt(((curve[:, None] - np.concatenate([[X - u * (T + 4)], new, [X + v * (T + 4)]])[None]) ** 2).sum(-1)).min(1)
        if gap.max() > 2 * tol + 0.12 * T * 0.3:
            continue
        found.append([joints, X, u, v, T, f, phi])
    if not found:
        return False
    found.sort(key=lambda q: q[4])
    k = 0
    while k < len(found):
        g = [q for q in found[k:] if q[4] - found[k][4] <= max(2 * tol, 0.08 * found[k][4]) and abs(q[6] - found[k][6]) < 0.03]
        T = float(np.mean([q[4] for q in g]))
        for q in g:
            q[4] = T
        k += max(1, len(g))
    drop = set()
    for joints, X, u, v, T, f, _ in found:
        i, r = joints[0], joints[-1]
        c.p[i], c.p[r] = X - u * T, X + v * T
        c.h[i] = np.array([X - u * T * (1 - f), X + v * T * (1 - f)])
        drop |= set(joints[1:-1])
    keep = [j for j in range(n) if j not in drop]
    c.p, c.h, c.smooth = [c.p[j] for j in keep], [c.h[j] for j in keep], [c.smooth[j] for j in keep]
    return True

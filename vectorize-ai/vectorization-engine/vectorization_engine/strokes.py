"""What outlines of letters look like, for the structure search of ``refine``.

A letter a dozen pixels high leaves too few pixels to tell a bent arc from a
round one by the misfit alone. But strokes are drawn by rules: an arc runs
smoothly from corner to corner, a stroke ends in a straight cut with two
corners, a straight side is longer than the stroke is thick. ``oddities``
counts what breaks these rules; ``cuts`` and ``arcs`` propose outlines that
keep them. The picture still decides: a rule gives way where the pixels
clearly say otherwise."""
from __future__ import annotations

import math

import numpy as np
from scipy import ndimage

from geometry_engine.fitting import fit_cubics

from .forms import area, canonical, distance, mirrored, outline, sample

WEAK = math.radians(65)  # letters hardly ever have a corner much flatter than this on a curve
SIDE = 1.5  # a straight side running into an arc is longer than this many strokes


def _dense(c, step: float = 0.25):
    """Points along a closed outline, their segment, arc length and the
    length of the whole."""
    pts, seg = [], []
    for i in range(c.n_seg()):
        q = sample(c, i)
        if c.h[i] is None:
            n = max(1, int(np.hypot(*(q[1] - q[0])) / step))
            q = q[0] + (q[1] - q[0]) * np.linspace(0, 1, n + 1)[:, None]
        pts.append(q[:-1])
        seg += [i] * (len(q) - 1)
    p = np.concatenate(pts)
    ln = np.hypot(*(np.roll(p, -1, 0) - p).T)
    return p, np.array(seg), np.concatenate([[0], np.cumsum(ln)[:-1]]), float(ln.sum())


def _turns(p):
    d = np.roll(p, -1, 0) - p
    e = np.roll(d, 1, 0)
    return np.arctan2(e[:, 0] * d[:, 1] - e[:, 1] * d[:, 0], (e * d).sum(1))


def bends(c, i0: int, m: int, least: float = math.radians(7)) -> int:
    """How often a smooth run of ``m`` segments changes the way it turns."""
    n = c.n_seg()
    q = [sample(c, (i0 + j) % n) for j in range(m) if c.h[(i0 + j) % n] is not None]
    if not q:
        return 0
    p = np.concatenate([x if k == len(q) - 1 else x[:-1] for k, x in enumerate(q)])
    t = _turns(p)[1:-1]
    k, way, run = 0, 0, 0.0
    for v in t:
        run = run + v if run * v >= 0 else v if abs(v) > 0 else run
        if abs(run) > least and np.sign(run) != way:
            k += way != 0
            way = np.sign(run)
    return k


def _runs(c):
    """(first segment, count) between nodes that are not smooth."""
    n = c.n_seg()
    hard = [i for i in range(len(c.p)) if not c.smooth[i]]
    if not hard:
        return [(0, n)]
    return [(a, (b - a) if b > a else b - a + n) for a, b in zip(hard, hard[1:] + hard[:1])]


def oddities(c, thick: float) -> float:
    """Breaches of the rules above, in degrees of freedom they cost."""
    if not c.closed:
        return 0.0
    n = c.n_seg()
    k = 0.0
    turn = [c.turn(i) for i in range(n)]
    ln = [float(np.hypot(*(c.seg(i)[2] - c.p[i]))) for i in range(n)]
    way = np.sign(area(outline(c)))
    for i in range(n):
        t = abs(turn[i])
        on_curve = c.h[i - 1] is not None or c.h[i] is not None
        if c.smooth[i]:
            continue
        if on_curve:
            k += 8.0 * min(1.0, max(0.0, (WEAK - t) / math.radians(20)))
            if t > math.radians(125):  # a needle; a sharp notch is common (3, B)
                k += 4.0 if turn[i] * way > 0 else 1.0
        elif t < math.radians(30):
            k += 5.0
    for i in range(n):
        j = (i + 1) % n
        if c.h[i] is not None:
            if ln[i] < 0.45 * thick:  # a crumb
                k += 3.0
            elif ln[i] < 1.2 * thick and (c.smooth[i] and c.h[i - 1] is None and not c.smooth[j] or c.smooth[j] and c.h[j] is None and not c.smooth[i]):
                k += 5.0  # a straight side bent off just before its corner
            elif ln[i] < SIDE * thick and not (c.smooth[i] or c.smooth[j]) and min(turn[i] * way, turn[j] * way) > math.radians(50):
                # the end of a stroke is cut straight
                q = sample(c, i) - c.p[i]
                d = (c.p[j] - c.p[i]) / ln[i]
                k += 4.0 if np.abs(q[:, 0] * d[1] - q[:, 1] * d[0]).max() < 0.3 * ln[i] else 0.0
            continue
        soft = [(c.smooth[q] or abs(turn[q]) < math.radians(35)) and c.h[s] is not None for q, s in ((i, i - 1), (j, j))]
        if any(soft) and ln[i] < SIDE * thick:
            k += 7.0 if ln[i] < 1.2 * thick else 4.0
        elif ln[i] < SIDE * thick and turn[i] * turn[j] > 0 and max(abs(turn[i]), abs(turn[j])) < math.radians(80):
            k += 7.0  # a facet of what is an arc
        elif not any(soft) and ln[i] < 0.5 * thick and turn[i] * turn[j] < 0:
            k += 4.0  # a step
        elif not any(soft) and ln[i] < 0.45 * thick:
            k += 3.0  # a bevel
    for a, m in _runs(c):
        b = bends(c, a, m)  # one is an S, more are a wave
        k += 1.0 * min(b, 1) + 4.0 * max(0, b - 1)
    # an end with one corner and one rounding
    for i in range(n):
        if c.smooth[i] or abs(turn[i]) < math.radians(65) or turn[i] * way < 0:
            continue
        for step in (1, -1):
            left, got, s = thick, 0.0, i if step > 0 else i - 1
            for _ in range(3):
                if left <= 0 or c.h[s % n] is None:
                    break
                q = sample(c, s % n)
                q = q if step > 0 else q[::-1]
                d = np.diff(q, axis=0)
                L = np.hypot(*d.T)
                a = np.arctan2(d[:-1, 0] * d[1:, 1] - d[:-1, 1] * d[1:, 0], (d[:-1] * d[1:]).sum(1))
                got += float(a[np.cumsum(L)[:-1] <= left].sum())
                left -= float(L.sum())
                e = (s + 1) % n if step > 0 else s % n
                if not c.smooth[e]:
                    break
                s += step
            if got * step * np.sign(turn[i]) > math.radians(42):
                k += 8.0
    return k + _sweeps(c, thick, way)


def _sweeps(c, thick: float, way: float) -> float:
    """Ends of strokes turned in one sweep, without any corner; and kinks
    that are smooth by name only: a sharp bend in the middle of an arc."""
    if sum(h is not None for h in c.h) < 2:
        return 0
    p, seg, s, total = _dense(c, 0.25)
    if total < 6 * thick:
        return 0
    t = _turns(p) * way
    corner = np.concatenate([[True], seg[1:] != seg[:-1]]) & ~np.array(c.smooth)[seg]
    t[corner] = -math.pi  # (a corner in the window speaks against it)
    C = np.concatenate([[0], np.cumsum(np.concatenate([t, t]))])
    b = np.searchsorted(np.concatenate([s, s + total]), s + 1.6 * thick)
    full = C[b] - C[: len(s)] > math.radians(150)
    b = np.searchsorted(np.concatenate([s, s + total]), s + 0.4 * thick)
    t[corner] = 0.0
    C = np.concatenate([[0], np.cumsum(np.concatenate([t, t]))])
    bend = np.abs(C[b] - C[: len(s)]) > math.radians(55)
    return 6.0 * int((full & ~np.roll(full, 1)).sum()) + 5.0 * int((bend & ~np.roll(bend, 1)).sum())


# ------------------------------------------------------------- proposals
def _replace(c, pts, hs, sm):
    q = c.copy()
    q.p, q.h, q.smooth = pts, hs, sm
    return q


def cuts(c, thick: float):
    """Ends of strokes as a straight cut between two corners."""
    from .refine import _split

    n = c.n_seg()
    if n < 3:
        return
    p, seg, s, total = _dense(c)
    if total < 6 * thick:
        return
    t = _turns(p)
    N = len(p)
    reach = 2.0 * thick
    P3, S3, T3 = np.concatenate([p] * 3), np.concatenate([s - total, s, s + total]), np.concatenate([t] * 3)
    C3 = np.concatenate([[0], np.cumsum(T3)])
    mid = np.arange(N) + N
    a, b = np.searchsorted(S3, S3[mid] - reach / 2), np.searchsorted(S3, S3[mid] + reach / 2, "right")
    w = C3[b] - C3[a]
    order = np.argsort(-np.abs(w))
    taken: list[float] = []
    for o in order:
        if abs(w[o]) < math.radians(125) or len(taken) >= 6:
            break
        so = s[o]
        if any(min(abs(so - q), total - abs(so - q)) < reach for q in taken):
            continue
        # the middle of the turning is the tip
        same = np.nonzero(np.abs(w - w[o]) < math.radians(12))[0]
        near = same[np.minimum(np.abs(s[same] - so), total - np.abs(s[same] - so)) < reach / 2]
        if not len(near):  # (an outline without any width)
            continue
        off = (s[near] - so + total / 2) % total - total / 2
        so = (so + 0.5 * (off.min() + off.max())) % total
        taken.append(so)
        for half in (0.95, 1.3):
            e = []
            for side in (-1, 1):
                x = (so + side * half * thick) % total
                i = int(np.searchsorted(s, x, "right") - 1)
                e.append(i)
            A, B = p[e[0]], p[e[1]]
            if np.hypot(*(A - B)) < 0.4 * thick or np.hypot(*(A - B)) > 1.8 * thick:
                continue
            dA = P3[e[0] + N] - P3[e[0] + N - 3]  # both towards the tip
            dB = P3[e[1] + N] - P3[e[1] + N + 3]
            dA, dB = dA / max(np.hypot(*dA), 1e-9), dB / max(np.hypot(*dB), 1e-9)
            ax = dA + dB
            if np.hypot(*ax) < 1.0:
                continue
            ax = ax / np.hypot(*ax)
            span = np.arange(e[0], e[1] + 1 if e[1] > e[0] else e[1] + N + 1) % N
            tip = float(((p[span] - 0.5 * (A + B)) @ ax).max())
            dirs = [np.array([-ax[1], ax[0]])]
            for v in (np.array([1.0, 0.0]), np.array([0.0, 1.0])):
                if abs(v @ ax) < 0.75 and abs(v @ dirs[0]) < 0.99:
                    dirs.append(v)
            for v in dirs:
                m = 0.5 * (A + B) + ax * (tip - 0.12 * thick)
                x = []
                for q, d in ((A, dA), (B, dB)):
                    k = d[0] * v[1] - d[1] * v[0]
                    if abs(k) < 0.3:
                        break
                    r = m - q
                    x.append(q + d * ((r[0] * v[1] - r[1] * v[0]) / k))
                if len(x) < 2 or any((x[j] - q) @ d < 0.15 for j, (q, d) in enumerate(((A, dA), (B, dB)))):
                    continue
                if np.hypot(*(x[0] - x[1])) < 0.45 * thick:
                    continue
                # outline from B round to A, then the cut
                pts, hs, sm = [], [], []
                q = c.copy()
                ok = True
                marks = []
                for j in e:
                    i = int(seg[j])
                    first = int(np.nonzero(seg == i)[0][0])
                    cnt = int((seg == i).sum())
                    marks.append((i, (j - first) / cnt))
                (iA, tA), (iB, tB) = marks
                if iA == iB and tB > tA:
                    continue  # the whole outline but a bit of one segment
                # split, remembering where the pieces go
                tA, tB = min(max(tA, 0.02), 0.98), min(max(tB, 0.02), 0.98)
                if iA == iB:
                    q = _split(_split(c, iA, tA), iA, tB / tA)
                    jB, jA = iA + 1, iA + 2  # nodes B and A
                elif iA > iB:
                    q = _split(_split(c, iA, tA), iB, tB)
                    jB, jA = iB + 1, iA + 2
                else:
                    q = _split(_split(c, iB, tB), iA, tA)
                    jA, jB = iA + 1, iB + 2
                M = len(q.p)
                j = jB
                while j % M != jA % M:
                    pts.append(q.p[j % M]); hs.append(q.h[j % M]); sm.append(q.smooth[j % M] if j != jB else True)
                    j += 1
                    if len(pts) > M:
                        ok = False
                        break
                if not ok or len(pts) < 2:
                    continue

                def reach_to(u, v_, d, back):
                    """Straight on as the curve before it, so that both can
                    later become one."""
                    ln = np.hypot(*(v_ - u))
                    h = np.array([u + d * ln / 3, v_ - d * ln / 3])
                    return h[::-1] if back else h

                lineA = q.h[(jA - 1) % M] is None
                lineB = q.h[jB % M] is None
                pts += [q.p[jA % M], x[0], x[1]]
                hs += [None if lineA else reach_to(A, x[0], dA, False), None, None if lineB else reach_to(B, x[1], dB, True)]
                sm += [True, False, False]
                out = _replace(c, pts, hs, sm)
                # nodes in the middle of a straight side are not needed
                for j in (len(pts) - 3, 0):
                    if len(out.p) > 3 and out.h[j - 1] is None and out.h[j] is None:
                        del out.p[j], out.smooth[j], out.h[j]
                # (judged without the helper nodes beside the new corners)
                yield ("cut", canonical(out, 0.15))


def mirrors(c, thick: float):
    """Both halves of an almost symmetric letter, each completed by its
    mirror image: a good end on one side repairs the other."""
    p = outline(c)
    for k in (0, 1):
        a = 0.5 * float(p[:, k].min() + p[:, k].max())
        r = p[:: max(1, len(p) // 80)].copy()
        r[:, k] = 2 * a - r[:, k]
        if distance(r, c, 4).max() > 0.5 * thick:
            continue
        for up in (False, True):
            m = mirrored(c, k, a, up)
            if m is not None and len(m.p) > 2:
                yield ("mirror", canonical(m, 0.1))
    mid = 0.5 * (p.min(0) + p.max(0))
    if distance(2 * mid - p[:: max(1, len(p) // 80)], c, 4).max() <= 0.5 * thick:  # S, N, Z
        yield from _turned(c, mid, thick)


def _turned(c, mid, thick: float):
    """Halves of an outline completed by themselves turned by 180 degrees."""
    from .refine import _nearest, _split

    n = len(c.p)
    soft = []
    for i in range(n):
        if c.smooth[i]:
            j, t, d = _nearest(c, 2 * mid - c.p[i])
            soft.append((d, i, j, t))
    for d, i, j, t in sorted(soft)[:2]:
        if d > 0.4 * thick:
            return
        q = c
        if t <= 0.08:
            e = j
        elif t >= 0.92:
            e = (j + 1) % n
        else:
            q = _split(c, j, t)
            q.smooth[j + 1] = q.h[j] is not None
            e, i = j + 1, i + (i > j)
        m = len(q.p)
        if e == i or not q.smooth[e]:
            continue
        for a, b in ((i, e), (e, i)):
            k = (b - a) % m
            pts = [q.p[(a + x) % m].copy() for x in range(k + 1)]
            hs = [None if q.h[(a + x) % m] is None else q.h[(a + x) % m].copy() for x in range(k)]
            sm = [q.smooth[(a + x) % m] for x in range(k)]
            off = 0.5 * (pts[0] + pts[-1]) - mid  # the two ends face each other exactly
            pts[0] -= off
            pts[-1] -= off
            if hs[0] is not None:
                hs[0][0] -= off
            if hs[-1] is not None:
                hs[-1][1] -= off
            new = _replace(c, pts[:-1] + [2 * mid - v for v in pts[:-1]], hs + [None if v is None else 2 * mid - v for v in hs], sm + sm)
            if len(new.p) >= 4:
                yield ("turned", canonical(new, 0.1))


def polygon(c, tol: float):
    """The outline with straight sides only, within ``tol``."""
    p = outline(c)
    far = int(np.hypot(*(p - p[0]).T).argmax())
    keep = {0, far}
    todo = [(0, far), (far, len(p))]
    q = np.concatenate([p, p[:1]])
    while todo:
        a, b = todo.pop()
        if b - a < 2:
            continue
        d = q[b] - q[a]
        ln = float(np.hypot(*d))
        v = q[a + 1 : b] - q[a]
        off = np.abs(v[:, 0] * d[1] - v[:, 1] * d[0]) / ln if ln > 1e-9 else np.hypot(*v.T)
        k = int(off.argmax())
        if off[k] > tol:
            keep.add(a + 1 + k)
            todo += [(a, a + 1 + k), (a + 1 + k, b)]
    ix = sorted(keep)
    if len(ix) < 3:
        return c
    return _replace(c, [p[i].copy() for i in ix], [None] * len(ix), [False] * len(ix))


def arcs(c, thick: float):
    """Everything between two real corners (or long straight sides) as one
    smooth curve."""
    n = c.n_seg()
    turn = [abs(c.turn(i)) for i in range(n)]
    line = [c.h[i] is None and np.hypot(*(c.seg(i)[2] - c.p[i])) > SIDE * thick for i in range(n)]

    def stretches(strong):
        """(first segment, count) of runs to be smoothed."""
        hard = [i for i in range(n) if strong[i] or line[i] or line[i - 1]]
        if not hard:
            yield 0, n
            return
        for a, b in zip(hard, hard[1:] + [hard[0] + n]):
            if b - a == 1 and (line[a % n] or c.h[a % n] is None and strong[a % n] and strong[b % n]):
                continue
            yield a, b - a

    base = [not c.smooth[i] and turn[i] > WEAK for i in range(n)]
    plans = [base]
    for i in range(n):  # a corner too many
        if base[i] and turn[i] < math.radians(100) and (c.h[i] is not None or c.h[i - 1] is not None):
            plans.append([v and j != i for j, v in enumerate(base)])
    seen = set()
    for strong in plans:
        for a, m in stretches(strong):
            if (a, m) in seen:
                continue
            seen.add((a, m))
            idx = [(a + j) % n for j in range(m)]
            inner = idx[1:]
            rough = any(not c.smooth[j] for j in inner) or any(c.h[j] is None for j in idx) or bends(c, a, m) > 0
            if not rough or m < 2:
                continue
            for wide in (0.2, 0.4):
                q = _smoothed(c, a, m, wide * thick, strong, line)
                if q is not None:
                    yield ("arc", q)


def _smoothed(c, a: int, m: int, sigma: float, strong, line):
    n = c.n_seg()
    step = 0.25
    P = np.concatenate([sample(c, (a + j) % n)[:-1] for j in range(m)] + [c.p[(a + m) % n][None]])
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P, axis=0).T))])
    if s[-1] < 2.5 or m >= n:
        return None
    k = max(8, int(s[-1] / step))
    u = np.linspace(0, s[-1], k + 1)
    Q = np.stack([np.interp(u, s, P[:, d]) for d in (0, 1)], 1)
    w = max(1.0, sigma / (s[-1] / k))
    pad = min(int(4 * w) + 1, k)
    ext = np.concatenate([2 * Q[0] - Q[pad:0:-1], Q, 2 * Q[-1] - Q[-2 : -pad - 2 : -1]])
    R = ndimage.gaussian_filter1d(ext, w, axis=0)[pad : pad + k + 1]
    R[0], R[-1] = Q[0], Q[-1]
    first, last = a % n, (a + m) % n
    t0, t1 = R[min(3, k)] - R[0], R[-1] - R[max(-4, -k - 1)]
    t0, t1 = t0 / max(np.hypot(*t0), 1e-9), t1 / max(np.hypot(*t1), 1e-9)
    sm = [c.smooth[first], c.smooth[last]]
    # running into a straight side without a corner
    for e, (node, side, t) in enumerate(((first, (a - 1) % n, t0), (last, last, t1))):
        if line[side] and not strong[node]:
            d = c.tangent(side, e == 0)
            if d @ t > math.cos(math.radians(40)):
                sm[e] = True
                if e == 0:
                    t0 = d
                else:
                    t1 = d
    cub = fit_cubics(R, np.ones(len(R)), 0.12, t0, -t1, 0, 3)
    pts, hs, smo = [], [], []
    for j, q in enumerate(cub):
        pts.append(np.array(q[0], float))
        hs.append(np.array([q[1], q[2]], float))
        smo.append(sm[0] if j == 0 else True)
    for j in range(m, n):
        i = (a + j) % n
        pts.append(c.p[i])
        hs.append(c.h[i])
        smo.append(sm[1] if j == m else c.smooth[i])
    return _replace(c, pts, hs, smo)

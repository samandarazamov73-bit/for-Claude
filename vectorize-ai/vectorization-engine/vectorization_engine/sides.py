"""The last look at single sides of a finished outline.

The fit of ``refine`` accepts or refuses an outline as a whole, and leaves out
what is too complex. This pass works on one stretch at a time and measures the
edge in the picture itself, so it always runs:

* a stretch between two corners is a straight line where a line describes the
  edge within its error, otherwise a plain arc; an S-bend stays only where the
  edge in the picture has one (``settle``);
* a crumb of straight line next to an arc becomes part of the arc where one
  curve describes both (``join``)."""
from __future__ import annotations

import math

import numpy as np
from scipy import ndimage, optimize
from scipy.spatial import cKDTree

from .forms import area, outline, put_side, sample

STEP = 0.5  # px between two places where the edge is measured
SWING = math.radians(2.5)  # a turn back by less than this is no bend


class Picture:
    """Where the edge between two colours runs in the picture."""

    def __init__(self, img: np.ndarray, first: np.ndarray, second: np.ndarray):
        d = second - first
        self.img, self.base, self.d = img, first, d / max(float(d @ d), 1e-9)

    def offsets(self, p: np.ndarray, n: np.ndarray, reach: float = 2.0) -> np.ndarray:
        """Distance along ``n`` from every point to the edge (half way from
        one colour to the other); NaN where there is none within ``reach``."""
        t = np.arange(-reach, reach + 1e-9, 0.125)
        x = p[:, None] + n[:, None] * t[None, :, None] - 0.5
        lo = np.maximum(np.floor(x.min((0, 1))).astype(int) - 1, 0)
        hi = np.ceil(x.max((0, 1))).astype(int) + 2
        win = (self.img[lo[1] : hi[1], lo[0] : hi[0]] - self.base) @ self.d
        if min(win.shape) < 2:
            return np.full(len(p), np.nan)
        u = ndimage.map_coordinates(win, [x[..., 1] - lo[1], x[..., 0] - lo[0]], order=1, mode="nearest") - 0.5
        a, b = u[:, :-1], u[:, 1:]
        with np.errstate(divide="ignore", invalid="ignore"):
            at = np.where((a * b <= 0) & (a != b), t[:-1] + 0.125 * a / (a - b), np.nan)
        best = np.full(len(p), np.nan)
        ok = ~np.isnan(at).all(1)
        best[ok] = at[ok, np.nanargmin(np.abs(at[ok]), 1)]
        return best


def _walk(c, step: float):
    """Points along an outline, their arc length, direction, and whether they
    lie on a straight segment."""
    P, L, flat, at = [], [], [], 0.0
    for i in range(c.n_seg()):
        q = sample(c, i)
        l = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))])
        m = max(2, int(math.ceil(l[-1] / step)))
        s = np.linspace(0, l[-1], m + 1)[:-1]
        P.append(np.stack([np.interp(s, l, q[:, k]) for k in (0, 1)], 1))
        L.append(at + s)
        flat += [c.h[i] is None] * m
        at += l[-1]
    return np.concatenate(P), np.concatenate(L), np.array(flat), at


def _stretches(c, least: float):
    """(first, last) arc length of what lies between corners and roundings
    (15 degrees or more within 3 px), and which of its ends are corners."""
    p, s, flat, total = _walk(c, 0.3)
    n = len(p)
    if n < 20 or total < least:
        return [], total
    d = np.roll(p, -1, 0) - p if c.closed else np.diff(np.concatenate([p, c.p[-1][None]]), axis=0)
    th = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    hard = {round(float(x), 6) for x in _corner_lengths(c)}
    w = 5
    if c.closed:
        e = np.concatenate([th[-w:] - (_lap(th)), th, th[:w] + _lap(th)])
        turn = np.abs(e[2 * w :] - e[: -2 * w])
    else:
        turn = np.zeros(n)
        turn[w : n - w] = np.abs(th[2 * w :] - th[: -2 * w])
    tight = turn > math.radians(15)
    ends = []  # (from, to) of every corner or rounding
    for x in sorted(hard):
        ends.append((x, x))
    i = 0
    while i < n:
        if tight[i]:
            j = i
            while j + 1 < n and tight[j + 1]:
                j += 1
            a, b = float(s[i]), float(s[j])
            if not any(a - 2.0 <= x <= b + 2.0 for x in hard):
                ends.append((a - 1.5, b + 1.5))  # (half the window: all of the rounding)
            i = j
        i += 1
    if not c.closed:
        ends += [(0.0, 0.0), (total, total)]
    ends = sorted(set(ends))
    if not ends:
        return [], total
    pairs = list(zip(ends[:-1], ends[1:]))
    if c.closed:
        pairs.append((ends[-1], (ends[0][0] + total, 0.0)))
    sharp = lambda e: any(abs(x - e) < 1e-6 or abs(x + total - e) < 1e-6 for x in hard)  # noqa: E731
    return [(a[1], b[0], (sharp(a[1]), sharp(b[0]))) for a, b in pairs if b[0] - a[1] >= least], total


def _lap(th):
    """The full turn of a closed outline."""
    return 2 * math.pi * round(float(th[-1] - th[0]) / (2 * math.pi)) if abs(th[-1] - th[0]) > math.pi else 0.0


def _corner_lengths(c):
    at = 0.0
    for i in range(c.n_seg()):
        if not c.smooth[i] and (c.closed or i > 0):
            if abs(c.turn(i)) > math.radians(8):
                yield at
        q = sample(c, i)
        at += float(np.hypot(*np.diff(q, axis=0).T).sum())


def _points(c, s0: float, s1: float, total: float, step: float = STEP, walk=None):
    p, s, flat, _ = walk or _walk(c, 0.25)
    if c.closed:
        p, s, flat = np.concatenate([p, p, p[:1]]), np.concatenate([s, s + total, [2 * total]]), np.concatenate([flat, flat, flat[:1]])
    else:
        p, s, flat = np.concatenate([p, c.p[-1][None]]), np.append(s, total), np.append(flat, flat[-1])
    x = np.linspace(s0, s1, max(8, int((s1 - s0) / step)) + 1)
    return np.stack([np.interp(x, s, p[:, k]) for k in (0, 1)], 1), flat[np.clip(np.searchsorted(s, x), 0, len(flat) - 1)]


def swings(q: np.ndarray) -> int:
    """Changes of the way a polyline turns, small ones left out."""
    d = np.diff(q, axis=0)
    th = np.unwrap(np.arctan2(d[:, 1], d[:, 0]))
    lo = hi = th[0]
    way, k = 0, 0
    for v in th:
        if way >= 0 and hi - v > SWING:
            k += way > 0
            way, lo = -1, v
        elif way <= 0 and v - lo > SWING:
            k += way < 0
            way, hi = 1, v
        lo, hi = (min(lo, v), hi) if way < 0 else (lo, max(hi, v)) if way > 0 else (min(lo, v), max(hi, v))
    return k


def _level(r: np.ndarray, k: int = 7) -> np.ndarray:
    """Noise of single pixels taken out: a mean over some 3 px."""
    return ndimage.uniform_filter1d(r, min(k, len(r)), mode="nearest")


def judge(q: np.ndarray, flat: np.ndarray, pic: Picture, ends: tuple):
    """What a stretch (points, whether on lines, which ends are corners)
    should be: ("line" | "arc", shift at its start, shift at its end, rise of
    the arc) in the frame of its chord; None to leave it, or an end (0, 1) to
    cut short because a rounding begins there."""
    sharp = all(ends)
    ch = q[-1] - q[0]
    L = float(np.hypot(*ch))
    if L < 6 or L < 0.97 * np.hypot(*np.diff(q, axis=0).T).sum() or flat[1:-1].all():
        return None
    u = ch / L
    N = np.array([-u[1], u[0]])
    x, off = (q - q[0]) @ u / L, (q - q[0]) @ N
    bent = swings(q) > 0
    if not bent and flat.mean() > 0.5:
        return None  # a side with the start of a rounding, drawn as such
    if not (bent or sharp or L >= 10) or np.ptp(off) > 0.08 * L or np.diff(x).min() <= 0:
        return None
    mid = (x * L > 1.5) & ((1 - x) * L > 1.5)  # a blurred corner shifts the edge next to it
    d = pic.offsets(q, np.repeat(N[None], len(q), 0))
    ok = mid & ~np.isnan(d)
    if ok.sum() < max(6, 0.7 * mid.sum()):
        return None
    xs, y = x[ok], off[ok] + d[ok]
    noise = 1.25 * float(np.median(np.abs(y - _level(y))))
    # (next to a rounding a line has to be certain: an arc is the safe guess)
    err = min(0.25 + 2.0 * noise, 0.45) if bent and sharp else 0.25 if sharp else 0.15

    def fits(deg, err):
        """Line or parabola, its ends near where they are, if it describes
        the edge within ``err``."""
        e = np.polyval(np.polyfit(xs, y, deg), [0.0, 1.0])
        at = np.clip(e, -0.35, 0.35)
        base = at[0] + (at[1] - at[0]) * xs
        w = xs * (1 - xs)
        rise = float((y - base) @ w / (w @ w)) if deg == 2 else 0.0
        return (*map(float, at), rise) if np.abs(_level(base + rise * w - y)).max() <= err else None

    f = fits(1, err)
    if f and not bent:
        # the edge leaves the line where a rounding begins
        off = [0.0 if ends[k] else abs(f[k]) for k in (0, 1)]
        if max(off) > 0.12:
            return int(off[1] > off[0])
    if f:
        return "line", *f
    # an S stays only where the edge itself clearly has one
    f = fits(2, min(max(0.25 + 2.0 * noise, 0.02 * L), 0.5)) if bent else None
    if f is None:
        return None
    arc = f[0] + (f[1] - f[0]) * xs + f[2] * xs * (1 - xs)
    # (and the arc follows the edge about as closely as what is there)
    return ("arc", *f) if np.abs(arc - y).mean() <= np.abs(d[ok]).mean() + 0.02 + noise else None


def settle(c, pic: Picture):
    """``c`` with every stretch as plain as the picture allows; None if there
    is nothing to change."""
    first, done = c, False
    for _ in range(12):
        spans, total = _stretches(c, 6.0)
        walk, before = _walk(c, 0.25), c
        # from the far end, so that earlier positions stay valid; what runs
        # across the starting point only when nothing else is left to do
        for s0, s1, ends in sorted(spans, key=lambda v: (v[1] > total, -v[0])):
            if s1 > total and c is not before:
                break
            q = _settled(c, pic, s0, s1, ends, total, walk)
            if q is not None and _closer(first, q):
                c, done = q, True
                walk = _walk(c, 0.25)
        if c is before:
            break
    return c if done else None


def _settled(c, pic: Picture, s0: float, s1: float, ends: tuple, total: float, walk):
    v = 0
    for _ in range(8):
        pts, flat = _points(c, s0, s1, total, walk=walk)
        v = judge(pts, flat, pic, ends)
        if v not in (0, 1):
            break
        s0, s1 = (s0 + 0.75, s1) if v == 0 else (s0, s1 - 0.75)
    q = put_side(c, s0, s1, v[0], fit=v[1:]) if isinstance(v, tuple) else None
    # a plain curve between roundings may be the middle of a soft bend: a
    # line there has to take the place of what is there
    if q is not None and not all(ends) and q.n_seg() > c.n_seg() and not swings(pts):
        return None
    return q


def _closer(c, q, most: float = 1.3) -> bool:
    """Safety: the new outline is a small change of the old one."""
    from .refine import _folded

    a, b = _walk(c, 0.25)[0], _walk(q, 0.25)[0]
    if max(cKDTree(b).query(a)[0].max(), cKDTree(a).query(b)[0].max()) > most:
        return False
    return _folded(q) <= _folded(c) and q.n_seg() <= c.n_seg() + 4


# ------------------------------------------------------- crumbs beside arcs
def _length(c, i: int) -> float:
    return float(np.hypot(*np.diff(sample(c, i), axis=0).T).sum())


def _one(pts: np.ndarray, t0, t1, free: tuple):
    """Handles of the cubic through the ends of ``pts`` closest to them, its
    directions at the ends free or held."""
    A, B = pts[0], pts[-1]
    l = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    L, t = l[-1], l / l[-1]
    a0, a1 = math.atan2(t0[1], t0[0]), math.atan2(t1[1], t1[0])

    def handles(v):
        b0, b1 = a0 + (v[2] if free[0] else 0.0), a1 + (v[3] if free[1] else 0.0)
        return np.array([A + abs(v[0]) * L * np.array([math.cos(b0), math.sin(b0)]), B - abs(v[1]) * L * np.array([math.cos(b1), math.sin(b1)])])

    w = np.linspace(0, 1, 41)[:, None]
    basis = np.concatenate([(1 - w) ** 3, 3 * w * (1 - w) ** 2, 3 * w * w * (1 - w), w**3], 1)

    def miss(v):
        q = basis @ np.array([A, *handles(v), B])
        s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))])
        s /= s[-1]
        e = np.stack([np.interp(t, s, q[:, k]) for k in (0, 1)], 1) - pts
        return np.concatenate([e.ravel(), 0.02 * np.asarray(v[2:])])

    r = optimize.least_squares(miss, [0.35, 0.35, 0.0, 0.0], max_nfev=40)
    return handles(r.x) if np.isfinite(r.x).all() and 0.05 < abs(r.x[0]) < 0.9 and 0.05 < abs(r.x[1]) < 0.9 else None


def join(c, pic: Picture, tol: float = 0.25, longest: float = 5.0):
    """``c`` without the crumbs of straight line that are part of an arc;
    None if there are none."""
    done = False
    i = 0
    while i < c.n_seg() and c.n_seg() > 2:
        q = _joined(c, pic, i, tol) if c.h[i] is None and _crumb(c, i, longest) else None
        if q is None:
            i += 1
        else:
            c, done, i = q, True, 0
    return c if done else None


def _crumb(c, i: int, longest: float) -> bool:
    """Is straight segment ``i`` too short to be a side of its own? Straight
    parts of letters are hardly shorter than a stroke is thick; up to
    one and a half strokes they show by what they are: the cut at the end of
    a stroke, or one of its two parallel sides."""
    a, _, b = c.seg(i)
    ln = math.dist(a, b)
    if not 1e-6 < ln <= longest:
        return False
    if not c.closed:
        return True
    o = outline(c)
    thick = 2 * abs(area(o)) / max(float(np.hypot(*(np.roll(o, -1, 0) - o).T).sum()), 1e-9)
    if ln <= 0.85 * thick:
        return True
    n = len(c.p)
    if ln > 1.5 * thick or any(math.radians(55) < abs(c.turn(j % n)) < math.radians(125) for j in (i, i + 1)):
        return False
    u = (b - a) / ln
    for j in range(c.n_seg()):
        p, h, q = c.seg(j)
        if h is None and j != i and math.dist(p, q) > 0.75 * thick:
            v = (q - p) / math.dist(p, q)
            m = 0.5 * (a + b) - p
            if u @ v < -0.96 and abs(m[0] * v[1] - m[1] * v[0]) < 2.0 * thick and -ln < m @ v < math.dist(p, q) + ln:
                return False
    return True


def _plain(pts: np.ndarray, t0, t1, free: tuple):
    """The same with a curve that cannot bend two ways (a parabola)."""
    A, B = pts[0], pts[-1]
    l = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
    t = l / l[-1]
    w = np.linspace(0, 1, 41)[:, None]
    t0, t1 = np.asarray(t0), np.asarray(t1)

    def mid(v):
        return A + v[0] * l[-1] * t0 if not free[0] else B - v[0] * l[-1] * t1 if not free[1] else np.array(v)

    def miss(v):
        q = (1 - w) ** 2 * A + 2 * w * (1 - w) * mid(v) + w * w * B
        s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))])
        return (np.stack([np.interp(t, s / s[-1], q[:, k]) for k in (0, 1)], 1) - pts).ravel()

    if not (free[0] or free[1]):
        d = float(t0[0] * t1[1] - t0[1] * t1[0])
        if abs(d) < 0.1:
            return None
        e = B - A
        m = A + t0 * float(e[0] * t1[1] - e[1] * t1[0]) / d
    else:
        m = mid(optimize.least_squares(miss, 2 * pts[np.searchsorted(t, 0.5)] - 0.5 * (A + B) if all(free) else [0.5], max_nfev=40).x)
    return np.array([A + (m - A) * 2 / 3, B + (m - B) * 2 / 3])


def _joined(c, pic: Picture, i: int, tol: float):
    from .refine import _folded

    n, m = c.n_seg(), len(c.p)
    ln = _length(c, i)
    sides = []
    for back in (True, False):
        j, node = (i - 1, i) if back else (i + 1, i + 1)
        if not c.closed and not 0 <= j < n:
            continue
        j, node = j % n, node % m
        # an arc next to the crumb, running on from it: a cut of a stroke
        # meets its arc at a corner
        if c.h[j] is None or abs(c.turn(node)) > math.radians(50) or ln > 0.75 * _run(c, j, back):
            continue
        # (the level top of a P or the foot of a 2 is a side of its own)
        a, _, b = c.seg(i)
        far = (i + 1 if back else i) % m
        if abs(c.turn(far)) > math.radians(60) and np.abs(b - a).min() < 0.035 * ln:
            continue
        sides.append((back, j))
    best = None
    for pick in ([sides] if len(sides) == 2 else []) + [[s] for s in sides]:
        first = next((j for back, j in pick if back), i)
        last = next((j for back, j in pick if not back), i)
        k = (last - first) % n + 1
        if k >= n:
            continue
        pts = np.concatenate([sample(c, (first + v) % n)[:-1] if c.h[(first + v) % n] is not None else _steps(c, (first + v) % n) for v in range(k)] + [c.p[(last + 1) % m][None]])
        a, b = first, (last + 1) % m
        keep0, keep1 = c.smooth[a], c.smooth[b]
        t0 = c.tangent((a - 1) % n, True) if keep0 else c.tangent(first, False)
        t1 = c.tangent(b % n, False) if keep1 else c.tangent(last, True)
        drop = {(first + v) % n for v in range(1, k)}
        for curve in (_one, _plain):
            h = curve(pts, t0, t1, (not keep0, not keep1))
            if h is None:
                continue
            q = c.copy()
            q.h[first] = h
            q.p = [v for j, v in enumerate(q.p) if j not in drop]
            q.smooth = [v for j, v in enumerate(q.smooth) if j not in drop]
            q.h = [v for j, v in enumerate(q.h) if j not in drop]
            new = sample(q, first - sum(j < first for j in drop))
            off = max(_far(pts, new), _far(new, pts))
            if off > tol or swings(new) > swings(pts) or _folded(q) > _folded(c) or _misfit(pic, new) > _misfit(pic, pts) + 0.06:
                continue
            if best is None or off < best[0]:
                best = (off, q)
            break
        if best and len(pick) == 2:
            break
    return best[1] if best else None


def _run(c, j: int, back: bool) -> float:
    """Length of the smooth run of curves that segment ``j`` belongs to."""
    n, at = c.n_seg(), 0.0
    for _ in range(n):
        at += _length(c, j)
        node = (j if back else j + 1) % len(c.p)
        j += -1 if back else 1
        if not c.closed and not 0 <= j < n:
            break
        j %= n
        if c.h[j] is None or not c.smooth[node]:
            break
    return at


def _steps(c, i: int) -> np.ndarray:
    a, _, b = c.seg(i)
    k = max(2, int(math.dist(a, b) / 0.25))
    return a + (b - a) * np.linspace(0, 1, k + 1)[:-1, None]


def _far(p: np.ndarray, line: np.ndarray) -> float:
    """Largest distance of points from a polyline."""
    a, d = line[:-1], np.diff(line, axis=0)
    t = np.clip(((p[:, None] - a) * d).sum(2) / np.maximum((d * d).sum(1), 1e-12), 0, 1)
    return float(np.hypot(*np.moveaxis(p[:, None] - a - t[..., None] * d, 2, 0)).min(1).max())


def _misfit(pic: Picture, p: np.ndarray) -> float:
    """Mean distance from the edge in the picture."""
    l = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))])
    s = np.linspace(0, l[-1], max(6, int(l[-1] / 0.4)))
    q = np.stack([np.interp(s, l, p[:, k]) for k in (0, 1)], 1)
    d = np.gradient(q, axis=0)
    d = d / np.maximum(np.hypot(*d.T)[:, None], 1e-9)
    o = np.abs(pic.offsets(q, np.stack([-d[:, 1], d[:, 0]], 1)))
    return float(np.nanmean(o)) if np.isfinite(o).any() else 0.0


def finish(c, pic: Picture, rules: bool = True):
    """Both, for one finished outline; None if it stays as it is."""
    q, done = c, False
    for f in ([lambda v: settle(v, pic)] if rules else []) + [lambda v: join(v, pic)]:
        r = f(q)
        if r is not None:
            q, done = r, True
    return q if done else None

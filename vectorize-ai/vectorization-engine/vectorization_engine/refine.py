"""Stage 7b — outlines fitted to the pixels themselves.

The curve stage works on boundary samples, and for lettering a few pixels
high those are too few and too blurred. Here the finished outlines are drawn
the way an image is (area coverage of every pixel), compared with the source
picture, and their nodes and handles moved until both agree
(Gauss-Newton on all pixels an outline touches):

* ``Component``     – outlines that share pixels or junctions, solved together;
* ``improve``       – node structure of small outlines: rounded-off corners
  become corners, needless nodes go, missing ones are added, each change kept
  only when the picture supports it;
* ``regularise``    – lines within the error of an edge from horizontal or
  vertical, from a parallel neighbour, from the same offset or the same
  stroke width are made exactly so; leaning lines stay as they are.

Everything is in source pixels; tolerances follow from the picture, not from
the resolution it was traced at. Flat artwork only."""
from __future__ import annotations

import math
from dataclasses import dataclass, field
from functools import lru_cache

import numpy as np
from scipy import ndimage, sparse

from geometry_engine import CubicBezier, Line

from . import forms, sides, strokes
from .graph import VectorGraph

TRACE: list | None = None  # rejected states, for diagnosis
STEP = 0.4  # outline sampling, px
SMOOTH = math.radians(14)  # joints turning less than this are smooth


# ---------------------------------------------------------------- outlines
@dataclass
class Chain:
    """One interface: nodes ``p`` and between them segments, each None (a
    line) or a 2x2 array of handles."""

    iid: int
    closed: bool
    p: list
    h: list
    smooth: list  # per node
    ends: tuple = (-1, -1)  # graph nodes of an open chain
    delta: np.ndarray | None = None  # colour step across the interface
    fixed: bool = False

    def copy(self) -> "Chain":
        return Chain(self.iid, self.closed, list(self.p), list(self.h), list(self.smooth), self.ends, self.delta, self.fixed)

    def n_seg(self) -> int:
        return len(self.h)

    def seg(self, i):
        n = len(self.h)
        return self.p[i % n if self.closed else i], self.h[i % n], self.p[(i + 1) % len(self.p)]

    def tangent(self, i: int, at_end: bool) -> np.ndarray:
        a, h, b = self.seg(i)
        if h is None:
            v = b - a
        else:
            pts = [a, h[0], h[1], b]
            if at_end:
                pts = pts[::-1]
            v = next((q - pts[0] for q in pts[1:] if np.hypot(*(q - pts[0])) > 1e-6), b - a)
            if at_end:
                v = -v
        return v / max(float(np.hypot(*v)), 1e-12)

    def turn(self, i: int) -> float:
        """Signed turn at node i (0 at the ends of an open chain)."""
        if not self.closed and i in (0, len(self.p) - 1):
            return 0.0
        a, b = self.tangent(i - 1, True), self.tangent(i, False)
        return math.atan2(a[0] * b[1] - a[1] * b[0], float(a @ b))

    def mark_smooth(self) -> None:
        for i in range(len(self.p)):
            inner = self.closed or 0 < i < len(self.p) - 1
            lines = inner and self.h[i - 1] is None and self.h[i % len(self.h)] is None
            self.smooth[i] = bool(inner and not lines and abs(self.turn(i)) < SMOOTH)


def chain_from_segments(f, k: float) -> Chain:
    p, h = [], []
    for s in f.segments:
        for c in [s] if isinstance(s, Line) else s.to_cubics():
            if math.dist(c.start(), c.end()) < 1e-6:
                continue
            p.append(np.array(c.start(), float) * k)
            h.append(None if isinstance(c, Line) else np.array([c.p1, c.p2], float) * k)
    if not f.closed:
        p.append(np.array(f.segments[-1].end(), float) * k)
    c = Chain(f.id, f.closed, p, h, [False] * len(p), (f.start, f.end))
    c.mark_smooth()
    return c


def chain_to_segments(c: Chain, k: float) -> list:
    out = []
    for i in range(c.n_seg()):
        a, h, b = c.seg(i)
        t = [tuple(float(v) * k for v in q) for q in ([a, b] if h is None else [a, h[0], h[1], b])]
        out.append(Line(*t) if h is None else CubicBezier(*t))
    return out


# ---------------------------------------------------------------- drawing
def accumulate(v0: np.ndarray, v1: np.ndarray, wts: np.ndarray, shape) -> np.ndarray:
    """Exact area coverage of short edges (each crosses at most one pixel
    column and one row). ``wts`` (n, channels): value added to the right of
    a downward edge."""
    h, w = shape
    d = v1 - v0
    with np.errstate(divide="ignore", invalid="ignore"):
        hi = np.maximum(np.floor(v0), np.floor(v1))
        t = np.where(np.floor(v0) != np.floor(v1), (hi - v0) / d, 1.0)
    t = np.clip(np.where(np.isfinite(t), t, 1.0), 0, 1)
    ta, tb = t.min(1), t.max(1)
    z = np.zeros_like(ta)
    t0, t1 = np.concatenate([z, ta, tb]), np.concatenate([ta, tb, z + 1])
    v0, d, wts = np.concatenate([v0] * 3), np.concatenate([d] * 3), np.concatenate([wts] * 3)
    mid = v0 + d * (0.5 * (t0 + t1))[:, None]
    dy = d[:, 1] * (t1 - t0)
    row = np.floor(mid[:, 1]).astype(np.int64)
    ok = (row >= 0) & (row < h) & (dy != 0)
    mid, dy, row, wts = mid[ok], dy[ok], row[ok], wts[ok]
    x = np.clip(mid[:, 0], 0, w)
    col = np.minimum(np.floor(x).astype(np.int64), w)
    fx = x - col
    idx = row * (w + 2) + col
    out = np.empty((h, w, wts.shape[1]))
    for ch in range(wts.shape[1]):
        q = dy * wts[:, ch]
        a = np.bincount(idx, q * (1 - fx), h * (w + 2)) + np.bincount(idx + 1, q * fx, h * (w + 2))
        out[..., ch] = np.cumsum(a.reshape(h, w + 2), 1)[:, :w]
    return out


@lru_cache(maxsize=4096)
def _sampled(n: int, line: bool) -> np.ndarray:
    t = np.linspace(0, 1, n + 1)
    return np.stack([1 - t, t, 0 * t, 0 * t], 1) if line else _basis(t)


def _basis(t: np.ndarray) -> np.ndarray:
    return np.stack([(1 - t) ** 3, 3 * (1 - t) ** 2 * t, 3 * (1 - t) * t * t, t**3], 1)


class Component:
    """Chains solved together. ``P`` holds every node and handle once."""

    def __init__(self, chains: list[Chain], image, others, psf: float, scale: float):
        self.chains = chains
        self.psf = psf
        self.ties: dict[int, np.ndarray] = {}  # interface -> tie matrix (see forms)
        self.scale = scale  # coverage units per colour unit
        allp = np.concatenate([np.array(c.p) for c in chains] + [h for c in chains for h in c.h if h is not None])
        pad = 4 + int(3 * psf)
        H, W = image.shape[:2]
        x0, y0 = np.floor(allp.min(0)).astype(int) - pad
        x1, y1 = np.ceil(allp.max(0)).astype(int) + pad
        self.win = (max(0, x0), max(0, y0), min(W, x1), min(H, y1))
        D = np.array([c.delta for c in chains]) * scale
        u, s, vt = np.linalg.svd(D, full_matrices=False)
        r = max(1, int((s > 0.02 * s[0]).sum()))
        self.V = vt[:r].T
        self.D = D @ self.V
        x0, y0, x1, y1 = self.win
        self.target = None
        self._image, self._others = image[y0:y1, x0:x1], others
        self.compile()

    def compile(self) -> None:
        """Number the points and sample every segment."""
        pts, node_ix, self.ref = [], {}, []
        ix, w0, w1, ew = [], [], [], []
        self.tags = []  # per point: may it move
        for ci, c in enumerate(self.chains):
            ids = []
            for i, q in enumerate(c.p):
                key = c.ends[0] if i == 0 else c.ends[1] if i == len(c.p) - 1 else -1
                if c.closed or key < 0 or key not in node_ix:
                    ids.append(len(pts))
                    pts.append(q)
                    self.tags.append(not c.fixed)
                    if not c.closed and key >= 0:
                        node_ix[key] = ids[-1]
                else:
                    ids.append(node_ix[key])
                    self.tags[ids[-1]] = self.tags[ids[-1]] and not c.fixed
            hid = []
            for i, h in enumerate(c.h):
                a, b = ids[i], ids[(i + 1) % len(ids)]
                if h is None:
                    ctl = (a, b)
                    hid.append(None)
                    ln = np.hypot(*(pts[b] - pts[a]))
                else:
                    hid.append((len(pts), len(pts) + 1))
                    pts.extend([h[0], h[1]])
                    self.tags += [not c.fixed] * 2
                    ctl = (a, *hid[-1], b)
                    q = [pts[j] for j in ctl]
                    ln = sum(np.hypot(*(q[j + 1] - q[j])) for j in range(3))
                n = max(2 if h is None else 6, int(math.ceil(ln / STEP)))
                B = _sampled(n, h is None)
                ix.append(np.broadcast_to((a, b, a, b) if h is None else ctl, (n, 4)))
                w0.append(B[:-1])
                w1.append(B[1:])
                ew.append(np.broadcast_to(self.D[ci], (n, self.D.shape[1])))
            self.ref.append((ids, hid))
        self.P = np.array(pts)
        # outline sample = weighted sum of (up to) four points
        self.ix, self.w0, self.w1 = np.concatenate(ix), np.concatenate(w0), np.concatenate(w1)
        self.wm = 0.5 * (self.w0 + self.w1)
        self.ew = np.concatenate(ew)
        self.free = np.array(self.tags)
        self.M = self._tie_matrix()
        if self.target is None:
            self.others_from(self._others)

    def _tie_matrix(self):
        """Free values of the whole component -> its points."""
        if not self.ties:
            return None
        N = len(self.P)
        tied, blocks = np.zeros(2 * N, bool), []
        for c, (ids, hid) in zip(self.chains, self.ref):
            m = self.ties.get(c.iid)
            if m is None:
                continue
            ix = np.array([2 * q + d for q in [*ids, *(j for h in hid if h for j in h)] for d in (0, 1)])
            if len(ix) != len(m):
                continue
            tied[ix] = True
            blocks.append((ix, m))
        rest = np.nonzero(~tied & np.repeat(self.free, 2))[0]
        M = np.zeros((2 * N, len(rest) + sum(m.shape[1] for _, m in blocks)))
        M[rest, np.arange(len(rest))] = 1
        k = len(rest)
        for ix, m in blocks:
            M[ix, k : k + m.shape[1]] = m
            k += m.shape[1]
        return M

    def project(self) -> None:
        """Put tied points exactly on their form."""
        for c, (ids, hid) in zip(self.chains, self.ref):
            m = self.ties.get(c.iid)
            if m is None:
                continue
            ix = [*ids, *(j for h in hid if h for j in h)]
            if 2 * len(ix) == len(m):
                self.P[ix] = (m @ np.linalg.lstsq(m, self.P[ix].ravel(), rcond=None)[0]).reshape(-1, 2)
        self.store()

    def others_from(self, full) -> None:
        """``full``: the whole picture as currently drawn, colour units."""
        x0, y0, x1, y1 = self.win
        rest = (full[y0:y1, x0:x1].reshape(-1, full.shape[2]) * self.scale) @ self.V
        self.target = (self._image.reshape(-1, full.shape[2]) * self.scale @ self.V - rest).reshape(y1 - y0, x1 - x0, -1) + self.draw(raw=True)

    def at(self, w) -> np.ndarray:
        return np.einsum("ij,ijk->ik", w, self.P[self.ix])

    def draw(self, raw=False) -> np.ndarray:
        o = np.array(self.win[:2], float)
        im = accumulate(self.at(self.w0) - o, self.at(self.w1) - o, self.ew, (self.win[3] - self.win[1], self.win[2] - self.win[0]))
        return im

    def blurred(self, im):
        return ndimage.gaussian_filter(im, (self.psf, self.psf, 0), mode="nearest") if self.psf > 0 else im

    def residual(self):
        # target = image - blur(rest) is approximated by blur applied to the
        # own outlines only; the rest is flat near them
        return self._psf_target() - self.blurred(self.draw())

    def _psf_target(self):
        if self.psf <= 0:
            return self.target
        key = getattr(self, "_pt", None)
        if key is None or key[0] is not self.target:
            # image - blur(rest) where rest = image - target (unblurred model)
            img = (self._image.reshape(-1, self._image.shape[2]) * self.scale @ self.V).reshape(self.target.shape)
            self._pt = key = (self.target, img - self.blurred(img_rest(img, self.target)))
        return key[1]

    def cost(self) -> float:
        r = self.residual()
        return float(np.minimum(r * r, 0.16).sum())

    def solve(self, iters: int = 4, rows=None, prior: float = 0.03, mu: float = 0.02) -> float:
        """Gauss-Newton; ``rows(P)`` gives extra equations (matrix, rhs) on
        the flattened (x0, y0, x1, y1, ...) points. Returns the cost."""
        N = self.P.shape[0]
        x0, y0, x1, y1 = self.win
        w, h = x1 - x0, y1 - y0
        start = self.P.copy()
        mov = np.repeat(self.free, 2)
        best, lam = self.cost(), mu
        C = rows(self.P) if rows else None
        for _ in range(iters):
            m = self.at(self.wm) - (x0, y0)
            d = self.at(self.w1) - self.at(self.w0)
            px = np.floor(m).astype(np.int64)
            ok = (px[:, 0] >= 0) & (px[:, 0] < w) & (px[:, 1] >= 0) & (px[:, 1] < h)
            ix = np.where(ok, px[:, 1] * w + px[:, 0], 0)
            r = self.residual()
            r = r * np.minimum(1.0, 0.4 / np.maximum(np.abs(r), 1e-9))
            used, inv = np.unique(ix, return_inverse=True)
            M, rr = [], []
            if self.psf > 0:
                inv2, used2, B = self._blur_matrix(used, w, h)
            cell = (inv.ravel()[:, None] * N + self.ix).ravel()
            wm = (self.wm * ok[:, None]).ravel()
            for ch in range(self.ew.shape[1]):
                e = self.ew[:, ch]
                jx = np.bincount(cell, np.repeat(-d[:, 1] * e, 4) * wm, len(used) * N).reshape(-1, N)
                jy = np.bincount(cell, np.repeat(d[:, 0] * e, 4) * wm, len(used) * N).reshape(-1, N)
                rch = r[..., ch].ravel()
                if self.psf > 0:
                    jx, jy, rch = B @ jx, B @ jy, rch[used2]
                else:
                    rch = rch[used]
                J = np.empty((jx.shape[0], 2 * N))
                J[:, 0::2], J[:, 1::2] = jx, jy
                M.append(J)
                rr.append(rch)
            J, rv = np.concatenate(M), np.concatenate(rr)
            A0 = J.T @ J
            b = J.T @ rv - prior**2 * (self.P - start).ravel()
            A0[np.diag_indices(2 * N)] += prior**2
            if C is not None:
                A0 += C[0].T @ C[0]
                b += C[0].T @ (C[1] - C[0] @ self.P.ravel())
            old = self.P.copy()
            penal = (lambda: float(((C[1] - C[0] @ self.P.ravel()) ** 2).sum())) if C is not None else (lambda: 0.0)
            base = best + penal()
            if self.M is not None:
                Ar, br = self.M.T @ A0 @ self.M, self.M.T @ b
            else:
                Ar, br = A0[np.ix_(mov, mov)], b[mov]
            for _try in range(4):
                A = Ar.copy()
                A[np.diag_indices(A.shape[0])] += lam
                step = np.linalg.solve(A, br)
                if self.M is not None:
                    step = self.M @ step
                else:
                    full_step = np.zeros(2 * N)
                    full_step[mov] = step
                    step = full_step
                step = step.reshape(-1, 2)
                big = np.hypot(step[:, 0], step[:, 1]).max()
                self.P = old + step * min(1.0, 1.0 / max(big, 1e-9))
                c = self.cost()
                if c + penal() <= base * (1 + 1e-6):
                    lam = max(lam * 0.4, 1e-3)
                    break
                lam *= 8
            else:
                self.P = old
                break
            done = base - (c + penal()) < 1e-3 * base and big < 0.02
            best = c
            if rows:
                C = rows(self.P)
            if done:
                break
        self.store()
        return best

    def _blur_matrix(self, used, w, h):
        key = (used.tobytes(), w)
        if getattr(self, "_bm", (None,))[0] == key:
            return self._bm[1]
        rad = max(1, int(math.ceil(2.5 * self.psf)))
        g = np.arange(-rad, rad + 1)
        k = np.exp(-0.5 * (g / self.psf) ** 2)
        k /= k.sum()
        yy, xx = np.divmod(used, w)
        dy, dx = [a.ravel() for a in np.meshgrid(g, g, indexing="ij")]
        ky = np.outer(k, k).ravel()
        Y, X = (yy[:, None] + dy).ravel(), (xx[:, None] + dx).ravel()
        src, v = np.repeat(np.arange(len(used)), len(dy)), np.tile(ky, len(used))
        ok = (X >= 0) & (X < w) & (Y >= 0) & (Y < h) & (v > 1e-4)
        used2, inv = np.unique((Y * w + X)[ok], return_inverse=True)
        B = sparse.csr_matrix((v[ok], (inv.ravel(), src[ok])), (len(used2), len(used)))
        self._bm = (key, (None, used2, B))
        return self._bm[1]

    def store(self) -> None:
        """Write the points back into the chains."""
        for c, (ids, hid) in zip(self.chains, self.ref):
            c.p = [self.P[i].copy() for i in ids]
            c.h = [None if q is None else self.P[list(q)].copy() for q in hid]

    # -------------------------------------------------- equations
    def joint_rows(self, extra=None, weight: float = 6.0):
        """Smooth joints (and ``extra``) as linear equations at P."""
        pairs = []
        ends: dict[int, list] = {}
        for ci, (c, (ids, hid)) in enumerate(zip(self.chains, self.ref)):
            n = len(hid)
            for i in range(len(ids)):
                if c.smooth[i] and not c.fixed:
                    l, r = (i - 1) % n, i % n
                    a = hid[l][1] if hid[l] else ids[(i - 1) % len(ids)]
                    b = hid[r][0] if hid[r] else ids[(i + 1) % len(ids)]
                    pairs.append((a, ids[i], b))
            if not c.closed:
                for i, s in ((0, 0), (-1, -1)):
                    o = (hid[0][0] if hid[0] else ids[1]) if i == 0 else (hid[-1][1] if hid[-1] else ids[-2])
                    ends.setdefault(ids[i], []).append(o)
        for n_, os_ in ends.items():  # outlines running on through a junction
            best = None
            for i in range(len(os_)):
                for j in range(i + 1, len(os_)):
                    u, v = self.P[n_] - self.P[os_[i]], self.P[os_[j]] - self.P[n_]
                    t = abs(math.atan2(u[0] * v[1] - u[1] * v[0], float(u @ v)))
                    if t < SMOOTH and (best is None or t < best[0]):
                        best = (t, os_[i], os_[j])
            if best:
                pairs.append((best[1], n_, best[2]))

        curves = [(ids[i], *q, ids[(i + 1) % len(ids)]) for c, (ids, hid) in zip(self.chains, self.ref) if not c.fixed for i, q in enumerate(hid) if q is not None]

        def rows(P):
            R, rhs = [], []
            for a, h0, h1, b in curves:
                # the picture hardly tells a handle's length: keep it near a
                # third of the chord, and firmly away from folding back
                ch = P[b] - P[a]
                ln = float(np.hypot(*ch))
                if ln < 1e-6:
                    continue
                for n_, h in ((a, h0), (b, h1)):
                    v = P[h] - P[n_]
                    lv = float(np.hypot(*v))
                    u = v / lv if lv > 0.05 * ln else (P[h1] - P[a] if n_ == a else P[h0] - P[b])
                    u = u / max(float(np.hypot(*u)), 1e-9)
                    k, goal = (0.6, 0.2) if lv < 0.12 * ln else (0.6, 0.9) if lv > 1.1 * ln else (0.04, 0.36)
                    eqs = [(k, u, goal)]
                    fwd = ch / ln if n_ == a else -ch / ln
                    if v @ fwd < -0.15 * ln:
                        eqs.append((1.0, fwd, -0.1))
                    for k, u, goal in eqs:
                        g = np.zeros(P.size)
                        g[2 * h : 2 * h + 2] = k * u
                        g[2 * n_ : 2 * n_ + 2] = -k * u
                        R.append(g)
                        rhs.append(k * goal * ln)
            for a, n_, b in pairs:
                u, v = P[n_] - P[a], P[b] - P[n_]
                lu, lv = np.hypot(*u), np.hypot(*v)
                if lu < 1e-3 or lv < 1e-3:
                    continue
                # cross(u, v)/(lu lv) = 0, linearised
                s = 1.0 / (lu * lv)
                g = np.zeros(P.size)
                g[2 * a : 2 * a + 2] += (-v[1] * s, v[0] * s)
                g[2 * n_ : 2 * n_ + 2] += (v[1] * s + u[1] * s, -v[0] * s - u[0] * s)
                g[2 * b : 2 * b + 2] += (-u[1] * s, u[0] * s)
                f = (u[0] * v[1] - u[1] * v[0]) * s
                # longer sides decide the direction
                k = weight * min(4.0, max(1.0, min(lu, lv)))
                R.append(k * g)
                rhs.append(k * (g @ P.ravel() - f))
            if extra is not None:
                R2, r2 = extra(P)
                R += R2
                rhs += r2
            if not R:
                return np.zeros((1, P.size)), np.zeros(1)
            return np.array(R), np.array(rhs)

        return rows


def img_rest(img, target):
    return img - target


# ---------------------------------------------------------------- structure
_T9 = np.linspace(0, 1, 9)
_T17 = np.linspace(0, 1, 17)
_T33 = np.linspace(0, 1, 33)
_T97 = np.linspace(0, 1, 97)


def _line_x(p, d, q, e):
    c = d[0] * e[1] - d[1] * e[0]
    if abs(c) < 0.17:
        return None
    w = q - p
    return p + d * ((w[0] * e[1] - w[1] * e[0]) / c)


def _length(a, h, b) -> float:
    return float(np.hypot(*(b - a))) if h is None else float(sum(np.hypot(*v) for v in np.diff(np.array([a, h[0], h[1], b]), axis=0)))


def _variants(c: Chain, reach: float):
    """Changed copies of a closed chain worth trying."""
    n = c.n_seg()
    L = [_length(*c.seg(i)) for i in range(n)]

    def rebuild(order, pts=None, hs=None, sm=None):
        return Chain(c.iid, True, pts, hs, sm, c.ends, c.delta)

    for k in (1, 2):  # curves that are really one straight side
        for i in range(n):
            run = [(i + j) % n for j in range(k)]
            if n - k < 2 or not any(c.h[j] is not None for j in run):
                continue
            a, b = c.p[i], c.p[(i + k) % n]
            ch = b - a
            ln = np.hypot(*ch)
            pts = np.concatenate([_basis(_T9) @ np.array([c.seg(j)[0], *(c.h[j] if c.h[j] is not None else (c.seg(j)[0], c.seg(j)[2])), c.seg(j)[2]]) for j in run]) - a
            if ln < 0.8 * reach or np.abs(ch[0] * pts[:, 1] - ch[1] * pts[:, 0]).max() / ln > min(0.45 * reach, 0.12 * ln + 0.2):
                continue
            keep = [(i + j) % n for j in range(k, n)]  # segments after the run, then the new line
            pts2, hs = [c.p[j] for j in keep] + [a], [c.h[j] for j in keep] + [None]
            sm = [c.smooth[j] for j in keep] + [c.smooth[i]]
            for free in (False, True):  # with smooth and with sharp ends
                sm2 = list(sm)
                for q, other in ((0, hs[0]), (-1, hs[-2])):
                    sm2[q] = sm2[q] and other is not None and not free
                if free and sm2 == [q and o for q, o in zip(sm, sm2)] and not (sm[0] or sm[-1]):
                    continue
                yield ("line", rebuild(None, pts2, hs, sm2))
    for k in (1, 2, 3):  # a short rounded run becomes a corner
        if n - k < 2:
            continue
        for i in range(n):
            run = [(i + j) % n for j in range(k)]
            a, b = (i - 1) % n, (i + k) % n
            bent = k == 1 and c.h[i] is None and c.h[a] is None and c.h[b] is None
            if sum(L[j] for j in run) > reach * (2.4 if bent else 1 + 0.5 * (k - 1)):
                continue
            x = _line_x(c.p[i], c.tangent(a, True), c.p[b], c.tangent(b, False))
            if k == 1 and c.h[i] is None and L[i] > 0.6 * reach:
                # a long side is dropped only as a bend next to a deep notch
                if not bent or x is None or min(np.hypot(*(x - c.p[i])), np.hypot(*(x - c.p[b]))) > reach:
                    continue
            if x is None or (L[i] <= 0.6 * reach or not bent) and max(np.hypot(*(x - c.p[i])), np.hypot(*(x - c.p[b]))) > reach:
                x = 0.5 * (c.p[i] + c.p[b])
            keep = [j for j in range(n) if j not in run]
            s = keep.index(b)
            keep = keep[s:] + keep[:s]
            pts, hs = [c.p[j] for j in keep], [None if c.h[j] is None else c.h[j].copy() for j in keep]
            if hs[-1] is not None:
                hs[-1][1] += 0.5 * (x - c.p[i])
            if hs[0] is not None:
                hs[0][0] += 0.5 * (x - c.p[b])
            sm = [c.smooth[j] for j in keep]
            pts[0], sm[0] = x, False
            yield ("corner", rebuild(None, pts, hs, sm))
    for i in range(n):  # one node less
        if n < 3:
            break
        a, b = (i - 1) % n, i
        keep = [j for j in range(n) if j != i]
        s = keep.index((i + 1) % n)
        keep = keep[s:] + keep[:s]  # starts after the removed node, ends with segment a
        pts, hs, sm = [c.p[j] for j in keep], [c.h[j] for j in keep], [c.smooth[j] for j in keep]
        p0, p3 = c.p[a], c.p[(i + 1) % n]
        if c.h[a] is None and c.h[b] is None:
            hs[-1] = None
            if abs(c.turn(i)) < 0.5:
                yield ("merge", rebuild(None, pts, hs, sm))
        elif abs(c.turn(i)) < 0.6:
            ln = L[a] + L[b]
            hs[-1] = np.array([p0 + c.tangent(a, False) * ln / 3, p3 - c.tangent(b, True) * ln / 3])
            yield ("merge", rebuild(None, pts, hs, sm))
    for i in range(n):
        if c.smooth[i] and (c.h[i] is not None and c.h[i - 1] is not None):
            q = c.copy()
            q.smooth[i] = False
            yield ("free", q)


def _split(c: Chain, i: int, t: float) -> Chain:
    a, h, b = c.seg(i)
    q = c.copy()
    if h is None:
        m = a + (b - a) * t
        q.h[i : i + 1] = [None, None]
    else:
        l1, m0, r2 = a + (h[0] - a) * t, h[0] + (h[1] - h[0]) * t, h[1] + (b - h[1]) * t
        l2, r1 = l1 + (m0 - l1) * t, m0 + (r2 - m0) * t
        m = l2 + (r1 - l2) * t
        q.h[i : i + 1] = [np.array([l1, l2]), np.array([r1, r2])]
    q.p.insert(i + 1, m)
    q.smooth.insert(i + 1, False)
    return q


def _chop(c: Chain, i: int, t: float, half: float) -> Chain | None:
    """The stretch ``half`` px to each side of a point replaced by a straight
    edge between two corners: the cut end of a stroke."""
    n = c.n_seg()

    def walk(i, t, sign):
        left = half
        for _ in range(4):
            a, h, b = c.seg(i)
            T = np.linspace(t, 1.0 if sign > 0 else 0.0, 9)
            pts = a + (b - a) * T[:, None] if h is None else _basis(T) @ np.array([a, h[0], h[1], b])
            s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(pts, axis=0).T))])
            if s[-1] >= left:
                return i, float(np.interp(left, s, T))
            left -= s[-1]
            i, t = (i + 1, 0.0) if sign > 0 else (i - 1, 1.0)
        return None

    e0, e1 = walk(i, t, -1), walk(i, t, 1)
    if e0 is None or e1 is None or e1[0] - e0[0] >= n - 1:
        return None
    (i0, t0), (i1, t1) = e0, e1
    i0, i1 = i0 % n, i1 % n
    t0, t1 = min(max(t0, 0.03), 0.97), min(max(t1, 0.03), 0.97)
    if i0 == i1:
        if t1 <= t0:
            return None
        q = _split(_split(c, i0, t1), i0, t0 / t1)
        q.h[i0 + 1] = None
        q.smooth[i0 + 1] = q.smooth[(i0 + 2) % len(q.p)] = False
        return q
    a, b = _split(c, i0, t0), _split(c, i1, t1)
    # segments: first part of i0, the new edge, last part of i1, the others
    pts, hs, sm = [c.p[i0], a.p[i0 + 1], b.p[i1 + 1]], [a.h[i0], None, b.h[i1 + 1]], [c.smooth[i0], False, False]
    j = (i1 + 1) % n
    while j != i0:
        pts.append(c.p[j])
        hs.append(c.h[j])
        sm.append(c.smooth[j])
        j = (j + 1) % n
    return Chain(c.iid, True, pts, hs, sm, c.ends, c.delta)


def _freedom(c: Chain) -> float:
    return sum(2.0 - 1.0 * s for s in c.smooth) + sum(3.0 for h in c.h if h is not None)


def _spare(c: Chain) -> float:
    """Freedom of the nodes at extreme points: every curve gets those in the
    end, so they say nothing about how complicated an outline is."""
    k = 0
    for i in range(len(c.p)):
        if c.smooth[i] and c.h[i - 1] is not None and c.h[i % c.n_seg()] is not None:
            k += np.abs(c.tangent(i, False)).min() < 0.1
    return 3.0 * k


def improve(comp: Component, reach: float, noise: float, thick: float) -> None:
    """Greedy search over node structures of the component's closed chains.
    Score: squared misfit in units of the noise plus the degrees of freedom."""
    pen = 5.0 * noise * noise  # Bayesian information criterion, a few hundred pixels

    def run(chains, iters):
        keep = comp.chains
        comp.chains = chains
        comp.compile()
        ok = True
        try:
            cost = comp.solve(iters, comp.joint_rows())
        except np.linalg.LinAlgError:
            ok, cost = False, 1e9
        out = comp.chains
        if ok:
            floor[0] = min(floor[0], cost)
            cost += 5.0 * sum(_folded(c) for c in out)
        comp.chains = keep
        return cost + pen * sum(map(price, out)), out

    def price(c):
        return 0.5 * (_freedom(c) - _spare(c)) + strokes.oddities(c, thick)

    floor = [1e9]  # the least misfit seen so far

    def search(start):
        best, cur = run(start, 6)
        budget = 80 + 20 * sum(c.n_seg() for c in cur)
        tried = 0
        for ci in range(len(cur)):
            if not cur[ci].closed or cur[ci].fixed or cur[ci].iid in comp.ties:
                continue
            progress = True
            while progress and tried < budget:
                progress = False
                tidy = forms.canonical(cur[ci], 0.1)
                cands = [("tidy", tidy)] if len(tidy.p) < len(cur[ci].p) else []
                cands += [*strokes.arcs(cur[ci], thick), *strokes.cuts(cur[ci], thick), *strokes.mirrors(cur[ci], thick), *_variants(cur[ci], reach)]
                # where the picture disagrees most, offer a corner
                comp.chains = cur
                comp.compile()
                r = np.abs(comp.residual()).sum(-1)
                if cur[ci].n_seg() < 40:
                    spots = 0
                    while r.max() > 2.5 * noise and spots < 3:
                        y, x = np.unravel_index(int(r.argmax()), r.shape)
                        r[max(0, y - 2) : y + 3, max(0, x - 2) : x + 3] = 0
                        spots += 1
                        i, t, d = _nearest(cur[ci], np.array([x + 0.5 + comp.win[0], y + 0.5 + comp.win[1]]))
                        if d > 2.0:
                            continue
                        new = [("chop", _chop(cur[ci], i, t, w * thick)) for w in (0.35, 0.55)]
                        if 0.08 < t < 0.92:
                            q = _split(cur[ci], i, t)
                            new.insert(0, ("split", q))
                            if cur[ci].h[i] is not None:
                                q = q.copy()
                                q.smooth[i + 1] = True
                                new.append(("node", q))
                        cands = [v for v in new if v[1] is not None] + cands
                scored = []
                others = sum(price(c) for j, c in enumerate(cur) if j != ci)
                for kind, v in cands:
                    if 0.9 * floor[0] + pen * (others + price(v)) > best:
                        continue  # too complicated even if it fitted best of all
                    tried += 1
                    s, out = run([v if j == ci else c.copy() for j, c in enumerate(cur)], 3)
                    if s < best - 0.5 * pen:
                        scored.append((s, kind, out))
                        if s < best - 12 * pen or len(scored) >= 4:
                            break
                if scored:
                    s, kind, out = min(scored, key=lambda q: q[0])
                    best, cur = s, out
                    progress = True
        last = run([c.copy() for c in cur], 6)
        return last if last[0] <= best else (best, cur)

    begin = [c.copy() for c in comp.chains]
    found = search([c.copy() for c in begin])
    # An outline that still breaks the rules may be a dead end of the search:
    # start once more from its plain polygon.
    for tol in (0.22, 0.45):
        fine = [not c.closed or c.fixed or c.iid in comp.ties or strokes.oddities(c, thick) < 2.5 for c in found[1]]
        if all(fine):
            break
        again = search([c.copy() if ok else strokes.polygon(q, max(tol * thick, 1.5 * tol)) for c, q, ok in zip(found[1], begin, fine)])
        if again[0] < found[0]:
            found = again
    # Or is it a letter of straight strokes (N, X, W)? Compression wears down
    # the tips of its wedges, and the search explains that by extra bends. As
    # long as the straight letter is off by no more than the error of an edge
    # and all its corners are true ones, it is the better reading.
    e = comp.at(comp.w1) - comp.at(comp.w0)
    slack = 0.5 * (0.04 + min(noise, 0.06)) ** 2 * float(np.hypot(*e.T).sum())
    for ci in range(len(begin)):
        for src, tol in ((found[1][ci], 0.25), (found[1][ci], 0.45), (begin[ci], 0.1), (begin[ci], 0.25)):
            c = found[1][ci]
            odd = strokes.oddities(c, thick)
            if not c.closed or c.fixed or c.iid in comp.ties or (all(h is None for h in c.h) and odd == 0):
                break
            v = strokes.polygon(src, max(tol * thick, 0.35))
            if len(v.p) > 24:
                continue
            s, out = run([v if j == ci else q.copy() for j, q in enumerate(found[1])], 6)
            q = out[ci]
            true = all(h is None for h in q.h) and min(abs(q.turn(i)) for i in range(len(q.p))) > math.radians(35)
            if s < found[0] or (true and strokes.oddities(q, thick) < odd and s <= found[0] + slack):
                found = s, out
    comp.chains = found[1]
    comp.compile()


def _nearest(c: Chain, q):
    best = (0, 0.5, 1e9)
    t = np.linspace(0, 1, 17)
    for i in range(c.n_seg()):
        a, h, b = c.seg(i)
        pts = a + (b - a) * t[:, None] if h is None else _basis(t) @ np.array([a, h[0], h[1], b])
        d = np.hypot(*(pts - q).T)
        j = int(d.argmin())
        if d[j] < best[2]:
            best = (i, float(t[j]), float(d[j]))
    return best


def _folded(c: Chain) -> bool:
    """Not a clean outline: crossing itself, a spike, or a handle turning
    back."""
    pts = []
    for i in range(c.n_seg()):
        a, h, b = c.seg(i)
        ch = b - a
        ln = float(np.hypot(*ch))
        if ln < 0.3:
            return True
        if h is None:
            pts.append(a[None])
        else:
            u = ch / ln
            if (h[0] - a) @ u < -0.35 * ln or (b - h[1]) @ u < -0.35 * ln or _length(a, h, b) > 3.2 * ln:
                return True
            pts.append(_basis(_T17[:-1]) @ np.array([a, h[0], h[1], b]))
        # (tangents in line are smooth only if they point the same way)
        if (c.closed or i > 0) and abs(c.turn(i)) > math.radians(120 if c.smooth[i] else 166):
            return True
    if not c.closed:
        pts.append(c.p[-1][None])
    return crosses_itself(np.concatenate(pts), c.closed)


def _unflip(c: Chain) -> bool:
    """Short handles that came out of a fit pointing backwards point along
    the outline again. The outline itself moves by next to nothing."""
    n, done = len(c.p), False
    for i in range(n):
        if not c.smooth[i] or (not c.closed and i in (0, n - 1)) or abs(c.turn(i)) < math.radians(120):
            continue
        j = (i - 1) % n  # the segment before the node
        hb, ha = c.h[j], c.h[i]
        back = c.p[i] - (hb[1] if hb is not None else c.p[j])
        fore = (ha[0] if ha is not None else c.p[(i + 1) % n]) - c.p[i]
        lb, lf = float(np.hypot(*back)), float(np.hypot(*fore))
        if ha is not None and (hb is None or lf < lb) and lf < 2.0:
            a, b = c.seg(i)[0], c.seg(i)[2]
            h = ha.copy()
            h[0] = a + back / max(lb, 1e-9) * min(0.3 * float(np.hypot(*(b - a))), max(lf, 0.3))
            c.h[i] = h
        elif hb is not None and lb < 2.0:
            a, b = c.seg(j)[0], c.seg(j)[2]
            h = hb.copy()
            h[1] = b - fore / max(lf, 1e-9) * min(0.3 * float(np.hypot(*(b - a))), max(lb, 0.3))
            c.h[j] = h
        else:
            continue
        done = True
    for i in range(c.n_seg()):  # a crumb whose own handle runs back
        a, h, b = c.seg(i)
        ln = float(np.hypot(*(b - a)))
        if h is None or not 0.3 < ln < 2.5:
            continue
        u = (b - a) / ln
        if (h[0] - a) @ u < -0.35 * ln or (b - h[1]) @ u < -0.35 * ln:
            c.h[i] = np.array([a + (b - a) / 3, b - (b - a) / 3])
            done = True
    return done


def crosses_itself(p: np.ndarray, closed: bool) -> bool:
    a, b = (p, np.roll(p, -1, 0)) if closed else (p[:-1], p[1:])
    n = len(a)
    if n > 1500:
        return False
    d = b - a
    # which side of edge i the ends of edge j are on
    s0 = d[:, None, 0] * (a[None, :, 1] - a[:, None, 1]) - d[:, None, 1] * (a[None, :, 0] - a[:, None, 0])
    s1 = d[:, None, 0] * (b[None, :, 1] - a[:, None, 1]) - d[:, None, 1] * (b[None, :, 0] - a[:, None, 0])
    opp = s0 * s1 < -1e-12
    hit = opp & opp.T
    i = np.arange(n)
    hit[i, i] = False
    hit[i, (i + 1) % n] = hit[(i + 1) % n, i] = False
    return bool(hit.any())


# ---------------------------------------------------------------- lines
@dataclass
class _Edge:
    a: int
    b: int
    ci: int
    d: np.ndarray
    ln: float
    axis: int = -1  # 0 horizontal, 1 vertical


@dataclass
class Regularity:
    axis: list = field(default_factory=list)  # (point, point, coordinate)
    parallel: list = field(default_factory=list)  # groups of edges
    offsets: list = field(default_factory=list)  # groups of points per coordinate
    widths: list = field(default_factory=list)  # (coordinate, [(i, j), ...])


def find_regularity(comp: Component, tol: float, full: bool = True) -> Regularity:
    """Which lines are horizontal, parallel, aligned or equally spaced
    within ``tol`` px."""
    P, out = comp.P, Regularity()
    edges: list[_Edge] = []
    for ci, (c, (ids, hid)) in enumerate(zip(comp.chains, comp.ref)):
        for i, h in enumerate(hid):
            if h is None:
                a, b = ids[i], ids[(i + 1) % len(ids)]
                v = P[b] - P[a]
                ln = float(np.hypot(*v))
                if ln > 1e-6:
                    edges.append(_Edge(a, b, ci, v / ln, ln))
    for c, (ids, hid) in zip(comp.chains, comp.ref):  # extreme points of curves
        for i in range(len(ids)):
            if not c.smooth[i] or c.fixed:
                continue
            l, r = hid[(i - 1) % len(hid)], hid[i % len(hid)]
            if l and r:
                v = P[r[0]] - P[l[1]]
                ln = float(np.hypot(*v))
                if ln > 1e-6 and min(abs(v)) / ln < 0.05:
                    co = int(abs(v[0]) > abs(v[1]))
                    out.axis += [(ids[i], l[1], co), (ids[i], r[0], co)]
    edges.sort(key=lambda e: -e.ln)
    lean: list[_Edge] = []  # edges that lean for certain
    for e in edges:
        off = min(abs(e.d[0]), abs(e.d[1]))
        ax = 0 if abs(e.d[0]) >= abs(e.d[1]) else 1
        host = next((q for q in lean if min(abs(e.d @ q.d), 1) > 1 - 1e-9 or _near(e, q, tol)), None)
        if host is not None and not (off * e.ln < 0.08 * tol):
            out.parallel.append((e, host))
        elif off * e.ln <= tol and off < 0.35:
            e.axis = ax
            out.axis.append((e.a, e.b, 1 - ax))
        else:
            lean.append(e)
    if not full:
        return out
    # equal offsets and stroke widths of axis-parallel lines
    for co in (0, 1):
        es = [e for e in edges if e.axis == 1 - co]
        if not es:
            continue
        val = [0.5 * (P[e.a][co] + P[e.b][co]) for e in es]
        order = np.argsort(val)
        groups, cur = [], [int(order[0])]
        for k in order[1:]:
            if val[k] - val[cur[0]] <= 0.7 * tol:
                cur.append(int(k))
            else:
                groups.append(cur)
                cur = [int(k)]
        groups.append(cur)
        pos, rep = [], []
        for g in groups:
            out.offsets.append((co, sorted({q for k in g for q in (es[k].a, es[k].b)})))
            w = np.array([es[k].ln for k in g])
            pos.append(float(np.average([val[k] for k in g], weights=w)))
            rep.append(es[g[0]].a)
        # facing lines of opposite direction that overlap: strokes
        strokes = []
        for i in range(len(groups)):
            for j in range(i + 1, len(groups)):
                if any(_faces(P, es[a], es[b], co) for a in groups[i] for b in groups[j]):
                    strokes.append((pos[j] - pos[i], rep[i], rep[j]))
                    break
        strokes.sort(key=lambda s: s[0])
        k = 0
        while k < len(strokes):
            g = [s for s in strokes[k:] if s[0] - strokes[k][0] <= 0.7 * tol]
            if len(g) > 1:
                out.widths.append((co, [(s[1], s[2]) for s in g]))
            k += len(g)
    return out


def _near(e, q, tol) -> bool:
    par = abs(float(e.d[0] * q.d[1] - e.d[1] * q.d[0]))
    per = abs(float(e.d @ q.d))
    return min(par, per) * e.ln <= 0.7 * tol and min(par, per) < 0.12


def _faces(P, a: _Edge, b: _Edge, co: int) -> bool:
    if float(a.d @ b.d) > 0:
        return False
    o = 1 - co
    lo = max(min(P[a.a][o], P[a.b][o]), min(P[b.a][o], P[b.b][o]))
    hi = min(max(P[a.a][o], P[a.b][o]), max(P[b.a][o], P[b.b][o]))
    return hi - lo > 0.3 * min(a.ln, b.ln)


def regular_rows(reg: Regularity, weight: float = 12.0):
    def rows(P):
        R, rhs = [], []

        def eq(items):
            g = np.zeros(P.size)
            for p, co, v in items:
                g[2 * p + co] += weight * v
            R.append(g)
            rhs.append(0.0)

        for a, b, co in reg.axis:
            eq([(a, co, 1.0), (b, co, -1.0)])
        for co, pts in reg.offsets:
            for q in pts[1:]:
                eq([(pts[0], co, 1.0), (q, co, -1.0)])
        for co, prs in reg.widths:
            i0, j0 = prs[0]
            for i, j in prs[1:]:
                eq([(j0, co, 1.0), (i0, co, -1.0), (j, co, -1.0), (i, co, 1.0)])
        for e, host in reg.parallel:
            d = P[host.b] - P[host.a]
            d = d / max(np.hypot(*d), 1e-9)
            if abs(e.d @ host.d) < 0.7:
                d = np.array([-d[1], d[0]])
            eq([(e.b, 1, d[0]), (e.a, 1, -d[0]), (e.b, 0, -d[1]), (e.a, 0, d[1])])
        return R, rhs

    return rows


def make_exact(comp: Component, reg: Regularity) -> None:
    """Remaining differences of a few thousandths are removed."""
    P = comp.P
    for co in (0, 1):
        up = list(range(len(P)))

        def find(i):
            while up[i] != i:
                up[i] = up[up[i]]
                i = up[i]
            return i

        for a, b, c in reg.axis:
            if c == co:
                up[find(a)] = find(b)
        for c, pts in reg.offsets:
            if c == co:
                for q in pts[1:]:
                    up[find(pts[0])] = find(q)
        groups: dict[int, list[int]] = {}
        for i in {q for a, b, c in reg.axis if c == co for q in (a, b)}:
            groups.setdefault(find(i), []).append(i)
        for g in sorted(groups.values()):
            stay = [i for i in g if not comp.free[i]]
            P[g, co] = P[stay, co].mean() if stay else P[g, co].mean()
    for c, (ids, hid) in zip(comp.chains, comp.ref):  # smooth joints
        n = len(hid)
        for i in range(len(ids)):
            if not c.smooth[i] or c.fixed:
                continue
            l, r, q = hid[(i - 1) % n], hid[i % n], P[ids[i]]
            u = q - P[l[1] if l else ids[i - 1]]
            v = P[r[0] if r else ids[(i + 1) % len(ids)]] - q
            lu, lv = np.hypot(*u), np.hypot(*v)
            if lu < 1e-6 or lv < 1e-6:
                continue
            d = u / lu if l is None else v / lv if r is None else u / lu * lu + v / lv * lv
            d = d / max(np.hypot(*d), 1e-9)
            if l is not None and r is not None and min(abs(d)) < 0.02:
                d = np.round(d)  # an extreme point: handles exactly along the axis
            if l:
                P[l[1]] = q - d * lu
            if r:
                P[r[0]] = q + d * lv
    comp.store()
    if comp.ties:
        comp.project()


# ---------------------------------------------------------------- driver
def _pm(c) -> np.ndarray:
    a = c[3] / 255.0
    return np.array([c[0] * a, c[1] * a, c[2] * a, float(c[3])])


def render(graph: VectorGraph, chains: dict[int, Chain], shape) -> np.ndarray:
    v0, v1, w = [], [], []
    t = None
    for c in chains.values():
        for i in range(c.n_seg()):
            a, h, b = c.seg(i)
            n = max(2, int(math.ceil(_length(a, h, b) / 0.45)))
            t = np.linspace(0, 1, n + 1)
            pts = a + (b - a) * t[:, None] if h is None else _basis(t) @ np.array([a, h[0], h[1], b])
            v0.append(pts[:-1])
            v1.append(pts[1:])
            w.append(np.repeat(c.delta[None], n, 0))
    return accumulate(np.concatenate(v0), np.concatenate(v1), np.concatenate(w), shape)


def _tidy(c: Chain, tol: float) -> None:
    """The last look at a finished outline: sides off an axis by no more than
    ``tol`` px are put on it, and one that crosses itself is opened up."""
    for co in (0, 1):
        n, m = len(c.p), c.n_seg()
        groups = [[i] for i in range(n)]
        at = list(range(n))
        for i in range(m):
            j = (i + 1) % n
            d = np.abs(c.p[j] - c.p[i])
            if c.h[i] is None and at[i] != at[j] and d[co] <= min(tol, 0.055 * d[1 - co]):
                g = groups[at[i]] + groups[at[j]]
                if np.ptp([c.p[q][co] for q in g]) <= 1.2 * tol:
                    k, gone = at[i], at[j]
                    groups[k], groups[gone] = g, []
                    for q in g:
                        at[q] = k
        for g in groups:
            if len(g) < 2 or (not c.closed and ({0, n - 1} & set(g))):
                continue  # (junctions are shared with other outlines)
            v = float(np.mean([c.p[q][co] for q in g]))
            for q in g:
                move = v - c.p[q][co]
                c.p[q] = c.p[q].copy()
                c.p[q][co] = v
                for seg, end in ((q, 0), ((q - 1) % n, 1)):
                    if seg < m and c.h[seg] is not None:
                        c.h[seg] = c.h[seg].copy()
                        c.h[seg][end][co] += move
        for i in range(m):  # curves leaving such a side smoothly
            j = (i + 1) % n
            if c.h[i] is not None or at[i] != at[j]:
                continue
            for q, seg, end in ((i, (i - 1) % n, 1), (j, j, 0)):
                if c.smooth[q] and seg < m and c.h[seg] is not None:
                    c.h[seg] = c.h[seg].copy()
                    c.h[seg][end][co] = c.p[q][co]
    n, m = len(c.p), c.n_seg()
    for i in range(n):  # a curve leaving back along the side it came by
        if (c.closed or 0 < i < n - 1) and abs(c.turn(i)) > math.radians(170):
            c.smooth[i] = False
            for seg, end in ((i, 0), ((i - 1) % n, 1)):
                if c.h[seg] is not None:
                    a, h, b = c.seg(seg)
                    h = h.copy()
                    h[end] = a + (b - a) / 3 if end == 0 else b - (b - a) / 3
                    # (the needle tip of a long shape turns as far; there
                    # this would bend the whole side)
                    if 0.45 * np.hypot(*(h[end] - c.h[seg][end])) <= max(tol, 0.25):
                        c.h[seg] = h
    if not _crossing(c):
        return
    for i in range(m):  # a curve drawn as its chord costs the least
        if c.h[i] is None:
            continue
        keep, c.h[i] = c.h[i], None
        if not _crossing(c):
            _sharp(c)
            return
        c.h[i] = keep
    curved = list(c.h)
    c.h = [None] * len(c.h)
    if _crossing(c):
        nodes = (list(c.p), list(c.smooth))
        for _ in range(4):
            if len(c.p) <= 4 or not c.closed:
                break
            trial = []
            for i in range(len(c.p)):
                q = c.copy()
                u, v = c.p[i] - c.p[i - 1], c.p[(i + 1) % len(c.p)] - c.p[i]
                del q.p[i], q.h[i], q.smooth[i]
                trial.append((_crossing(q), abs(u[0] * v[1] - u[1] * v[0]), i, q))
            bad, _, _, q = min(trial, key=lambda t: t[:3])
            c.p, c.h, c.smooth = q.p, q.h, q.smooth
            if not bad:
                _sharp(c)
                return
        c.p, c.smooth = nodes
        c.h = curved
        return
    for i, h in enumerate(curved):  # every curve that does no harm comes back
        c.h[i] = h
        if _crossing(c):
            c.h[i] = None
    _sharp(c)


def _sharp(c: Chain) -> None:
    for i in range(len(c.p)):
        if (c.closed or 0 < i < len(c.p) - 1) and c.smooth[i] and abs(c.turn(i)) > 0.03:
            c.smooth[i] = False


def _crossing(c: Chain) -> bool:
    T = _T97 if c.n_seg() < 14 else _T33
    pts = [c.seg(i)[0][None] if c.h[i] is None else _basis(T[:-1]) @ np.array([c.seg(i)[0], *c.h[i], c.seg(i)[2]]) for i in range(c.n_seg())]
    if not c.closed:
        pts.append(c.p[-1][None])
    return crosses_itself(np.concatenate(pts), c.closed)


def _finish_sides(graph: VectorGraph, f, chains, img, mirror, adapt: bool) -> None:
    """Single sides of a finished outline against the picture (``sides``)."""
    c = chains[f.id]
    first, second = (np.zeros(4) if s < 0 else _pm(graph.color_of(graph.shapes[s])) for s in (f.left, f.right))
    if adapt:
        first, second = first @ LUMA, second @ LUMA
    # (in letters the structure search has settled the sides already)
    q = sides.finish(c, sides.Picture(img, first, second), np.ptp(np.array(c.p), axis=0).max() >= 24)
    if q is None:
        return
    if f.id in mirror:  # still symmetric
        for k, a in mirror[f.id]:
            r = [m for m in (forms.mirrored(q, k, a, up) for up in (True, False)) if m is not None]
            r = [(max(forms.distance(forms.outline(m), c).max(), forms.distance(forms.outline(c), m).max()), i, m) for i, m in enumerate(r)]
            if not r:
                return
            q = min(r, key=lambda v: v[:2])[2]
    chains[f.id] = q


def _copies(graph: VectorGraph, chains, prims, mirror, tol: float = 0.15) -> None:
    """Shapes found to be repeats become exact copies of the cleanest one,
    where that moves no outline by more than ``tol`` px."""
    groups: dict[int, list] = {}
    for s in graph.shapes.values():
        if s.repeat_group is not None:
            groups.setdefault(s.repeat_group, []).append(s)
    for g in groups.values():
        ok = [s for s in g if len(s.loops[0]) == 1 and s.loops[0][0][0] in chains and chains[s.loops[0][0][0]].closed]
        # (two small letters sampled at different places of the pixel grid
        # tell more together than one copied over the other)
        ok = [s for s in ok if np.ptp(np.array(chains[s.loops[0][0][0]].p), axis=0).max() >= 24]
        if len(ok) < 2:
            continue
        ids = [s.loops[0][0][0] for s in ok]
        root = min(ids, key=lambda i: (len(chains[i].p), i))
        src = chains[root]
        line = forms.outline(src)
        for s, iid in zip(ok, ids):
            if iid == root:
                continue
            c = chains[iid]
            own = forms.outline(c)
            best = None
            for q in range(4):
                R = np.array([[1, 0], [0, 1]]) if q == 0 else np.array([[0, -1], [1, 0]]) if q == 1 else -np.eye(2) if q == 2 else np.array([[0, 1], [-1, 0]])
                p = line @ R.T
                t = 0.5 * (own.min(0) + own.max(0) - p.min(0) - p.max(0))
                d = max(forms.distance(p + t, c).max(), forms.distance((own - t) @ R, src).max())
                if best is None or d < best[0] - 1e-3:
                    best = (d, R, t, q)
            d, R, t, q = best
            if d > tol:
                continue
            new = src.copy()
            new.iid, new.delta = c.iid, c.delta
            new.p = [R @ v + t for v in src.p]
            new.h = [None if h is None else h @ R.T + t for h in src.h]
            if (forms.area(forms.outline(new)) > 0) != (forms.area(own) > 0):
                n = len(new.p)
                new.p = new.p[::-1]
                new.smooth = src.smooth[::-1]
                new.h = [None if h is None else h[::-1] for h in new.h[: n - 1][::-1] + [new.h[-1]]]
            chains[iid] = new
            if root in mirror:
                mirror[iid] = [((k + q) % 2, float((R @ (np.eye(2)[k] * a) + t)[(k + q) % 2])) for k, a in mirror[root]]


_LENGTHS = ("cx", "cy", "r", "rx", "ry", "width", "height", "radius", "outer_radius", "inner_radius")


def _scaled(d: dict, k: float) -> dict:
    return {q: round(v * k, 4) if q in _LENGTHS else v for q, v in d.items()}


def _polygon(prim: dict, c: Chain, k: float) -> dict | None:
    """A recognised polygon described by its fitted corners, or None when
    the outline is no longer that polygon."""
    p = np.array(c.p) * k
    if any(h is not None for h in c.h):
        return None
    if len(p) == 4 and prim.get("type") == "rectangle":
        e = np.abs(np.diff(np.concatenate([p, p[:1]]), axis=0))
        if e.min(1).max() < 1e-3:
            lo, hi = p.min(0), p.max(0)
            return {"type": "rectangle", "cx": round(float(lo[0] + hi[0]) / 2, 4), "cy": round(float(lo[1] + hi[1]) / 2, 4), "width": round(float(hi[0] - lo[0]), 4), "height": round(float(hi[1] - lo[1]), 4), "rotation": 0.0}
    if (prim.get("type"), len(p)) in (("triangle", 3), ("quadrilateral", 4), ("rectangle", 4)):
        return {"type": "triangle" if len(p) == 3 else "quadrilateral", "points": p.round(3).tolist()}
    return None


# Lossy pictures keep colour at half the resolution and more coarsely than
# brightness: their edges are where the brightness says. Colours as rows
# times this matrix: brightness in full, colour differences at a quarter.
_Y, _CB, _CR = (0.299, 0.587, 0.114), (-0.1687, -0.3313, 0.5), (0.5, -0.4187, -0.0813)
LUMA = np.zeros((4, 4))
LUMA[:3, 0], LUMA[:3, 1], LUMA[:3, 2], LUMA[3, 3] = np.multiply(_Y, math.sqrt(3)), np.multiply(_CB, 0.25), np.multiply(_CR, 0.25), 1.0


def measure_blur(full: np.ndarray, img: np.ndarray, guess: float) -> float:
    """Blur of the picture (Gaussian sigma, px) beyond plain anti-aliasing:
    the one that turns the rendered outlines into what the picture shows.

    The width of an edge alone underestimates it around thin strokes, and a
    fit with too little blur swells every stroke to make up for it."""
    edge = np.abs(ndimage.sobel(full, 0)).sum(-1) + np.abs(ndimage.sobel(full, 1)).sum(-1)
    zone = ndimage.binary_dilation(edge > 40, iterations=2)
    if zone.sum() < 50:
        return guess

    def misfit(s):
        d = (ndimage.gaussian_filter(full, (s, s, 0)) if s > 0 else full) - img
        e = np.sort((d[zone] ** 2).sum(-1))
        return float(e[: int(0.85 * len(e))].mean())  # corners cut by the tracer left out

    grid = np.array([0.0, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.2, 1.5, 2.0])
    cost = np.array([misfit(s) for s in grid])
    i = int(cost.argmin())
    if i == len(grid) - 1:
        return guess
    if i == 0:
        return 0.0
    s = np.linspace(grid[i - 1], grid[i + 1], 7)[1:-1]
    s = float(s[int(np.argmin([misfit(q) for q in s]))])
    return s


def choose_blur(groups, chains, img, full, guess: float) -> float:
    """Of the plausible blurs, the one under which a quick fit of some
    outlines explains the picture best."""
    options = sorted({round(q, 3) for q in (0.0, guess, measure_blur(full, img, guess))})
    if len(options) < 2:
        return options[0]
    trial = []
    for ids in groups:
        if all(chains[i].fixed for i in ids) or not 8 <= sum(len(chains[i].p) for i in ids) <= 90:
            continue
        d = max(float(np.linalg.norm(chains[i].delta)) for i in ids)
        if d >= 60:
            trial.append((ids, 1.0 / d))
    if not trial:
        return guess
    trial = trial[:: max(1, len(trial) // 10)][:12]
    cost = []
    for psf in options:
        c = 0.0
        for ids, sc in trial:
            comp = Component([chains[i].copy() for i in ids], img, full, psf, sc)
            try:
                c += comp.solve(5, comp.joint_rows())
            except np.linalg.LinAlgError:
                c += comp.cost()
        cost.append(c)
    if TRACE is not None:
        TRACE.append(("blur", options, [round(c, 2) for c in cost]))
    return options[int(np.argmin(cost))]


def refine_graph(graph: VectorGraph, rgba: np.ndarray, *, psf: float, noise: float, small: float = 8.0, tol: float = 0.5, symmetry: float = 0.0, adapt: bool = False, progress=None, max_points: int = 420) -> dict:
    """Fit every outline of flat artwork to ``rgba`` (source resolution)."""
    k = 1.0 / graph.scale
    img = rgba.astype(np.float64)
    img[..., :3] *= img[..., 3:4] / 255.0
    none = np.zeros(4)
    chains: dict[int, Chain] = {}
    for f in graph.interfaces.values():
        if not f.segments:
            continue
        c = chain_from_segments(f, k)
        if not c.h:
            continue
        col = [none if s < 0 else _pm(graph.color_of(graph.shapes[s])) for s in (f.left, f.right)]
        c.delta = col[1] - col[0]
        c.fixed = f.border
        chains[f.id] = c
    shape = img.shape[:2]
    full = render(graph, chains, shape)
    if np.abs(full - img).mean() > np.abs(-full - img).mean():  # orientation convention
        for c in chains.values():
            c.delta = -c.delta
        full = -full
    contrast = {i: float(np.abs(c.delta).max()) for i, c in chains.items()}
    if adapt:
        full, img = full @ LUMA, img @ LUMA
        for c in chains.values():
            c.delta = c.delta @ LUMA
    prims, owner = {}, {}
    for s in graph.shapes.values():
        if s.primitive and s.loops and len(s.loops[0]) == 1:
            iid = s.loops[0][0][0]
            owner[iid] = s
            prims[iid] = {q: v * k if q in _LENGTHS and isinstance(v, (int, float)) else v for q, v in s.primitive.items()}
        elif s.primitive:
            s.primitive = None  # its outline is fitted piece by piece
    groups = _components(graph, chains, max_points)
    psf = choose_blur(groups, chains, img, full, psf)
    keep: set[int] = set()
    mirror: dict[int, list] = {}
    stats = {"outlines": 0, "blur": round(psf, 3), "before": 0.0, "after": 0.0}
    for gi, ids in enumerate(groups):
        if progress and gi % 8 == 0:
            progress(gi / len(groups), "fitting outlines to the picture")
        cs = [chains[i].copy() for i in ids]
        if all(c.fixed for c in cs):
            continue
        if max(contrast[c.iid] for c in cs) < 12:
            continue
        sc = 1.0 / max(float(np.linalg.norm(c.delta)) for c in cs)
        comp = Component(cs, img, full, psf, sc)
        before = comp.draw()
        try:
            c0, c1 = _fit_component(comp, noise * 255 * sc if noise else 0.03, small, tol, symmetry, prims, adapt)
        except np.linalg.LinAlgError:
            continue
        if not np.isfinite(comp.P).all() or c1 > 1.02 * c0 + 0.05:
            continue
        diff = (comp.draw() - before) @ comp.V.T / sc
        x0, y0, x1, y1 = comp.win
        full[y0:y1, x0:x1] += diff
        for c in comp.chains:
            chains[c.iid] = c
            d = comp.desc.get(c.iid)
            if d and d[0] == "mirror":
                mirror[c.iid] = d[1]
            elif d:
                owner[c.iid].primitive = _scaled(forms.primitive_json(d, comp.ties[c.iid], forms.vector(c)), 1.0 / k)
                keep.add(c.iid)
        stats["outlines"] += len(ids)
        stats["before"] += c0
        stats["after"] += c1
    if tol > 0:
        for iid in chains:
            f = graph.interfaces[iid]
            if f.border or iid in keep or contrast[iid] < 12:
                continue
            _finish_sides(graph, f, chains, img, mirror, adapt)
    _copies(graph, chains, prims, mirror)
    for iid, c in chains.items():
        if not c.fixed and iid not in keep:
            _tidy(c, 0.5 * tol)
    for iid, c in chains.items():
        f = graph.interfaces[iid]
        if f.border:
            continue
        f.segments = chain_to_segments(c, 1.0 / k)
        if not f.closed:
            for nid, q in ((f.start, f.segments[0].start()), (f.end, f.segments[-1].end())):
                graph.nodes[nid].x, graph.nodes[nid].y = q
    for iid, s in owner.items():
        if iid not in keep:
            s.primitive = _polygon(s.primitive, chains[iid], 1.0 / k) if iid in chains else None
    for s in graph.shapes.values():
        if s.loops and len(s.loops[0]) == 1 and s.loops[0][0][0] in mirror:
            axes = mirror[s.loops[0][0][0]]
            mid = [next((a / k for q, a in axes if q == d), None) for d in (0, 1)]
            pts = forms.outline(chains[s.loops[0][0][0]]) / k
            box = 0.5 * (pts.min(0) + pts.max(0))
            s.symmetry = {
                "mirror": [{"angle": round(math.pi / 2, 5) if q == 0 else 0.0, "axis": "horizontal" if q else "vertical"} for q, _ in axes],
                "rotation": (s.symmetry or {}).get("rotation", 1),
                "center": [round(float(box[d] if mid[d] is None else mid[d]), 3) for d in (0, 1)],
            }
    for f in graph.interfaces.values():
        if f.border:
            f.segments = [Line(graph.nodes[f.start].pt, graph.nodes[f.end].pt)] if not f.closed else f.segments
    return stats


def _fit_component(comp: Component, noise: float, small: float, tol: float, symmetry: float = 0.0, prims: dict | None = None, adapt: bool = False):
    prims = prims or {}
    c0 = comp.cost()
    size = np.ptp(np.array([p for c in comp.chains for p in c.p]), axis=0).max()
    thick = _thickness(comp)
    folds = sum(_folded(c) for c in comp.chains)
    comp.desc = {}
    states = [(c0, [c.copy() for c in comp.chains], {}, {})]

    def settle(limit):
        """Keep the present state unless it is worse than ``limit``."""
        nonlocal folds
        c = comp.cost()
        fine = np.isfinite(comp.P).all() and sum(_folded(q) for q in comp.chains) <= folds
        if c <= limit and fine:
            folds = sum(_folded(q) for q in comp.chains)
            states.append((c, [q.copy() for q in comp.chains], dict(comp.ties), dict(comp.desc)))
            return True
        if TRACE is not None:
            TRACE.append((comp.win, round(c, 3), round(limit, 3), fine))
        comp.chains = [q.copy() for q in states[-1][1]]
        comp.ties, comp.desc = dict(states[-1][2]), dict(states[-1][3])
        comp.compile()
        return False

    noise = max(noise, 0.02)
    e = comp.at(comp.w1) - comp.at(comp.w0)
    length = float(np.hypot(*e.T).sum())
    slack = 8 * noise * noise
    large = thick >= small
    comp.solve(5, comp.joint_rows())
    settle(c0 + slack)
    r = np.abs(comp.residual())
    edge = comp.draw()[..., 0]
    near = r[np.hypot(ndimage.sobel(edge, 0), ndimage.sobel(edge, 1)) > 0.5]
    if adapt and near.size > 20:  # compression noise, measured where it matters
        noise = max(noise, 1.2 * float(np.median(near)))
    # misfit of an outline moved by no more than the error of an edge
    shift = (0.04 + min(noise, 0.06)) ** 2 * length * (1.0 if tol > 0 else 0.25)

    def recognised():
        """Circles, ellipses and rounded boxes stay exactly that."""
        for ci, c in enumerate(comp.chains):
            form = forms.primitive(c, prims[c.iid]) if c.iid in prims and not c.fixed else None
            if form is None:
                continue
            spare = _freedom(c) - form[1].shape[1]
            comp.chains[ci], comp.ties[c.iid], comp.desc[c.iid] = form
            comp.compile()
            comp.solve(6, comp.joint_rows())
            settle(1.3 * states[-1][0] + shift if large else states[-1][0] + 5 * noise * noise * max(spare, 0.0) + 0.3 * shift)

    def boxes():
        """A small bar reads as an ellipse once its corners are blurred away;
        the picture decides which of the two it is."""
        for ci, c in enumerate(comp.chains):
            if c.fixed or not c.closed or c.n_seg() > 12:
                continue
            pts = forms.outline(c)
            lo, hi = pts.min(0), pts.max(0)
            w, h = hi - lo
            if min(w, h) < 1.0 or max(w, h) > 30 or abs(forms.area(pts)) < 0.7 * w * h:
                continue
            q = [np.array(v, float) for v in ((lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1]))]
            if forms.area(pts) * forms.area(np.array(q)) < 0:
                q = q[::-1]
            n = c.copy()
            n.p, n.h, n.smooth = q, [None] * 4, [False] * 4
            spare = (4 if c.iid in comp.ties else _freedom(c)) - 4
            comp.chains[ci] = n
            comp.ties.pop(c.iid, None)
            comp.desc.pop(c.iid, None)
            comp.compile()
            comp.solve(6, comp.joint_rows(regular_rows(find_regularity(comp, tol, False))))
            # (ellipses this thin are rare, bars are not)
            settle((1.5 if max(w, h) > 2.5 * min(w, h) else 1.02) * states[-1][0] + 5 * noise * noise * max(spare, 0))

    def plain():
        """Straight stretches between corners or roundings as one line, no
        waves where the picture shows none."""

        def put(todo):
            old = [q.copy() for q in comp.chains]
            length = 0.0
            for ci, c in enumerate(comp.chains):
                # from the far end, so that earlier positions stay valid
                for s0, s1, kind in sorted((w for j, w in todo if j == ci), reverse=True):
                    q = forms.put_side(comp.chains[ci], s0, s1, kind)
                    if q is not None:
                        comp.chains[ci] = q
                        length += s1 - s0
            if not length:
                comp.chains = old
                return True
            comp.compile()
            comp.solve(5, comp.joint_rows())
            if any([_unflip(q) for j, q in enumerate(comp.chains) if loose[j]]):
                comp.compile()
            # an edge off by some hundredths of a pixel is the same edge
            return settle(states[-1][0] + 0.06**2 * length + 15 * noise * noise * len(todo))

        todo = [(ci, w) for ci, c in enumerate(comp.chains) if loose[ci] for w in forms.plain_sides(c, 0.35)]
        if todo and not put(todo):
            for ci in range(len(comp.chains)):
                if not loose[ci]:
                    continue
                tried = 0
                at = 0
                while tried < 12:
                    mine = forms.plain_sides(comp.chains[ci], 0.35)
                    if at >= len(mine):
                        break
                    tried += 1
                    before = len(mine)
                    put([(ci, mine[at])])
                    at += len(forms.plain_sides(comp.chains[ci], 0.35)) >= before

    if large:
        recognised()
    if not large and size < 120 and sum(c.n_seg() for c in comp.chains) < 90:
        improve(comp, min(3.0, max(1.9, 0.9 * thick)), noise, thick)
        settle(states[-1][0] + 20 * slack + 0.5 * shift)
    if not large:
        recognised()
        boxes()
    loose = [not (c.fixed or c.iid in comp.ties) for c in comp.chains]
    if tol > 0:
        comp.chains = [forms.straighten(c, (0.5 if large else 0.3) * tol) if ok else c for c, ok in zip(comp.chains, loose)]
        comp.compile()
        comp.solve(4, comp.joint_rows())
        settle(1.1 * states[-1][0] + 0.5 * shift)
        if any([ok and forms.round_corners(c, 0.5 * tol) for c, ok in zip(comp.chains, loose)]):
            comp.compile()
            comp.solve(4, comp.joint_rows())
            settle(1.15 * states[-1][0] + shift)
    if tol > 0 and large:
        plain()
        for ci, c in enumerate(comp.chains):
            q = forms.unbevel(c) if loose[ci] else None
            if q is not None:
                crumbs = c.n_seg() - q.n_seg()
                comp.chains[ci] = q
                comp.compile()
                comp.solve(5, comp.joint_rows())
                settle(states[-1][0] + 0.15 * crumbs)
    # nodes at the extreme points, as few others as the shape allows
    for eps in (0.2, 0.1):
        comp.chains = [forms.canonical(c, eps) if ok else c for c, ok in zip(comp.chains, loose)]
        comp.compile()
        comp.solve(5, comp.joint_rows(regular_rows(find_regularity(comp, 0.0, False))))
        if settle(1.1 * states[-1][0] + 0.15 * shift):
            break
    def worth(ci):
        """Misfit of the picture and breaches of the rules of strokes, for
        another outline in place of one."""
        def f(q):
            keep = comp.chains
            comp.chains = [q if j == ci else v for j, v in enumerate(keep)]
            comp.compile()
            cost = comp.cost()
            comp.chains = keep
            comp.compile()
            return cost + 5 * noise * noise * (_freedom(q) + strokes.oddities(q, thick))

        return f

    if symmetry > 0:
        for ci, c in enumerate(comp.chains):
            if c.fixed or not c.closed or c.iid in comp.ties or c.n_seg() > 160:
                continue
            form = forms.symmetric(c, min(symmetry, 0.06 * size), None if large else worth(ci))
            if form is None:
                continue
            comp.chains[ci], comp.ties[c.iid] = form[0], form[1]
            comp.compile()
            comp.solve(5, comp.joint_rows())
            comp.project()
            comp.desc[c.iid] = ("mirror", form[2])
            settle(1.25 * states[-1][0] + 1.5 * shift)
    if any(_folded(c) for c in comp.chains) and not large:
        _untangle(comp, states, settle, noise)
    done = False
    allowed = max(shift, (0.2 * tol) ** 2 * length)
    for share, full, extra in ((1.0, True, shift), (1.0, False, shift), (0.5, True, shift), (1.0, False, allowed), (0.5, False, allowed)):
        if tol <= 0 or done:
            break
        for _ in range(3):  # the second look sees the lines already straight
            reg = find_regularity(comp, tol * share, full)
            comp.solve(4, comp.joint_rows(regular_rows(reg)))
        make_exact(comp, reg)
        done = settle(1.25 * states[-1][0] + extra)
    if not done:  # at least what is off by a few hundredths of a pixel
        for reg in (find_regularity(comp, 0.3 * tol, False), Regularity()):
            make_exact(comp, reg)
            if settle(1.25 * states[-1][0] + allowed):
                break
    if tol > 0 and any([forms.round_corners(c, 0.5 * tol) for c in comp.chains if not c.fixed and c.iid not in comp.ties]):
        comp.compile()
        settle(1.25 * states[-1][0] + shift)
    return c0, states[-1][0]


def _untangle(comp: Component, states, settle, noise: float) -> None:
    """Outlines still crossing themselves: the cheapest clean variant."""
    for ci in range(len(comp.chains)):
        for _ in range(3):
            c = comp.chains[ci]
            if c.fixed or not c.closed or c.iid in comp.ties or not _folded(c):
                break
            base, best = [q.copy() for q in comp.chains], None
            for _, v in _variants(c, 3.0):
                comp.chains = [v if j == ci else q.copy() for j, q in enumerate(base)]
                comp.compile()
                cost = comp.solve(3, comp.joint_rows()) + 0.5 * (len(c.p) - len(v.p) < 0) + 5 * sum(_folded(q) for q in comp.chains)
                if best is None or cost < best[0]:
                    best = (cost, [q.copy() for q in comp.chains])
            comp.chains = best[1] if best else base
            comp.compile()
    settle(states[-1][0] + 1.5)


def _thickness(comp: Component) -> float:
    """Typical stroke thickness: 2 x area / perimeter."""
    e = comp.at(comp.w1) - comp.at(comp.w0)
    m = comp.at(comp.wm)
    per = float(np.hypot(*e.T).sum())
    area = abs(float((m[:, 0] * e[:, 1]).sum()))
    return 2 * area / max(per, 1e-6)


def _components(graph: VectorGraph, chains, max_points: int) -> list[list[int]]:
    def split(use_shapes: bool, ids):
        up = {i: i for i in ids}

        def find(i):
            while up[i] != i:
                up[i] = up[up[i]]
                i = up[i]
            return i

        at: dict[int, int] = {}
        for i in ids:
            f = graph.interfaces[i]
            if f.border:
                continue
            for n in () if f.closed else (f.start, f.end):
                if graph.nodes[n].border:
                    continue
                if n in at:
                    up[find(i)] = find(at[n])
                at[n] = i
        if use_shapes:
            for s in graph.shapes.values():
                own = [i for lp in s.loops for i, _ in lp if i in up]
                box = np.ptp(np.array([p for i in own for p in chains[i].p]), axis=0).max() if own else 0.0
                if len(s.loops) <= 5 and box < 120 and not any(graph.interfaces[i].border for i in own):
                    for i in own[1:]:
                        up[find(i)] = find(own[0])
        out: dict[int, list[int]] = {}
        for i in ids:
            out.setdefault(find(i), []).append(i)
        return list(out.values())

    size = lambda g: sum(len(chains[i].p) + 2 * sum(h is not None for h in chains[i].h) for i in g)  # noqa: E731
    res = []
    for g in split(True, list(chains)):
        parts = [g] if size(g) <= max_points else split(False, g)
        res += [q for q in parts if size(q) <= 2 * max_points]
    return res


__all__ = ["refine_graph", "Component", "Chain", "render"]

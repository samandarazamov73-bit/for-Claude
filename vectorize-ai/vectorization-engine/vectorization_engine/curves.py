"""Stage 6 — curve optimisation for every interface of the graph."""
from __future__ import annotations

import math
from dataclasses import dataclass

import numpy as np

from geometry_engine import CornerOptions, CurveOptions, Line, fit_closed, fit_open, move_endpoint
from geometry_engine.fitting import merge_collinear
from geometry_engine.primitives import Affine

from .graph import VectorGraph
from .options import ProcessingOptions


# Detail levels (normal, high, max, photo): curve tolerance and fairing scale,
# and how strongly weak (texture) boundaries are simplified.
DETAIL_TOL = (1.0, 0.85, 0.7, 0.6)
DETAIL_SIGMA = (1.0, 1.0, 1.0, 0.6)
DETAIL_RELAX = (1.0, 1.0, 1.0, 0.3)


@dataclass
class FitParams:
    tolerance: float
    sigma: float
    curve: CurveOptions
    corner: CornerOptions
    hard_edges: bool
    relax: float = 1.0  # how much weak boundaries are simplified (0..1)


def fit_parameters(opts: ProcessingOptions, soft_edge_ratio: float, compressed: bool, edge_width: float) -> FitParams:
    hard = soft_edge_ratio < 0.12
    # JPEG noise in edge positions still needs the "max" amount of fairing
    lv = min(opts.detail_level, 2) if compressed else opts.detail_level
    if opts.fit_tolerance > 0:
        tol = float(opts.fit_tolerance)
    else:
        tol = 0.75 if hard else 0.5
        if compressed:
            tol += 0.15
        tol *= DETAIL_TOL[lv]
    sigma = (1.6 if hard else (1.2 if compressed else 0.9)) * DETAIL_SIGMA[lv]
    scale = max(2.0, min(4.0, 1.1 * edge_width + 0.9)) + (0.5 if hard else 0.0)
    curve = CurveOptions(
        tolerance=tol,
        allow_cubic=opts.curves_cubic,
        allow_quadratic=opts.curves_quadratic,
        allow_arcs=opts.curves_arcs,
    )
    corner = CornerOptions(mode=opts.corners_mode, strength=opts.corners_strength, scale=scale)
    return FitParams(tol, sigma, curve, corner, hard, DETAIL_RELAX[lv])


def _weakness(contrast: float) -> float:
    return float(np.clip((70.0 - contrast) / 70.0, 0.0, 1.0))


def adaptive_tolerance(base: float, contrast: float, relax: float = 1.0) -> float:
    """Weak (low-contrast) boundaries are simplified more aggressively."""
    return base * (1.0 + 0.9 * relax * _weakness(contrast))


def adaptive_sigma(base: float, contrast: float, relax: float = 1.0) -> float:
    """Low-contrast boundaries are iso-lines of smooth shading: their pixel
    position is noisy (a small colour error moves them far), so they are
    faired more strongly; strong edges keep the base smoothing. At high
    detail levels (``relax`` < 1) the texture boundaries keep their shape."""
    return base * (1.0 + 1.6 * relax * _weakness(contrast))


def fit_interface(f, g: VectorGraph, p: FitParams, max_radius: float, zoom: float = 1.0) -> None:
    """Fit curves to one interface. With ``zoom`` != 1 the samples are
    fitted in scaled coordinates and the curves scaled back."""
    if zoom != 1.0 and not f.border:
        a, b = (g.nodes[f.start].pt, g.nodes[f.end].pt) if not f.closed else (None, None)
        samples = f.samples
        f.samples = samples * zoom
        try:
            _fit_interface(f, g, p, max_radius * zoom, zoom)
        finally:
            f.samples = samples
        back = Affine.scale(1.0 / zoom)
        segs = [t for s in f.segments for t in s.transformed(back)]
        if a is not None and segs:
            if segs[0].start() != a:
                segs = move_endpoint(segs[0], a, at_end=False) + segs[1:]
            if segs[-1].end() != b:
                segs = segs[:-1] + move_endpoint(segs[-1], b, at_end=True)
        f.segments = segs
        return
    _fit_interface(f, g, p, max_radius, 1.0)


def _fit_interface(f, g: VectorGraph, p: FitParams, max_radius: float, zoom: float) -> None:
    def node(i):
        x, y = g.nodes[i].pt
        return (x * zoom, y * zoom) if zoom != 1.0 else (x, y)

    if f.border:
        a, b = node(f.start), node(f.end)
        f.segments = [Line(a, b)]
        return
    pts, w = f.samples, f.weights
    tol = adaptive_tolerance(p.tolerance, f.contrast, p.relax)
    sigma = adaptive_sigma(p.sigma, f.contrast, p.relax)
    copts = CurveOptions(tolerance=tol, allow_cubic=p.curve.allow_cubic, allow_quadratic=p.curve.allow_quadratic, allow_arcs=p.curve.allow_arcs)
    if f.closed:
        if pts.shape[0] < 3:
            q = tuple(pts[0])
            f.segments = [Line(q, q)]
            return
        f.segments = fit_closed(pts, w, copts, p.corner, sigma, max_radius).segments
        return
    a, b = node(f.start), node(f.end)
    length = float(np.sqrt((np.diff(pts, axis=0) ** 2).sum(1)).sum())
    if pts.shape[0] <= 3 or length < 1.5:
        f.segments = [Line(a, b)]
        return
    segs = fit_open(pts, w, copts, p.corner, sigma, max_radius).segments
    # guarantee exact attachment to the (refined) junctions
    if segs[0].start() != a:
        segs = move_endpoint(segs[0], a, at_end=False) + segs[1:]
    if segs[-1].end() != b:
        segs = segs[:-1] + move_endpoint(segs[-1], b, at_end=True)
    f.segments = segs


def fit_all(g: VectorGraph, p: FitParams, progress=None, zoomed: dict | None = None) -> None:
    """``zoomed``: interface id -> (zoom, params) for interfaces fitted in
    scaled coordinates (outlines of large shapes in an enlarged image are
    fitted in source pixels)."""
    max_radius = 4.0 * max(g.width, g.height)
    items = list(g.interfaces.values())
    total = max(1, len(items))
    step = max(1, total // 40)
    zoomed = zoomed or {}
    for i, f in enumerate(items):
        if f.id in zoomed:
            zoom, pf = zoomed[f.id]
            fit_interface(f, g, pf, max_radius, zoom)
        else:
            fit_interface(f, g, p, max_radius)
        if progress and i % step == 0:
            progress(i / total, f"fitting curves {i}/{total}")


def finalize_interfaces(g: VectorGraph, tol: float) -> None:
    for f in g.interfaces.values():
        segs = [s for s in f.segments]
        if len(segs) > 1:
            segs = merge_collinear(segs, tol * 0.25)
        # drop degenerate pieces while keeping continuity
        clean = [s for s in segs if s.kind != "L" or math.dist(s.start(), s.end()) > 1e-7]
        if not clean:
            clean = segs[:1]
        f.segments = clean

"""The one clean model every writer draws from.

``clean_items`` turns the Vector Graph (shared borders between regions) into
plain filled shapes:

* the background is found from the image border and left out, and so are
  areas of the background colour inside shapes: they stay holes;
* one shape is one object. Seams between touching colours are avoided by
  painting order: a shape fills the holes other shapes cover, and reaches a
  fraction of a pixel under neighbours painted after it;
* outer contours run one way, holes the other (``nonzero`` and ``evenodd``
  give the same picture);
* a contour starts at a real corner (or an extreme point), has no redundant
  nodes on straight sides and is closed by the close operator alone.
"""
from __future__ import annotations

import math

import numpy as np

from geometry_engine import Affine, CubicBezier, Line, Segment, path_flatten, reverse_path, signed_area
from geometry_engine.paint import GradientPaint


# ------------------------------------------------------------------ background
def background_shapes(graph, enclosed: bool = True) -> set[int]:
    """Shapes of the background colour: the colour that owns the image
    border. Empty when no single colour does (a photo, a full-bleed picture)
    or when the border is already transparent."""
    per: dict[int, float] = {}
    on_border: set[int] = set()
    for f in graph.interfaces.values():
        if not f.border:
            continue
        sid = f.left if f.left >= 0 else f.right
        s = graph.shapes.get(sid)
        if s is None:
            continue
        key = -1 if s.transparent else (-2 if s.fill else s.color)
        per[key] = per.get(key, 0.0) + sum(g.length() for g in f.segments)
        on_border.add(sid)
    total = sum(per.values())
    if total <= 0:
        return set()
    col, share = max(per.items(), key=lambda kv: kv[1])
    flat = bool(graph.stats.get("flat_artwork", len(graph.palette) <= 16))
    if col < 0 or share / total < (0.5 if flat else 0.9):
        return set()
    ref = np.array(graph.palette[col], float)
    near = {i for i, c in enumerate(graph.palette) if c[3] == 255 and np.abs(np.array(c, float) - ref).max() <= 10}
    out = set()
    for s in graph.shapes.values():
        if not s.transparent and not s.fill and s.color in near and (s.id in on_border or (enclosed and flat)):
            out.add(s.id)
    return out


# ------------------------------------------------------------------ loops
def _tangent(seg: Segment, at_end: bool) -> np.ndarray:
    return np.asarray(seg.end_tangent() if at_end else seg.start_tangent(), float)


def _shift(segs: list[Segment], d: float) -> list[Segment]:
    """Path moved by ``d`` to its outer side ((ty, -tx)); hidden geometry, so
    handles are simply carried along with their nodes."""
    if not segs or d <= 0:
        return segs
    cubs: list[Segment] = []
    for s in segs:
        cubs += [s] if isinstance(s, Line) else s.to_cubics()
    closed = math.dist(cubs[0].start(), cubs[-1].end()) < 1e-9
    nrm = []
    for s in cubs:
        for end in (False, True):
            t = _tangent(s, end)
            nrm.append(np.array([t[1], -t[0]]))
    m = len(cubs)
    v = []
    for i in range(m + 1):
        a = nrm[2 * i - 1] if i > 0 else (nrm[-1] if closed else nrm[0])
        b = nrm[2 * i] if i < m else (nrm[0] if closed else nrm[-1])
        k = a + b
        q = float(k @ k)
        v.append(2 * k / q if q > 0.8 else k / max(math.sqrt(q), 1e-6))
    out: list[Segment] = []
    for i, s in enumerate(cubs):
        a, b = d * v[i], d * v[i + 1]
        p0, p1 = tuple(np.add(s.start(), a)), tuple(np.add(s.end(), b))
        if isinstance(s, Line):
            out.append(Line(p0, p1))
        else:
            out.append(CubicBezier(p0, tuple(np.add(s.p1, a)), tuple(np.add(s.p2, b)), p1))
    return out


def _join(out: list[Segment], segs: list[Segment]) -> None:
    if out and segs and math.dist(out[-1].end(), segs[0].start()) > 1e-9:
        out.append(Line(out[-1].end(), segs[0].start()))
    out.extend(segs)


def normalise_loop(segs: list[Segment], outer: bool, tol: float = 0.02) -> list[Segment]:
    """Cyclic clean-up of one contour (see the module docstring). A final
    straight edge back to the start is kept in the model; writers leave it to
    the close operator."""
    segs = [s for s in segs if not (isinstance(s, Line) and math.dist(s.p0, s.p1) < 1e-9)]
    if not segs:
        return segs
    if (signed_area(path_flatten(segs, 0.2)) > 0) != outer:
        segs = reverse_path(segs)
    # straight sides: one edge each, also across the old starting point
    changed = True
    while changed and len(segs) > 2:
        changed = False
        for i in range(len(segs)):
            a, b = segs[i - 1], segs[i]
            if not (isinstance(a, Line) and isinstance(b, Line)):
                continue
            p, q, r = (np.asarray(x, float) for x in (a.p0, a.p1, b.p1))
            ln = float(np.hypot(*(r - p)))
            if ln < 1e-9:
                continue
            off = abs(float((r - p)[0] * (q - p)[1] - (r - p)[1] * (q - p)[0])) / ln
            if off <= tol and -1e-9 <= float((q - p) @ (r - p)) / ln**2 <= 1 + 1e-9:
                segs[i - 1] = Line(a.p0, b.p1)
                del segs[i]
                changed = True
                break
    # start: a corner reached by a straight edge, else any node reached by
    # one, else a corner, else the topmost node
    best, best_key = 0, None
    for i in range(len(segs)):
        t0, t1 = _tangent(segs[i - 1], True), _tangent(segs[i], False)
        turn = abs(math.atan2(t0[0] * t1[1] - t0[1] * t1[0], float(t0 @ t1)))
        p = segs[i].start()
        line_in = isinstance(segs[i - 1], Line)
        # (a straight last edge is left to closepath; a curve has to be written
        # up to its end point, which is the first point again)
        key = (0 if line_in and turn > 0.3 else 1 if line_in else 2 if turn > 0.3 else 3, round(p[1], 2), round(p[0], 2))
        if best_key is None or key < best_key:
            best, best_key = i, key
    return segs[best:] + segs[:best]


# ------------------------------------------------------------------ items
def clean_items(graph, opts, m: Affine):
    """(shape, colour, loops, paint, hidden geometry changed?) in painting
    order; coordinates transformed by ``m``."""
    hidden = background_shapes(graph) if opts.background == "transparent" else set()
    drawn = [s for s in graph.drawable_shapes() if s.id not in hidden and s.loops]
    if not drawn:  # one colour everywhere: that colour is the picture
        hidden, drawn = set(), [s for s in graph.drawable_shapes() if s.loops]
    stacked = opts.shape_stacking == "stacked"
    opaque = {}
    for s in drawn:
        paint = GradientPaint.from_json(s.fill) if s.fill else None
        opaque[s.id] = all(c[3] == 255 for _, c in paint.stops) if paint else graph.color_of(s)[3] == 255
    kids: dict[tuple[int, int], list[int]] = {}
    for s in graph.shapes.values():
        kids.setdefault((s.parent, s.parent_hole), []).append(s.id)
    solid: dict[int, bool] = {}
    for s in reversed(drawn):  # children come after their parents
        solid[s.id] = opaque[s.id] and all(_filled(kids.get((s.id, li)), solid) for li in range(1, len(s.loops)))

    # parents first; within a nesting level one colour after the other
    size: dict[int, float] = {}
    for s in drawn:
        size[s.color] = size.get(s.color, 0.0) + s.area
    rank = {c: i for i, c in enumerate(sorted(size, key=lambda c: -size[c]))}
    drawn.sort(key=lambda s: (s.depth, rank[s.color], -s.area))
    pos = {s.id: i for i, s in enumerate(drawn)}

    overlap = opts.overlap * graph.scale if opts.draw_style == "fill_shapes" and opts.file_format != "dxf" else 0.0
    at_node: dict[int, list] = {}
    if overlap > 0:
        for f in graph.interfaces.values():
            if not f.closed and f.segments:
                at_node.setdefault(f.start, []).append((f, False))
                at_node.setdefault(f.end, []).append((f, True))
    reach = {}
    for s in drawn:
        per = sum(graph.interfaces[i].segments and sum(g.length() for g in graph.interfaces[i].segments) or 0.0 for i, _ in s.loops[0])
        reach[s.id] = min(overlap, 0.7 * s.area / max(per, 1e-6))

    for s in drawn:
        loops, changed = [], False
        for li, lp in enumerate(s.loops):
            if li and stacked and _filled(kids.get((s.id, li)), solid):
                continue  # other shapes cover it
            out: list[Segment] = []
            # loops keep the shape on one fixed side; make that side known
            segs0 = graph.loop_segments(lp)
            flip = (signed_area(path_flatten(segs0, 0.3)) > 0) != (li == 0)
            seq = [(i, not r) for i, r in reversed(lp)] if flip else list(lp)
            pieces = []
            for iid, rev in seq:
                f = graph.interfaces[iid]
                nb = f.other(s.id)
                under = overlap > 0 and opaque[s.id] and nb in pos and pos[nb] > pos[s.id] and opaque[nb]
                pieces.append((f, rev, nb if under else None))
            for f, rev, nb in pieces:
                path = f.path(rev)
                if nb is None or not path:
                    _join(out, path)
                    continue
                changed = True
                d = reach[nb]
                if f.closed:
                    _join(out, _shift(path, d))
                    continue
                moved = _shift(path, d)
                a, b = (f.end, f.start) if rev else (f.start, f.end)
                va = _along_neighbour(at_node, a, f, nb, _tangent(path[0], False), d)
                vb = _along_neighbour(at_node, b, f, nb, -_tangent(path[-1], True), d)
                moved = _pin(moved, np.add(path[0].start(), va), np.add(path[-1].end(), vb))
                if out or len(pieces) > 1:
                    _join(out, [Line(path[0].start(), moved[0].start())] if math.hypot(*va) > 1e-9 else [])
                _join(out, moved)
                if len(pieces) > 1 and math.hypot(*vb) > 1e-9:
                    out.append(Line(moved[-1].end(), path[-1].end()))
            if out and math.dist(out[-1].end(), out[0].start()) > 1e-9:
                out.append(Line(out[-1].end(), out[0].start()))
            out = [t for g in out for t in g.transformed(m)] if m != Affine() else out
            out = normalise_loop(_drop_spikes(out), li == 0, 0.02 * m.a * graph.scale)
            if out:
                loops.append(out)
        if loops:
            yield s, loops, changed


def _filled(ids, solid) -> bool:
    """A hole completely covered by opaque shapes painted later."""
    return bool(ids) and all(solid.get(i, False) for i in ids)


def _along_neighbour(at_node, nid: int, f, nb: int, leave: np.ndarray, d: float) -> np.ndarray:
    """At a junction the hidden strip ends along the neighbour's other edge,
    so that it never shows outside the neighbour."""
    for g, at_end in at_node.get(nid, ()):
        if g is f or nb not in (g.left, g.right):
            continue
        e = -_tangent(g.segments[-1], True) if at_end else _tangent(g.segments[0], False)
        sin = abs(float(leave[0] * e[1] - leave[1] * e[0]))
        if sin < 0.2:
            return np.zeros(2)
        return e * d / max(sin, 0.5)
    return np.zeros(2)


def _pin(segs: list[Segment], a, b) -> list[Segment]:
    from geometry_engine import move_endpoint

    segs = move_endpoint(segs[0], tuple(map(float, a)), at_end=False) + segs[1:]
    return segs[:-1] + move_endpoint(segs[-1], tuple(map(float, b)), at_end=True)


def _drop_spikes(segs: list[Segment]) -> list[Segment]:
    """Remove edges that run out and straight back (left where two hidden
    strips meet at one junction)."""
    i = 0
    while i < len(segs) and len(segs) > 2:
        a, b = segs[i - 1], segs[i]
        if isinstance(a, Line) and isinstance(b, Line) and math.dist(a.p0, b.p1) < 1e-6:
            for k in sorted((i % len(segs), (i - 1) % len(segs)), reverse=True):
                del segs[k]
            i = 0
            continue
        i += 1
    return segs


__all__ = ["background_shapes", "clean_items", "normalise_loop"]

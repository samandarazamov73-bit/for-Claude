"""Shared export model: options, unit handling and the drawable item list."""
from __future__ import annotations

import math
from dataclasses import dataclass, field, fields

import numpy as np

from geometry_engine import Affine, Line, Segment, path_flatten
from geometry_engine.paint import GradientPaint

from .model import clean_items

FORMATS = ("svg", "pdf", "eps", "cmx", "dxf", "png")
MIME = {
    "svg": "image/svg+xml",
    "pdf": "application/pdf",
    "eps": "application/postscript",
    "cmx": "image/x-cmx",
    "dxf": "application/dxf",
    "png": "image/png",
}
UNITS = ("px", "pt", "in", "cm", "mm")


@dataclass
class ExportOptions:
    file_format: str = "svg"
    svg_version: str = "svg_1_1"  # svg_1_0 | svg_1_1 | svg_tiny_1_2
    svg_illustrator: bool = False  # Adobe Illustrator compatibility tweaks
    use_primitives: bool = True  # native <circle>/<rect>/... where possible
    background: str = "transparent"  # transparent | keep
    shape_stacking: str = "stacked"  # cutouts | stacked
    overlap: float = 0.6  # how far a colour reaches under its neighbour (source px)
    group_by: str = "color"  # none | color | parent | layer
    draw_style: str = "fill_shapes"  # fill_shapes | stroke_shapes | stroke_edges
    stroke_width: float = 1.0
    gap_filler: bool = False
    gap_filler_width: float = 1.5
    size_scale: float = 1.0
    size_width: float = 0.0
    size_height: float = 0.0
    size_unit: str = "px"
    size_dpi: float = 72.0
    bounds: str = "auto"  # auto | drawing | canvas
    color_space: str = "rgb"  # rgb | cmyk (EPS, PDF)
    png_antialias: bool = True
    png_scale: float = 0.0  # 0 = derive from size options
    dxf_compatibility: str = "lines_arcs_splines"  # lines | lines_arcs | lines_arcs_splines
    watermark: str = "none"  # none | test | preview

    @classmethod
    def from_dict(cls, d: dict | None) -> "ExportOptions":
        d = d or {}
        names = {f.name for f in fields(cls)}
        o = cls(**{k: v for k, v in d.items() if k in names})
        return validate_export(o)


class ExportError(ValueError):
    def __init__(self, name: str, message: str):
        super().__init__(f"{name}: {message}")
        self.name = name
        self.message = message


EXPORT_SPECS = (
    ("output.file_format", "file_format", "enum", FORMATS, "Output file format."),
    ("output.svg.version", "svg_version", "enum", ("svg_1_0", "svg_1_1", "svg_tiny_1_2"), "SVG version."),
    ("output.svg.adobe_compatibility_mode", "svg_illustrator", "boolean", None, "Adobe Illustrator compatibility (no arcs, explicit units)."),
    ("output.shape_primitives", "use_primitives", "boolean", None, "Emit native circle/ellipse/rect/polygon elements for recognised shapes."),
    ("output.background", "background", "enum", ("transparent", "keep"), "transparent: the background colour (found from the image border) is left out, also inside shapes; keep: it is drawn."),
    ("output.shape_stacking", "shape_stacking", "enum", ("cutouts", "stacked"), "cutouts: shapes are cut out of each other; stacked: shapes are layered on top of each other."),
    ("output.overlap", "overlap", "number", (0, 5), "Stacked shapes: how far a colour continues under a touching colour painted later (source pixels)."),
    ("output.group_by", "group_by", "enum", ("none", "color", "parent", "layer"), "Grouping of shapes in SVG/DXF output."),
    ("output.draw_style", "draw_style", "enum", ("fill_shapes", "stroke_shapes", "stroke_edges"), "Fill shapes, outline shapes, or stroke each shared edge once."),
    ("output.strokes.width", "stroke_width", "number", (0.01, 100), "Stroke width for stroke draw styles (output units)."),
    ("output.gap_filler.enabled", "gap_filler", "boolean", None, "Cut-out shapes: hide anti-aliasing seams with an outline under every shape (off by default: it doubles every object)."),
    ("output.gap_filler.stroke_width", "gap_filler_width", "number", (0.1, 5), "Gap filler stroke width."),
    ("output.size.scale", "size_scale", "number", (0.001, 1000), "Uniform scale applied to the result."),
    ("output.size.width", "size_width", "number", (0, 1e6), "Target width (0 = automatic, aspect ratio is preserved)."),
    ("output.size.height", "size_height", "number", (0, 1e6), "Target height (0 = automatic)."),
    ("output.size.unit", "size_unit", "enum", UNITS, "Unit of the output size."),
    ("output.size.dpi", "size_dpi", "number", (1, 10000), "Resolution used to convert pixels to physical units."),
    ("output.bounds", "bounds", "enum", ("auto", "drawing", "canvas"), "BoundingBox / page: the drawing or the whole canvas (auto: drawing for EPS and PDF, canvas otherwise)."),
    ("output.color_space", "color_space", "enum", ("rgb", "cmyk"), "Colour space of EPS and PDF output (CMYK values are computed without an ICC profile)."),
    ("output.bitmap.anti_aliasing", "png_antialias", "boolean", None, "Anti-aliased PNG rendering."),
    ("output.dxf.compatibility_level", "dxf_compatibility", "enum", ("lines", "lines_arcs", "lines_arcs_splines"), "DXF primitives: lines only, lines and arcs, or lines, arcs and splines."),
)


def validate_export(o: ExportOptions) -> ExportOptions:
    for name, attr, kind, extra, _ in EXPORT_SPECS:
        v = getattr(o, attr)
        if kind == "enum":
            if v not in extra:
                raise ExportError(name, f"expected one of {', '.join(extra)}")
        elif kind == "boolean":
            if isinstance(v, str):
                s = v.strip().lower()
                if s in ("true", "1", "yes", "on"):
                    v = True
                elif s in ("false", "0", "no", "off"):
                    v = False
                else:
                    raise ExportError(name, "expected true or false")
            setattr(o, attr, bool(v))
        elif kind == "number":
            try:
                v = float(v)
            except (TypeError, ValueError) as exc:
                raise ExportError(name, "expected a number") from exc
            lo, hi = extra
            if not (lo <= v <= hi):
                raise ExportError(name, f"must be between {lo:g} and {hi:g}")
            setattr(o, attr, v)
    if o.watermark not in ("none", "test", "preview"):
        raise ExportError("watermark", "invalid watermark")
    return o


def parse_export_public(params: dict) -> ExportOptions:
    o = ExportOptions()
    by_name = {s[0]: s for s in EXPORT_SPECS}
    for k, v in params.items():
        spec = by_name.get(k)
        if spec is None or v is None or v == "":
            continue
        setattr(o, spec[1], v)
    return validate_export(o)


UNIT_PER_INCH = {"in": 1.0, "pt": 72.0, "cm": 2.54, "mm": 25.4}


@dataclass
class OutputGeometry:
    """Working-resolution pixels -> output "user pixels" (+ physical size)."""

    transform: Affine
    width: float  # user px
    height: float
    unit: str
    unit_per_px: float  # physical units per user px
    dpi: float

    @property
    def physical_width(self) -> float:
        return self.width * self.unit_per_px

    @property
    def physical_height(self) -> float:
        return self.height * self.unit_per_px

    @property
    def points_per_px(self) -> float:
        return 72.0 / self.dpi


def output_geometry(graph, opts: ExportOptions) -> OutputGeometry:
    base = 1.0 / graph.scale if graph.scale > 0 else 1.0
    w_px, h_px = graph.width * base, graph.height * base
    unit_per_px = 1.0 if opts.size_unit == "px" else UNIT_PER_INCH[opts.size_unit] / opts.size_dpi
    s = opts.size_scale
    if opts.size_width > 0 or opts.size_height > 0:
        sx = (opts.size_width / unit_per_px) / w_px if opts.size_width > 0 else math.inf
        sy = (opts.size_height / unit_per_px) / h_px if opts.size_height > 0 else math.inf
        s = min(sx, sy)
    k = base * s
    return OutputGeometry(Affine.scale(k), graph.width * k, graph.height * k, opts.size_unit, unit_per_px, opts.size_dpi)


@dataclass
class DrawItem:
    shape_id: int
    color: tuple[int, int, int, int]
    color_index: int
    loops: list[list[Segment]]
    parent: int
    depth: int
    primitive: dict | None = None
    has_holes: bool = False
    paint: "GradientPaint | None" = None  # gradient fill in output coordinates


@dataclass
class EdgeItem:
    interface_id: int
    segments: list[Segment]
    color: tuple[int, int, int, int]


@dataclass
class Drawing:
    width: float
    height: float
    items: list[DrawItem] = field(default_factory=list)
    edges: list[EdgeItem] = field(default_factory=list)
    background: list[DrawItem] = field(default_factory=list)  # gap filler underlay
    overlay: list[DrawItem] = field(default_factory=list)  # watermark
    transform: Affine = field(default_factory=Affine)
    geometry: OutputGeometry | None = None
    decimals: int = 2  # written by every format, so their geometry agrees

    def bounds(self, opts: ExportOptions, auto: str) -> tuple[float, float, float, float]:
        """(x0, y0, x1, y1) of the page: the drawing or the whole canvas."""
        mode = auto if opts.bounds == "auto" else opts.bounds
        canvas = (0.0, 0.0, self.width, self.height)
        if mode == "canvas":
            return canvas
        pts = [path_flatten(lp, 0.02) for it in self.items + self.overlay for lp in it.loops]
        pts += [path_flatten(e.segments, 0.02) for e in self.edges]
        if not pts:
            return canvas
        allp = np.concatenate(pts)
        pad = {"stroke_shapes": opts.stroke_width, "stroke_edges": opts.stroke_width}.get(opts.draw_style, opts.gap_filler_width if opts.gap_filler and opts.shape_stacking == "cutouts" else 0.0) / 2
        q = 10.0**-self.decimals
        x0, y0 = allp.min(0) - pad
        x1, y1 = allp.max(0) + pad
        # a picture cut by its frame: nothing outside the canvas belongs to it
        x0, y0, x1, y1 = max(x0, -pad), max(y0, -pad), min(x1, self.width + pad), min(y1, self.height + pad)
        return (math.floor(x0 / q) * q, math.floor(y0 / q) * q, math.ceil(x1 / q) * q, math.ceil(y1 / q) * q)


def _tx(segs: list[Segment], m: Affine) -> list[Segment]:
    if m == Affine():
        return segs
    return [t for s in segs for t in s.transformed(m)]


def _tx_primitive(prim: dict | None, m: Affine) -> dict | None:
    if not prim:
        return None
    k = m.a  # uniform scale only
    p = dict(prim)
    for key in ("cx", "cy", "r", "rx", "ry", "width", "height", "radius", "outer_radius", "inner_radius"):
        if key in p:
            p[key] = p[key] * k
    if "points" in p and isinstance(p["points"], list):
        p["points"] = [[x * k, y * k] for x, y in p["points"]]
    return p


def build_drawing(graph, opts: ExportOptions) -> Drawing:
    geo = output_geometry(graph, opts)
    m, w, h = geo.transform, geo.width, geo.height
    d = Drawing(width=w, height=h, transform=m, geometry=geo)
    # 0.01 source pixel is far below what a picture can tell
    d.decimals = min(6, max(2, math.ceil(2.0 - math.log10(max(m.a * graph.scale, 1e-6)) - 1e-9)))
    for s, loops, changed in clean_items(graph, opts, m):
        col = graph.color_of(s)
        paint = GradientPaint.from_json(s.fill).transformed(m) if s.fill else None
        if paint is not None:
            col = paint.mean_color()  # fallback colour (DXF, gap filler)
        prim = None if changed else _tx_primitive(s.primitive, m)
        d.items.append(DrawItem(s.id, col, s.color, loops, s.parent, s.depth, prim, has_holes=len(loops) > 1, paint=paint))
    if opts.draw_style == "stroke_edges":
        for f in graph.interfaces.values():
            l_draw = f.left >= 0 and not graph.shapes[f.left].transparent
            r_draw = f.right >= 0 and not graph.shapes[f.right].transparent
            if not (l_draw or r_draw):
                continue
            cols = [graph.color_of(graph.shapes[x]) for x, ok in ((f.left, l_draw), (f.right, r_draw)) if ok]
            # darker side colour reads best as an outline
            col = min(cols, key=lambda c: 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2])
            d.edges.append(EdgeItem(f.id, _tx(f.segments, m), col))
    if opts.watermark != "none":
        from .watermark import watermark_items

        d.overlay = watermark_items(w, h, opts.watermark)
    return d


def fmt(v: float) -> str:
    s = f"{v:.3f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def polyline_segments(points: list[tuple[float, float]], closed: bool = True) -> list[Segment]:
    segs = [Line(points[i], points[i + 1]) for i in range(len(points) - 1)]
    if closed and points[0] != points[-1]:
        segs.append(Line(points[-1], points[0]))
    return segs


@dataclass
class PaintOp:
    """A format-neutral painting instruction (used by PDF and EPS)."""

    kind: str  # fill | stroke
    loops: list[list[Segment]]
    color: tuple[int, int, int, int]
    width: float = 0.0
    close: bool = True
    paint: "GradientPaint | None" = None


def paint_ops(d: Drawing, opts: ExportOptions) -> list[PaintOp]:
    ops: list[PaintOp] = []
    if opts.draw_style == "stroke_edges":
        for e in d.edges:
            ops.append(PaintOp("stroke", [e.segments], e.color, opts.stroke_width, close=False))
    else:
        if opts.draw_style == "fill_shapes" and opts.gap_filler and opts.shape_stacking == "cutouts":
            for it in d.items:
                if it.color[3] == 255:
                    ops.append(PaintOp("stroke", it.loops, it.color, opts.gap_filler_width))
        for it in d.items:
            if opts.draw_style == "stroke_shapes":
                ops.append(PaintOp("stroke", it.loops, it.color, opts.stroke_width))
            else:
                ops.append(PaintOp("fill", it.loops, it.color, paint=it.paint))
    for it in d.overlay:
        ops.append(PaintOp("fill", it.loops, it.color))
    return ops


def without_closing_edge(loop: list[Segment]) -> list[Segment]:
    """The straight edge back to the start is drawn by the close operator;
    writing it as well would repeat the first point."""
    if len(loop) > 1 and isinstance(loop[-1], Line) and math.dist(loop[-1].end(), loop[0].start()) < 1e-6:
        return loop[:-1]
    return loop


def path_operators(loops: list[list[Segment]], n: int, close: bool, ops=("m", "l", "c", "h")) -> list[str]:
    """Path construction operators of PDF and EPS."""
    def xy(p):
        return f"{number(p[0], n)} {number(p[1], n)}"

    out = []
    for lp in loops:
        if not lp:
            continue
        out.append(f"{xy(lp[0].start())} {ops[0]}")
        for cmd in cubic_path(without_closing_edge(lp) if close else lp):
            out.append(f"{xy(cmd[1])} {ops[1]}" if cmd[0] == "L" else f"{xy(cmd[1])} {xy(cmd[2])} {xy(cmd[3])} {ops[2]}")
        if close:
            out.append(ops[3])
    return out


def number(v: float, n: int = 4) -> str:
    s = f"{v:.{n}f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def rgb_to_cmyk(r: float, g: float, b: float) -> tuple[float, float, float, float]:
    """Device conversion (0..1) with full black generation, without an ICC
    profile: greys print in black ink alone."""
    k = 1.0 - max(r, g, b)
    if k >= 1.0 - 1e-9:
        return (0.0, 0.0, 0.0, 1.0)
    return tuple((1.0 - v - k) / (1.0 - k) for v in (r, g, b)) + (k,)  # type: ignore[return-value]


def color_numbers(rgb01, space: str) -> str:
    return " ".join(number(v) for v in (rgb_to_cmyk(*rgb01) if space == "cmyk" else rgb01))


def cubic_path(loop: list[Segment]) -> list:
    """Loop as a list of ('L', p) / ('C', p1, p2, p3) commands (arcs and
    quadratics converted exactly / to cubics)."""
    from geometry_engine import CubicBezier, QuadBezier

    out = []
    for s in loop:
        if isinstance(s, Line):
            out.append(("L", s.p1))
        elif isinstance(s, (CubicBezier, QuadBezier)) or s.kind in ("A", "E"):
            for c in s.to_cubics():
                out.append(("C", c.p1, c.p2, c.p3))
        else:  # pragma: no cover
            raise TypeError(type(s))
    return out

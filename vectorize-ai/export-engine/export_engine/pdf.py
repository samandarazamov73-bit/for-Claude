"""PDF 1.4 export (hand-written, FlateDecode content stream)."""
from __future__ import annotations

import datetime as _dt
import zlib

from .common import ExportOptions, build_drawing, color_numbers, number as _n, paint_ops, path_operators


def ps_function(stops, space: str = "rgb") -> str:
    """PDF/PostScript function dictionary for gradient stops (type 2 for one
    interval, type 3 stitching for several)."""
    def c(col):
        return "[" + color_numbers(tuple(v / 255.0 for v in col[:3]), space) + "]"

    if len(stops) == 1:
        stops = [stops[0], (1.0, stops[0][1])]
    parts = [f"<< /FunctionType 2 /Domain [0 1] /C0 {c(a[1])} /C1 {c(b[1])} /N 1 >>" for a, b in zip(stops[:-1], stops[1:])]
    if len(parts) == 1:
        return parts[0]
    bounds = " ".join(_n(o) for o, _ in stops[1:-1])
    encode = " ".join(["0 1"] * len(parts))
    return f"<< /FunctionType 3 /Domain [0 1] /Functions [{' '.join(parts)}] /Bounds [{bounds}] /Encode [{encode}] >>"


def shading_dict(paint, space: str = "rgb") -> str:
    fn = ps_function(paint.stops, space)
    cs = "/DeviceCMYK" if space == "cmyk" else "/DeviceRGB"
    if paint.kind == "linear":
        return f"<< /ShadingType 2 /ColorSpace {cs} /Coords [{_n(paint.x1)} {_n(paint.y1)} {_n(paint.x2)} {_n(paint.y2)}] /Function {fn} /Extend [true true] >>"
    return f"<< /ShadingType 3 /ColorSpace {cs} /Coords [0 0 0 0 0 1] /Function {fn} /Extend [true true] >>"


def write_pdf(graph, opts: ExportOptions) -> bytes:
    d = build_drawing(graph, opts)
    geo = d.geometry
    k = geo.points_per_px
    w_pt, h_pt = d.width * k, d.height * k
    x0, y0, x1, y1 = d.bounds(opts, "drawing")
    page = f"{_n(x0 * k)} {_n(h_pt - y1 * k)} {_n(x1 * k)} {_n(h_pt - y0 * k)}"
    alphas: dict[int, str] = {}
    shadings: list[str] = []
    content = [f"q {_n(k)} 0 0 {_n(-k)} 0 {_n(h_pt)} cm", "1 J 1 j"]
    fill_op, stroke_op = ("k", "K") if opts.color_space == "cmyk" else ("rg", "RG")
    current: tuple | None = None  # colour and opacity set by the last shape
    for op in paint_ops(d, opts):
        path = path_operators(op.loops, d.decimals, op.close)
        if op.kind == "fill" and op.paint is not None:
            name = f"Sh{len(shadings)}"
            shadings.append(shading_dict(op.paint, opts.color_space))
            content += ["q", *path, "W* n"]
            if op.paint.kind == "radial":
                content.append(" ".join(_n(v) for v in op.paint.m) + " cm")
            content += [f"/{name} sh", "Q"]
            continue
        rgb = color_numbers(tuple(c / 255.0 for c in op.color[:3]), opts.color_space)
        state = (op.kind, rgb, op.color[3], op.width)
        if state != current:  # shapes of one colour follow one another
            if current is not None:
                content.append("Q")
            content.append("q")
            if op.color[3] < 255:
                name = alphas.setdefault(op.color[3], f"GS{len(alphas)}")
                content.append(f"/{name} gs")
            content.append(f"{rgb} {fill_op}" if op.kind == "fill" else f"{rgb} {stroke_op} {_n(op.width)} w")
            current = state
        content += [*path, "f*" if op.kind == "fill" else "S"]
    if current is not None:
        content.append("Q")
    content.append("Q")
    stream = zlib.compress("\n".join(content).encode("ascii"), 6)

    first_extra = 6
    gs_ids = {name: first_extra + i for i, name in enumerate(alphas.values())}
    sh_first = first_extra + len(alphas)
    res = []
    if alphas:
        res.append("/ExtGState << " + " ".join(f"/{nm} {oid} 0 R" for nm, oid in gs_ids.items()) + " >>")
    if shadings:
        res.append("/Shading << " + " ".join(f"/Sh{i} {sh_first + i} 0 R" for i in range(len(shadings))) + " >>")
    resources = "<< " + " ".join(res) + " >>"
    objs: list[bytes] = []
    objs.append(b"<< /Type /Catalog /Pages 2 0 R >>")
    objs.append(b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>")
    objs.append(f"<< /Type /Page /Parent 2 0 R /MediaBox [{page}] /VZCanvas [{_n(w_pt)} {_n(h_pt)}] /Contents 4 0 R /Resources {resources} >>".encode())
    objs.append(f"<< /Length {len(stream)} /Filter /FlateDecode >>\nstream\n".encode() + stream + b"\nendstream")
    now = _dt.datetime.now(_dt.timezone.utc).strftime("D:%Y%m%d%H%M%SZ")
    objs.append(f"<< /Producer (Vectorize AI) /Creator (Vectorize AI) /CreationDate ({now}) >>".encode())
    for alpha in alphas:
        av = _n(alpha / 255.0)
        objs.append(f"<< /Type /ExtGState /ca {av} /CA {av} >>".encode())
    for sh in shadings:
        objs.append(sh.encode())

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = []
    for i, body in enumerate(objs, start=1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode()
    for off in offsets:
        out += f"{off:010d} 00000 n \n".encode()
    out += f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R /Info 5 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    return bytes(out)

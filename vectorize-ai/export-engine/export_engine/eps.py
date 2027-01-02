"""EPS export: Encapsulated PostScript, EPSF-3.0 / PostScript Language
Level 3. PostScript has no transparency, so translucent colours are
composited over white."""
from __future__ import annotations

import math

from .common import ExportOptions, build_drawing, color_numbers, number as _n, paint_ops, path_operators


def _flatten_alpha(c) -> tuple[float, float, float]:
    a = c[3] / 255.0
    return tuple((v / 255.0) * a + (1.0 - a) for v in c[:3])  # type: ignore[return-value]


def _process_colors(d, cmyk: bool) -> list[str]:
    """The DSC comment names printing inks, so RGB artwork has none to name."""
    if not cmyk:
        return []
    colors = [c for it in d.items + d.overlay for c in ([c for _, c in it.paint.stops] if it.paint else [it.color])]
    inks = [[float(v) > 0 for v in color_numbers(_flatten_alpha(c), "cmyk").split()] for c in colors]
    used = [n for n, on in zip(("Cyan", "Magenta", "Yellow", "Black"), zip(*inks)) if any(on)] if inks else []
    return [f"%%DocumentProcessColors: {' '.join(used)}"] if used else []


def write_eps(graph, opts: ExportOptions) -> bytes:
    d = build_drawing(graph, opts)
    k = d.geometry.points_per_px
    w_pt, h_pt = d.width * k, d.height * k
    x0, y0, x1, y1 = d.bounds(opts, "drawing")
    box = (x0 * k, h_pt - y1 * k, x1 * k, h_pt - y0 * k)  # PostScript: y upwards
    cmyk = opts.color_space == "cmyk"
    lines = [
        "%!PS-Adobe-3.0 EPSF-3.0",
        f"%%BoundingBox: {math.floor(box[0] + 1e-6)} {math.floor(box[1] + 1e-6)} {math.ceil(box[2] - 1e-6)} {math.ceil(box[3] - 1e-6)}",
        "%%HiResBoundingBox: " + " ".join(_n(v) for v in box),
        f"%%VZCanvas: {_n(w_pt)} {_n(h_pt)}",
        "%%Creator: Vectorize AI",
        "%%Title: (Vectorize AI result)",
        "%%LanguageLevel: 3",
        "%%Pages: 1",
        "%%DocumentData: Clean7Bit",
        *_process_colors(d, cmyk),
        "%%EndComments",
        "%%BeginProlog",
        "/vzdict 16 dict def vzdict begin",
        "/m {moveto} bind def /l {lineto} bind def /c {curveto} bind def /h {closepath} bind def",
        "/f {eofill} bind def /rgb {setrgbcolor} bind def /cmyk {setcmykcolor} bind def",
        "end",
        "%%EndProlog",
        "%%Page: 1 1",
        "vzdict begin",
        "gsave",
        f"0 {_n(h_pt)} translate {_n(k)} {_n(-k)} scale",
    ]
    from .pdf import shading_dict

    current = None
    for op in paint_ops(d, opts):
        path = path_operators(op.loops, d.decimals, op.close)
        if op.paint is not None:
            lines += ["gsave newpath", *_wrap(path), "eoclip newpath"]
            if op.paint.kind == "radial":
                lines.append("[" + " ".join(_n(v) for v in op.paint.m) + "] concat")
            lines.extend(_wrap(shading_dict(op.paint, opts.color_space).split(" ")))
            lines.append("shfill grestore")
            continue
        color = color_numbers(_flatten_alpha(op.color), opts.color_space) + (" cmyk" if cmyk else " rgb")
        if color != current:  # shapes of one colour follow one another
            lines.append(color)
            current = color
        lines += ["newpath", *_wrap(path), "f"]
    lines += ["grestore", "end", "showpage", "%%Trailer", "%%EOF", ""]
    return "\n".join(lines).encode("ascii")


def _wrap(tokens: list[str], width: int = 200) -> list[str]:
    """DSC recommends lines shorter than 255 characters."""
    out, cur = [], ""
    for t in tokens:
        if cur and len(cur) + 1 + len(t) > width:
            out.append(cur)
            cur = t
        else:
            cur = f"{cur} {t}" if cur else t
    if cur:
        out.append(cur)
    return out

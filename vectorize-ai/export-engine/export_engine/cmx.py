"""CMX export: Corel Presentation Exchange, the vector exchange format of
CorelDRAW (opened with File > Open / Import, then saved as .cdr).

Written from scratch: a RIFF file ("CMX1") with 32-bit tagged records.
Coordinates are signed 32-bit integers in tenths of a micrometre
(1/254000 inch) with the y axis pointing up, as in CorelDRAW. Every shape
is a poly-curve (sub-paths for holes) with a uniform fill referencing the
colour table; strokes reference an outline table (line style, pen,
colour). Gradient fills are written with their mean colour.

Layout::

    RIFF 'CMX1'
      'cont'  file header (offsets of the index and the bounding box)
      'page'  instruction stream: BeginPage, BeginLayer, PolyCurve..., EndLayer, EndPage, EndSection
      'rclr'  colours        'rott' line styles
      'rpen'  pens           'rotl' outlines
      'ixpg'  page index     'ixmr' master index
"""
from __future__ import annotations

import struct

from .common import ExportOptions, build_drawing, cubic_path, paint_ops, without_closing_edge

UNITS_PER_INCH = 254000.0

# instruction codes (negative: tagged 32-bit form)
_BEGIN_PAGE, _END_PAGE, _BEGIN_LAYER, _END_LAYER = 9, 10, 11, 12
_END_SECTION, _POLY_CURVE = 18, 67
_END_TAG = 0xFF

# master index entry types
_PAGE_INDEX, _OUTLINE, _LINE_STYLE, _PEN, _COLOR = 2, 15, 16, 19, 21

# point types
_MOVE, _LINE, _CTRL, _CURVE, _CLOSE = 0x00, 0x40, 0xC0, 0x80, 0x08


def _tag(tag_id: int, payload: bytes) -> bytes:
    return struct.pack("<BH", tag_id, 3 + len(payload)) + payload


def _chunk(fourcc: bytes, payload: bytes) -> bytes:
    pad = b"\0" if len(payload) % 2 else b""
    return fourcc + struct.pack("<I", len(payload)) + payload + pad


def _instruction(code: int, body: bytes) -> bytes:
    size = 4 + len(body)
    if size <= 0x7FFF:
        return struct.pack("<hh", size, -code) + body
    return struct.pack("<hih", -1, size + 4, -code) + body


def _flatten_alpha(c) -> tuple[int, int, int]:
    a = c[3] / 255.0
    return tuple(int(round(v * a + 255 * (1.0 - a))) for v in c[:3])  # type: ignore[return-value]


def _bbox(xs: list[int], ys: list[int]) -> bytes:
    return struct.pack("<iiii", min(xs), max(ys), max(xs), min(ys))


class _Writer:
    def __init__(self, k: float, height: float):
        self.k, self.h = k, height
        self.colors: dict[tuple[int, int, int], int] = {}
        self.pens: dict[int, int] = {}
        self.outlines: dict[tuple[int, int], int] = {}
        self.count = 0

    def xy(self, p) -> tuple[int, int]:
        return int(round(p[0] * self.k)), int(round((self.h - p[1]) * self.k))

    def color(self, c) -> int:
        rgb = _flatten_alpha(c)
        return self.colors.setdefault(rgb, len(self.colors) + 1)

    def outline(self, c, width: float) -> int:
        pen_w = max(1, int(round(width * self.k)))
        pen = self.pens.setdefault(pen_w, len(self.pens) + 1)
        return self.outlines.setdefault((self.color(c), pen), len(self.outlines) + 1)

    def poly_curve(self, loops, fill_color=None, outline=None, close=True) -> bytes | None:
        pts: list[tuple[int, int]] = []
        types: list[int] = []
        for lp in loops:
            if not lp:
                continue
            pts.append(self.xy(lp[0].start()))
            types.append(_MOVE)
            for cmd in cubic_path(without_closing_edge(lp) if close else lp):
                if cmd[0] == "L":
                    pts.append(self.xy(cmd[1]))
                    types.append(_LINE)
                else:
                    pts += [self.xy(cmd[1]), self.xy(cmd[2]), self.xy(cmd[3])]
                    types += [_CTRL, _CTRL, _CURVE]
            if close:
                types[-1] |= _CLOSE
        if len(pts) < 2:
            return None
        mask, attrs = 0, b""
        if fill_color is not None:
            mask |= 0x01
            uniform = _tag(1, struct.pack("<HH", self.color(fill_color), 0)) + bytes([_END_TAG])
            attrs += _tag(1, struct.pack("<H", 1) + uniform) + bytes([_END_TAG])
        if outline is not None:
            mask |= 0x02
            attrs += _tag(1, struct.pack("<H", outline)) + bytes([_END_TAG])
        body = _tag(1, bytes([mask]) + attrs)
        out = []
        # a point list holds at most 65535 points: very long outlines are
        # split into consecutive poly-curves with the same attributes
        start = 0
        while start < len(pts):
            end = min(len(pts), start + 65535)
            if end < len(pts):  # cut at a sub-path start
                cut = max((i for i in range(start + 1, end) if types[i] == _MOVE), default=end)
                end = cut
            seg_pts, seg_types = pts[start:end], types[start:end]
            xs, ys = [p[0] for p in seg_pts], [p[1] for p in seg_pts]
            plist = struct.pack("<H", len(seg_pts)) + b"".join(struct.pack("<ii", *p) for p in seg_pts) + bytes(seg_types)
            payload = body + _tag(2, plist) + _tag(3, _bbox(xs, ys)) + bytes([_END_TAG])
            out.append(_instruction(_POLY_CURVE, payload))
            self.count += 1
            start = end
        return b"".join(out)


def write_cmx(graph, opts: ExportOptions) -> bytes:
    d = build_drawing(graph, opts)
    k = UNITS_PER_INCH * d.geometry.points_per_px / 72.0
    w = _Writer(k, d.height)

    shapes = []
    for op in paint_ops(d, opts):
        color = op.paint.mean_color() if op.paint is not None else op.color
        if op.kind == "fill":
            rec = w.poly_curve(op.loops, fill_color=color)
        else:
            rec = w.poly_curve(op.loops, outline=w.outline(color, op.width), close=op.close)
        if rec:
            shapes.append(rec)

    page_w, page_h = int(round(d.width * k)), int(round(d.height * k))
    page_box = struct.pack("<iiii", 0, page_h, page_w, 0)
    identity = struct.pack("<H", 1)
    end = bytes([_END_TAG])
    name = b"Vectorize AI"
    stream = [
        _instruction(_BEGIN_PAGE, _tag(1, struct.pack("<HI", 1, 0) + page_box) + _tag(2, identity) + end),
        _instruction(_BEGIN_LAYER, _tag(1, struct.pack("<HHII", 1, 1, 0, len(shapes)) + struct.pack("<H", len(name)) + name) + _tag(2, identity) + end),
        *shapes,
        _instruction(_END_LAYER, end),
        _instruction(_END_PAGE, end),
        _instruction(_END_SECTION, end),
    ]
    tally = w.count + 5

    # description tables (1-based references)
    rclr = struct.pack("<H", len(w.colors)) + b"".join(
        _tag(1, bytes([5, 0])) + _tag(2, bytes(rgb)) + end for rgb in w.colors
    )
    rott = struct.pack("<H", 1) + _tag(1, bytes([0x02, 0x11])) + end  # solid, round cap + join
    rpen = struct.pack("<H", len(w.pens)) + b"".join(
        _tag(1, struct.pack("<iHi", width, 100, 0) + identity) + end for width in w.pens
    )
    rotl = struct.pack("<H", len(w.outlines)) + b"".join(
        _tag(1, struct.pack("<HHHHHH", 1, 0, color, 0, pen, 0)) + end for (color, pen) in w.outlines
    )

    # assemble: offsets are absolute file positions
    header_len = 8 + 4  # 'RIFF' size 'CMX1'
    cont_len = 8 + 32 + 16 + 4 + 2 + 4 + 4 + 2 + 8 + 12 + 12 + 16 + 4 + 64
    body = bytearray()
    page_off = header_len + cont_len + len(body)
    body += _chunk(b"page", b"".join(stream))
    tables = {}
    for code, fourcc, data in ((_COLOR, b"rclr", rclr), (_LINE_STYLE, b"rott", rott), (_PEN, b"rpen", rpen), (_OUTLINE, b"rotl", rotl)):
        tables[code] = header_len + cont_len + len(body)
        body += _chunk(fourcc, data)
    tables[_PAGE_INDEX] = header_len + cont_len + len(body)
    body += _chunk(b"ixpg", struct.pack("<HHIIII", 1, 16, page_off, 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF))
    ixmr_off = header_len + cont_len + len(body)
    entries = sorted(tables.items())
    body += _chunk(b"ixmr", struct.pack("<HHH", 1, 6, len(entries)) + b"".join(struct.pack("<HI", t, o) for t, o in entries))

    cont = (
        b"Corel Corporation".ljust(32, b"\0")
        + b"Windows 3.1".ljust(16, b"\0")
        + b"2".ljust(4, b"\0")  # little-endian
        + b"4".ljust(2, b"\0")  # 32-bit coordinates
        + b"2".ljust(4, b"\0")
        + b"0".ljust(4, b"\0")
        + struct.pack("<H", 35)  # millimetres ...
        + struct.pack("<d", 25.4 / UNITS_PER_INCH)  # ... per coordinate unit
        + struct.pack("<III", 0, 0, 0)
        + struct.pack("<III", ixmr_off, 0xFFFFFFFF, 0xFFFFFFFF)
        + page_box
        + struct.pack("<I", tally)
        + b"\0" * 64
    )
    data = _chunk(b"cont", cont)
    assert len(data) == cont_len, (len(data), cont_len)
    riff = b"CMX1" + data + bytes(body)
    return b"RIFF" + struct.pack("<I", len(riff)) + riff

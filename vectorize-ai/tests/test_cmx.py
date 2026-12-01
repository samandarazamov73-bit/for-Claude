"""CorelDRAW export (Corel Presentation Exchange, CMX)."""
import re
import shutil
import struct
import subprocess

import numpy as np
import pytest

from export_engine import ExportOptions, build_drawing, export
from synthetic import png_bytes, transparent_scene
from vectorization_engine import vectorize


def _read_cmx(data: bytes):
    """Minimal independent reader: header -> master index -> colour table and
    page -> poly-curves (fill colour, points, point types)."""
    assert data[:4] == b"RIFF" and data[8:12] == b"CMX1"
    assert struct.unpack_from("<I", data, 4)[0] == len(data) - 8
    assert data[12:16] == b"cont"
    head = 20
    assert data[head:head + 17] == b"Corel Corporation"
    assert data[head + 48:head + 49] == b"2" and data[head + 52:head + 53] == b"4"  # little endian, 32-bit
    ixmr = struct.unpack_from("<I", data, head + 48 + 4 + 2 + 8 + 2 + 8 + 12)[0]
    assert data[ixmr:ixmr + 4] == b"ixmr"
    n = struct.unpack_from("<H", data, ixmr + 12)[0]
    offsets = dict(struct.unpack_from("<HI", data, ixmr + 14 + 6 * i) for i in range(n))
    rclr = offsets[21]
    assert data[rclr:rclr + 4] == b"rclr"
    colors, pos = [], rclr + 10
    for _ in range(struct.unpack_from("<H", data, rclr + 8)[0]):
        tags = {}
        while data[pos] != 0xFF:
            tid, ln = struct.unpack_from("<BH", data, pos)
            tags[tid] = data[pos + 3:pos + ln]
            pos += ln
        pos += 1
        assert tags[1][0] == 5  # RGB
        colors.append(tuple(tags[2]))
    ixpg = offsets[2]
    page = struct.unpack_from("<I", data, ixpg + 12)[0]
    assert data[page:page + 4] == b"page"
    end = page + 8 + struct.unpack_from("<I", data, page + 4)[0]
    pos, codes, curves = page + 8, [], []
    while pos < end:
        size, code = struct.unpack_from("<hh", data, pos)
        if size < 0:
            size, code = struct.unpack_from("<ih", data, pos + 2)
        codes.append(-code)
        if -code == 67:
            q, fill, pts, types = pos + (4 if struct.unpack_from("<h", data, pos)[0] > 0 else 8), None, None, None
            while data[q] != 0xFF:
                tid, ln = struct.unpack_from("<BH", data, q)
                body = data[q + 3:q + ln]
                if tid == 1 and body[0] & 1:
                    fill = struct.unpack_from("<H", body, 9)[0]  # mask, fill tag, type, uniform tag
                elif tid == 2:
                    cnt = struct.unpack_from("<H", body)[0]
                    pts = np.frombuffer(body[2:2 + 8 * cnt], "<i4").reshape(-1, 2)
                    types = list(body[2 + 8 * cnt:2 + 9 * cnt])
                q += ln
            curves.append((fill, pts, types))
        pos += size
    return colors, codes, curves


def test_cmx_structure_and_geometry(logo_result):
    g = logo_result.graph
    data = export(g, ExportOptions(file_format="cmx", gap_filler=False))
    colors, codes, curves = _read_cmx(data)
    assert codes[:2] == [9, 11] and codes[-3:] == [12, 10, 18]  # page, layer ... end layer, end page, end section
    d = build_drawing(g, ExportOptions(file_format="cmx", gap_filler=False))
    assert len(curves) == len(d.items)
    k = 254000 / 72.0  # 72 dpi user px -> tenths of a micrometre
    for (fill, pts, types), it in zip(curves, d.items):
        assert colors[fill - 1] == tuple(it.color[:3])
        assert types[0] == 0 and types[-1] & 0x08  # move to ... closed
        x0, y0 = it.loops[0][0].start()
        assert abs(pts[0][0] - x0 * k) <= 1 and abs(pts[0][1] - (d.height - y0) * k) <= 1  # y axis up
        assert set(types) <= {0x00, 0x40, 0xC0, 0x80, 0x48, 0x88}


def test_cmx_outlines_and_transparency():
    g = vectorize(png_bytes(transparent_scene())).graph
    data = export(g, ExportOptions(file_format="cmx", draw_style="stroke_shapes", stroke_width=2.0))
    assert b"rotl" in data and b"rpen" in data
    colors, codes, curves = _read_cmx(data)
    assert curves and all(fill is None for fill, _, _ in curves)


@pytest.mark.skipif(not shutil.which("cmx2xhtml"), reason="libcdr tools not installed")
def test_cmx_opens_in_libcdr(logo_result, tmp_path):
    # libcdr is the Corel file reader used by Inkscape and LibreOffice
    g = logo_result.graph
    path = tmp_path / "logo.cmx"
    path.write_bytes(export(g, ExportOptions(file_format="cmx", gap_filler=False)))
    out = subprocess.run(["cmx2xhtml", str(path)], capture_output=True, text=True, timeout=60)
    assert out.returncode == 0
    fills = re.findall(r"fill: (#[0-9a-f]{6})", out.stdout)
    d = build_drawing(g, ExportOptions(file_format="cmx", gap_filler=False))
    assert fills == ["#%02x%02x%02x" % it.color[:3] for it in d.items]
    w = float(re.search(r'viewBox="0 0 ([0-9.]+) ', out.stdout).group(1))
    assert abs(w - d.width) < 0.01

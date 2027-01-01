"""The finished files, read back by a parser that shares no code with the
exporters, must be clean drawings of the source (see scripts/vector_check.py)."""
import functools
import os

import numpy as np
import pytest

from clean_corpus import CASES, FONTS, measure
from export_engine import ExportOptions, export
from vector_check import Contour, Obj, VectorFile, check, parse, render_labels
from vectorization_engine import ProcessingOptions, vectorize

# IoU and largest edge deviation (source px) of the version before the clean
# output work, per kind of detail: the floor no later version may go below
BEFORE = {
    "logo": {"large": (0.9941, 0.90), "small": (0.9654, 1.60)},
    "text": {"small": (0.9377, 1.80)},
    "circles": {"large": (0.9979, 0.25)},
    "slanted": {"large": (0.9968, 0.55)},
    "touching": {"large": (0.9913, 0.50), "small": (0.9716, 1.05)},
    "lowres": {"large": (0.9831, 5.70), "small": (0.7649, 2.00)},
    "inverse": {"large": (0.9988, 0.25), "small": (0.9063, 1.25)},
}


@functools.lru_cache(None)
def traced(name):
    if name not in ("circles", "slanted") and not all(os.path.exists(p[0]) for p in FONTS.values()):
        pytest.skip("the lettering needs the fonts Inter, Liberation Sans and DejaVu Serif")
    case = CASES[name]()
    return case, vectorize(case.data).graph


@functools.lru_cache(None)
def written(name, fmt):
    case, g = traced(name)
    return case, parse(export(g, ExportOptions(file_format=fmt)))


def violations(f, case, background="transparent"):
    return {k: v for k, v in check(f, background, case.palette[0], f.width / case.size[0]).items() if v}


@pytest.mark.parametrize("name", list(CASES))
def test_files_are_clean(name):
    for fmt in ("eps", "svg", "pdf"):
        case, f = written(name, fmt)
        assert f.objects
        assert violations(f, case) == {}, fmt


@pytest.mark.parametrize("name", list(CASES))
def test_shapes_are_no_worse_than_before(name):
    case, f = written(name, "eps")
    got = measure(f, case)
    assert set(got) >= set(BEFORE[name])
    for zone, (iou, far) in BEFORE[name].items():
        assert got[zone]["iou"] >= iou, zone
        assert got[zone]["max"] <= far + 1e-6, zone


@pytest.mark.parametrize("name", ["circles", "touching", "slanted"])
def test_formats_share_one_geometry(name):
    images = [np.nan_to_num(render_labels(written(name, fmt)[1], 4.0), nan=-1.0) for fmt in ("eps", "pdf", "svg")]
    for other in images[1:]:
        assert other.shape == images[0].shape
        # (primitives are native elements in SVG: true arcs, not Beziers)
        assert (np.abs(other - images[0]).max(-1) > 2).mean() < 3e-4


def test_background_can_be_kept():
    case, g = traced("touching")
    f = parse(export(g, ExportOptions(file_format="eps", background="keep")))
    clear = parse(export(g, ExportOptions(file_format="eps")))
    assert len(f.objects) > len(clear.objects)
    assert not np.isnan(render_labels(f, 1.0)).any()
    assert np.isnan(render_labels(clear, 1.0)).any()
    assert violations(f, case, "keep") == {}


def test_touching_colours_leave_no_gap():
    case, g = traced("touching")
    lapped = render_labels(parse(export(g, ExportOptions(file_format="eps"))), 8.0)
    alone = render_labels(parse(export(g, ExportOptions(file_format="eps", overlap=0.0))), 8.0)
    # laps are hidden: what one sees stays the same
    a, b = np.nan_to_num(lapped, nan=-1.0), np.nan_to_num(alone, nan=-1.0)
    assert (np.abs(a - b).max(-1) > 2).mean() < 2e-3


def test_bounding_box_follows_the_drawing_or_the_canvas():
    _, g = traced("circles")
    drawing = parse(export(g, ExportOptions(file_format="eps", bounds="drawing")))
    canvas = parse(export(g, ExportOptions(file_format="eps", bounds="canvas")))
    w, h = g.original_size
    assert canvas.bbox[2] - canvas.bbox[0] == pytest.approx(w, abs=0.01)
    assert canvas.bbox[3] - canvas.bbox[1] == pytest.approx(h, abs=0.01)
    assert drawing.bbox[2] - drawing.bbox[0] < w - 10


@pytest.mark.parametrize("fmt", ["eps", "pdf"])
def test_cmyk(fmt):
    import re
    import zlib

    _, g = traced("circles")
    data = export(g, ExportOptions(file_format=fmt, color_space="cmyk"))
    text = data
    if fmt == "pdf":
        text = b"".join(zlib.decompress(m) for m in re.findall(rb"/FlateDecode[^>]*>>\s*stream\r?\n(.*?)\r?\nendstream", data, re.S)) or data
        assert re.search(rb"[\d.]+ [\d.]+ [\d.]+ [\d.]+ k\b", text) and not re.search(rb"[\d.]+ [\d.]+ [\d.]+ rg\b", text)
    else:
        assert b"setcmykcolor" in text or re.search(rb"[\d.]+ [\d.]+ [\d.]+ [\d.]+ k\b", text)
        assert not re.search(rb"[\d.]+ [\d.]+ [\d.]+ rg\b", text)


def test_deliberate_slant_survives():
    import cv2

    img = np.full((120, 400, 3), 255, np.uint8)
    # 1.5 degrees over 340 px is 9 px: far beyond the error of an edge
    bar = np.array([[30, 40], [370, 49], [370, 79], [30, 70]], np.float64)
    big = np.full((960, 3200, 3), 255, np.uint8)
    cv2.fillPoly(big, [np.round(bar * 8).astype(np.int32)], (20, 20, 200))
    img = cv2.resize(big, (400, 120), interpolation=cv2.INTER_AREA)
    f = parse(export(vectorize(cv2.imencode(".png", img)[1].tobytes()).graph, ExportOptions(file_format="eps")))
    p = np.array(sorted(f.objects[0].contours[0].nodes()))
    k = f.width / 400
    assert len(p) == 4
    assert abs(abs(p[0][1] - p[2][1]) / k - 9) < 0.6 or abs(abs(p[0][1] - p[3][1]) / k - 9) < 0.6


def test_refinement_can_be_switched_off():
    case = CASES["circles"]()
    assert vectorize(case.data, ProcessingOptions(refine=False)).graph.stats.get("refined") is None


# ------------------------------------------------- the checker itself
def _square(x, y, s, cw=True):
    p = [(x, y), (x + s, y), (x + s, y + s), (x, y + s)]
    p = p if cw else p[::-1]
    return Contour(p[0], [("L", q) for q in p[1:]], True)


def _file(*objects, **kw):
    f = VectorFile("svg", 100.0, 100.0, bbox=(0, 0, 100, 100))
    f.objects = list(objects)
    for k, v in kw.items():
        setattr(f, k, v)
    return f


def _found(f):
    return {k for k, v in check(f).items() if v}


def test_checker_finds_each_defect():
    red = (200, 0, 0)
    good = Obj([_square(10, 10, 40)], red)
    assert _found(_file(good)) == set()
    assert "duplicates" in _found(_file(good, Obj([_square(10, 10, 40)], red)))
    assert "raster" in _found(_file(good, images=1))
    assert "background" in _found(_file(Obj([_square(0, 0, 100)], (255, 255, 255)), good))
    assert "open" in _found(_file(Obj([Contour((10, 10), [("L", (50, 10)), ("L", (50, 50))], False)], red)))
    c = _square(10, 10, 40)
    c.segs.append(("L", (10, 10)))
    assert "repeated_end" in _found(_file(Obj([c], red)))
    c = _square(10, 10, 40)
    c.segs.insert(0, ("L", (30, 10)))
    assert "collinear" in _found(_file(Obj([c], red)))
    bow = Contour((10, 10), [("L", (50, 50)), ("L", (50, 10)), ("L", (10, 40))], True)
    assert "self_intersection" in _found(_file(Obj([bow], red)))
    lean = Contour((10, 10), [("L", (50, 10.3)), ("L", (50, 50)), ("L", (10, 50))], True)
    assert "tilted" in _found(_file(Obj([lean], red)))
    same_way = Obj([_square(10, 10, 40), _square(20, 20, 10)], red)
    assert {"direction", "fill_rule"} <= _found(_file(same_way))

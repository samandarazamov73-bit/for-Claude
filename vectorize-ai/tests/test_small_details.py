"""Small letters with round strokes, short straight edges between corners, and
the brightness of JPEG pictures: compared with outlines known exactly."""
import io
import os

import numpy as np
import pytest
from PIL import Image

from export_engine import ExportOptions, export
from neck_corpus import necks, sides
from vector_check import parse
from vectorization_engine import vectorize

pytest.importorskip("fontTools")
from glyph_corpus import FONTS, results, sheet  # noqa: E402


def drawn(data):
    return parse(export(vectorize(data).graph, ExportOptions(file_format="eps")))


@pytest.mark.parametrize("font", ["inter", "nimbus"])
@pytest.mark.parametrize("fmt", ["PNG", "JPEG"])
def test_round_letters_of_12_to_15_px(font, fmt):
    """C, S, 2, 3 and 0: no bends, flats or beaks the font does not have."""
    if not os.path.exists(FONTS[font]):
        pytest.skip("font not installed")
    s = sheet(font, fmt, "CS230", quality=90)
    rows = results(drawn(s.data), s)
    got = {k: np.array([r[1][k] for r in rows], float) for k in ("iou", "area", "false", "missed", "tangent", "bent")}
    assert len(rows) == 20
    assert np.abs(got["area"]).max() <= 0.02
    if fmt == "PNG":
        assert got["iou"].min() >= 0.97
        assert got["false"].max() <= 2 and got["missed"].max() == 0
        assert got["tangent"].max() <= 2.5 and got["bent"].max() <= 0.25
    else:
        assert got["iou"].min() >= 0.96
        assert got["false"].mean() <= 1.0 and got["missed"].sum() <= 1
        assert got["tangent"].mean() <= 2.0 and (got["bent"] > 0.5).sum() <= 1


@pytest.mark.parametrize("fmt,quality,blur,seed,curved", [("PNG", 0, 0.0, 5, 2), ("JPEG", 90, 0.0, 7, 1), ("JPEG", 88, 0.0, 1, 1), ("JPEG", 75, 0.7, 4, 1), ("JPEG", 60, 0.0, 2, 4)])
def test_short_straight_edges_stay_straight(fmt, quality, blur, seed, curved):
    data, truth, size = necks(fmt, quality, blur, seed)
    rows = sides(drawn(data), truth, size)
    assert len(rows) == 24
    assert max(r[0] for r in rows) <= 0.25  # px from the true side
    assert sum(r[1] for r in rows) <= curved


def test_straight_edges_of_an_enlarged_picture():
    """A picture reduced, compressed and enlarged again: no side waves."""
    data, truth, size = necks("JPEG", 85, 0.0, 2, n=4, enlarged=(0.5, 75))
    rows = sides(drawn(data), truth, size)
    assert max(r[0] for r in rows) <= 0.35
    assert sum(r[1] for r in rows) == 0


def test_jpeg_brightness_is_read_from_the_file():
    """Turning a JPEG into RGB clips the values around sharp edges; brightness
    computed back from them makes shapes too heavy."""
    from image_processing.decode import decode_image

    a = np.full((64, 64, 3), 255, np.uint8)
    a[16:48, 29:33] = (238, 24, 32)
    b = io.BytesIO()
    Image.fromarray(a).save(b, "JPEG", quality=80)
    d = decode_image(b.getvalue())
    im = Image.open(io.BytesIO(b.getvalue()))
    im.draft("YCbCr", None)
    assert d.luma is not None
    assert np.abs(np.asarray(d.luma, float) - np.asarray(im.convert("YCbCr"), float)[..., 0]).max() <= 1.0
    b = io.BytesIO()
    Image.fromarray(a).save(b, "PNG")
    assert decode_image(b.getvalue()).luma is None

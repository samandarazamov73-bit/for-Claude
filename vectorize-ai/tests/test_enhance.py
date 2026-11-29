"""Enhancement of blurry flat artwork before tracing."""
import io

import numpy as np
import pytest

from export_engine import render_graph
from image_processing.enhance import blur_sigma, enhance_flat
from image_processing.segmentation import _label_regions_per_value, _label_regions_sparse
from vectorization_engine import vectorize
import vectorization_engine.pipeline as pipeline

RED = (238, 24, 32)


def _lettering(scale=4):
    """Block letters and a thin bar on white, rendered at ``scale`` x."""
    from PIL import Image, ImageDraw

    W, H = 240, 90
    im = Image.new("RGB", (W * scale, H * scale), "white")
    d = ImageDraw.Draw(im)

    def box(x0, y0, x1, y1):
        d.rectangle([x0 * scale, y0 * scale, x1 * scale - 1, y1 * scale - 1], fill=RED)

    # "E", "T", "L", "H" with 3 px strokes, 16 px tall, and a 2 px bar
    for i, x in enumerate((20, 50, 80, 110)):
        if i == 0:
            box(x, 20, x + 3, 36); box(x, 20, x + 12, 23); box(x, 26.5, x + 10, 29.5); box(x, 33, x + 12, 36)
        elif i == 1:
            box(x, 20, x + 13, 23); box(x + 5, 20, x + 8, 36)
        elif i == 2:
            box(x, 20, x + 3, 36); box(x, 33, x + 11, 36)
        else:
            box(x, 20, x + 3, 36); box(x + 9, 20, x + 12, 36); box(x, 26.5, x + 12, 29.5)
    box(20, 50, 200, 52)
    box(150, 15, 220, 40)
    return im, (W, H)


def _blurry_jpeg(big, size, sigma=0.8, quality=85):
    """The artwork blurred by ``sigma`` source pixels, then JPEG-compressed."""
    import cv2
    from PIL import Image

    arr = cv2.GaussianBlur(np.asarray(big), (0, 0), sigma * big.size[0] / size[0])
    buf = io.BytesIO()
    Image.fromarray(arr).resize(size, Image.BOX).save(buf, "JPEG", quality=quality)
    return buf.getvalue()


def _error(graph, big, size):
    from PIL import Image

    W, H = size
    ref = np.asarray(big.resize((W * 2, H * 2), Image.BOX)).astype(int)
    ren = render_graph(graph, scale=2)[..., :3][: H * 2, : W * 2].astype(int)
    return float(np.abs(ren - ref).mean())


def test_blur_sigma_from_edge_width():
    assert blur_sigma(1.0) == 0.0 and blur_sigma(0.8) == 0.0
    assert 0.6 < blur_sigma(2.0) < 0.75


def test_enhancement_keeps_area_and_sharpens_corners():
    # a 4 x 4 px square (a small detail) blurred like an enlarged screenshot
    import cv2

    hi = np.zeros((160, 160), np.float32)
    hi[64:96, 64:96] = 1.0
    lo = cv2.resize(cv2.GaussianBlur(hi, (0, 0), 6.0), (20, 20), interpolation=cv2.INTER_AREA)
    rgba = np.zeros((20, 20, 4), np.uint8)
    rgba[..., 0] = np.round(255 * (1 - lo)).astype(np.uint8)
    rgba[..., 1] = rgba[..., 0]
    rgba[..., 2] = 255
    rgba[..., 3] = 255
    labels = (lo < 0.5).astype(np.int32)  # 0 = blue square, 1 = white
    palette = np.array([[0, 0, 255, 255], [255, 255, 255, 255]], np.uint8)
    out = enhance_flat(rgba, labels, palette, factor=2, sigma=0.75)
    cover = 1.0 - out[..., 0].astype(float) / 255.0
    assert abs(cover.sum() / 4.0 - lo.sum()) < 0.03 * lo.sum()  # same amount of colour
    bicubic = np.clip(cv2.resize(lo, (40, 40), interpolation=cv2.INTER_CUBIC), 0, 1)
    # the square spans 16..24 at 2x: its corner is square again, while plain
    # enlargement keeps the blur-rounded corner
    corner = (slice(16, 18), slice(16, 18))
    assert 4 - cover[corner].sum() < 1.0  # at most the very tip is cut
    assert 4 - bicubic[corner].sum() > 1.5
    assert cover[15, 16:24].max() < 0.15 and cover[17:23, 16].min() > 0.9  # straight, sharp sides


def test_large_shapes_are_not_deblurred():
    # deblurring is for thin strokes and small details; the outline of a
    # large shape stays a plain enlargement (no JPEG noise amplification)
    from image_processing.enhance import feature_weight

    labels = np.zeros((60, 60), np.int32)
    labels[10:50, 10:50] = 1  # 40 px square
    labels[5:7, 5:55] = 2  # 2 px bar
    w = feature_weight(labels)
    assert w[30, 10] == 0.0 and w[5, 30] == 1.0


def test_blurry_lettering_is_deblurred_before_tracing(monkeypatch):
    big, size = _lettering()
    data = _blurry_jpeg(big, size)
    res = vectorize(data)
    g = res.graph
    assert g.stats["enhancement"] == "deblur" and g.scale == 2.0
    assert tuple(g.original_size) == size and res.prepared.rgba.shape[:2] == (size[1], size[0])
    err = _error(g, big, size)
    monkeypatch.setattr(pipeline, "ENHANCE_MIN_SIGMA", 99.0)  # no deblurring
    plain = vectorize(data).graph
    assert plain.stats["enhancement"] != "deblur"
    assert err < 0.7 * _error(plain, big, size)


def test_sharp_artwork_is_only_enlarged():
    from PIL import Image

    big, size = _lettering()
    buf = io.BytesIO()
    big.resize(size, Image.BOX).save(buf, "JPEG", quality=90)
    g = vectorize(buf.getvalue()).graph
    assert g.stats["enhancement"] == "upscale"


def test_enhanced_working_image_is_cached(tmp_path):
    from vectorization_engine import ProcessingOptions, StageCache

    big, size = _lettering()
    data = _blurry_jpeg(big, size)
    cache = StageCache(str(tmp_path))
    first = vectorize(data, ProcessingOptions(), cache=cache).graph
    msgs = []
    again = vectorize(data, ProcessingOptions(corners_mode="sharp"), cache=cache, progress=lambda s, f, m: msgs.append(m)).graph
    assert "using cached segmentation" in msgs
    assert again.scale == first.scale == 2.0 and again.stats["enhancement"] == "deblur"


@pytest.mark.parametrize("seed", range(12))
def test_fast_region_labelling_matches_sparse(seed):
    rng = np.random.default_rng(seed)
    h, w = rng.integers(5, 50, 2)
    lab = rng.integers(-1, int(rng.integers(1, 6)), (h, w)).astype(np.int32)
    if seed % 2:
        lab = np.repeat(np.repeat(lab[: h // 3 + 1, : w // 3 + 1], 3, 0), 3, 1)[:h, :w]
    r1, c1 = _label_regions_per_value(lab, np.unique(lab))
    r2, c2 = _label_regions_sparse(lab)
    assert r1.max() == r2.max() == len(c1) - 1 == len(c2) - 1 and r1.min() >= 1
    pairs = np.unique(np.stack([r1.ravel(), r2.ravel()], 1), axis=0)
    assert len(pairs) == r1.max() and (c1[pairs[:, 0]] == c2[pairs[:, 1]]).all()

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
    from vectorization_engine import ProcessingOptions

    big, size = _lettering()
    pictures = [_blurry_jpeg(big, size, sigma) for sigma in (0.8, 0.9, 1.0)]
    # without the later fit to the picture, which copes with blur on its own
    unfitted = ProcessingOptions(refine=False)
    err = []
    for data in pictures:
        res = vectorize(data, unfitted)
        g = res.graph
        assert g.stats["enhancement"] == "deblur" and g.scale == 2.0
        assert tuple(g.original_size) == size and res.prepared.rgba.shape[:2] == (size[1], size[0])
        err.append(_error(g, big, size))
    fitted = [_error(vectorize(data).graph, big, size) for data in pictures]
    assert np.mean(fitted) < 0.8 * np.mean(err)
    monkeypatch.setattr(pipeline, "ENHANCE_MIN_SIGMA", 99.0)  # no deblurring
    plain = [vectorize(data, unfitted).graph for data in pictures]
    assert all(g.stats["enhancement"] != "deblur" for g in plain)
    assert np.mean(err) < 0.9 * np.mean([_error(g, big, size) for g in plain])


def test_block_letters_keep_only_their_corners():
    # a foot cut by the axis of symmetry got a notch, the corner of the large
    # box a bevel of one pixel
    from export_engine import ExportOptions, export
    from vector_check import parse

    big, size = _lettering()
    f = parse(export(vectorize(_blurry_jpeg(big, size)).graph, ExportOptions(file_format="eps")))
    nodes = sorted(len(c.nodes()) for o in f.objects for c in o.contours)
    assert nodes == [4, 4, 6, 8, 12, 12]  # bar, box, L, T, E, H
    assert all(s[0] == "L" for o in f.objects for c in o.contours for s in c.segs)


@pytest.mark.parametrize("sigma", [0.3, 0.5, 0.8, 1.0])
def test_outlines_are_fitted_under_the_blur_of_the_picture(sigma):
    # a fit that assumes too little blur swells every stroke
    from vectorization_engine import ProcessingOptions

    big, size = _lettering()
    data = _blurry_jpeg(big, size, sigma=sigma)
    before = _error(vectorize(data, ProcessingOptions(refine=False)).graph, big, size)
    assert _error(vectorize(data).graph, big, size) < max(1.05 * before, 0.45)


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


def _text_image(font_path, fg, bg, size=16, scale=4):
    from PIL import Image, ImageDraw, ImageFont

    try:
        font = ImageFont.truetype(font_path, size * scale)
    except OSError:
        pytest.skip("font not available")
    W, H = 420, 40
    big = Image.new("RGB", (W * scale, H * scale), bg)
    ImageDraw.Draw(big).text((10.37 * scale, 8.21 * scale), "Vector ВЕКТОР 2025", font=font, fill=fg)
    return big, (W, H)


@pytest.mark.parametrize(
    "font, fg, bg, quality",
    [
        ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", (255, 255, 255), (28, 52, 110), "q85"),  # light text on dark, JPEG
        ("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", (238, 24, 32), (255, 255, 255), "png"),  # thin serif strokes
        ("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf", (255, 255, 255), (28, 52, 110), "soft"),  # thin, blurry, light on dark
    ],
)
def test_lettering_is_flat_artwork_with_its_two_colours(font, fg, bg, quality):
    from PIL import Image

    big, size = _text_image(font, fg, bg)
    buf = io.BytesIO()
    if quality == "png":
        big.resize(size, Image.BOX).save(buf, "PNG")
    elif quality == "q85":
        big.resize(size, Image.BOX).save(buf, "JPEG", quality=85)
    else:  # enlarged from a small copy, recompressed
        w, h = size
        big.resize((int(w * 0.6), int(h * 0.6)), Image.BOX).resize(size, Image.BICUBIC).save(buf, "JPEG", quality=80)
    g = vectorize(buf.getvalue()).graph
    # the anti-aliased / JPEG shades along the letters are not colours of
    # the design, so the text is traced as artwork (enlarged, rebuilt edges)
    assert g.stats["enhancement"] in ("upscale", "deblur")
    pal = [tuple(c[:3]) for c in g.palette]
    assert len(pal) == 2
    def dist(p, q):
        return sum(abs(a - b) for a, b in zip(p, q))

    assert min(dist(p, bg) for p in pal) < 30
    text = max(pal, key=lambda p: dist(p, bg))
    if quality == "soft":
        # blurred 1-2 px strokes never reach their pure colour: the text
        # colour is a lighter shade, but clearly on the side of the text
        assert dist(text, fg) < 0.5 * dist(fg, bg)
    else:  # the pure colour, not a paler blend of it
        assert dist(text, fg) < 30
    assert _error(g, big, size) < (4.5 if quality == "soft" else 2.5)


def test_jpeg_white_and_black_are_pure():
    from PIL import Image

    im = np.full((80, 160, 3), 255, np.uint8)
    im[20:60, 20:70] = 0
    im[20:60, 90:140] = RED
    buf = io.BytesIO()
    Image.fromarray(im).save(buf, "JPEG", quality=70)
    pal = {tuple(int(v) for v in c[:3]) for c in vectorize(buf.getvalue()).graph.palette}
    assert (255, 255, 255) in pal and (0, 0, 0) in pal and len(pal) == 3


def _picture():
    """A small shaded picture: too many tones to be flat artwork."""
    from synthetic import photo_like

    return photo_like(240, 180, seed=3)[..., :3]


def _picture_error(graph, clean):
    return float(np.abs(render_graph(graph)[..., :3].astype(int) - clean.astype(int)).mean())


def test_dithered_picture_is_cleaned_before_tracing(monkeypatch):
    from PIL import Image

    from vectorization_engine import ProcessingOptions

    clean = _picture()
    buf = io.BytesIO()
    Image.fromarray(clean).quantize(32, dither=Image.Dither.FLOYDSTEINBERG).save(buf, "PNG")
    opts = ProcessingOptions(detail="max")
    g = vectorize(buf.getvalue(), opts).graph
    assert g.stats["enhancement"] == "dedither" and g.stats["validation_problems"] == []
    monkeypatch.setattr(pipeline, "_dedithered", lambda rgba: None)
    dots = vectorize(buf.getvalue(), opts).graph
    # nearer to the picture before dithering
    assert _picture_error(g, clean) < 0.95 * _picture_error(dots, clean)


def test_small_picture_is_traced_at_2x_on_high_detail(monkeypatch, tmp_path):
    from synthetic import png_bytes

    from vectorization_engine import ProcessingOptions, StageCache

    clean = _picture()
    data = png_bytes(np.dstack([clean, np.full(clean.shape[:2], 255, np.uint8)]))
    opts, cache = ProcessingOptions(detail="max"), StageCache(str(tmp_path))
    g = vectorize(data, opts, cache=cache).graph
    assert g.scale == 2.0 and tuple(g.original_size) == (240, 180) and g.stats["enhancement"] == "upscale"
    again = vectorize(data, opts, cache=cache).graph  # working image comes from the cache
    assert again.scale == 2.0 and again.stats["shapes"] == g.stats["shapes"]
    assert vectorize(data).graph.scale == 1.0  # "normal" stays fast
    monkeypatch.setattr(pipeline, "PICTURE_UPSCALE_MAX_PIXELS", 0)
    assert _picture_error(g, clean) < _picture_error(vectorize(data, opts).graph, clean)

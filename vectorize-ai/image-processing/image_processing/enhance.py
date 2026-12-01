"""Resolution enhancement for blurry flat artwork (logos, lettering).

A logo consists of a few flat colours; every pixel of a raster copy is a mix
of at most two of them near an edge. When the copy is blurred (it was
enlarged from a small file, re-compressed by a messenger, ...), corners of
small letters are rounded off and thin strokes melt into their neighbours.

The enhancement rebuilds a sharper image at a higher resolution with the
classic iterative back-projection (Irani & Peleg): for each palette colour a
coverage field is estimated per pixel, upsampled, and corrected repeatedly
so that the field - blurred with the estimated blur and averaged back to the
original pixel grid - reproduces the observed coverage, while each step
pushes the field towards a clean 0/1 shape. The palette is known, so the
reconstruction only decides *where* each colour is, never invents colours.
"""

from __future__ import annotations

import math

import cv2
import numpy as np

# Blur (Gaussian sigma in source pixels) below which an image counts as
# sharp: plain anti-aliasing and JPEG ringing need no deblurring.
MIN_SIGMA = 0.5
# 10-90 % width of an edge that is only area anti-aliased, in pixels
_AA_EDGE_WIDTH = 1.0


def blur_sigma(edge_width: float) -> float:
    """Gaussian blur on top of pixel-area anti-aliasing implied by a measured
    10-90 % edge width (a Gaussian's 10-90 % width is 2.56 sigma)."""
    return math.sqrt(max(float(edge_width) ** 2 - _AA_EDGE_WIDTH**2, 0.0)) / 2.56


def _offsets(radius: int) -> list[tuple[int, int]]:
    return [(dy, dx) for dy in range(-radius, radius + 1) for dx in range(-radius, radius + 1) if (dy or dx)]


def _shifted(a: np.ndarray, dy: int, dx: int, fill) -> np.ndarray:
    h, w = a.shape[:2]
    out = np.full_like(a, fill)
    ys0, ys1 = max(dy, 0), h + min(dy, 0)
    xs0, xs1 = max(dx, 0), w + min(dx, 0)
    out[ys0 - dy:ys1 - dy, xs0 - dx:xs1 - dx] = a[ys0:ys1, xs0:xs1]
    return out


def mixtures(rgba: np.ndarray, labels: np.ndarray, palette: np.ndarray, radius: int = 1):
    """Per pixel: its own palette colour ``c1``, the neighbouring colour
    ``c2`` that best explains the pixel as a mix, and the share ``a`` of
    ``c1`` (premultiplied RGBA, so mixing with transparency works too).
    Index ``len(palette)`` stands for "transparent"."""
    f = rgba.astype(np.float32)
    pm = f.copy()
    pm[..., :3] *= f[..., 3:4] / 255.0
    pal = palette.astype(np.float32).copy()
    pal[:, :3] *= pal[:, 3:4] / 255.0
    pal = np.concatenate([pal, np.zeros((1, 4), np.float32)], 0)
    k = len(palette)
    c1 = np.where(labels < 0, k, labels).astype(np.int32)
    p1 = pal[c1]
    best = np.sum((pm - p1) ** 2, -1)
    c2 = c1.copy()
    a = np.ones(labels.shape, np.float32)
    for dy, dx in _offsets(radius):
        n = _shifted(c1, dy, dx, -1)
        ok = (n >= 0) & (n != c1)
        if not ok.any():
            continue
        d = pal[np.where(ok, n, 0)] - p1
        dd = np.maximum(np.sum(d * d, -1), 1e-6)
        t = np.clip(np.sum((pm - p1) * d, -1) / dd, 0.0, 1.0)
        r = np.sum((pm - p1 - t[..., None] * d) ** 2, -1)
        better = ok & (r < best - 1e-6) & (t > 0.02)
        best = np.where(better, r, best)
        c2 = np.where(better, n, c2)
        a = np.where(better, 1.0 - t, a)
    return c1, c2, a, pal


def feature_weight(labels: np.ndarray, thin: float = 2.5, thick: float = 6.0) -> np.ndarray:
    """How much each pixel needs deblurring: 1 next to thin strokes, gaps
    and small details (local half-width <= ``thin`` px), 0 along edges of
    large shapes (half-width >= ``thick``), whose outlines are already
    straight in a plain enlargement and would only pick up JPEG block
    noise from deconvolution."""
    h, w = labels.shape
    edge = np.zeros((h, w), bool)
    edge[:, 1:] |= labels[:, 1:] != labels[:, :-1]
    edge[:, :-1] |= labels[:, :-1] != labels[:, 1:]
    edge[1:, :] |= labels[1:, :] != labels[:-1, :]
    edge[:-1, :] |= labels[:-1, :] != labels[1:, :]
    dt = cv2.distanceTransform((~edge).view(np.uint8), cv2.DIST_L2, 3).astype(np.float32) + 0.5
    # local half-width: largest distance to an edge reachable within the
    # same region in a few steps (a geodesic dilation)
    half = dt.copy()
    nbrs = _offsets(1)
    same = [(_shifted(labels, dy, dx, -999) == labels) for dy, dx in nbrs]
    for _ in range(int(math.ceil(thick)) + 1):
        grown = half
        for (dy, dx), ok in zip(nbrs, same):
            grown = np.maximum(grown, np.where(ok, _shifted(half, dy, dx, 0.0), 0.0))
        half = np.minimum(grown, dt + 2.0 * thick)
    # an edge is as thin as the thinner of the two regions meeting there
    other = half.copy()
    for (dy, dx), ok in zip(nbrs, same):
        other = np.minimum(other, np.where(ok, np.inf, _shifted(half, dy, dx, np.inf)))
    width = np.minimum(half, other)
    return np.clip((thick - width) / (thick - thin), 0.0, 1.0).astype(np.float32)


def _back_project(field: np.ndarray, f: int, sigma_hr: float, iters: int, push: float) -> np.ndarray:
    h, w = field.shape
    W, H = w * f, h * f
    B = np.clip(cv2.resize(field, (W, H), interpolation=cv2.INTER_CUBIC), 0.0, 1.0)
    for _ in range(iters):
        sim = cv2.GaussianBlur(B, (0, 0), sigma_hr) if sigma_hr > 0.05 else B
        e = field - cv2.resize(sim, (w, h), interpolation=cv2.INTER_AREA)
        u = cv2.resize(e, (W, H), interpolation=cv2.INTER_NEAREST)
        if sigma_hr > 0.05:
            u = cv2.GaussianBlur(u, (0, 0), sigma_hr)
        B = np.clip(0.5 + push * (B + u - 0.5), 0.0, 1.0)
    return B


def enhance_flat(
    rgba: np.ndarray,
    labels: np.ndarray,
    palette: np.ndarray,
    *,
    factor: int = 2,
    sigma: float = 0.0,
    internal: int = 4,
    iters: int = 12,
    push: float = 1.25,
    thin: float = 2.5,
    thick: float = 6.0,
) -> np.ndarray:
    """Return a ``factor`` times larger RGBA image of flat artwork with
    deblurred, sharp colour boundaries. ``labels``/``palette`` come from a
    segmentation of ``rgba``; ``sigma`` is the blur in source pixels."""
    h, w = labels.shape
    fi = max(int(internal), int(factor))
    if fi % factor:
        fi = factor
    c1, c2, a, pal = mixtures(rgba, labels, palette, radius=2 if sigma >= 0.6 else 1)
    weight = feature_weight(labels, thin, thick)
    mixed = c2 != c1
    k1 = pal.shape[0]
    counts = np.bincount(c1.ravel(), minlength=k1)
    dominant = int(np.argmax(counts))
    acc = np.zeros((h * factor, w * factor, 4), np.float32)
    tot = np.zeros((h * factor, w * factor), np.float32)
    margin = 3 + int(math.ceil(3 * sigma))
    for c in range(k1):
        if c == dominant or (counts[c] == 0 and not (mixed & (c2 == c)).any()):
            continue
        field = np.where(c1 == c, a, 0.0) + np.where(mixed & (c2 == c), 1.0 - a, 0.0)
        ys, xs = np.nonzero(field > 0)
        if ys.size == 0:
            continue
        y0, y1 = max(int(ys.min()) - margin, 0), min(int(ys.max()) + margin + 1, h)
        x0, x1 = max(int(xs.min()) - margin, 0), min(int(xs.max()) + margin + 1, w)
        crop = field[y0:y1, x0:x1].astype(np.float32)
        size = ((x1 - x0) * factor, (y1 - y0) * factor)
        if ((crop > 0) & (crop < 1)).any():
            B = _back_project(crop, fi, sigma * fi, iters, push)
            if fi != factor:
                B = cv2.resize(B, size, interpolation=cv2.INTER_AREA)
            # plain enlargement along the outlines of large shapes
            wgt = np.clip(cv2.resize(weight[y0:y1, x0:x1], size, interpolation=cv2.INTER_LINEAR), 0.0, 1.0)
            if (wgt < 1.0).any():
                plain = np.clip(cv2.resize(crop, size, interpolation=cv2.INTER_CUBIC), 0.0, 1.0)
                B = wgt * B + (1.0 - wgt) * plain
        else:
            B = cv2.resize(crop, size, interpolation=cv2.INTER_NEAREST)
        sl = (slice(y0 * factor, y1 * factor), slice(x0 * factor, x1 * factor))
        acc[sl] += B[..., None] * pal[c]
        tot[sl] += B
    # the most frequent colour (usually the background) fills the rest
    rest = np.clip(1.0 - tot, 0.0, 1.0)
    acc += rest[..., None] * pal[dominant]
    tot += rest
    out = acc / np.maximum(tot, 1e-6)[..., None]
    alpha = out[..., 3:4]
    rgb = np.where(alpha > 0, out[..., :3] * 255.0 / np.maximum(alpha, 1e-6), 0.0)
    return np.clip(np.concatenate([rgb, alpha], -1) + 0.5, 0, 255).astype(np.uint8)


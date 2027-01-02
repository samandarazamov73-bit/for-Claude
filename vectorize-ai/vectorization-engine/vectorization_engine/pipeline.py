"""End-to-end vectorisation pipeline.

    decode → preprocess → segmentation → topology → sub-pixel sampling →
    curve optimisation → shape recognition → symmetry/repeats → finalise

Progress is reported per stage with real work fractions (e.g. interfaces
fitted so far). The progress callback may raise :class:`Cancelled` to abort.
Stages 1–3 are cached on disk so geometry-only option changes re-run in a
fraction of the time."""
from __future__ import annotations

import hashlib
import json
import os
import time
from dataclasses import dataclass, field, replace
from typing import Callable

import numpy as np

from image_processing import (
    DecodedImage,
    ImageAnalysis,
    Segmentation,
    SegmentationOptions,
    decode_image,
    merge_gradients,
    parse_palette,
    preprocess,
    segment,
)

from image_processing.chroma import restore_subsampled_chroma
from image_processing.preprocess import analyze
from image_processing.enhance import MIN_SIGMA as ENHANCE_MIN_SIGMA, blur_sigma

from .curves import finalize_interfaces, fit_all, fit_parameters
from .graph import VectorGraph
from .ml import registry
from .options import SEGMENTATION_VERSION, ProcessingOptions
from .recognition import apply_repeats, apply_symmetry, recognize_shapes
from .subpixel import assign_samples, crack_samples, refine_junctions, region_pm_colors
from .topology import build_topology


class Cancelled(Exception):
    pass


ProgressFn = Callable[[str, float, str], None]

# (stage, weight) — weights reflect typical relative runtime
STAGES: list[tuple[str, float]] = [
    ("decode", 0.04),
    ("preprocess", 0.08),
    ("segmentation", 0.26),
    ("topology", 0.05),
    ("subpixel", 0.05),
    ("curves", 0.34),
    ("shapes", 0.07),
    ("symmetry", 0.02),
    ("refine", 0.05),
    ("finalize", 0.04),
]
STAGE_PHASE = {
    "decode": "preparing",
    "preprocess": "preparing",
    "segmentation": "processing",
    "topology": "processing",
    "subpixel": "processing",
    "curves": "processing",
    "shapes": "optimizing",
    "symmetry": "optimizing",
    "refine": "optimizing",
    "finalize": "optimizing",
}


class _Reporter:
    def __init__(self, cb: ProgressFn | None):
        self.cb = cb
        self.offsets = {}
        acc = 0.0
        for name, w in STAGES:
            self.offsets[name] = (acc, w)
            acc += w

    def __call__(self, stage: str, frac: float = 0.0, msg: str = ""):
        if self.cb is None:
            return
        off, w = self.offsets[stage]
        self.cb(stage, min(0.999, off + w * max(0.0, min(1.0, frac))), msg or stage)

    def sub(self, stage: str):
        return lambda frac, msg="": self(stage, frac, msg)


@dataclass
class PreparedImage:
    rgba: np.ndarray
    analysis: ImageAnalysis
    scale: float
    original_size: tuple[int, int]
    denoise_applied: str
    source_format: str
    chroma_restored: bool = False
    few_colors: bool = False  # the file holds at most 256 colours (possibly dithered)


@dataclass
class PipelineResult:
    graph: VectorGraph
    prepared: PreparedImage
    timings: dict = field(default_factory=dict)


class StageCache:
    """On-disk cache for the preprocessed image and segmentation."""

    def __init__(self, directory: str):
        self.dir = directory
        os.makedirs(directory, exist_ok=True)

    def _p(self, name: str) -> str:
        return os.path.join(self.dir, name)

    def load_prepared(self, key: str) -> PreparedImage | None:
        path = self._p(f"prep_{key}.npz")
        if not os.path.exists(path):
            return None
        try:
            z = np.load(path, allow_pickle=False)
            meta = json.loads(str(z["meta"]))
            a = ImageAnalysis(**meta["analysis"])
            return PreparedImage(z["rgba"], a, meta["scale"], tuple(meta["original_size"]), meta["denoise"], meta["format"], bool(meta.get("chroma_restored", False)), bool(meta.get("few_colors", False)))
        except Exception:  # noqa: BLE001 - corrupt cache entries are ignored
            return None

    def save_prepared(self, key: str, p: PreparedImage) -> None:
        meta = {
            "analysis": p.analysis.__dict__,
            "scale": p.scale,
            "original_size": list(p.original_size),
            "denoise": p.denoise_applied,
            "format": p.source_format,
            "chroma_restored": p.chroma_restored,
            "few_colors": p.few_colors,
        }
        tmp = self._p(f"prep_{key}.tmp.npz")
        np.savez_compressed(tmp, rgba=p.rgba, meta=json.dumps(meta))
        os.replace(tmp, self._p(f"prep_{key}.npz"))

    def load_segmentation(self, key: str) -> Segmentation | None:
        path = self._p(f"seg_{key}.npz")
        if not os.path.exists(path):
            return None
        try:
            z = np.load(path, allow_pickle=False)
            fills = {int(k): v for k, v in json.loads(str(z["fills"])).items()} if "fills" in z.files else {}
            return Segmentation(z["labels"], z["palette"], z["counts"], z["regions"], z["region_color"], json.loads(str(z["stats"])), fills)
        except Exception:  # noqa: BLE001
            return None

    def save_segmentation(self, key: str, s: Segmentation) -> None:
        tmp = self._p(f"seg_{key}.tmp.npz")
        np.savez_compressed(tmp, labels=s.labels, palette=s.palette, counts=s.counts, regions=s.regions, region_color=s.region_color, stats=json.dumps(s.stats), fills=json.dumps({str(k): v for k, v in s.fills.items()}))
        os.replace(tmp, self._p(f"seg_{key}.npz"))


def _prep_key(opts: ProcessingOptions, crop) -> str:
    raw = json.dumps({"mp": opts.max_pixels, "cp": opts.color_profile, "dn": opts.denoise, "crop": crop, "v": SEGMENTATION_VERSION}, sort_keys=True)
    return hashlib.sha256(raw.encode()).hexdigest()[:20]


def _seg_key(opts: ProcessingOptions, crop) -> str:
    return hashlib.sha256((opts.segmentation_key() + json.dumps(crop)).encode()).hexdigest()[:20]


def prepare(data: bytes, opts: ProcessingOptions, crop: tuple[int, int, int, int] | None = None, report: _Reporter | None = None) -> PreparedImage:
    report = report or _Reporter(None)
    report("decode", 0.1, "decoding image")
    dec: DecodedImage = decode_image(data, color_profile=opts.color_profile)
    rgba = dec.rgba
    restored = False
    if dec.chroma_subsampling is not None:
        # sharp colour for thin strokes (small text) of subsampled JPEGs
        rgba = restore_subsampled_chroma(rgba, dec.chroma_subsampling, luma=dec.luma)
        restored = True
    if crop:
        x, y, w, h = crop
        x0, y0 = max(0, int(x)), max(0, int(y))
        x1, y1 = min(rgba.shape[1], int(x + w)), min(rgba.shape[0], int(y + h))
        if x1 - x0 < 2 or y1 - y0 < 2:
            raise ValueError("Crop rectangle is empty.")
        rgba = np.ascontiguousarray(rgba[y0:y1, x0:x1])
    report("decode", 1.0, "decoded")
    report("preprocess", 0.1, "analysing image")
    few = _few_colors(rgba)
    pp = preprocess(rgba, max_pixels=opts.max_pixels, denoise_mode=opts.denoise, source_format=dec.source_format)
    report("preprocess", 1.0, "preprocessed")
    return PreparedImage(pp.rgba, pp.analysis, pp.scale, (rgba.shape[1], rgba.shape[0]), pp.denoise_applied, dec.source_format, restored, few)


# Flat artwork (logos, lettering) is traced at twice the resolution when the
# result stays below this many working pixels: strokes of small text are
# only two or three pixels wide, too few for clean outlines and corners.
LOGO_UPSCALE = 2
LOGO_UPSCALE_MAX_PIXELS = 6_400_000
# Below this blur estimate the artwork is sharp (anti-aliasing and JPEG only):
# its edges are rebuilt from the anti-aliased coverage too, which keeps the
# inner corners of small letters square.
SHARP_SIGMA = 0.35
FIT_SCALE = 2  # working resolution the curve, corner and shape settings are tuned for


def _upscaled(prepared: PreparedImage, f: int) -> PreparedImage:
    import cv2

    h, w = prepared.rgba.shape[:2]
    src = prepared.rgba
    work = cv2.resize(src.astype(np.float32), (w * f, h * f), interpolation=cv2.INTER_CUBIC)
    # no ringing: bicubic overshoot next to an edge (a halo darker than the
    # background around light letters) would become a colour of its own
    k3 = np.ones((3, 3), np.uint8)
    lo = cv2.resize(cv2.erode(src, k3), (w * f, h * f), interpolation=cv2.INTER_NEAREST)
    hi = cv2.resize(cv2.dilate(src, k3), (w * f, h * f), interpolation=cv2.INTER_NEAREST)
    work = np.clip(np.clip(work + 0.5, lo, hi), 0, 255).astype(np.uint8)
    analysis = replace(prepared.analysis, edge_width=prepared.analysis.edge_width * f)
    return replace(prepared, rgba=work, analysis=analysis, scale=prepared.scale * f)


# local half-width range over which edges are rebuilt (thin strokes fully,
# large shapes not at all): blurry artwork, sharp artwork
DEBLUR_WIDTHS = (2.5, 6.0)
SHARP_WIDTHS = (1.5, 3.0)


def _enhanced(prepared: PreparedImage, seg: Segmentation, f: int, sigma: float) -> PreparedImage:
    from image_processing.enhance import enhance_flat

    thin, thick = DEBLUR_WIDTHS if sigma >= ENHANCE_MIN_SIGMA else SHARP_WIDTHS
    work = enhance_flat(prepared.rgba, seg.labels, seg.palette, factor=f, sigma=sigma, thin=thin, thick=thick)
    analysis = replace(prepared.analysis, edge_width=prepared.analysis.edge_width * f)
    return replace(prepared, rgba=work, analysis=analysis, scale=prepared.scale * f)


# Regions thicker than this (largest inscribed circle, source pixels) are
# large shapes whose outlines are fitted in source pixels.
FINE_DETAIL_PX = 8.0


def _coarse_interfaces(graph: VectorGraph, seg: Segmentation, up: int) -> list[int]:
    import cv2
    from scipy import ndimage

    regions = seg.regions
    edge = np.zeros(regions.shape, bool)
    edge[:, 1:] |= regions[:, 1:] != regions[:, :-1]
    edge[:, :-1] |= regions[:, :-1] != regions[:, 1:]
    edge[1:, :] |= regions[1:, :] != regions[:-1, :]
    edge[:-1, :] |= regions[:-1, :] != regions[1:, :]
    dt = cv2.distanceTransform((~edge).view(np.uint8), cv2.DIST_L2, 3)
    n = int(regions.max())
    radius = np.asarray(ndimage.maximum(dt, labels=regions, index=np.arange(1, n + 1)), dtype=np.float64)
    thick = 2.0 * (radius + 0.5) / up  # shape id = region id - 1
    out = []
    for f in graph.interfaces.values():
        sides = [thick[s] for s in (f.left, f.right) if 0 <= s < n]
        if sides and min(sides) >= FINE_DETAIL_PX:
            out.append(f.id)
    return out


# Pictures (not flat artwork) at "high" detail and above are traced at twice
# the resolution while the enlarged image stays below this many pixels:
# faces, hair and foliage of a small picture are only a few pixels wide.
PICTURE_UPSCALE = 2
PICTURE_UPSCALE_MAX_PIXELS = 3_000_000


def _few_colors(rgba: np.ndarray) -> bool:
    packed = np.ascontiguousarray(rgba).view(np.uint32)
    return np.unique(packed).shape[0] <= 256


def _dedithered(rgba: np.ndarray) -> np.ndarray | None:
    """An image saved with at most 256 colours (GIF, 8-bit PNG) imitates the
    missing shades with a pattern of dots, which would be traced as noise and
    ragged edges. Two small bilateral passes average the dots and keep the
    edges. None when the image is not dithered."""
    import cv2

    bgr = np.ascontiguousarray(rgba[..., :3])
    out = cv2.bilateralFilter(cv2.bilateralFilter(bgr, 5, 28, 1.6), 5, 22, 1.6)
    if float(np.abs(out.astype(np.int16) - bgr).mean()) < 1.0:
        return None  # few colours, but no dots
    return np.dstack([out, rgba[..., 3]])


def _enhancement(seg: Segmentation) -> str | None:
    if seg.stats.get("dedithered"):
        return "dedither"
    if int(seg.stats.get("upscaled", 1)) <= 1:
        return None
    return "deblur" if (seg.stats.get("enhanced") or {}).get("deblurred") else "upscale"


def _is_flat_artwork(seg: Segmentation, limit: int = 16) -> bool:
    """Logo-like input: almost all pixels flat, only a few colours, and those
    colours clearly distinct. (The bands of a smooth ramp are flat pixel by
    pixel too, but their colours are only a threshold apart.)"""
    if seg.fills:  # smooth gradients were found: not flat artwork
        return False
    flat = max(float(seg.stats.get("flat_ratio", 0.0)), float(seg.stats.get("flat_like_ratio", 0.0)))
    if flat < 0.85 or not 0 < len(seg.palette) <= limit:
        return False
    from image_processing.color import rgba_features

    counts = np.asarray(seg.counts, dtype=np.float64)
    total = float(counts.sum())
    if total <= 0:
        return False
    keep = counts / total >= 0.005
    if keep.sum() < 2:
        return True
    lab = rgba_features(seg.palette[keep][None, :, :].astype(np.uint8))[0][:, :3].astype(np.float64)
    d = np.sqrt(((lab[:, None, :] - lab[None, :, :]) ** 2).sum(-1))
    d[np.diag_indices_from(d)] = np.inf
    thr = float(seg.stats.get("color_threshold", 6.0))
    return float(d.min()) >= max(20.0, 2.5 * thr)


def opts_psf(a) -> float:
    """Blur beyond plain anti-aliasing (Gaussian sigma, px)."""
    s = blur_sigma(a.edge_width)
    return float(s) if s >= SHARP_SIGMA else 0.0


def outline_noise(a) -> float:
    """Expected error of a pixel, as a fraction of full contrast."""
    return max(0.02, 2.0 * float(a.noise_sigma) / 255.0) + (0.01 if a.compressed else 0.0)


def vectorize(
    data: bytes,
    opts: ProcessingOptions | None = None,
    *,
    progress: ProgressFn | None = None,
    cache: StageCache | None = None,
    crop: tuple[int, int, int, int] | None = None,
) -> PipelineResult:
    opts = opts or ProcessingOptions()
    rep = _Reporter(progress)
    timings: dict[str, float] = {}
    t0 = time.perf_counter()
    crop_l = list(crop) if crop else None

    # ---- stages 1-2 ---------------------------------------------------
    pkey = _prep_key(opts, crop_l)
    prepared = cache.load_prepared(pkey) if cache else None
    if prepared is None:
        prepared = prepare(data, opts, crop, rep)
        if cache:
            cache.save_prepared(pkey, prepared)
    else:
        rep("preprocess", 1.0, "using cached preprocessing")
    timings["prepare"] = time.perf_counter() - t0
    a = prepared.analysis

    # ---- stage 3 --------------------------------------------------------
    t = time.perf_counter()
    skey = _seg_key(opts, crop_l)
    seg = cache.load_segmentation(skey) if cache else None
    # the result reports the decoded image; an upscaled copy is internal
    source_prepared = prepared
    work_key = f"{skey}_work"
    if seg is not None and (int(seg.stats.get("upscaled", 1)) > 1 or seg.stats.get("dedithered")):
        # the segmentation belongs to the enlarged (and possibly deblurred)
        # working image cached next to it
        work = cache.load_prepared(work_key) if cache else None
        if work is None:
            seg = None
        else:
            prepared = work
            a = prepared.analysis
    if seg is None:
        model = registry.segmentation()

        def run_segmentation(level: int, lo: float = 0.0, hi: float = 0.55) -> Segmentation:
            # progress share of this pass within the segmentation stage
            def sp(f: float, msg: str = "") -> None:
                rep("segmentation", lo + (hi - lo) * f, msg)

            sopts = SegmentationOptions(
                max_colors=opts.max_colors,
                palette=parse_palette(opts.palette) if opts.palette else None,
                min_region_px=opts.min_area_px,
                color_threshold=opts.color_threshold,
                detail=level,
                lossy=str(prepared.source_format).upper() in ("JPEG", "WEBP"),
            )
            out = model.segment(
                prepared.rgba,
                sopts,
                noise_sigma=a.noise_sigma,
                edge_width=a.edge_width,
                compressed=a.compressed,
                progress=lambda f, msg="": sp(0.8 * f, msg),
            )
            # flat artwork keeps flat fills: in a logo a "gradient" is only
            # compression noise across a solid colour
            if opts.gradients and not _is_flat_artwork(out):
                out, _, _ = merge_gradients(
                    prepared.rgba,
                    out,
                    noise_sigma=a.noise_sigma,
                    compressed=a.compressed,
                    detail=level,
                    progress=lambda f, msg="": sp(0.8 + 0.2 * f, msg),
                )
            return out

        seg = run_segmentation(opts.detail_level)
        if opts.detail_level > 0 and _is_flat_artwork(seg, limit=24):
            # Logos and lettering: finer colour steps only pick up
            # compression noise; the "normal" segmentation is the best one.
            base = run_segmentation(0, 0.55, 0.7)
            if _is_flat_artwork(base):
                seg = base
        h0, w0 = prepared.rgba.shape[:2]
        sigma = blur_sigma(a.edge_width)
        deblur = sigma >= ENHANCE_MIN_SIGMA
        factor = LOGO_UPSCALE
        if _is_flat_artwork(seg) and prepared.scale >= 1.0 and h0 * w0 * factor * factor <= LOGO_UPSCALE_MAX_PIXELS:
            # Enhancement before tracing: blurry artwork is deblurred into a
            # sharper image at double resolution; sharp artwork is enlarged.
            rep("segmentation", 0.62, "enhancing image quality" if deblur else f"tracing artwork at {factor}x resolution")
            base_prepared = prepared
            if deblur or sigma < SHARP_SIGMA:
                prepared = _enhanced(prepared, seg, factor, sigma)
            else:
                prepared = _upscaled(prepared, factor)
            a = prepared.analysis
            up = run_segmentation(0, 0.7, 1.0)
            if _is_flat_artwork(up, limit=24):
                seg = up
                seg.stats["upscaled"] = factor
                seg.stats["enhanced"] = {"deblurred": deblur, "blur_sigma": round(sigma, 3)}
            else:  # keep the result the decision was based on
                prepared = base_prepared
                a = prepared.analysis
        elif not _is_flat_artwork(seg):
            clean = _dedithered(prepared.rgba) if prepared.few_colors else None
            enlarge = opts.detail_level >= 1 and prepared.scale >= 1.0 and h0 * w0 * PICTURE_UPSCALE**2 <= PICTURE_UPSCALE_MAX_PIXELS
            if clean is not None or enlarge:
                rep("segmentation", 0.62, "cleaning up the picture" if clean is not None else "tracing the picture at 2x resolution")
                if clean is not None:
                    prepared = replace(prepared, rgba=clean)
                if enlarge:
                    prepared = _upscaled(prepared, PICTURE_UPSCALE)
                prepared = replace(prepared, analysis=analyze(prepared.rgba))
                a = prepared.analysis
                seg = run_segmentation(opts.detail_level, 0.7, 1.0)
                seg.stats["upscaled"] = PICTURE_UPSCALE if enlarge else 1
                seg.stats["dedithered"] = clean is not None
        if cache:
            cache.save_segmentation(skey, seg)
            if prepared is not source_prepared:
                cache.save_prepared(work_key, prepared)
    else:
        rep("segmentation", 1.0, "using cached segmentation")
    timings["segmentation"] = time.perf_counter() - t

    # ---- stage 4 --------------------------------------------------------
    t = time.perf_counter()
    rep("topology", 0.1, "building vector graph")
    graph, cf = build_topology(seg.regions, seg.region_color, seg.palette, seg.counts, fills=seg.fills)
    graph.scale = prepared.scale
    graph.original_size = prepared.original_size
    rep("topology", 1.0, f"{len(graph.interfaces)} interfaces")
    timings["topology"] = time.perf_counter() - t

    # ---- stage 5 --------------------------------------------------------
    t = time.perf_counter()
    reg_pm = region_pm_colors(seg.region_color, seg.palette)
    samples, soft, contrast = crack_samples(cf, prepared.rgba, seg.regions, reg_pm, enabled=opts.subpixel, fills=seg.fills)
    refiner = registry.edge_refiner()
    if refiner is not None:
        samples = refiner.refine(prepared.rgba, cf, samples)
    assign_samples(graph, cf, samples, soft, contrast)
    refine_junctions(graph)
    up = int(seg.stats.get("upscaled", 1))
    coarse_ids: list[int] = []
    if up > 1 and _is_flat_artwork(seg):
        # Boundaries were found at the enlarged resolution. Outlines of large
        # shapes are fitted in source pixels, the units the curve and corner
        # settings are tuned for (at 2x their straight edges and corners
        # pick up blur and compression noise); thin strokes and small details
        # (small text) keep the finer enlarged coordinates.
        coarse_ids = _coarse_interfaces(graph, seg, up)
    rep("subpixel", 1.0, "sub-pixel boundaries")
    timings["subpixel"] = time.perf_counter() - t

    # ---- stage 6 --------------------------------------------------------
    t = time.perf_counter()
    # Flat artwork (logos, icons, lettering): higher detail levels refine
    # colours only. Their finer curve settings would trace compression
    # noise into the outlines of letters, so geometry stays at "normal".
    flat_art = _is_flat_artwork(seg)
    gopts = replace(opts, detail="normal") if flat_art and opts.detail_level > 0 else opts
    params = fit_parameters(gopts, a.soft_edge_ratio, a.compressed, a.edge_width)
    zoomed = None
    if up > 1 and _is_flat_artwork(seg):
        sa = source_prepared.analysis
        zoomed = {}
        if up > FIT_SCALE:
            # small details: the curve and corner settings are tuned for a
            # 2x working resolution; a finer trace only adds sample detail
            pf = fit_parameters(gopts, sa.soft_edge_ratio, sa.compressed, sa.edge_width * FIT_SCALE)
            zoomed.update({i: (FIT_SCALE / up, pf) for i in graph.interfaces})
        ps = fit_parameters(gopts, sa.soft_edge_ratio, sa.compressed, sa.edge_width)
        zoomed.update({i: (1.0 / up, ps) for i in coarse_ids})
    fit_all(graph, params, rep.sub("curves"), zoomed=zoomed)
    timings["curves"] = time.perf_counter() - t

    # ---- stages 7-8 -----------------------------------------------------
    t = time.perf_counter()
    # shape and symmetry tolerances in working pixels, as tuned at 2x
    k_tol = up / FIT_SCALE if up > FIT_SCALE else 1.0
    n_prims = recognize_shapes(graph, gopts, params.tolerance, rep.sub("shapes"), unit=k_tol)
    timings["shapes"] = time.perf_counter() - t
    t = time.perf_counter()
    sopts = replace(gopts, symmetry_tolerance=gopts.symmetry_tolerance * k_tol) if k_tol != 1.0 else gopts
    n_sym = apply_symmetry(graph, sopts, params.curve, params.corner, rep.sub("symmetry"))
    n_rep = apply_repeats(graph, sopts, params.curve, params.corner)
    timings["symmetry"] = time.perf_counter() - t

    # ---- stage 7b: outlines against the source picture -------------------
    refined = None
    if flat_art and opts.refine and opts.curves_cubic and source_prepared.rgba.shape[:2] == (round(graph.height * source_prepared.scale / graph.scale), round(graph.width * source_prepared.scale / graph.scale)):
        from .refine import refine_graph

        t = time.perf_counter()
        sa = source_prepared.analysis
        # (graph units -> pixels of the decoded picture)
        keep_scale = graph.scale
        graph.scale = graph.width / source_prepared.rgba.shape[1]
        try:
            refined = refine_graph(graph, source_prepared.rgba, small=8.0 if opts.corners_mode == "auto" else 0.0, psf=opts_psf(sa), noise=outline_noise(sa), tol=opts.straighten_tolerance, symmetry=0.5 * opts.symmetry_tolerance if opts.symmetry_mirror else 0.0, adapt=sa.compressed or source_prepared.source_format == "JPEG", progress=rep.sub("refine"))
        finally:
            graph.scale = keep_scale
        timings["refine"] = time.perf_counter() - t

    # ---- stage 9 --------------------------------------------------------
    t = time.perf_counter()
    rep("finalize", 0.2, "final optimisation")
    finalize_interfaces(graph, params.tolerance)
    graph.compute_bboxes()
    problems = graph.validate()
    kinds: dict[str, int] = {}
    for f in graph.interfaces.values():
        for s in f.segments:
            kinds[s.kind] = kinds.get(s.kind, 0) + 1
        f.raw = f.cracks = f.samples = f.weights = None
    timings["finalize"] = time.perf_counter() - t
    timings["total"] = time.perf_counter() - t0
    drawn = [s for s in graph.shapes.values() if not s.transparent]
    graph.stats = {
        "width": graph.width,
        "height": graph.height,
        "original_width": prepared.original_size[0],
        "original_height": prepared.original_size[1],
        "scale": round(prepared.scale, 6),
        "colors": len(graph.palette),
        "shapes": len(drawn),
        "interfaces": len(graph.interfaces),
        "nodes": len(graph.nodes),
        "segments": sum(kinds.values()),
        "segment_kinds": kinds,
        "primitives": n_prims,
        "symmetric_shapes": n_sym,
        "repeated_shapes": n_rep,
        "gradient_shapes": sum(1 for s_ in drawn if s_.fill),
        "fit_tolerance": round(params.tolerance, 3),
        "hard_edges": params.hard_edges,
        "analysis": a.to_dict(),
        "denoise": prepared.denoise_applied,
        "chroma_restored": prepared.chroma_restored,
        "flat_artwork": flat_art,
        "working_scale": round(prepared.scale, 6),
        # "deblur" / "upscale": the image was enhanced before tracing
        "enhancement": _enhancement(seg),
        "refined": refined,
        "segmentation": seg.stats,
        "validation_problems": problems[:20],
        "timings": {k: round(v, 3) for k, v in timings.items()},
    }
    rep("finalize", 1.0, "done")
    return PipelineResult(graph=graph, prepared=source_prepared, timings=timings)

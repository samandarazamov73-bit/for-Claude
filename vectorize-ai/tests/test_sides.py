"""Single sides of finished outlines (``sides``): straight where the picture
is straight, no S-bends it does not have, no crumbs of line inside arcs."""
import math

import cv2
import numpy as np
import pytest

from vectorization_engine import sides
from vectorization_engine.refine import Chain

K = 16


def chain(nodes):
    """Closed chain from [(point, handles of the segment after it)]."""
    c = Chain(0, True, [np.array(p, float) for p, _ in nodes], [None if h is None else np.array(h, float) for _, h in nodes], [False] * len(nodes))
    c.mark_smooth()
    return c


def picture(points, w=80, h=80, noise=0.0):
    a = np.zeros((h * K, w * K), np.uint8)
    cv2.fillPoly(a, [np.round(np.array(points) * K - 0.5).astype(np.int32)], 1)
    a = cv2.resize(a.astype(np.float32), (w, h), interpolation=cv2.INTER_AREA)[..., None]
    if noise:
        a = a + np.random.default_rng(3).normal(0, noise, a.shape)
    return sides.Picture(a, np.zeros(1), np.ones(1))


# the right side between two corners is an S although its ends are all but
# one above the other (bulge of one pixel)
WAVE = [((20, 15), None), ((45.95, 15), [(43.14, 23.3), (45.61, 30.55)]), ((45.23, 38.69), None), ((60, 60), None), ((20, 60), None)]


def side(c):
    i = next(i for i in range(c.n_seg()) if abs(c.p[i][0] - 45.9) < 0.6 and abs(c.p[i][1] - 15) < 0.6)
    return c.h[i], c.p[i], c.seg(i)[2]


@pytest.mark.parametrize("noise", [0.0, 0.04])
def test_wave_on_a_straight_edge_becomes_a_line(noise):
    q = sides.finish(chain(WAVE), picture([(20, 15), (45.95, 15), (45.23, 38.69), (60, 60), (20, 60)], noise=noise))
    h, a, b = side(q)
    assert h is None and q.n_seg() == 5
    assert math.dist(a, (45.95, 15)) < 0.2 and math.dist(b, (45.23, 38.69)) < 0.2


def test_wave_on_a_hollow_edge_becomes_a_plain_arc():
    t = np.linspace(0, 1, 60)[:, None]
    a, b, m = np.array([45.95, 15.0]), np.array([45.23, 38.69]), np.array([43.6, 26.8])
    arc = (1 - t) ** 2 * a + 2 * t * (1 - t) * m + t * t * b
    q = sides.finish(chain(WAVE), picture([(20, 15), *arc, (60, 60), (20, 60)]))
    h, a, b = side(q)
    assert h is not None and q.n_seg() == 5
    w = np.linspace(0, 1, 30)[:, None]
    assert sides.swings((1 - w) ** 3 * a + 3 * w * (1 - w) ** 2 * h[0] + 3 * w * w * (1 - w) * h[1] + w**3 * b) == 0


def test_wave_the_picture_has_stays():
    a, b = np.array([45.95, 15.0]), np.array([45.23, 48.69])
    hs = [(38.0, 26.0), (53.0, 37.0)]
    t = np.linspace(0, 1, 80)[:, None]
    s = (1 - t) ** 3 * a + 3 * t * (1 - t) ** 2 * np.array(hs[0]) + 3 * t * t * (1 - t) * np.array(hs[1]) + t**3 * b
    c = chain([((20, 15), None), (a, hs), (b, None), ((60, 60), None), ((20, 60), None)])
    q = sides.finish(c, picture([(20, 15), *s, (60, 60), (20, 60)])) or c
    assert side(q)[0] is not None
    p = sides._points(q, *_span(q), sides._walk(q, 0.25)[3])[0]
    assert sides.swings(p) == 1


def _span(c):
    i = next(i for i in range(c.n_seg()) if abs(c.p[i][0] - 45.9) < 0.6 and abs(c.p[i][1] - 15) < 0.6)
    at = sum(sides._length(c, j) for j in range(i))
    return at, at + sides._length(c, i)


def _ring(cut: bool):
    """A fat hook; its inner arc starts with a crumb of line if ``cut``."""
    def arc(r, a0, a1):
        k = 4 / 3 * math.tan(math.radians(a1 - a0) / 4)
        p = [np.array([40 + r * math.cos(math.radians(a)), 40 + r * math.sin(math.radians(a))]) for a in (a0, a1)]
        d = [np.array([-math.sin(math.radians(a)), math.cos(math.radians(a))]) for a in (a0, a1)]
        return p[0], [p[0] + k * r * d[0], p[1] - k * r * d[1]], p[1]

    o1, o2 = arc(9, -60, 30), arc(9, 30, 120)
    i0, i1, i2 = arc(5, 120, 102), arc(5, 102, 20), arc(5, 20, -60)
    nodes = [(o1[0], o1[1]), (o2[0], o2[1]), (o2[2], None), (i0[0], None if cut else i0[1]), (i1[0], i1[1]), (i2[0], i2[1]), (i2[2], None)]
    c = chain(nodes)
    full = np.concatenate([[(40 + r * math.cos(math.radians(a)), 40 + r * math.sin(math.radians(a))) for a in np.linspace(*s, 100)] for r, s in ((9, (-60, 120)), (5, (120, -60)))])
    return c, picture(full)


def test_crumb_of_line_joins_its_arc():
    c, pic = _ring(True)
    assert sum(h is None for h in c.h) == 3
    q = sides.finish(c, pic, rules=False)
    assert q is not None and sum(h is None for h in q.h) == 2  # the two cuts of the stroke
    assert q.n_seg() == c.n_seg() - 1
    assert sides._misfit(pic, sides.outline(q)) < sides._misfit(pic, sides.outline(_ring(False)[0])) + 0.01
    # the cuts keep their corners
    assert sum(not s for s in q.smooth) == 4


def test_clean_outline_is_left_alone():
    c, pic = _ring(False)
    assert sides.finish(c, pic) is None
    c = chain([((20, 15), None), ((45.95, 15), None), ((45.23, 38.69), None), ((60, 60), None), ((20, 60), None)])
    assert sides.finish(c, picture(c.p)) is None


def test_needle_tip_keeps_its_sides():
    """The turn at a thin tip is close to a fold; nothing may move for it."""
    from vectorization_engine.forms import distance, outline
    from vectorization_engine.refine import _tidy

    c = chain([((40, 60), [(150, 30), (280, 100)]), ((426, 38), [(284, 112), (150, 46)])])
    assert abs(c.turn(1)) > math.radians(160)
    c.p[1], c.h[0][1] = np.array([426.0, 38.0]), np.array([290.0, 104.0])
    assert abs(c.turn(1)) > math.radians(170)
    before = c.copy()
    _tidy(c, 0.25)
    assert distance(outline(before), c).max() < 0.3

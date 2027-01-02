"""Logos of other kinds than the one the rules were written for (the rest of
``logo_corpus`` is for measuring by hand: it takes minutes)."""
import pytest

from clean_corpus import measure
from export_engine import ExportOptions, export
from logo_corpus import LOGOS
from vector_check import check, parse
from vectorization_engine import vectorize


@pytest.mark.parametrize("name,large,far,small", [("rings", 0.985, 0.3, None), ("thin_lines", 0.995, 0.5, 0.985), ("script", 0.99, 1.0, 0.95)])
def test_other_logos(name, large, far, small):
    """Circles; lines of 1 to 2 px; a swoosh with needle tips, whose S-bend is
    real, and italic lettering in a JPEG."""
    case = LOGOS[name]()
    f = parse(export(vectorize(case.data).graph, ExportOptions(file_format="eps")))
    got = measure(f, case)
    assert got["large"]["iou"] >= large and got["large"]["max"] <= far
    assert small is None or got["small"]["iou"] >= small
    bad = check(f, "transparent", case.palette[0], f.width / case.size[0])
    assert not {k: v for k, v in bad.items() if v}

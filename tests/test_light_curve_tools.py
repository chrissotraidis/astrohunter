"""The interactive light curve's tools: only opened data is drawn, binning keeps the time order, and a person's mark is kept."""

import pytest

from astrohunter import case, server
from astrohunter.project import Project

from test_case import build, windows


def test_held_back_data_waits_for_its_reveal_and_marks_are_kept(tmp_path):
    p, manifest = build(tmp_path / "tic")
    assert not case.openable(p, "TESS-S0089-SPOC")
    with pytest.raises(ValueError, match="held back"):
        server.light_curve(str(p.root), "TESS-S0089-SPOC")
    first, last = manifest["original_centers_btjd"]
    saved = case.save_prediction(p, "transit_windows", {"dips_btjd": [first, last], "cycles": manifest["elapsed_cycles"]},
                                 windows(manifest), by="Test Reviewer")
    case.reveal(p, saved["id"], by="Test Reviewer")
    assert case.openable(p, "TESS-S0089-SPOC")

    mark = server.mark_light_curve(str(p.root), 3726.56, "the dip I see", "Test Reviewer", "TESS-S0089-SPOC", 0.001)
    assert mark["phase"] == 0.001 and case.marks(Project(p.root))[0]["note"] == "the dip I see"
    with pytest.raises(ValueError):
        case.add_mark(p, 3726.56, "no name", " ")

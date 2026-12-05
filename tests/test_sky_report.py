"""The report Find and report back ends with, for a star's project: decisions first, at most 400 words."""

from astrohunter import case, report
from astrohunter.project import Project

from test_case import build, windows


def test_the_report_puts_the_decision_first_and_stays_short(tmp_path):
    p, manifest = build(tmp_path / "tic")
    first, last = manifest["original_centers_btjd"]
    saved = case.save_prediction(p, "transit_windows", {"dips_btjd": [first, last], "cycles": manifest["elapsed_cycles"],
                                                       "period_days": (last - first) / manifest["elapsed_cycles"]},
                                 windows(manifest), by="Test Reviewer")
    case.reveal(p, saved["id"], by="Test Reviewer")
    case.record_results(p, saved["id"], [{"observation_id": "TESS-S0089-QLP", "sector": "89", "reduction": "QLP",
                                          "center": 3726.56492, "offset_hours": 0, "depth_ppt": 3.0}], method="window_check")
    case.save_window_states(p, saved["id"])
    # Many checks, as a long run would leave, so the lists have to be cut for the report to fit.
    case.add_checks(p, [{"check": "literature", "about": f"paper {i}", "status": "could_not_check", "source": "arXiv",
                         "words": "arXiv did not answer about " + "this target's light curve and its neighbours " * 3} for i in range(40)])

    written = report.write(Project(tmp_path / "tic"), "Ask for the sector 89 target pixels.")
    text = (tmp_path / "tic" / written["written"]).read_text()

    assert written["words"] <= 400 and report.count(text) <= 400
    headings = [line for line in text.splitlines() if line.startswith("## ")]
    assert headings[0] == "## What needs your decision"
    assert "TIC 1504460** waits for your decision" in text and "no second model has given its opinion" in text
    assert "sector 89: dims" in text and "more in case/reasons.json" in text
    assert "Dims in sector 89" not in text   # each window is reported once, under its prediction
    assert written["waiting_for_a_person"] == ["TIC 1504460"]

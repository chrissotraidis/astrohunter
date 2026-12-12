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


def test_import_csv_is_atomic_and_keeps_units(tmp_path):
    p, _ = build(tmp_path / "tic")
    for csv in ("time,note\n1,dip", "time_btjd\n1\nnan", "time_btjd\n1\n2,extra", "time_btjd\n", 'time_btjd,note\n1,"broken'):
        with pytest.raises(ValueError):
            server.import_marks_csv(str(p.root), csv, "Test operator")
        assert case.marks(p) == []
    result = server.import_marks_csv(str(p.root), '\ufefftime_btjd,note\n2345.12345,"dip, maybe"\n', "Test operator")
    assert result["imported"] == 1
    mark = case.marks(Project(p.root))[0]
    assert mark["time_btjd"] == 2345.12345 and mark["note"] == "dip, maybe"
    assert mark["by"] == "Test operator"


def test_import_blink_checks_open_seasons_and_bounds(tmp_path, monkeypatch):
    p, _ = build(tmp_path / "tic")
    saved = {"kind": "motion_track", "id": "track", "basis": {"training_seasons": [1, 2, 3],
             "grid": {"shape": [101, 145]}}, "windows": [{"track": {"xy_training": [[1, 1], [2, 2], [3, 3]]}}]}
    monkeypatch.setattr(case, "predictions", lambda p: [saved])
    header = "season_index,x_px,y_px,note\n"
    for row in ("-1,1,1,bad", "3,1,1,hidden", "0,145,1,out", "0,nan,1,bad"):
        with pytest.raises(ValueError):
            server.import_marks_csv(str(p.root), header + row, "Test operator", "track")
        assert not case.marks(p)
    server.import_marks_csv(str(p.root), header + "1,5,6,point", "Test operator", "track")
    assert case.marks(p)[0]["offset_pixels"] == 5


def test_negative_phase_and_revealed_blink(tmp_path, monkeypatch):
    p, _ = build(tmp_path / "tic")
    mark = server.mark_light_curve(str(p.root), 123, "", "Test operator", phase=-0.1)
    assert mark["phase"] == -0.1
    saved = {"kind": "motion_track", "id": "track", "basis": {"training_seasons": [1, 2, 3],
             "grid": {"shape": [101, 145]}}}
    monkeypatch.setattr(case, "predictions", lambda p: [saved])
    monkeypatch.setattr(case, "reveals", lambda p: [{"prediction": "track", "results": [{"found_xy": [5, 6]}]}])
    mark = server.mark_blink(str(p.root), "track", 3, 5, 6, "", "Test operator")
    assert mark["offset_pixels"] == 0


def test_offline_gaia_leaves_pixels_visible_and_not_cached_as_empty(tmp_path, monkeypatch):
    p, _ = build(tmp_path / "tic")
    monkeypatch.setattr(case, "openable", lambda *a: True)
    monkeypatch.setattr(case, "observations", lambda p: [{"id": "pixels", "product": "pixels.fits"}])
    def unavailable(*args):
        raise ValueError("offline")
    monkeypatch.setattr(server.skychecks, "gaia_neighbours", unavailable)
    monkeypatch.setattr(server.skychecks, "pixel_grid", lambda *args: {"grid": [[1]], "neighbours": args[-1]})
    result = server.pixel_grid(str(p.root), "pixels", 1, 2)
    assert result["grid"] == [[1]] and not result["gaia_available"]
    assert not p.path("data", "gaia-neighbours.json").exists()

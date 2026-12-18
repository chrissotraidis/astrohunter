"""Measuring light curves and predicting from two dips: the research replay reproduced through the tools."""

import json
import shutil
from pathlib import Path

import numpy as np
import pytest

from astrohunter import case, lightcurves, server
from astrohunter.project import Project

FIXTURE = Path(__file__).parent / "fixtures" / "tic1504460.json"
REFERENCE = Path(__file__).parents[1] / "research" / "window_check.csv"
CACHE = Path(__file__).parents[1] / ".cache" / "tess"


def test_two_dips_allow_many_orbits():
    found = lightcurves.orbits(1528.39739, 2261.1199, min_period_days=20)
    assert found[0]["cycles"] == 1 and found[-1]["period_days"] >= 20
    assert any(o["cycles"] == 24 and abs(o["period_days"] - 30.53010) < 1e-4 for o in found)
    with pytest.raises(ValueError, match="after the first"):
        lightcurves.orbits(10, 5)


def test_a_box_dip_is_measured_and_a_gap_is_too_little_data():
    time = np.arange(0, 2, 2 / 1440)
    flux = np.ones_like(time)
    flux[(time > 0.95) & (time < 1.05)] = 0.997
    assert abs(lightcurves.deficit(time, flux, 1.0, 0.1, time[1] - time[0]) - 3.0) < 1e-9
    gap = (time < 0.9) | (time > 1.2)
    assert lightcurves.deficit(time[gap], flux[gap], 1.0, 0.1, time[1] - time[0]) is None


def test_the_predicted_centres_fall_inside_their_files():
    first, last = 1528.39739, 2261.1199
    assert [round(c, 5) for c in lightcurves.windows_in(first, last, 24, 3718.142, 3746.935)] == [3726.56492]
    assert lightcurves.windows_in(first, last, 24, 3700.0, 3720.0) == []


def test_a_reveal_needs_a_saved_prediction(tmp_path):
    p = Project.create(tmp_path / "x", "x", "q")
    with pytest.raises(ValueError, match="No prediction P-001"):
        server.reveal_prediction(str(p.root), "P-001", by="Test Reviewer")


def project_with_files(root: Path, files: Path) -> Project:
    manifest = json.loads(FIXTURE.read_text())
    p = Project.create(root, "TIC 1504460", "q")
    t = manifest["target"]
    case.set_target(p, t["name"], t["ra_deg"], t["dec_deg"], t["ids"])
    (root / "data" / "archive").mkdir(parents=True, exist_ok=True)
    for product in manifest["products"]:
        shutil.copy(files / product["file"], root / "data" / "archive" / product["file"])
        case.add_observation(p, {"id": product["id"], "instrument": "TESS", "product": product["file"], "url": product["url"],
                                 "sha256": product["sha256"], "time_system": "BTJD", "sector": product["sector"],
                                 "reduction": product["pipeline"], "flux_field": product["field"], "held_back": True})
    return p


def replay_matches_reference(p: Project) -> None:
    manifest = json.loads(FIXTURE.read_text())
    first, last = manifest["original_centers_btjd"]
    saved = server.save_transit_prediction(str(p.root), first, last, manifest["elapsed_cycles"], manifest["duration_hours"], by="Test Reviewer")
    assert len(saved["windows"]) == 5
    out = server.reveal_prediction(str(p.root), saved["id"], by="Test Reviewer")
    got = {(r["sector"], r["reduction"], r["offset_hours"]): r for r in out["results"]}
    rows = REFERENCE.read_text().splitlines()[1:]
    assert len(rows) == 15 and len(got) == 15
    for line in rows:
        sector, pipeline, centre, hours, coverage, depth = line.split(",")
        r = got[(sector, pipeline, int(hours))]
        assert r["center"] == float(centre)
        if coverage == "insufficient":
            assert r["coverage"] == "too little data" and r["depth_ppt"] is None
        else:
            assert r["depth_ppt"] == float(depth)
    recorded = case.load(p)["reveals"][0]["results"]
    assert len(recorded) == 15 and all(r["method"].startswith("lightcurves.measure") for r in recorded)

    states = {w["sector"]: w["words"] for w in out["windows"]}
    assert states == {"88": "Reductions disagree", "89": "Both reductions dim", "99": "Too little data"}
    # One file per window and observation, named by both.
    [drawn_file] = p.path("case", "windows", saved["id"]).glob("TESS-S0089-QLP-*.json")
    drawn = json.loads(drawn_file.read_text())
    assert drawn["points"] and all(abs(h) <= 0.6 * 24 for h, _ in drawn["points"])


def test_a_decision_needs_a_known_key_a_reason_and_a_name(tmp_path):
    p = Project.create(tmp_path / "d", "d", "q")
    with pytest.raises(ValueError, match="one of"):
        server.decide_target(str(p.root), "planet", "dips", "Test Reviewer")
    with pytest.raises(ValueError, match="reason"):
        server.decide_target(str(p.root), "closer_look", " ", "Test Reviewer")
    server.decide_target(str(p.root), "other_star", "Looks like a blend", "Test Reviewer")
    latest = server.decide_target(str(p.root), "known_object", "Already a TOI", "Test Reviewer")
    assert [d["words"] for d in case.decisions(Project(p.root))] == ["Other star", "Known object"]
    assert latest["by"] == "Test Reviewer"


@pytest.mark.skipif(not all((CACHE / p["file"]).exists() for p in json.loads(FIXTURE.read_text())["products"]),
                    reason="the five TESS files are not in .cache/tess (run the live test or research/BUILD.md once)")
def test_the_tools_reproduce_the_15_reference_measurements(tmp_path):
    replay_matches_reference(project_with_files(tmp_path / "tic", CACHE))


@pytest.mark.live
def test_the_tools_reproduce_the_15_reference_measurements_from_the_archive(tmp_path):
    from astrohunter import archives
    manifest = json.loads(FIXTURE.read_text())
    files = tmp_path / "files"
    for product in manifest["products"]:
        archives.fetch(product["url"], files, product["file"], expected_sha256=product["sha256"])
    replay_matches_reference(project_with_files(tmp_path / "tic", files))


@pytest.mark.parametrize("first, second, cycles, hours", [
    (1, 1, 1, 2), (1, 2, 0, 2), (1, 2, -1, 2), (1, 2, 1.5, 2), (1, 2, 1, 0),
    (1, 2, 1, float("nan")), (1, float("inf"), 1, 2), (1, 2, 12, 3),
])
def test_invalid_transit_inputs_fail_before_reading_files(tmp_path, first, second, cycles, hours):
    p = Project.create(tmp_path / "case", "Test", "Test")
    with pytest.raises(ValueError, match="^The second|cycle|duration|finite"):
        server.save_transit_prediction(str(p.root), first, second, cycles, hours, "Codex (test operator)")
    assert not case.predictions(p)


def test_new_transit_uses_only_unopened_light_curves(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "case", "Test", "Test")
    who = "Codex (test operator)"
    for name in ("opened", "pixels", "new"):
        case.add_observation(p, dict(id=name, instrument="TESS", product=name, url="test", time_system="BTJD",
                                     held_back=True, sector="01", sha256="1" * 64, flux_field="FLUX",
                                     reduction="SPOC target pixels" if name == "pixels" else "SPOC"))
    previous = case.save_prediction(p, "transit_windows", {}, [{"observation_ids": ["opened"], "time_system": "BTJD"}], who)
    case.reveal(p, previous["id"], who)
    def header(file):
        assert file.name == "new"
        return 2, 4
    monkeypatch.setattr(lightcurves, "time_span", header)
    saved = server.save_transit_prediction(str(p.root), -1, 1, 1, 2, who)
    assert [w["observation_ids"] for w in saved["windows"]] == [["new"]]


def test_save_transit_prediction_rejects_future_or_backwards_btjd(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "case-btjd", "Test", "Test")
    case.add_observation(p, dict(id="TESS-S0088-QLP", instrument="TESS", product="s88", url="test", time_system="BTJD",
                                 held_back=True, sector="88", sha256="1" * 64, flux_field="FLUX", reduction="QLP"))
    monkeypatch.setattr(lightcurves, "time_span", lambda _file: (3685.0, 3712.0))
    with pytest.raises(ValueError, match="not before any held-back TESS observation"):
        server.save_transit_prediction(str(p.root), 5975.56, 6127.36, 10, 4.0, "local/tyche-1:latest")
    assert not case.predictions(p)

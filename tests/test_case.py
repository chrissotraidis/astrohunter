"""The case record: a target, its observations with checksums, a prediction saved before the reveal, and results.

The fixture is the published two-dip candidate TIC 1504460 (Hawthorn et al. 2024) with the five later TESS products
the research replay used (research/BUILD.md)."""

import json
from pathlib import Path

import pytest

from astrohunter import case
from astrohunter.project import Project

FIXTURE = Path(__file__).parent / "fixtures" / "tic1504460.json"


def build(root: Path) -> tuple[Project, dict]:
    manifest = json.loads(FIXTURE.read_text())
    p = Project.create(root, "TIC 1504460", "Do the later TESS sectors show the dips a 30.53-day orbit predicts?")
    t = manifest["target"]
    case.set_target(p, t["name"], t["ra_deg"], t["dec_deg"], t["ids"], t["frame"], t["epoch"], t["source"])
    for product in manifest["products"]:
        case.add_observation(p, {"id": product["id"], "instrument": "TESS", "product": product["file"],
                                 "url": product["url"], "sha256": product["sha256"], "time_system": product["time_system"],
                                 "sector": product["sector"], "reduction": product["pipeline"], "flux_field": product["field"],
                                 "cadence_s": product["cadence_s"], "held_back": True})
    return p, manifest


def windows(manifest: dict) -> list[dict]:
    first, last = manifest["original_centers_btjd"]
    period = (last - first) / manifest["elapsed_cycles"]
    centres = {"88": 3696.03482, "89": 3726.56492, "99": 4062.39607}   # research/window_check.csv
    out = []
    for sector, centre in centres.items():
        assert abs((centre - last) / period - round((centre - last) / period)) < 1e-4   # each is a whole number of orbits on
        ids = [p["id"] for p in manifest["products"] if p["sector"] == sector]
        out.append({"observation_ids": ids, "center": centre, "half_width_days": manifest["duration_hours"] / 48,
                    "time_system": "BTJD"})
    return out


def test_the_case_reopens_as_it_was_saved(tmp_path):
    p, manifest = build(tmp_path / "tic")
    first, last = manifest["original_centers_btjd"]
    saved = case.save_prediction(p, "transit_windows", {"dips_btjd": [first, last], "cycles": manifest["elapsed_cycles"],
                                                       "period_days": (last - first) / manifest["elapsed_cycles"]},
                                 windows(manifest), by="Test Reviewer")
    case.reveal(p, saved["id"], by="Test Reviewer")
    case.record_results(p, saved["id"], [{"observation_id": "TESS-S0089-QLP", "center": 3726.56492, "depth_ppt": 3.0}],
                        method="window_check")
    before = case.load(p)

    again = case.load(Project(tmp_path / "tic"))   # a new reader, as after closing and reopening
    assert again == before
    assert again["target"]["ids"] == {"TIC": "1504460"}
    assert [o["id"] for o in again["observations"]] == ["TESS-S0088-QLP", "TESS-S0088-SPOC", "TESS-S0089-QLP",
                                                         "TESS-S0089-SPOC", "TESS-S0099-QLP"]
    assert all(len(o["sha256"]) == 64 for o in again["observations"])
    assert again["predictions"][0]["digest"] == saved["digest"]

    import subprocess
    history = subprocess.run(["git", "-C", str(tmp_path / "tic"), "log", "--format=%s"], capture_output=True, text=True).stdout
    order = [line for line in history.splitlines()][::-1]
    assert order[:2] == ["Start the project: TIC 1504460", "Target: TIC 1504460"]
    assert order.index("Prediction P-001, saved before its observations were opened") < order.index("Reveal P-001: open 5 held-back observations")


def test_a_prediction_changed_after_its_reveal_is_refused(tmp_path):
    p, manifest = build(tmp_path / "tic")
    saved = case.save_prediction(p, "transit_windows", {"note": "by hand"}, windows(manifest), by="Test Reviewer")
    case.reveal(p, saved["id"], by="Test Reviewer")

    f = p.path("case", "predictions", f"{saved['id']}.json")
    edited = json.loads(f.read_text())
    edited["windows"][0]["center"] += 0.1   # moved to suit what the reveal showed
    f.write_text(json.dumps(edited))
    with pytest.raises(ValueError, match="changed after it was saved"):
        case.load(p)
    with pytest.raises(ValueError, match="changed after it was saved"):
        case.record_results(p, saved["id"], [{"observation_id": "TESS-S0089-QLP"}], method="window_check")


def test_a_prediction_must_come_before_the_data_it_is_about(tmp_path):
    p, manifest = build(tmp_path / "tic")
    saved = case.save_prediction(p, "transit_windows", {}, windows(manifest), by="Test Reviewer")
    case.reveal(p, saved["id"], by="Test Reviewer")
    with pytest.raises(ValueError, match="already opened"):
        case.save_prediction(p, "transit_windows", {}, windows(manifest), by="Test Reviewer")
    with pytest.raises(ValueError, match="already been revealed"):
        case.reveal(p, saved["id"], by="Test Reviewer")


def test_results_wait_for_the_reveal(tmp_path):
    p, manifest = build(tmp_path / "tic")
    saved = case.save_prediction(p, "transit_windows", {}, windows(manifest), by="Test Reviewer")
    with pytest.raises(ValueError, match="has not been revealed"):
        case.record_results(p, saved["id"], [{"observation_id": "TESS-S0089-QLP"}], method="window_check")


def test_an_observation_keeps_its_file(tmp_path):
    p, manifest = build(tmp_path / "tic")
    product = manifest["products"][0]
    with pytest.raises(ValueError, match="different file"):
        case.add_observation(p, {"id": product["id"], "instrument": "TESS", "product": product["file"], "url": product["url"],
                                 "sha256": "0" * 64, "time_system": "BTJD"})
    with pytest.raises(ValueError, match="64 lowercase"):
        case.add_observation(p, {"id": "X", "instrument": "TESS", "product": "x", "url": "x", "sha256": "abc", "time_system": "BTJD"})


def test_catalogue_numbers_stay_text(tmp_path):
    p = Project.create(tmp_path / "g", "Gaia source", "q")
    with pytest.raises(ValueError, match="as text"):
        case.set_target(p, "Gaia DR3 4041396206419566464", 270.0, -30.0, {"Gaia DR3": 4041396206419566464})
    target = case.set_target(p, "Gaia DR3 4041396206419566464", 270.0, -30.0, {"Gaia DR3": "4041396206419566464"})
    assert case.load(Project(tmp_path / "g"))["target"]["ids"]["Gaia DR3"] == "4041396206419566464"



def test_a_star_project_is_laid_out_for_its_case(tmp_path):
    p = Project.create(tmp_path / "new", "TIC 1", "What changed?")
    assert (p.root / "case" / "README.md").exists() and (p.root / "data" / "archive").is_dir()
    assert not (p.root / "candidates").exists() and not (p.root / "data" / "tiles").exists()
    assert "Save a prediction before opening anything held back" in (p.root / "PROJECT.md").read_text()
    assert "**List the observations**" in (p.root / "METHODOLOGY.md").read_text()


def test_a_star_project_made_before_gets_the_star_layout_and_keeps_its_lessons(tmp_path):
    p = Project.create(tmp_path / "old", "TIC 1", "What changed?")
    # As an older version left it: the ground's rules and method, no case/README.md, and the ground's empty folders.
    (p.root / "PROJECT.md").write_text("# TIC 1\n\n## Question\n\nWhat changed?\n\n## Rules for agents\n\n- Never call a site new.\n")
    (p.root / "METHODOLOGY.md").write_text("# Method\n\n1. **Get the ground.** Fetch open lidar.\n\n## Lessons\n\nAdd a dated line.\n")
    (p.root / "case" / "README.md").unlink()
    (p.root / "candidates").mkdir()
    p.add_lesson("Sector 88's QLP light curve is noisy.")
    case.set_target(p, "TIC 1", 10.0, -20.0, {"TIC": "1"})
    Project(p.root).check()
    assert "Never call a site new" not in (p.root / "PROJECT.md").read_text()
    method = (p.root / "METHODOLOGY.md").read_text()
    assert "**Get the ground.**" not in method and "Sector 88's QLP light curve is noisy." in method
    assert (p.root / "case" / "README.md").exists() and not (p.root / "candidates").exists()


def test_missing_earlier_prediction_does_not_reuse_a_sealed_id(tmp_path):
    p, manifest = build(tmp_path / "tic")
    def save(note):
        return case.save_prediction(p, "transit_windows", {}, windows(manifest), "Codex (test operator)", note)
    save("First")
    second = save("Second")
    p.path("case", "predictions", "P-001.json").rename(tmp_path / "moved.json")
    assert save("Third")["id"] == "P-003"
    assert case.prediction(p, "P-002") == second


def test_a_reveal_while_waiting_for_the_lock_prevents_another_prediction(tmp_path, monkeypatch):
    from contextlib import contextmanager
    p, manifest = build(tmp_path / "tic")
    who = "Codex (test operator)"
    saved = case.save_prediction(p, "transit_windows", {}, windows(manifest), who)
    original = p.locked

    @contextmanager
    def queued(name):
        monkeypatch.setattr(p, "locked", original)
        case.reveal(p, saved["id"], who)
        with original(name):
            yield

    monkeypatch.setattr(p, "locked", queued)
    with pytest.raises(ValueError, match="already opened"):
        case.save_prediction(p, "transit_windows", {}, windows(manifest), who)
    assert case.predictions(p) == [saved]


def test_reveal_retains_its_original_seal_and_requires_a_name(tmp_path):
    p, manifest = build(tmp_path / "tic")
    who = "Codex (test operator)"
    saved = case.save_prediction(p, "transit_windows", {}, windows(manifest), who)
    with pytest.raises(ValueError, match="name"):
        case.reveal(p, saved["id"], "  ")
    case.reveal(p, saved["id"], who)
    saved["note"] = "A different sealed file"
    saved["digest"] = case._digest(saved)
    case._write(p.path("case", "predictions", "P-001.json"), saved)
    with pytest.raises(ValueError, match="seal"):
        case.load(p)
    with pytest.raises(ValueError, match="seal"):
        case.record_results(p, saved["id"], [{"observation_id": "TESS-S0089-QLP"}], "test")


def test_reveal_cannot_open_extra_observations(tmp_path):
    p, manifest = build(tmp_path / "tic")
    who = "Codex (test operator)"
    expected, other = windows(manifest)[:2]
    saved = case.save_prediction(p, "transit_windows", {}, [expected], who)
    done = case.reveal(p, saved["id"], who)
    oid = other["observation_ids"][0]
    assert not case.openable(p, oid)
    done["opened"].append(oid)
    case._write(p.path("case", "reveals", "P-001.json"), done)
    with pytest.raises(ValueError, match="sealed"):
        case.openable(p, oid)

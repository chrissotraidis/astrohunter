"""Second opinions: the same evidence for every model, no opinion from the model that predicted, failures kept apart,
and the measurements left exactly as they were whatever the models say or do."""

import json
from pathlib import Path

import pytest

from astrohunter import case, sky_review
from astrohunter.project import Project


def revealed(root: Path) -> Project:
    p = Project.create(root, "TIC 1", "q")
    case.set_target(p, "TIC 1", 10.0, 10.0, {"TIC": "1"})
    case.add_observation(p, {"id": "TESS-S0001-SPOC", "instrument": "TESS", "product": "x", "url": "x", "sha256": "a" * 64,
                             "time_system": "BTJD", "held_back": True, "sector": "1", "reduction": "SPOC"})
    saved = case.save_prediction(p, "transit_windows", {"duration_hours": 3.0},
                                 [{"observation_ids": ["TESS-S0001-SPOC"], "center": 5.0, "time_system": "BTJD"}], by="Model A")
    case.reveal(p, saved["id"], by="Test Reviewer")
    case.record_results(p, saved["id"], [{"observation_id": "TESS-S0001-SPOC", "sector": "1", "reduction": "SPOC", "center": 5.0,
                                          "offset_hours": 0, "coverage": "adequate", "depth_ppt": 2.0}], method="test")
    case.save_window_states(p, saved["id"])
    case._write(p.path("case", "windows", saved["id"], "TESS-S0001-SPOC.json"),
                {"sector": "1", "reduction": "SPOC", "center": 5.0, "points": [[-1.0, 0.1], [0.0, -2.0], [1.0, 0.0]]})
    return p


def test_every_model_gets_the_same_evidence_and_never_another_opinion(tmp_path, monkeypatch):
    p = revealed(tmp_path / "t")
    seen = []

    def answer(model, images, question):
        seen.append((model, len(images), question))
        return json.dumps({"what_it_shows": "a 2 ppt dip", "agrees": model == "m-b", "note": "One sector.", "cited": ["TESS-S0001-SPOC", "made-up"]})
    monkeypatch.setattr(sky_review, "ask_raw", answer)

    first = sky_review.second_opinion(str(p.root), [("m-b", "Model B")])["opinion"]
    assert first["model"] == "Model B" and first["agrees"] and first["question_version"] == sky_review.QUESTION_VERSION
    assert first["cited"] == ["TESS-S0001-SPOC"], "only observations that were shown are kept"
    second = sky_review.second_opinion(str(p.root), [("m-c", "Model C")])["opinion"]
    assert second["model"] == "Model C" and not second["agrees"]
    assert seen[0][1:] == seen[1][1:], "the second model saw exactly what the first did"
    assert "a 2 ppt dip" not in seen[1][2], "no model is told another's opinion"
    assert [o["model"] for o in case.opinions(p)] == ["Model B", "Model C"]


def test_the_model_that_predicted_cannot_give_the_second_opinion(tmp_path, monkeypatch):
    p = revealed(tmp_path / "t")
    monkeypatch.setattr(sky_review, "ask_raw", lambda m, i, q: json.dumps({"agrees": True, "what_it_shows": "dip", "note": "", "cited": []}))
    out = sky_review.second_opinion(str(p.root), [("m-a", "Model A")])
    assert out["opinion"] is None and "made the prediction" in out["tried"][0]["reason"]
    sky_review.second_opinion(str(p.root), [("m-b", "Model B")])
    again = sky_review.second_opinion(str(p.root), [("m-b", "Model B")])
    assert again["opinion"] is None and "already given" in again["tried"][0]["reason"]


def test_a_model_that_fails_is_tried_not_counted_and_nothing_measured_changes(tmp_path, monkeypatch):
    p = revealed(tmp_path / "t")
    before = case.load(p)

    def offline(model, images, question):
        raise ConnectionError("the router is not running")
    monkeypatch.setattr(sky_review, "ask_raw", offline)
    out = sky_review.second_opinion(str(p.root), [("m-b", "Model B"), ("claude-code/sonnet", "Claude Sonnet")])
    assert out["opinion"] is None and len(out["tried"]) == 2
    assert case.opinions(p) == []
    after = case.load(Project(p.root))
    assert after["reveals"] == before["reveals"] and after["predictions"] == before["predictions"]
    assert after["observations"] == before["observations"] and after["decisions"] == before["decisions"]
    assert json.loads(p.path("case", "opinions-tried.json").read_text())[0]["model"] == "Model B"


def test_a_second_opinion_lifts_the_last_condition_on_closer_look(tmp_path, monkeypatch):
    p = revealed(tmp_path / "t")
    case.add_checks(p, [{"check": "pixels", "status": "matched", "words": "on target", "source": "SPOC target pixels", "about": "sector 1"},
                        {"check": "simbad", "status": "no_match", "words": "Nothing in SIMBAD", "source": "SIMBAD", "about": "target"}])
    assert case.blockers(p, "closer_look") == ["no second model has given its opinion"]
    monkeypatch.setattr(sky_review, "ask_raw", lambda m, i, q: json.dumps({"agrees": False, "what_it_shows": "noise", "note": "", "cited": []}))
    sky_review.second_opinion(str(p.root), [("m-b", "Model B")])
    assert case.blockers(p, "closer_look") == []
    assert any("Model B" in x for x in case.reasons(p)["against"])


@pytest.mark.parametrize("change", [{"agrees": "false"}, {"agrees": 1}, {"agrees": None}, {"note": []},
                                     {"cited": "TESS-S0001-SPOC"}, {"cited": None}, {"what_it_shows": ""}])
def test_malformed_opinion_cannot_clear_g8(tmp_path, monkeypatch, change):
    from astrohunter import verify

    p = revealed(tmp_path / "t")
    reply = {"agrees": True, "what_it_shows": "dip", "note": "one", "cited": [], **change}
    monkeypatch.setattr(sky_review, "ask_raw", lambda *args: json.dumps(reply))
    result = sky_review.second_opinion(str(p.root), [("local/test", "B")])
    assert result["opinion"] is None and result["tried"]
    assert not case.opinions(p)
    assert verify.evaluate_case(p)["gates"]["G8"]["status"] == "untested"
    assert "no second model has given its opinion" in case.blockers(p, "closer_look")


def test_model_identity_and_simultaneous_opinions(tmp_path, monkeypatch):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier

    p = revealed(tmp_path / "t")
    ready = Barrier(2)

    def answer(*args):
        ready.wait(timeout=5)
        return json.dumps({"agrees": False, "what_it_shows": "noise", "note": "", "cited": []})

    monkeypatch.setattr(sky_review, "ask_raw", answer)
    with ThreadPoolExecutor(max_workers=2) as pool:
        replies = list(pool.map(lambda name: sky_review.second_opinion(str(p.root), [("local/test", name)]), ["B", "C"]))
    assert sum(r["opinion"] is not None for r in replies) == 1
    assert len(case.opinions(p)) == 1
    monkeypatch.setattr(sky_review, "ask_raw", lambda *args: pytest.fail("Repeated model was asked"))
    assert sky_review.second_opinion(str(p.root), [("local/test", "New label")])["opinion"] is None
    assert sky_review.second_opinion(str(p.root), [("Model A", "Alias")])["opinion"] is None


@pytest.mark.parametrize("agrees", [True, False])
def test_opinion_on_precomputed_measurements_is_not_independent_replication(tmp_path, monkeypatch, agrees):
    from astrohunter import verify

    p = revealed(tmp_path / "t")
    reply = {"agrees": agrees, "what_it_shows": "dip", "note": "", "cited": ["TESS-S0001-SPOC"]}
    monkeypatch.setattr(sky_review, "ask_raw", lambda *args: json.dumps(reply))
    sky_review.second_opinion(str(p.root), [("m-b", "Model B")])
    gate = verify.evaluate_case(p)["gates"]["G8"]
    assert gate["status"] == "untested" and "replication" in gate["summary"]
    verify.record_gate(p, "G8", "failed", "Independent measurement differed", method="control")
    assert verify.evaluate_case(p)["gates"]["G8"]["status"] == "failed"


def test_old_opinion_snapshot_does_not_pass_g8_on_reopen(tmp_path):
    from astrohunter import verify

    p = revealed(tmp_path / "t")
    gate = {"status": "passed", "measured": {"opinions": 1}, "recorded": ""}
    case._write(p.path("case", "verification.json"), {"gates": {"G8": gate}})
    assert verify.evaluate_case(p)["gates"]["G8"]["status"] == "untested"
    verify.verification_report(p)
    assert case._read(p.path("case", "verification.json"))["gates"]["G8"]["status"] == "untested"


def test_verification_still_checks_prediction_seals_before_scoring(tmp_path):
    from astrohunter import verify

    p = revealed(tmp_path / "t")
    file = next(p.path("case", "predictions").glob("P-*.json"))
    case._write(file, {**case._read(file), "saved_by": "Changed"})
    with pytest.raises(ValueError, match="changed after"):
        verify.evaluate_case(p)

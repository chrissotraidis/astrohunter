"""The scorecard's screen and scoring, offline: what the screen does with a window, how each case is scored against
its answer, and the counts with their denominators."""

from astrohunter import scorecard


def test_the_screen_reads_only_the_window_and_the_checks():
    assert scorecard.screen("both_dim", False, False) == "promoted"
    assert scorecard.screen("dims", False, True) == "known"
    assert scorecard.screen("dims", True, False) == "artefact"
    assert scorecard.screen("lands", False, False) == "promoted"
    assert scorecard.screen("no_dip", False, False) == "rejected"
    assert scorecard.screen("misses", False, False) == "rejected"
    assert scorecard.screen("too_little_data", False, False) == "abstained"
    assert scorecard.screen("disagree", False, False) == "abstained"


def test_each_case_is_scored_against_its_answer():
    assert scorecard.verdict("signal", "known") == "found"
    assert scorecard.verdict("signal", "promoted") == "found"
    assert scorecard.verdict("signal", "rejected") == "missed"
    assert scorecard.verdict("signal", "abstained") == "abstained"
    assert scorecard.verdict("nothing", "promoted") == "false promotion"
    assert scorecard.verdict("nothing", "rejected") == "right"
    assert scorecard.verdict("artefact", "abstained") == "right"
    assert scorecard.verdict("abstain", "abstained") == "right"


def test_the_counts_carry_their_denominators():
    cases = [{"answer": "signal", "outcome": "promoted", "verdict": "found"},
             {"answer": "signal", "outcome": "rejected", "verdict": "missed"},
             {"answer": "nothing", "outcome": "promoted", "verdict": "false promotion"},
             {"answer": "artefact", "outcome": "abstained", "verdict": "right"},
             {"answer": "abstain", "outcome": "abstained", "verdict": "right"}]
    counts = scorecard.tally(cases, {"a": {"seconds": 45}, "b": {"seconds": 75}})
    assert counts["found"] == [1, 2] and counts["missed"] == [1, 2]
    assert counts["false_promotions"] == [1, 2] and counts["abstentions"] == [2, 5]
    assert counts["put_to_a_person"] == 2 and counts["reviewed"] == [2, 2] and counts["review_minutes"] == 2.0


def test_every_case_has_an_answer_and_a_kind():
    assert len(scorecard.CASES) == 12
    assert {c["answer"] for c in scorecard.CASES} == {"signal", "nothing", "artefact", "abstain"}
    assert sorted(i[1] for i in scorecard.INJECTIONS) == [500, 1500, 5000]


def _synthetic_runs(tmp_path, monkeypatch):
    monkeypatch.setattr(scorecard, "_folder", lambda: tmp_path)
    monkeypatch.setattr(scorecard, "_run_case", lambda _: {"outcome": "promoted"})


def test_same_minute_run_and_repeat_review_cannot_overwrite_history(tmp_path, monkeypatch):
    import datetime
    import json
    import pytest

    _synthetic_runs(tmp_path, monkeypatch)
    class Frozen(datetime.datetime):
        @classmethod
        def now(cls, tz=None):
            return cls(2026, 12, 11, 3, 4, tzinfo=tz)
    monkeypatch.setattr(scorecard.dt, "datetime", Frozen)
    first = scorecard.run()["run"]
    who = "Codex (test operator)"
    scorecard.review(first, "inject-500", "not", 4, who)
    second = scorecard.run()["run"]
    assert second != first
    assert [r["run"] for r in scorecard.runs()["runs"]] == [second, first]
    with pytest.raises(ValueError, match="already"):
        scorecard.review(first, "inject-500", "closer_look", 2, who)
    assert json.loads((tmp_path / f"{first}.json").read_text())["reviews"]["inject-500"]["decision"] == "not"


def test_scorecard_rejects_invalid_reviews_and_incomplete_baselines(tmp_path, monkeypatch):
    import pytest
    _synthetic_runs(tmp_path, monkeypatch)
    run = scorecard.run(only=["inject-500"])["run"]
    for answer, seconds, name in [("yes", 1, "Test"), ("not", -1, "Test"), ("not", float("nan"), "Test"), ("not", 1, " ")]:
        with pytest.raises(ValueError):
            scorecard.review(run, "inject-500", answer, seconds, name)
    with pytest.raises(ValueError, match="complete"):
        scorecard.record_baseline(run)
    monkeypatch.setattr(scorecard, "_run_case", lambda _: {"outcome": "abstained", "checks": [{"status": "could_not_check"}]})
    with pytest.raises(ValueError, match="complete"):
        scorecard.record_baseline(scorecard.run()["run"])

    def offline(_):
        raise OSError("offline")

    monkeypatch.setattr(scorecard, "_run_case", offline)
    with pytest.raises(ValueError, match="complete"):
        scorecard.record_baseline(scorecard.run()["run"])
    assert scorecard.runs()["baseline"] is None


def test_parallel_scorecard_reviews_keep_both_answers(tmp_path, monkeypatch):
    from concurrent.futures import ThreadPoolExecutor
    _synthetic_runs(tmp_path, monkeypatch)
    run = scorecard.run()["run"]
    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(lambda cid: scorecard.review(run, cid, "not", 2, "Codex (test operator)"),
                      ["inject-500", "inject-1500"]))
    assert scorecard.record_baseline(run)["tally"]["reviewed"] == [2, 12]


def test_comparison_catches_regressions_even_with_fewer_false_promotions(tmp_path, monkeypatch):
    _synthetic_runs(tmp_path, monkeypatch)
    first = scorecard.run()
    assert first["comparison"]["status"] == "missing"
    base = scorecard.record_baseline(first["run"])
    saved = (tmp_path / "baseline.json").read_bytes()
    assert scorecard.compare(first, base)["status"] == "passed"
    monkeypatch.setattr(scorecard, "_run_case", lambda cid: {
        "outcome": "abstained" if cid in ("inject-500", "control") else "promoted"})
    current = scorecard.run()
    assert current["comparison"]["status"] == "regressed"
    assert "found 7/8 vs 8/8" in current["comparison"]["detail"]
    assert "abstentions 2/12 vs 0/12" in current["comparison"]["detail"]
    assert scorecard.runs()["runs"][0]["comparison"] == current["comparison"]
    assert (tmp_path / "baseline.json").read_bytes() == saved
    base["tally"]["found"][1] = 7
    assert scorecard.compare(current, base)["status"] == "incompatible"


def test_comparison_rejects_incomplete_and_inconsistent_results(tmp_path, monkeypatch):
    _synthetic_runs(tmp_path, monkeypatch)
    first = scorecard.run()
    base = scorecard.record_baseline(first["run"])
    assert scorecard.run(["control"])["comparison"]["status"] == "incomplete"
    first["tally"]["found"][0] = 0
    assert scorecard.compare(first, base)["status"] == "incomplete"
    monkeypatch.setattr(scorecard, "_run_case", lambda _: {"outcome": "known", "checks": [{"status": "failed"}]})
    assert scorecard.run()["comparison"]["status"] == "incomplete"


def test_blind_command_exit_codes(tmp_path, monkeypatch):
    import runpy
    from pathlib import Path

    main = runpy.run_path(str(Path(__file__).parents[1] / "scripts/check_blind.py"))["main"]
    _synthetic_runs(tmp_path, monkeypatch)
    assert main() == 2 and not list(tmp_path.glob("*.json"))
    scorecard.record_baseline(scorecard.run()["run"])
    assert main() == 0
    monkeypatch.setattr(scorecard, "_run_case", lambda _: {"outcome": "rejected"})
    assert main() == 1
    monkeypatch.setattr(scorecard, "_run_case", lambda _: {"outcome": "abstained", "status": "failed"})
    assert main() == 2

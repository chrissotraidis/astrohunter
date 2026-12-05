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

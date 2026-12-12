import asyncio

import pytest

from astrohunter import agent, case, server
from astrohunter.project import Project

WHO = "Codex (test operator)"


def example(tmp_path):
    p = Project.create(tmp_path / "example", "TIC 42", "Test")
    case.set_target(p, "TIC 42", 30, 20, {"TIC": "42"})
    case.add_observation(p, dict(id="A", instrument="TESS", product="test.fits", url="test",
                                 time_system="BTJD", held_back=True, sha256="a" * 64))
    saved = case.save_prediction(p, "transit", {}, [{"observation_ids": ["A"], "time_system": "BTJD"}], WHO)
    case.add_checks(p, [dict(check="toi", about="target", status="matched", rows=[{"tid":42}], words="TIC 42 has a TOI", source="Archive")])
    return p, saved["id"]


def test_only_the_direct_app_connection_offers_decisions():
    names = {t.name for t in asyncio.run(server.mcp.list_tools())}
    expected = {"decide_target", "review_target", "ask_sky_opinion", "run_scorecard", "review_scorecard_case",
                "record_scorecard_baseline", "new_practice", "answer_practice", "practice_history", "report_follow_up"}
    assert agent.AGENT_HIDDEN_TOOLS == expected
    for name in expected:
        assert name not in names
        assert agent.execute_tool(name, {})[1]


def test_review_requires_reveal_and_exact_catalogue_evidence(tmp_path):
    p, pid = example(tmp_path)
    def read():
        return server.review_target(str(p.root))
    assert not read()["suggestion"]
    case.reveal(p, pid, WHO)
    case.record_results(p, pid, [{"observation_id": "A"}], "test")
    before = read()
    assert before["suggestion"] == "known_object"
    case.add_checks(p, [dict(check="toi", about="target", status="no_match", words="No TOI", source="Archive"),
                        dict(check="toi", about="control", status="matched", words="Nearby", source="Archive")])
    assert not read()["suggestion"]
    with pytest.raises(ValueError, match="changed"):
        server.review_target(str(p.root), "agree", before["revision"], WHO, "Checked")
    with pytest.raises(ValueError, match="eligible"):
        server.review_target(str(p.root), "agree", read()["revision"], WHO, "Checked")
    assert not case.decisions(p)


def test_undo_is_owner_only_preserves_history_and_rejects_stale_retries(tmp_path):
    p, pid = example(tmp_path)
    case.reveal(p, pid, WHO)
    case.record_results(p, pid, [{"observation_id": "A"}], "test")
    def review(action="read", revision="", by=WHO, reason="I checked the catalogue."):
        return server.review_target(str(p.root), action, revision, by, reason)
    initial = review()
    with pytest.raises(ValueError, match="reason"):
        review("agree", initial["revision"], reason="  ")
    agreed = review("agree", initial["revision"])
    assert case.decisions(p)[0]["by"] == WHO
    assert not agreed["suggestion"]
    with pytest.raises(ValueError, match="name"):
        review("undo", agreed["revision"], "Other")
    case.decide(p, "other_star", "Blend", WHO)
    with pytest.raises(ValueError, match="changed"):
        review("undo", agreed["revision"])
    restored = review("undo", review()["revision"])
    assert restored["latest"]["decision"] == "known_object"
    undone = review("undo", restored["revision"])
    assert not undone["latest"] and not case.decisions(p)
    assert len(case.decision_history(p)) == 2
    assert all(d["undone_by"] == WHO for d in case.decision_history(p))
    with pytest.raises(ValueError, match="changed"):
        review("agree", initial["revision"])
    case.decide(p, "artefact", "Check", WHO)
    assert len(case.decision_history(p)) == 3 and len(case.decisions(p)) == 1


def test_wrong_tic_never_becomes_a_bulk_match(tmp_path):
    p, pid = example(tmp_path)
    case.reveal(p, pid, WHO)
    case.record_results(p, pid, [{"observation_id": "A"}], "test")
    case.add_checks(p, [dict(check="toi", about="target", status="matched", words="Different TIC",
                             rows=[{"tid": 420}], source="Test")])
    assert not server.review_target(str(p.root))["suggestion"]

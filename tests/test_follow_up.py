import hashlib
import sys

import pytest

from astrohunter import case, server
from astrohunter.project import Project

WHO = "Codex (test operator)"


def test_follow_up_tracks_the_version_actually_reported(tmp_path):
    p = Project.create(tmp_path / "case", "TIC 42", "Test")
    report = p.path("reports", "tns-at-report.json")
    report.write_text("{}")
    def log(action="read", sha="", name=WHO, note="Test reference"):
        revision = server.report_follow_up(str(p.root))["revision"]
        return server.report_follow_up(str(p.root), action, report.name, sha, name, note, revision)
    version = log()["reports"][0]["sha256"]
    assert version == hashlib.sha256(b"{}").hexdigest()
    with pytest.raises(ValueError, match="first"):
        log("reply", version)
    with pytest.raises(ValueError, match="name"):
        log("submitted", version, name=" ")
    with pytest.raises(ValueError, match="note"):
        log("submitted", version, note=" ")
    assert not log()["history"]
    first = log("submitted", version)
    assert first["history"][0]["by"] == WHO
    with pytest.raises(ValueError, match="already"):
        log("submitted", version)
    report.write_text('{"updated":true}')
    fresh = log()["reports"][0]["sha256"]
    assert fresh != version
    with pytest.raises(ValueError, match="changed"):
        log("observed", version)
    with pytest.raises(ValueError, match="first"):
        log("reply", fresh)
    report.unlink()
    answer = log("reply", version, note="Simulated reply")
    assert [e["action"] for e in answer["history"]] == ["submitted", "reply"]
    assert answer["history"] == case.load(p)["follow_up"]
    with pytest.raises(ValueError, match="changed"):
        server.report_follow_up(str(p.root), "undo", report.name, version, WHO, "Test", first["revision"])
    with pytest.raises(ValueError, match="name"):
        log("undo", version, name="Other")
    assert log("undo", version, note="Wrong entry")["history"][-1]["undo_reason"] == "Wrong entry"
    assert not case.decisions(p)


def test_follow_up_only_accepts_local_project_reports(tmp_path):
    p = Project.create(tmp_path / "case", "TIC 42", "Test")
    p.path("reports", "notes.md").write_text("Test")
    p.path("reports", "test.png").write_bytes(b"")
    if sys.platform != "win32":
        p.path("reports", "alias.md").symlink_to(p.path("PROJECT.md"))
    result = server.report_follow_up(str(p.root))
    assert [f["file"] for f in result["reports"]] == ["notes.md"]
    for action in ("send", "submitted"):
        with pytest.raises(ValueError):
            server.report_follow_up(str(p.root), action, "../PROJECT.md", "", WHO, "Test", result["revision"])
    saved = server.report_follow_up(str(p.root), "observed", "notes.md", result["reports"][0]["sha256"], WHO, "Data", result["revision"])
    assert saved["history"][0]["action"] == "observed"
    assert p.path("reports", "notes.md").read_text() == "Test"

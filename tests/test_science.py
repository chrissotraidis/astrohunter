import json
from pathlib import Path

import pytest

from astrohunter import science, science_worker
from astrohunter.project import Project


def test_no_science_environment_is_not_a_negative(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_SCIENCE_PYTHON", str(tmp_path / "missing"))
    p = Project.create(tmp_path / "target", "TIC 1", "Test")
    assert science.run(p, "kbmod", {})["status"] == "could_not_check"
    with pytest.raises(ValueError):
        science.run(p, "unknown", {})


def test_malformed_worker_result_and_nonfinite_inputs(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "target", "TIC 1", "Test")
    monkeypatch.setattr(science, "interpreter", lambda: Path(__file__).resolve())
    def worker(cmd, **kwargs):
        assert cmd[-1] == "leo"
        Path(kwargs["cwd"], "result.json").write_text(json.dumps({"version": "1", "result": {"depth": 0.1}}))
    monkeypatch.setattr(science.subprocess, "run", worker)
    assert science.run(p, "leo", {})["status"] == "could_not_check"
    with pytest.raises(ValueError):
        science.run(p, "leo", {"flux": [float("nan")]})
    with pytest.raises(ValueError):
        science_worker.times([3, 2, 1])
    with pytest.raises(ValueError, match="opened"):
        science.run(p, "triceratops", {"pixel_observation": "unknown"})
    assert not (p.root / "case/verification.json").exists()

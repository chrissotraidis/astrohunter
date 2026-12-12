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
    monkeypatch.setattr(science, "interpreter", lambda environment: Path(__file__).resolve())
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


def test_analysis_inputs_and_interpreter(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_ANALYSIS_PYTHON", str(tmp_path / "analysis"))
    p = Project.create(tmp_path / "example", "Example", "Measure")
    for method in ("tls", "photutils", "adam_core"):
        assert science.run(p, method, {})["status"] == "could_not_check"
    with pytest.raises(ValueError, match="aperture"):
        science_worker.photutils({"image": [[1, 2], [2, 1]], "error": [[1, 1], [1, 1]], "x": 0, "y": 0, "radius": 2})
    with pytest.raises(ValueError, match="period"):
        science_worker.tls({"time_btjd": list(range(100)), "flux": [1]*100, "flux_err": [1]*100,
                            "period_min": 5, "period_max": 2})
    with pytest.raises(ValueError, match="six"):
        science_worker.adam_core({"state": [1, 0], "epoch_mjd_tdb": 60000, "mjd_tdb": [60001]})


def test_partition_bounds_before_network():
    for bad in (dict(survey="unknown", order=1, pixel=2), dict(survey="neowise", order=5, pixel=12288, year=1),
                dict(survey="ztf_lc", order=3, pixel=385, sample=26)):
        with pytest.raises(ValueError):
            science_worker.irsa_partition(bad)

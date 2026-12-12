import hashlib

import numpy as np
import pytest

from astrohunter import case, server
from astrohunter.project import Project

WHO = "Codex (test operator)"


def test_training_cannot_open_a_held_back_observation(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "star", "Test", "Test")
    rows = [dict(id=f"obs-{n}", instrument="NEOWISE", product=f"file{n}", season=n, mjd=50000+n,
                 time_system="MJD", held_back=n == 1, url="test", sha256="1"*64) for n in range(4)]
    case.save_available(p, "wise", {"observations": rows})
    case.add_observation(p, rows[1])
    monkeypatch.setattr(server, "fetch_observation", lambda *a, **kw: pytest.fail("unexpected fetch"))
    with pytest.raises(ValueError, match="held back"):
        server.save_motion_prediction(str(p.root), [0, 1, 2], 3, 12, 13, WHO)
    for seasons, held in (([0, 0, 2], 3), ([2, 1, 0], 3), ([0, 1, 2], 2)):
        with pytest.raises(ValueError, match="oldest"):
            server.save_motion_prediction(str(p.root), seasons, held, 12, 13, WHO)
    assert not case.openable(p, "obs-1")


def test_handover_rebuilds_only_permitted_blink_frames(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "star", "Test", "Test")
    p.path("data", "archive").mkdir(exist_ok=True, parents=True)
    for n in range(4):
        p.path("data", "archive", f"file{n}").write_bytes(b"frame")
        case.add_observation(p, dict(id=str(n), instrument="NEOWISE", product=f"file{n}", season=n,
                                    time_system="MJD", held_back=n == 3, url="test", sha256=hashlib.sha256(b"frame").hexdigest()))
    basis = dict(grid=dict(center_ra=12, center_dec=13), training_seasons=[0,1,2],
                 training_observations=[["0"],["1"],["2"]], held_back_season=3)
    saved = case.save_prediction(p, "motion_track", basis, [{"time_system":"MJD", "observation_ids":["3"]}], WHO)
    seen = []
    def stack(paths, sky):
        seen.append(paths[0].name)
        return np.full(server.images.SHAPE, len(seen), dtype=float)
    monkeypatch.setattr(server.images, "stack", stack)
    p.path("data", "archive", "file0").write_bytes(b"changed")
    with pytest.raises(ValueError, match="SHA-256"):
        server.reveal_prediction(str(p.root), saved["id"], WHO)
    assert not case.reveals(p)
    assert not seen
    p.path("data", "archive", "file0").write_bytes(b"frame")
    first = server.blink_stacks(str(p.root), saved["id"])
    assert first["seasons"] == [0,1,2] and seen == ["file0","file1","file2"]
    case.reveal(p, saved["id"], WHO)
    second = server.blink_stacks(str(p.root), saved["id"])
    assert second["seasons"] == [0,1,2,3] and seen == ["file0","file1","file2","file3"]

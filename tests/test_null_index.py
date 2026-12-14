"""Tests for local-only shared null results index and suggestion integration (Backlog Item 17)."""

from __future__ import annotations

import json

from astrohunter import case, null_index, server, targets
from astrohunter.project import Project


def test_local_null_index_records_revealed_null_and_dip_orbits_and_surfaces_on_suggestions(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_PROJECTS_HOME", str(tmp_path))

    # Create a local project for TIC 25194908 with one revealed null-result prediction and one unrevealed prediction
    p = Project.create(tmp_path / "tic-25194908", "TIC 25194908", "Test orbit")
    case.set_target(p, "TIC 25194908", 63.903, -66.352, {"TIC": "25194908"}, "ICRS", 2000.0, "TIC")
    case.add_observation(p, {
        "id": "TESS-S0065-SPOC",
        "instrument": "TESS",
        "sector": 65,
        "reduction": "SPOC",
        "product": "s65_lc.fits",
        "url": "https://example.org/s65_lc.fits",
        "sha256": "b" * 64,
        "bytes": 100,
        "held_back": True,
        "flux_field": "PDCSAP_FLUX",
        "time_system": "BTJD",
    })
    pred = case.save_prediction(
        p,
        "transit_windows",
        {"dips_btjd": [1402.29491, 2077.28343], "cycles": 2, "period_days": 337.49426, "duration_hours": 9.16},
        [{"observation_ids": ["TESS-S0065-SPOC"], "center": 3089.77, "half_width_days": 0.19, "time_system": "BTJD"}],
        by="Test Operator",
    )
    case.reveal(p, pred["id"], by="Test Operator")
    # Write a null-result window outcome into the reveal JSON
    rev_path = p.path("case", "reveals", f"{pred['id']}.json")
    rev = json.loads(rev_path.read_text(encoding="utf-8"))
    rev["windows"] = [{"sector": "65", "center": 3089.77, "state": "no_dip", "words": "No dip"}]
    rev_path.write_text(json.dumps(rev, indent=2), encoding="utf-8")

    idx = server.local_null_index()
    assert idx["local_only"] is True
    assert idx["sharing_requires_approval"] is True
    assert idx["stars_count"] == 1
    assert idx["total_tested_orbits"] == 1
    assert idx["total_null_orbits"] == 1
    assert (tmp_path / null_index.INDEX_FILENAME).exists()

    # Lookup for TIC 25194908 returns the tested orbit; TIC 349091983 is untested
    hit = server.local_null_index(tic="TIC 25194908")
    assert hit["tested"] is True
    assert hit["entry"]["null_orbits_count"] == 1
    assert "1 null result" in hit["entry"]["summary"]
    assert "337.49 d" in hit["entry"]["summary"]

    miss = server.local_null_index(tic="TIC 349091983")
    assert miss["tested"] is False

    # Suggestions automatically surface local_tested + local_null_summary so tests aren't duplicated
    sugs = targets.two_dip_targets(count=2, check_archives=False, tics=["25194908", "349091983"])
    by_tic = {s["tic"]: s for s in sugs}
    assert by_tic["25194908"]["local_tested"] is True
    assert "1 null result" in by_tic["25194908"]["local_null_summary"]
    assert by_tic["349091983"]["local_tested"] is False
    assert by_tic["349091983"]["local_null_summary"] == ""

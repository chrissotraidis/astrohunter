"""Tests for Spoiler Guard: classify, warn/hold before prediction & reveal, release after reveal (Backlog Item 5)."""

from __future__ import annotations

from astrohunter import case, checks, moretools, server, spoilers
from astrohunter.project import Project


def _setup_project(tmp_path):
    p = Project.create(tmp_path / "tic25194908", "TIC 25194908", "Test spoiler guard")
    case.set_target(p, "TIC 25194908", 63.903, -66.352, {"TIC": "25194908"}, "ICRS", 2000.0, "TIC")
    case.add_observation(p, {
        "id": "TESS-S0088-SPOC",
        "instrument": "TESS",
        "sector": 88,
        "reduction": "SPOC",
        "product": "s88_lc.fits",
        "url": "https://example.org/s88_lc.fits",
        "sha256": "a" * 64,
        "bytes": 100,
        "held_back": True,
        "flux_field": "PDCSAP_FLUX",
        "time_system": "BTJD",
    })
    return p


def test_spoiler_guard_holds_before_prediction_and_releases_after_reveal(tmp_path, monkeypatch):
    p = _setup_project(tmp_path)

    dv_raw = {
        "status": "found",
        "three_state": "matched",
        "detail": "1 DV report",
        "total": 1,
        "sectors_searched": ["S1–S96"],
        "reports": [{
            "name": "tess2018206190142-s0001-s0096-0000000025194908-01071_dvr.pdf",
            "kind": "full report",
            "pipeline": "SPOC",
            "sector_start": 1,
            "sector_end": 96,
            "sectors_label": "S1–S96",
            "url": "https://mast.stsci.edu/dvr.pdf",
        }],
    }
    exofop_raw = {
        "status": "found",
        "three_state": "matched",
        "detail": "Follow-up",
        "tois": [],
        "ctois": [],
        "planet_parameters": [{"period_days": "337.46", "epoch_bjd": "2458400.1", "date": "2026-03-02", "observer": "tan"}],
        "follow_up": {"time_series": 1},
        "entries": [{
            "kind": "time_series",
            "observer": "tan",
            "date": "2026-03-02",
            "instrument": "PEST-CDK14 / QHY268M",
            "observation_type": "Continuous",
            "notes": "This is the 337.46d period (TOI 99.22).",
        }],
    }
    toi_raw = {
        "check": "toi",
        "status": "matched",
        "words": "TOI-99.22 (PC, 337.46 d)",
        "source": "NASA Exoplanet Archive",
        "rows": [{"tid": 25194908, "toi": 99.22, "tfopwg_disp": "PC", "pl_orbper": 337.46}],
    }

    monkeypatch.setattr(moretools, "dv_reports", lambda tic: dv_raw)
    monkeypatch.setattr(moretools, "exofop", lambda tic: exofop_raw)

    # 1. Pre-prediction: all three spoilers must be warned and held
    pre_state = spoilers.project_reveal_state(p)
    assert pre_state["phase"] == "pre_prediction"
    dv_pre = server.tess_dv_reports("TIC 25194908", project=str(p.root))
    assert dv_pre["spoiler_guard"]["status"] == "held"
    assert dv_pre["spoiler_guard"]["held_count"] == 1
    assert "url" not in dv_pre["reports"][0]
    assert dv_pre["reports"][0]["spoiler_guard"] == "held"

    ef_pre = server.exofop_target("TIC 25194908", project=str(p.root))
    assert ef_pre["spoiler_guard"]["status"] == "held"
    assert ef_pre["entries"][0]["spoiler_guard"] == "held"
    assert "337.46" not in ef_pre["entries"][0]["notes"]
    assert "period_days" not in ef_pre["planet_parameters"][0]

    toi_pre = spoilers.guard_toi_check(toi_raw, pre_state, hold=True)
    assert toi_pre["spoiler_guard"]["status"] == "held"
    assert "pl_orbper" not in toi_pre["rows"][0]
    assert "337.46" not in toi_pre["words"]

    # 2. Predicted but NOT yet revealed: still held!
    pred = case.save_prediction(
        p,
        "transit_windows",
        {"dips_btjd": [1500.0, 2174.92], "cycles": 2, "period_days": 337.46, "duration_hours": 4.0},
        [{"observation_ids": ["TESS-S0088-SPOC"], "center": 3524.76, "half_width_days": 0.1, "time_system": "BTJD"}],
        by="Test Operator",
    )
    mid_state = spoilers.project_reveal_state(p)
    assert mid_state["phase"] == "predicted_unrevealed"
    dv_mid = server.tess_dv_reports("TIC 25194908", project=str(p.root))
    assert dv_mid["spoiler_guard"]["status"] == "held"
    assert "url" not in dv_mid["reports"][0]

    # 3. After reveal: spoilers are released!
    case.reveal(p, pred["id"], by="Test Operator")
    post_state = spoilers.project_reveal_state(p)
    assert post_state["phase"] == "revealed"
    dv_post = server.tess_dv_reports("TIC 25194908", project=str(p.root))
    assert dv_post["spoiler_guard"]["status"] == "released"
    assert dv_post["reports"][0]["url"] == "https://mast.stsci.edu/dvr.pdf"
    assert dv_post["reports"][0]["spoiler_guard"] == "released"

    ef_post = server.exofop_target("TIC 25194908", project=str(p.root))
    assert ef_post["spoiler_guard"]["status"] == "released"
    assert "337.46d" in ef_post["entries"][0]["notes"]
    assert ef_post["planet_parameters"][0]["period_days"] == "337.46"

    toi_post = spoilers.guard_toi_check(toi_raw, post_state, hold=True)
    assert toi_post["spoiler_guard"]["status"] == "released"
    assert toi_post["rows"][0]["pl_orbper"] == 337.46


def test_read_source_blocks_spoiler_dv_pdf_until_reveal(tmp_path, monkeypatch):
    p = _setup_project(tmp_path)
    dv_url = "https://mast.stsci.edu/api/v0.1/Download/file/?uri=mast:TESS/product/tess2018206190142-s0001-s0096-0000000025194908-01071_dvr.pdf"
    called = []
    monkeypatch.setattr(
        checks,
        "read_source",
        lambda url, start=0, folder=None: (called.append(url), {"url": url, "characters": 500, "start": 0, "text": "DV text", "more_from": None})[1],
    )

    # Blocked before prediction/reveal
    blocked = server.read_source(str(p.root), dv_url)
    assert blocked["spoiler_guard"] == "held"
    assert blocked["text"] == ""
    assert called == []

    # Allowed after prediction + reveal
    pred = case.save_prediction(
        p,
        "transit_windows",
        {"dips_btjd": [1500.0, 2174.92], "cycles": 2, "period_days": 337.46, "duration_hours": 4.0},
        [{"observation_ids": ["TESS-S0088-SPOC"], "center": 3524.76, "half_width_days": 0.1, "time_system": "BTJD"}],
        by="Test Operator",
    )
    case.reveal(p, pred["id"], by="Test Operator")
    opened = server.read_source(str(p.root), dv_url)
    assert opened["text"] == "DV text"
    assert called == [dv_url]

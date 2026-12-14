"""Tests for H2: FITS single-open window grouping and PREVIEW_CACHE auto-pruning."""

from __future__ import annotations

import os
import time
from pathlib import Path

import numpy as np

from astrohunter import case, lightcurves, previews, server
from astrohunter.project import Project


def test_reveal_and_draw_windows_open_each_fits_file_once_per_observation(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "multi-win", "TIC 999", "Verify single FITS read per sector")
    case.set_target(p, "TIC 999", 60.0, -60.0, {"TIC": "999"}, "ICRS", 2000.0, "TIC")
    fake_fits = p.path("data", "archive", "s65_lc.fits")
    fake_fits.parent.mkdir(parents=True, exist_ok=True)
    fake_fits.write_bytes(b"placeholder")
    import hashlib
    sha = hashlib.sha256(b"placeholder").hexdigest()
    case.add_observation(p, {
        "id": "TESS-S0065-SPOC",
        "instrument": "TESS",
        "sector": 65,
        "reduction": "SPOC",
        "product": "s65_lc.fits",
        "url": "https://example.org/s65_lc.fits",
        "sha256": sha,
        "bytes": len(b"placeholder"),
        "held_back": True,
        "flux_field": "PDCSAP_FLUX",
        "time_system": "BTJD",
    })
    pred = case.save_prediction(
        p,
        "transit_windows",
        {"dips_btjd": [1500.0, 2100.0], "cycles": 60, "period_days": 10.0, "duration_hours": 3.0},
        [
            {"observation_ids": ["TESS-S0065-SPOC"], "center": 3070.0, "half_width_days": 0.1, "time_system": "BTJD"},
            {"observation_ids": ["TESS-S0065-SPOC"], "center": 3080.0, "half_width_days": 0.1, "time_system": "BTJD"},
            {"observation_ids": ["TESS-S0065-SPOC"], "center": 3090.0, "half_width_days": 0.1, "time_system": "BTJD"},
        ],
        by="Test Operator",
    )

    read_calls = 0
    t_arr = np.linspace(3068.0, 3095.0, 4000)
    f_arr = np.ones_like(t_arr)

    def fake_read(path, flux_field):
        nonlocal read_calls
        read_calls += 1
        return t_arr, f_arr, {"sector": 65}

    monkeypatch.setattr(lightcurves, "read", fake_read)
    res = server.reveal_prediction(str(p.root), pred["id"], by="Test Operator")
    assert len(res["results"]) == 3 * len(lightcurves.OFFSETS_HOURS)
    # 1 read for measure() + 1 read for draw_windows() = 2 reads total across 3 windows (previously 6 reads!)
    assert read_calls == 2, f"Expected 2 FITS reads total (measure + draw), got {read_calls}"
    win_files = list(p.path("case", "windows", pred["id"]).glob("TESS-S0065-SPOC-*.json"))
    assert len(win_files) == 3


def test_prune_preview_cache_evicts_expired_and_oversized_files(tmp_path):
    cache = tmp_path / "preview-cache"
    cache.mkdir()
    old = cache / "old.fits"
    old.write_bytes(b"x" * 100)
    old_ts = time.time() - 10 * 86400
    os.utime(old, (old_ts, old_ts))

    mid = cache / "mid.fits"
    mid.write_bytes(b"y" * 400)
    mid_ts = time.time() - 60
    os.utime(mid, (mid_ts, mid_ts))

    newest = cache / "new.fits"
    newest.write_bytes(b"z" * 400)

    removed = previews.prune_preview_cache(cache, max_bytes=500, max_age_days=7.0)
    assert removed == 2
    assert not old.exists()
    assert not mid.exists()
    assert newest.exists()

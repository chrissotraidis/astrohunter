"""Tests for orbit elimination against existing coverage & quality-flag gaps (Backlog Item 7)."""

from __future__ import annotations

import json

import numpy as np
from astropy.io import fits

from astrohunter import orbits, server


def _write_synthetic_tess_fits(path, sector: int, start: float, stop: float, *, gap: tuple[float, float] | None = None, flagged: tuple[float, float] | None = None):
    cadence = 2.0 / 1440.0  # 2-minute cadence
    t = np.arange(start, stop, cadence)
    if gap is not None:
        t = t[(t < gap[0]) | (t > gap[1])]
    flux = np.full(len(t), 1000.0, dtype=float)
    qual = np.zeros(len(t), dtype=np.int32)
    if flagged is not None:
        mask = (t >= flagged[0]) & (t <= flagged[1])
        qual[mask] = 32  # momentum dump / quality flag
    col_t = fits.Column(name="TIME", format="D", array=t)
    col_f = fits.Column(name="PDCSAP_FLUX", format="E", array=flux)
    col_q = fits.Column(name="QUALITY", format="J", array=qual)
    hdu0 = fits.PrimaryHDU()
    hdu0.header["SECTOR"] = sector
    hdu0.header["TICID"] = "12345678"
    hdu1 = fits.BinTableHDU.from_columns([col_t, col_f, col_q])
    hdu1.header["TSTART"] = float(start)
    hdu1.header["TSTOP"] = float(stop)
    hdu1.header["TIMESYS"] = "TDB"
    hdu1.header["BJDREFI"] = 2457000
    fits.HDUList([hdu0, hdu1]).writeto(path, overwrite=True)


def test_evaluate_orbits_marks_ruled_out_possible_and_untestable():
    # Two dips 600 days apart: BTJD 1500.0 and 2100.0
    # Existing coverage: S10 (1790..1815) cleanly covers n=2 midpoint 1800.0 (rules out n=2!)
    # Existing coverage: S12 (1695..1710) has a data gap right over n=3 dip at 1700.0 (does NOT rule out n=3!)
    # Later coverage: S61 (2690..2715) covers n=1 (2700.0) and n=3 (2700.0); S65 (3000..3025) covers nothing for n=1.
    cov = [
        {"sector": 10, "start_btjd": 1790.0, "stop_btjd": 1815.0, "gaps": [], "flagged_intervals": [], "role": "existing"},
        {"sector": 12, "start_btjd": 1695.0, "stop_btjd": 1710.0, "gaps": [[1699.5, 1700.5]], "flagged_intervals": [], "role": "existing"},
        {"sector": 61, "start_btjd": 2690.0, "stop_btjd": 2715.0, "gaps": [], "flagged_intervals": [], "role": "later", "has_light_curve": True},
    ]
    out = server.two_dip_orbits(1500.0, 2100.0, min_period_days=140.0, duration_hours=4.0, coverage_json=json.dumps(cov))
    by_n = {o["cycles"]: o for o in out["orbits"]}

    # n=1 (P=600): no intermediate dip; later dip at 2700 in S61 -> possible
    assert by_n[1]["status"] == "possible"
    assert by_n[1]["testable_sectors"] == [61]

    # n=2 (P=300): intermediate dip at 1800 inside clean S10 -> ruled_out!
    assert by_n[2]["status"] == "ruled_out"
    assert by_n[2]["ruled_out_by"][0]["sector"] == 10
    assert abs(by_n[2]["ruled_out_by"][0]["time_btjd"] - 1800.0) < 1e-4

    # n=3 (P=200): dip at 1700 fell inside S12 data gap, 1900 unobserved, later dip at 2700 in S61 -> possible!
    assert by_n[3]["status"] == "possible"
    assert len(by_n[3]["gap_hits"]) == 1 and by_n[3]["gap_hits"][0]["sector"] == 12

    # n=4 (P=150): dip at 1650 (unobs), 1800 inside clean S10 -> ruled_out!
    assert by_n[4]["status"] == "ruled_out"

    # Now check untestable: if later sector S61 is replaced by S65 (2800..2825), n=1 (next dip 2700, 3300) is untestable!
    cov_untest = [
        {"sector": 10, "start_btjd": 1790.0, "stop_btjd": 1815.0, "gaps": [], "flagged_intervals": [], "role": "existing"},
        {"sector": 65, "start_btjd": 2800.0, "stop_btjd": 2825.0, "gaps": [], "flagged_intervals": [], "role": "later", "has_light_curve": True},
    ]
    out2 = server.two_dip_orbits(1500.0, 2100.0, min_period_days=250.0, duration_hours=4.0, coverage_json=json.dumps(cov_untest))
    by_n2 = {o["cycles"]: o for o in out2["orbits"]}
    assert by_n2[1]["status"] == "untestable"
    assert by_n2[1]["survives_existing"] is True


def test_extract_fits_coverage_detects_gaps_and_quality_flags(tmp_path):
    fp = tmp_path / "s10_lc.fits"
    _write_synthetic_tess_fits(fp, sector=10, start=1780.0, stop=1806.0, gap=(1792.0, 1793.5), flagged=(1800.0, 1800.6))
    cov = orbits.extract_fits_coverage(fp, "PDCSAP_FLUX", sector=10)
    assert cov["sector"] == 10
    assert any(g[0] <= 1792.1 and g[1] >= 1793.4 for g in cov["gaps"])
    assert any(f[0] <= 1800.1 and f[1] >= 1800.5 for f in cov["flagged_intervals"])

    assert orbits.window_coverage_status(1785.0, 4.0, cov)[0] == "clean"
    assert orbits.window_coverage_status(1792.7, 4.0, cov)[0] == "data_gap"
    assert orbits.window_coverage_status(1800.3, 4.0, cov)[0] == "quality_flagged"


def test_sector_test_plan_includes_cycle5_and_explains_exclusions():
    # Two dips 675d apart (BTJD 1402.3 and 2077.3 -> n=2 period 337.5d predicts 3089.8 in S65 and 3764.8 in S90)
    cov = [
        {"sector": 10, "start_btjd": 1730.0, "stop_btjd": 1755.0, "role": "existing"},  # covers n=2? 1402.3+337.5=1739.8 -> wait, let's keep n=2 surviving!
    ]
    # Use existing coverage that rules out n=3 (1402.3+225=1627.3 in S12) while keeping n=1 (675d) and n=2 (337.5d) alive:
    cov = [
        {"sector": 12, "start_btjd": 1620.0, "stop_btjd": 1645.0, "role": "existing"},
        {"sector": 61, "start_btjd": 2962.8, "stop_btjd": 2988.2, "role": "later", "has_light_curve": True},  # no dip
        {"sector": 65, "start_btjd": 3068.7, "stop_btjd": 3096.6, "role": "later", "has_light_curve": True},  # tests n=2 at 3089.8!
        {"sector": 66, "start_btjd": 3097.7, "stop_btjd": 3126.4, "role": "later", "has_light_curve": False,
         "excluded_reason": "FFI footprint only (no SPOC/QLP light curve)"},
        {"sector": 90, "start_btjd": 3747.1, "stop_btjd": 3775.1, "role": "later", "has_light_curve": True,
         "flagged_intervals": [[3764.5, 3765.1]]},  # n=2 window at 3764.8 falls in flagged data!
    ]
    plan = server.sector_test_plan(
        first_dip_btjd=1402.3,
        second_dip_btjd=2077.3,
        duration_hours=6.0,
        min_period_days=200.0,
        coverage_json=json.dumps(cov),
    )
    assert plan["status"] == "found"
    assert plan["includes_cycle5_61_69"] is True
    assert plan["surviving_orbits_count"] == 2
    assert plan["testable_orbits_count"] == 1
    assert plan["reveal_worth"] == "Flat data at the predicted times would rule out 1 of 2 possible orbits."
    by_sec = {r["sector"]: r for r in plan["sectors"]}
    assert by_sec[61]["included"] is False and "No surviving orbit" in by_sec[61]["excluded_reason"]
    assert by_sec[65]["included"] is True and by_sec[65]["orbits_tested_count"] == 1
    assert by_sec[66]["included"] is False and "FFI footprint" in by_sec[66]["excluded_reason"]
    assert by_sec[90]["included"] is False and by_sec[90]["orbits_blocked_count"] == 1
    assert by_sec[90]["orbits_blocked"][0]["window_status"] == "quality_flagged"


def test_orbit_timeline_builds_rows_bands_and_respects_held_back():
    cov = [
        {"sector": 12, "start_btjd": 1620.0, "stop_btjd": 1645.0, "role": "existing"},
        {"sector": 65, "start_btjd": 3068.7, "stop_btjd": 3096.6, "role": "later", "has_light_curve": True},
    ]
    tl = server.orbit_timeline(
        first_dip_btjd=1402.3,
        second_dip_btjd=2077.3,
        min_period_days=200.0,
        coverage_json=json.dumps(cov),
    )
    assert tl["status"] == "found"
    assert len(tl["sectors"]) == 2
    by_n = {r["cycles"]: r for r in tl["rows"]}
    assert by_n[2]["state"] == "testable_now"
    assert by_n[1]["state"] == "not_testable_yet"
    assert by_n[3]["state"] == "ruled_out"
    # Held-back S65 dot must NOT be openable before reveal
    s65_dots = [d for d in by_n[2]["dots"] if d["sector"] == 65]
    assert len(s65_dots) == 1 and s65_dots[0]["state"] == "testable_now" and s65_dots[0]["openable"] is False
    # Known discovery dips are always openable
    known_dots = [d for d in by_n[2]["dots"] if d["state"] == "known_dip"]
    assert len(known_dots) == 2 and all(d["openable"] for d in known_dots)



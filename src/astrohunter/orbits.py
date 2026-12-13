"""Orbit vetting against existing and later TESS coverage (Backlog Items 7, 8, 9, 10).

Deterministically classifies every orbit allowed by two dips as:
- `ruled_out`: a predicted dip (outside the two discovery dips) falls in clean existing coverage
- `possible`: survives existing coverage and can be tested (or has no later-coverage restriction yet)
- `untestable`: survives existing coverage, but no predicted dip falls in clean later coverage
  (all later-sector predicted dips fall between sectors, in data gaps, or in quality-flagged cadences)

Predict-then-reveal invariant: held-back FITS files are NEVER opened for flux/quality values here;
only their FITS header TSTART/TSTOP or MAST CAOM metadata spans are used before reveal.
"""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from astropy.io import fits

from . import archives, case, lightcurves, targets
from .project import Project

# Observed TESS sector BTJD (BJD - 2457000) spans anchored from MAST CAOM single-sector products.
# Unlisted sectors interpolate smoothly from the nearest anchor (~27.35 d/sector).
TESS_SECTOR_ANCHORS: dict[int, tuple[float, float]] = {
    1: (1325.31, 1353.17),
    2: (1354.10, 1381.50),
    3: (1382.04, 1409.38),
    4: (1410.92, 1436.83),
    5: (1437.98, 1464.27),
    6: (1468.27, 1490.04),
    7: (1491.62, 1516.08),
    8: (1517.35, 1542.00),
    9: (1543.23, 1568.46),
    10: (1569.44, 1595.67),
    11: (1596.77, 1623.88),
    12: (1624.96, 1652.87),
    13: (1653.92, 1682.35),
    27: (2036.28, 2060.64),
    28: (2061.85, 2087.10),
    29: (2088.24, 2114.43),
    30: (2115.88, 2143.22),
    31: (2144.51, 2169.94),
    32: (2174.22, 2200.23),
    33: (2201.73, 2227.57),
    34: (2228.75, 2254.06),
    35: (2254.99, 2279.98),
    36: (2280.90, 2305.99),
    37: (2307.24, 2332.58),
    38: (2333.85, 2360.55),
    39: (2361.77, 2389.71),
    61: (2962.79, 2988.22),
    62: (2988.44, 3014.15),
    63: (3014.36, 3040.90),
    64: (3041.11, 3068.03),
    65: (3068.73, 3096.59),
    66: (3097.67, 3126.42),
    67: (3126.64, 3154.40),
    68: (3154.61, 3182.14),
    69: (3182.35, 3208.14),
    87: (3663.04, 3689.94),
    88: (3690.15, 3717.92),
    89: (3718.13, 3746.94),
    90: (3747.15, 3775.08),
    93: (3829.85, 3856.05),
    94: (3856.26, 3882.12),
    95: (3882.33, 3907.56),
    96: (3907.75, 3933.45),
    97: (3933.65, 3960.90),
    98: (3961.10, 3988.28),
    99: (3988.49, 4015.80),
}
_ANCHOR_KEYS = sorted(TESS_SECTOR_ANCHORS)
_NOMINAL_SECTOR_DAYS = 27.35
_NOMINAL_DUTY_DAYS = 26.2


def sector_span(sector: int) -> tuple[float, float]:
    """Approximate or observed BTJD (start, stop) for any TESS sector 1..150."""
    if sector in TESS_SECTOR_ANCHORS:
        return TESS_SECTOR_ANCHORS[sector]
    # Interpolate between surrounding anchors if available, else extrapolate at ~27.35 d/sector.
    below = [s for s in _ANCHOR_KEYS if s < sector]
    above = [s for s in _ANCHOR_KEYS if s > sector]
    if below and above:
        s0, s1 = below[-1], above[0]
        t0, _ = TESS_SECTOR_ANCHORS[s0]
        t1, _ = TESS_SECTOR_ANCHORS[s1]
        frac = (sector - s0) / (s1 - s0)
        start = t0 + frac * (t1 - t0)
        step = (t1 - t0) / (s1 - s0)
        return (round(start, 2), round(start + max(24.0, step - 0.8), 2))
    if below:
        s0 = below[-1]
        t0, _ = TESS_SECTOR_ANCHORS[s0]
        start = t0 + (sector - s0) * _NOMINAL_SECTOR_DAYS
        return (round(start, 2), round(start + _NOMINAL_DUTY_DAYS, 2))
    s1 = above[0]
    t1, _ = TESS_SECTOR_ANCHORS[s1]
    start = t1 - (s1 - sector) * _NOMINAL_SECTOR_DAYS
    return (round(start, 2), round(start + _NOMINAL_DUTY_DAYS, 2))


def extract_fits_coverage(path: str | Path, flux_field: str, sector: int | None = None) -> dict:
    """Read an OPENED TESS FITS light curve and return its span plus data gaps and quality-flagged intervals.
    Never call this on a held-back unrevealed observation."""
    with fits.open(path) as hdus:
        hdr0, hdr1, data = hdus[0].header, hdus[1].header, hdus[1].data
        sec = int(sector if sector is not None else hdr0.get("SECTOR", 0))
        tstart = float(hdr1.get("TSTART", np.nan))
        tstop = float(hdr1.get("TSTOP", np.nan))
        time = np.asarray(data["TIME"], dtype=float)
        flux = np.asarray(data[flux_field], dtype=float)
        qual = np.asarray(data["QUALITY"]) if "QUALITY" in data.names else np.zeros(len(time), dtype=int)

    finite_t = np.isfinite(time)
    if not finite_t.any():
        return {
            "sector": sec,
            "start_btjd": tstart if math.isfinite(tstart) else 0.0,
            "stop_btjd": tstop if math.isfinite(tstop) else 0.0,
            "gaps": [],
            "flagged_intervals": [],
            "cadence_days": None,
            "source": "fits_opened",
        }

    t_all = time[finite_t]
    f_all = flux[finite_t]
    q_all = qual[finite_t]
    order = np.argsort(t_all)
    t_all, f_all, q_all = t_all[order], f_all[order], q_all[order]

    diffs = np.diff(t_all)
    pos_diffs = diffs[diffs > 0]
    cadence = float(np.median(pos_diffs)) if len(pos_diffs) else (1.0 / 72.0)
    gap_thresh = max(0.04, 4.0 * cadence)

    gaps: list[list[float]] = []
    # Leading / trailing gaps relative to header span
    s0 = float(tstart) if math.isfinite(tstart) else float(t_all[0])
    s1 = float(tstop) if math.isfinite(tstop) else float(t_all[-1])
    if t_all[0] - s0 > gap_thresh:
        gaps.append([round(s0, 5), round(float(t_all[0]), 5)])
    for i in np.where(diffs > gap_thresh)[0]:
        gaps.append([round(float(t_all[i]), 5), round(float(t_all[i + 1]), 5)])
    if s1 - t_all[-1] > gap_thresh:
        gaps.append([round(float(t_all[-1]), 5), round(s1, 5)])

    # Contiguous quality-flagged or NaN-flux intervals
    bad = (q_all != 0) | (~np.isfinite(f_all))
    flagged_intervals: list[list[float]] = []
    if bad.any():
        idx = np.where(bad)[0]
        run_start = idx[0]
        prev = idx[0]
        for cur in idx[1:]:
            if cur == prev + 1 and (t_all[cur] - t_all[prev]) <= gap_thresh:
                prev = cur
            else:
                if t_all[prev] - t_all[run_start] >= 0.02 or (prev - run_start + 1) >= 3:
                    flagged_intervals.append([round(float(t_all[run_start]), 5), round(float(t_all[prev]), 5)])
                run_start = cur
                prev = cur
        if t_all[prev] - t_all[run_start] >= 0.02 or (prev - run_start + 1) >= 3:
            flagged_intervals.append([round(float(t_all[run_start]), 5), round(float(t_all[prev]), 5)])

    return {
        "sector": sec,
        "start_btjd": round(s0, 5),
        "stop_btjd": round(s1, 5),
        "gaps": gaps,
        "flagged_intervals": flagged_intervals,
        "cadence_days": round(cadence, 6),
        "source": "fits_opened",
    }


def _overlap_fraction(win_start: float, win_stop: float, intervals: list[list[float]]) -> float:
    width = win_stop - win_start
    if width <= 0 or not intervals:
        return 0.0
    covered = 0.0
    for a, b in intervals:
        lo, hi = max(win_start, float(a)), min(win_stop, float(b))
        if hi > lo:
            covered += hi - lo
    return min(1.0, covered / width)


def window_coverage_status(center: float, duration_hours: float, span: dict) -> tuple[str, str]:
    """Return (kind, reason) for a predicted dip center inside `span`:
    - ('clean', '') if >=75% of the window is outside gaps and quality-flagged intervals
    - ('data_gap', reason) if >=25% falls in a data gap
    - ('quality_flagged', reason) if >=25% falls in quality-flagged/NaN data
    """
    half = max(0.01, duration_hours / 48.0)
    w0, w1 = center - half, center + half
    s0, s1 = float(span["start_btjd"]), float(span["stop_btjd"])
    # Check partial edge cutoff
    inside_frac = max(0.0, min(w1, s1) - max(w0, s0)) / (w1 - w0)
    if inside_frac < lightcurves.COVERAGE:
        return "data_gap", f"Window overlaps sector S{span.get('sector')} edge ({inside_frac:.0%} in span)"

    gap_frac = _overlap_fraction(w0, w1, span.get("gaps") or [])
    if gap_frac > (1.0 - lightcurves.COVERAGE):
        return "data_gap", f"Predicted dip falls in a data gap in S{span.get('sector')} ({gap_frac:.0%} missing)"

    flag_frac = _overlap_fraction(w0, w1, span.get("flagged_intervals") or [])
    if flag_frac > (1.0 - lightcurves.COVERAGE):
        return "quality_flagged", f"Predicted dip falls in quality-flagged cadences in S{span.get('sector')} ({flag_frac:.0%} flagged)"

    if (gap_frac + flag_frac) > (1.0 - lightcurves.COVERAGE):
        return "quality_flagged", f"Combined gap + flagged cadences cover {gap_frac + flag_frac:.0%} of window in S{span.get('sector')}"

    return "clean", ""


def fetch_star_coverage(
    tic: str,
    ra: float | None = None,
    dec: float | None = None,
    *,
    discovery_max_sector: int | None = None,
) -> dict:
    """Fetch every TESS sector covering a star (TESScut footprint + MAST CAOM single-sector BTJD spans),
    splitting them into `existing` (<= discovery_max_sector) and `later` (> discovery_max_sector) sectors,
    including Cycle 5 sectors 61–69 and noting why any sector has no light curve."""
    clean_tic = str(tic).removeprefix("TIC").strip()
    if ra is None or dec is None:
        found = archives.find_target(f"TIC {clean_tic}")
        if found["status"] != "found":
            return {"status": found["status"], "detail": found["detail"], "sectors": [], "existing": [], "later": []}
        ra, dec = float(found["target"]["ra_deg"]), float(found["target"]["dec_deg"])

    tess_cov = archives.tess_sectors(ra, dec)
    if tess_cov["status"] == "failed":
        return {"status": "failed", "detail": tess_cov["detail"], "sectors": [], "existing": [], "later": []}

    footprint_sectors = sorted({int(s["sector"]) for s in tess_cov.get("sectors") or []})
    caom_by_sector: dict[int, dict] = {}
    caom_failed = False
    try:
        with archives._client() as client:
            rows = archives._mast(client, {
                "service": "Mast.Caom.Filtered",
                "format": "json",
                "params": {
                    "columns": "obs_collection,provenance_name,sequence_number,t_min,t_max,obs_id",
                    "filters": [
                        {"paramName": "target_name", "values": [clean_tic]},
                        {"paramName": "dataproduct_type", "values": ["timeseries"]},
                    ],
                },
            })
        for r in rows:
            coll, prov = r.get("obs_collection"), r.get("provenance_name")
            obs_id = str(r.get("obs_id") or "")
            if (coll, prov) not in archives.REDUCTIONS and prov != "TESS-SPOC":
                continue
            if coll == "TESS" and not archives.SINGLE_SECTOR.search(obs_id + "-"):
                continue
            sn = r.get("sequence_number")
            if sn is None:
                continue
            sec = int(sn)
            t_min, t_max = r.get("t_min"), r.get("t_max")
            if not (t_min and t_max):
                continue
            lo, hi = float(t_min) - 56999.5, float(t_max) - 56999.5
            # Guard against multi-sector products accidentally tagged with one sequence_number
            if hi <= lo or (hi - lo) > 65.0:
                continue
            red = archives.REDUCTIONS.get((coll, prov), prov or coll)
            entry = caom_by_sector.setdefault(sec, {"start_btjd": lo, "stop_btjd": hi, "reductions": set()})
            entry["start_btjd"] = min(entry["start_btjd"], lo)
            entry["stop_btjd"] = max(entry["stop_btjd"], hi)
            entry["reductions"].add(red)
    except Exception:
        caom_failed = True

    all_sec_nums = sorted(set(footprint_sectors) | set(caom_by_sector.keys()))
    duot = targets.duotransit_raw(clean_tic)
    if discovery_max_sector is None:
        if duot and duot.get("sectors"):
            # Hawthorn 2024 searched Cycles 1–3/4 (up through sector 55, or at least the second dip's cycle end)
            max_dip_sec = max(duot["sectors"])
            discovery_max_sector = max(max_dip_sec, 55 if max_dip_sec <= 55 else max_dip_sec)
        else:
            discovery_max_sector = 55

    sectors_out: list[dict] = []
    for sec in all_sec_nums:
        if sec in caom_by_sector:
            lo = round(caom_by_sector[sec]["start_btjd"], 4)
            hi = round(caom_by_sector[sec]["stop_btjd"], 4)
            reds = sorted(caom_by_sector[sec]["reductions"])
            has_lc = any(r in ("SPOC", "QLP") for r in reds)
            span_source = "mast_caom"
            excluded_reason = "" if has_lc else f"Only {','.join(reds)} product on MAST (no SPOC/QLP light curve; TESScut FFI pixels available)"
        else:
            lo, hi = sector_span(sec)
            reds = []
            has_lc = False
            span_source = "tess_nominal_calendar"
            excluded_reason = (
                "MAST light-curve query did not answer"
                if caom_failed
                else "FFI footprint only (no SPOC/QLP light curve published on MAST; can still cut pixels with TESScut)"
            )
        role = "existing" if sec <= discovery_max_sector else "later"
        sectors_out.append({
            "sector": sec,
            "start_btjd": lo,
            "stop_btjd": hi,
            "gaps": [],
            "flagged_intervals": [],
            "reductions": reds,
            "has_light_curve": has_lc,
            "role": role,
            "span_source": span_source,
            "excluded_reason": excluded_reason,
        })

    existing = [s for s in sectors_out if s["role"] == "existing"]
    later = [s for s in sectors_out if s["role"] == "later"]
    return {
        "status": "found" if sectors_out else "off_coverage",
        "detail": f"{len(sectors_out)} TESS sector(s): {len(existing)} existing (<=S{discovery_max_sector}), {len(later)} later (>S{discovery_max_sector}).",
        "discovery_max_sector": discovery_max_sector,
        "sectors": sectors_out,
        "existing": existing,
        "later": later,
    }


def project_coverage(p: Project, *, discovery_max_sector: int | None = None) -> dict:
    """Build coverage spans for a project without ever opening held-back unrevealed files.
    - Opened TESS light curves: exact FITS good-cadence spans, data gaps, and quality-flagged intervals.
    - Held-back unrevealed TESS light curves: FITS header TSTART/TSTOP ONLY (marked role='later')."""
    obs = case.observations(p)
    opened_ids = {oid for rev in case.reveals(p) for oid in rev.get("opened") or []}
    existing_by_sec: dict[int, dict] = {}
    later_by_sec: dict[int, dict] = {}

    for o in obs:
        if o.get("instrument") != "TESS" or not o.get("flux_field") or o.get("reduction") == "SPOC target pixels":
            continue
        sec = int(o.get("sector") or 0)
        fpath = p.path("data", "archive", o["product"])
        if not fpath.exists():
            continue
        is_open = (not o.get("held_back")) or (o["id"] in opened_ids)
        if is_open:
            cov = extract_fits_coverage(fpath, o["flux_field"], sector=sec)
            cov["role"] = "existing"
            cov["has_light_curve"] = True
            cov["reductions"] = [o.get("reduction", "")]
            cov["excluded_reason"] = ""
            # Prefer SPOC over QLP if both reductions are opened for one sector
            if sec not in existing_by_sec or o.get("reduction") == "SPOC":
                existing_by_sec[sec] = cov
        else:
            # Predict-then-reveal invariant: read header TSTART/TSTOP ONLY, never flux or QUALITY!
            s0, s1 = lightcurves.time_span(fpath)
            cov = {
                "sector": sec,
                "start_btjd": round(s0, 5),
                "stop_btjd": round(s1, 5),
                "gaps": [],
                "flagged_intervals": [],
                "role": "later",
                "has_light_curve": True,
                "reductions": [o.get("reduction", "")],
                "span_source": "fits_header_held_back",
                "excluded_reason": "",
            }
            if sec not in later_by_sec:
                later_by_sec[sec] = cov
            else:
                later_by_sec[sec]["start_btjd"] = min(later_by_sec[sec]["start_btjd"], cov["start_btjd"])
                later_by_sec[sec]["stop_btjd"] = max(later_by_sec[sec]["stop_btjd"], cov["stop_btjd"])
                if o.get("reduction") and o.get("reduction") not in later_by_sec[sec]["reductions"]:
                    later_by_sec[sec]["reductions"].append(o.get("reduction"))

    existing = [existing_by_sec[s] for s in sorted(existing_by_sec)]
    later = [later_by_sec[s] for s in sorted(later_by_sec)]
    return {
        "status": "found" if (existing or later) else "empty",
        "detail": f"{len(existing)} opened sector(s) with quality/gap profiles, {len(later)} held-back later sector(s) (header spans only).",
        "discovery_max_sector": discovery_max_sector,
        "sectors": sorted(existing + later, key=lambda s: s["sector"]),
        "existing": existing,
        "later": later,
    }


def evaluate_orbits(
    first_dip_btjd: float,
    second_dip_btjd: float,
    *,
    min_period_days: float = 1.0,
    max_period_days: float = 0.0,
    duration_hours: float = 4.0,
    existing_coverage: list[dict] | None = None,
    later_coverage: list[dict] | None = None,
    known_dip_tolerance_days: float = 0.5,
) -> dict:
    """Evaluate every orbit allowed by two dips against existing coverage (to remove ruled-out orbits)
    and optional later coverage (to distinguish `possible` vs `untestable`)."""
    if not (math.isfinite(first_dip_btjd) and math.isfinite(second_dip_btjd) and second_dip_btjd > first_dip_btjd):
        raise ValueError("Provide finite dip times with second_dip_btjd > first_dip_btjd.")
    if not math.isfinite(min_period_days) or min_period_days < 0.1:
        raise ValueError("min_period_days must be finite and at least 0.1 days.")
    gap = second_dip_btjd - first_dip_btjd
    if int(gap / min_period_days) > 10_000:
        raise ValueError("Too many candidate orbits (> 10,000); increase min_period_days.")
    raw_orbits = lightcurves.orbits(first_dip_btjd, second_dip_btjd, min_period_days, max_period_days)
    existing = list(existing_coverage or [])
    later = list(later_coverage) if later_coverage is not None else None

    evaluated: list[dict] = []
    for orb in raw_orbits:
        cycles = int(orb["cycles"])
        period = float(orb["period_days"])

        ruled_out_by: list[dict] = []
        gap_hits: list[dict] = []
        for span in existing:
            s0, s1 = float(span["start_btjd"]), float(span["stop_btjd"])
            for t_pred in lightcurves.windows_in(first_dip_btjd, second_dip_btjd, cycles, s0, s1):
                if abs(t_pred - first_dip_btjd) <= known_dip_tolerance_days or abs(t_pred - second_dip_btjd) <= known_dip_tolerance_days:
                    continue
                kind, reason = window_coverage_status(t_pred, duration_hours, span)
                if kind == "clean":
                    ruled_out_by.append({
                        "sector": span.get("sector"),
                        "time_btjd": round(t_pred, 5),
                        "reason": f"Predicted dip at BTJD {t_pred:.3f} fell inside clean existing coverage in S{span.get('sector')}",
                    })
                else:
                    gap_hits.append({
                        "sector": span.get("sector"),
                        "time_btjd": round(t_pred, 5),
                        "gap_kind": kind,
                        "reason": reason,
                    })

        later_windows: list[dict] = []
        if later is not None:
            for span in later:
                s0, s1 = float(span["start_btjd"]), float(span["stop_btjd"])
                for t_pred in lightcurves.windows_in(first_dip_btjd, second_dip_btjd, cycles, s0, s1):
                    kind, reason = window_coverage_status(t_pred, duration_hours, span)
                    has_lc = span.get("has_light_curve", True)
                    testable = (kind == "clean") and bool(has_lc)
                    later_windows.append({
                        "sector": span.get("sector"),
                        "time_btjd": round(t_pred, 5),
                        "coverage": kind,
                        "has_light_curve": has_lc,
                        "testable": testable,
                        "reason": reason or ("" if has_lc else span.get("excluded_reason", "No SPOC/QLP light curve")),
                    })

        if ruled_out_by:
            status = "ruled_out"
            first_hit = ruled_out_by[0]
            summary = f"Ruled out by S{first_hit['sector']} at BTJD {first_hit['time_btjd']:.3f} ({len(ruled_out_by)} clean hit(s))."
        elif later is not None:
            testable_wins = [w for w in later_windows if w["testable"]]
            if testable_wins:
                status = "possible"
                secs = sorted({w["sector"] for w in testable_wins})
                summary = f"Still possible; testable in later sector(s) {secs}."
            else:
                status = "untestable"
                if later_windows:
                    summary = f"Survives existing coverage, but all {len(later_windows)} later window(s) fall in gaps, flagged data, or FFI-only sectors."
                else:
                    summary = "Survives existing coverage, but no predicted dip falls in any available later sector."
        else:
            if not existing:
                status = "possible"
                summary = "No coverage provided; orbit remains possible."
            elif gap_hits:
                status = "possible"
                summary = f"Survives existing coverage ({len(gap_hits)} predicted dip(s) fell in gaps/flagged data)."
            else:
                status = "possible"
                summary = "Survives existing coverage (no intermediate dip fell in observed sectors)."

        evaluated.append({
            "cycles": cycles,
            "period_days": round(period, 6),
            "status": status,
            "survives_existing": not bool(ruled_out_by),
            "ruled_out_by": ruled_out_by,
            "gap_hits": gap_hits,
            "later_windows": later_windows,
            "testable_sectors": sorted({w["sector"] for w in later_windows if w["testable"]}),
            "reason": summary,
        })

    possible = [o for o in evaluated if o["status"] == "possible"]
    ruled_out = [o for o in evaluated if o["status"] == "ruled_out"]
    untestable = [o for o in evaluated if o["status"] == "untestable"]
    surviving = [o for o in evaluated if o["survives_existing"]]

    return {
        "orbits": evaluated,
        "count": len(evaluated),
        "gap_days": round(gap, 5),
        "possible_count": len(possible),
        "ruled_out_count": len(ruled_out),
        "untestable_count": len(untestable),
        "surviving_count": len(surviving),
        "possible_orbits": possible,
        "untestable_orbits": untestable,
        "ruled_out_orbits": ruled_out,
    }


def sector_orbit_plan(
    first_dip_btjd: float,
    second_dip_btjd: float,
    *,
    min_period_days: float = 1.0,
    max_period_days: float = 0.0,
    duration_hours: float = 4.0,
    existing_coverage: list[dict] | None = None,
    later_coverage: list[dict] | None = None,
) -> dict:
    """For every later sector (including 61–69), report which surviving orbits it tests, whether each
    predicted window falls in a data gap or quality-flagged data, and why any sector is excluded."""
    ev = evaluate_orbits(
        first_dip_btjd,
        second_dip_btjd,
        min_period_days=min_period_days,
        max_period_days=max_period_days,
        duration_hours=duration_hours,
        existing_coverage=existing_coverage,
        later_coverage=later_coverage or [],
    )
    surviving = [o for o in ev["orbits"] if o["survives_existing"]]
    later_list = sorted(later_coverage or [], key=lambda s: int(s.get("sector") or 0))

    sector_rows: list[dict] = []
    testable_orbit_cycles: set[int] = set()
    for span in later_list:
        sec = int(span.get("sector") or 0)
        s0, s1 = float(span["start_btjd"]), float(span["stop_btjd"])
        has_lc = bool(span.get("has_light_curve", True))
        quality_checked = bool(span.get("source") == "fits_opened" or span.get("gaps") or span.get("flagged_intervals"))

        windows: list[dict] = []
        tested: list[dict] = []
        blocked: list[dict] = []
        for orb in surviving:
            cycles = orb["cycles"]
            period = orb["period_days"]
            for t_pred in lightcurves.windows_in(first_dip_btjd, second_dip_btjd, cycles, s0, s1):
                kind, reason = window_coverage_status(t_pred, duration_hours, span)
                testable = (kind == "clean") and has_lc
                win = {
                    "cycles": cycles,
                    "period_days": period,
                    "predicted_btjd": round(t_pred, 5),
                    "window_status": kind,
                    "testable": testable,
                    "note": reason or (
                        "" if has_lc else (span.get("excluded_reason") or "No SPOC/QLP light curve")
                    ),
                }
                windows.append(win)
                if testable:
                    tested.append(win)
                    testable_orbit_cycles.add(cycles)
                else:
                    blocked.append(win)

        if not has_lc:
            included = False
            excluded_reason = span.get("excluded_reason") or "No SPOC/QLP light curve published on MAST (FFI pixels may still be available via TESScut)."
        elif not windows:
            included = False
            excluded_reason = "No surviving orbit predicts a dip during this sector's time span."
        elif not tested:
            included = False
            excluded_reason = f"All {len(blocked)} predicted window(s) fall in a data gap or quality-flagged cadences."
        else:
            included = True
            excluded_reason = ""

        sector_rows.append({
            "sector": sec,
            "start_btjd": round(s0, 4),
            "stop_btjd": round(s1, 4),
            "reductions": list(span.get("reductions") or []),
            "has_light_curve": has_lc,
            "quality_flags_checked": quality_checked,
            "quality_note": "" if quality_checked else "Quality flags not inspected yet (held-back or archive span only).",
            "included": included,
            "excluded_reason": excluded_reason,
            "orbits_tested_count": len({w["cycles"] for w in tested}),
            "orbits_tested": tested,
            "orbits_blocked_count": len({w["cycles"] for w in blocked}),
            "orbits_blocked": blocked,
            "windows": windows,
        })

    m_possible = len(surviving)
    n_rule_out = len(testable_orbit_cycles)
    reveal_worth = f"Flat data at the predicted times would rule out {n_rule_out} of {m_possible} possible orbit{'' if m_possible == 1 else 's'}."

    return {
        "gap_days": ev["gap_days"],
        "total_orbits": ev["count"],
        "ruled_out_count": ev["ruled_out_count"],
        "surviving_orbits_count": m_possible,
        "testable_orbits_count": n_rule_out,
        "untestable_orbits_count": m_possible - n_rule_out,
        "reveal_worth": reveal_worth,
        "later_sectors_count": len(sector_rows),
        "included_sectors_count": sum(1 for r in sector_rows if r["included"]),
        "excluded_sectors_count": sum(1 for r in sector_rows if not r["included"]),
        "includes_cycle5_61_69": any(61 <= r["sector"] <= 69 for r in sector_rows),
        "sectors": sector_rows,
        "surviving_orbits": surviving,
    }


def orbit_timeline(
    first_dip_btjd: float,
    second_dip_btjd: float,
    *,
    min_period_days: float = 10.0,
    max_period_days: float = 0.0,
    duration_hours: float = 4.0,
    existing_coverage: list[dict] | None = None,
    later_coverage: list[dict] | None = None,
    opened_sectors: set[int] | None = None,
    max_orbits: int = 24,
) -> dict:
    """Structured data for the interactive Orbit Timeline view:
    one row per orbit, dots for predicted dips, shaded TESS watching bands, and three colours
    (`ruled_out`, `testable_now`, `not_testable_yet`). Clicking a dot opens its light curve only
    when `openable` is True (respecting predict-then-reveal for held-back sectors)."""
    ev = evaluate_orbits(
        first_dip_btjd,
        second_dip_btjd,
        min_period_days=min_period_days,
        max_period_days=max_period_days,
        duration_hours=duration_hours,
        existing_coverage=existing_coverage,
        later_coverage=later_coverage or [],
    )

    all_sectors: list[dict] = []
    for s in existing_coverage or []:
        all_sectors.append({
            "sector": int(s["sector"]),
            "start_btjd": round(float(s["start_btjd"]), 3),
            "stop_btjd": round(float(s["stop_btjd"]), 3),
            "role": "existing",
            "has_light_curve": bool(s.get("has_light_curve", True)),
        })
    for s in later_coverage or []:
        all_sectors.append({
            "sector": int(s["sector"]),
            "start_btjd": round(float(s["start_btjd"]), 3),
            "stop_btjd": round(float(s["stop_btjd"]), 3),
            "role": "later",
            "has_light_curve": bool(s.get("has_light_curve", True)),
        })
    all_sectors.sort(key=lambda x: x["start_btjd"])

    t_min = min([first_dip_btjd - 20.0] + [s["start_btjd"] for s in all_sectors])
    t_max = max([second_dip_btjd + 60.0] + [s["stop_btjd"] for s in all_sectors])
    # Extend timeline slightly into future TESS window (~200 d beyond last observed sector) for "will be watching" context.
    t_end = t_max + 120.0

    opened = set(opened_sectors or ())
    if not opened:
        # Discovery dip sectors are always openable
        for s in all_sectors:
            if s["role"] == "existing" and (
                s["start_btjd"] <= first_dip_btjd <= s["stop_btjd"]
                or s["start_btjd"] <= second_dip_btjd <= s["stop_btjd"]
            ):
                opened.add(s["sector"])

    status_rank = {"possible": 0, "untestable": 1, "ruled_out": 2}
    ordered = sorted(ev["orbits"], key=lambda o: (status_rank.get(o["status"], 9), o["cycles"]))

    def _find_sector(t: float) -> dict | None:
        for s in all_sectors:
            if s["start_btjd"] <= t <= s["stop_btjd"]:
                return s
        return None

    rows: list[dict] = []
    for orb in ordered[:max_orbits]:
        cycles = int(orb["cycles"])
        period = float(orb["period_days"])
        row_state = {
            "possible": "testable_now",
            "untestable": "not_testable_yet",
            "ruled_out": "ruled_out",
        }[orb["status"]]
        ruled_times = {round(h["time_btjd"], 2) for h in orb.get("ruled_out_by") or []}
        later_by_time = {round(w["time_btjd"], 2): w for w in orb.get("later_windows") or []}

        dots: list[dict] = []
        for t_pred in lightcurves.windows_in(first_dip_btjd, second_dip_btjd, cycles, t_min, t_end):
            is_known = abs(t_pred - first_dip_btjd) <= 0.5 or abs(t_pred - second_dip_btjd) <= 0.5
            sec_obj = _find_sector(t_pred)
            sec_num = sec_obj["sector"] if sec_obj else None
            t_key = round(t_pred, 2)
            if is_known:
                dot_state = "known_dip"
                openable = True
            elif t_key in ruled_times:
                dot_state = "ruled_out"
                openable = sec_num in opened
            elif t_key in later_by_time:
                lw = later_by_time[t_key]
                dot_state = "testable_now" if lw["testable"] else "not_testable_yet"
                openable = sec_num in opened
            else:
                dot_state = "not_testable_yet"
                openable = False
            dots.append({
                "time_btjd": round(t_pred, 5),
                "sector": sec_num,
                "state": dot_state,
                "openable": openable,
            })

        rows.append({
            "cycles": cycles,
            "period_days": period,
            "state": row_state,
            "reason": orb["reason"],
            "testable_sectors": orb["testable_sectors"],
            "dots": dots,
        })

    return {
        "time_range_btjd": [round(t_min, 2), round(t_end, 2)],
        "known_dips_btjd": [round(first_dip_btjd, 5), round(second_dip_btjd, 5)],
        "sectors": all_sectors,
        "counts": {
            "total": ev["count"],
            "testable_now": ev["possible_count"],
            "not_testable_yet": ev["untestable_count"],
            "ruled_out": ev["ruled_out_count"],
        },
        "rows": rows,
    }

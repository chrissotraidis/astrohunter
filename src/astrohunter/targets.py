"""Where to look: published lists a search can start from.

The first is Hawthorn et al. 2024's 85 TESS duotransit candidates: stars that dipped once, then again about two
years later, so many orbits fit. Each later TESS sector is a chance to test one of them with a saved prediction.
"""

from __future__ import annotations

import csv
import functools
import io
from pathlib import Path

from . import lightcurves

DUOTRANSITS = Path(__file__).with_name("catalogues") / "hawthorn2024_duotransits.csv"
SOURCE = "Hawthorn et al. 2024, MNRAS (arXiv:2310.17268), Table A2"


@functools.lru_cache(maxsize=1)
def _duotransits_cached() -> tuple[dict, ...]:
    text = "".join(line for line in DUOTRANSITS.read_text(encoding="utf-8").splitlines(keepends=True) if not line.startswith("#"))
    rows = []
    for r in csv.DictReader(io.StringIO(text)):
        rows.append({"tic": r["tic"], "dips_btjd": [float(r["t1_btjd"]), float(r["t2_btjd"])],
                     "sectors": [int(r["sector1"]), int(r["sector2"])], "depth_ppt": float(r["depth1_ppt"]),
                     "duration_hours": float(r["duration_hours"]),
                     "later_sectors": [int(s) for s in r["later_sectors"].split()], "known_planet_host": r["known_planet_host"] == "True"})
    return tuple(rows)


@functools.lru_cache(maxsize=1)
def _duotransits_by_tic() -> dict[str, dict]:
    return {r["tic"]: r for r in _duotransits_cached()}


def duotransits() -> list[dict]:
    return [
        {
            **r,
            "dips_btjd": list(r["dips_btjd"]),
            "sectors": list(r["sectors"]),
            "later_sectors": list(r["later_sectors"]),
        }
        for r in _duotransits_cached()
    ]


def duotransit_raw(tic: str) -> dict | None:
    """Lightweight Hawthorn 2024 duotransit lookup without running full orbit evaluation."""
    clean = str(tic).removeprefix("TIC").strip()
    row = _duotransits_by_tic().get(clean)
    if row is None:
        return None
    return {
        **row,
        "dips_btjd": list(row["dips_btjd"]),
        "sectors": list(row["sectors"]),
        "later_sectors": list(row["later_sectors"]),
    }


def reveal_worth_summary(
    row: dict,
    *,
    existing_coverage: list[dict] | None = None,
    later_coverage: list[dict] | None = None,
    min_period_days: float = 10.0,
) -> dict:
    """Compute how many surviving possible orbits M remain and how many N later sectors can test."""
    from . import orbits

    if existing_coverage is None:
        existing_coverage = [
            {
                "sector": sec,
                "start_btjd": orbits.sector_span(sec)[0],
                "stop_btjd": orbits.sector_span(sec)[1],
                "role": "existing",
                "has_light_curve": True,
            }
            for sec in (row.get("sectors") or [])
            if 1 <= int(sec) <= 200
        ]
    if later_coverage is None:
        later_coverage = [
            {
                "sector": sec,
                "start_btjd": orbits.sector_span(sec)[0],
                "stop_btjd": orbits.sector_span(sec)[1],
                "role": "later",
                "has_light_curve": True,
            }
            for sec in (row.get("later_sectors") or [])
            if 1 <= int(sec) <= 200
        ]

    plan = orbits.sector_orbit_plan(
        row["dips_btjd"][0],
        row["dips_btjd"][1],
        min_period_days=min_period_days,
        duration_hours=row.get("duration_hours", 4.0),
        existing_coverage=existing_coverage,
        later_coverage=later_coverage,
    )
    m_possible = plan["surviving_orbits_count"]
    n_testable = plan["testable_orbits_count"]
    worth = f"Flat data at the predicted times would rule out {n_testable} of {m_possible} possible orbit{'' if m_possible == 1 else 's'}."
    return {
        "possible_orbits_count": m_possible,
        "testable_orbits_count": n_testable,
        "ruled_out_orbits_count": plan["ruled_out_count"],
        "testable_sectors": [s["sector"] for s in plan["sectors"] if s["included"]],
        "reveal_worth": worth,
    }


def duotransit(tic: str) -> dict | None:
    from . import dossier
    row = duotransit_raw(tic)
    if row is None:
        return None
    worth = reveal_worth_summary(row)
    out = {**row, **worth}
    out["what_youd_contribute"] = dossier.contribution_line(None, out)
    return out


def _enrich_suggestion(item: dict) -> dict:
    """Enrich one two-dip suggestion with live MAST coverage (incl. S61–S69) and Item 3/5 dossier & spoiler info."""
    import concurrent.futures
    from . import dossier, orbits

    tic = item["tic"]
    out = dict(item)

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        f_cov = pool.submit(orbits.fetch_star_coverage, tic)
        f_known = pool.submit(dossier.whats_known, f"TIC {tic}", apply_spoiler_guard=True)
        try:
            cov = f_cov.result()
        except Exception:
            cov = {"status": "failed"}
        try:
            known = f_known.result()
        except Exception:
            known = {"status": "failed"}

    if cov.get("status") == "found":
        worth = reveal_worth_summary(
            item,
            existing_coverage=cov["existing"],
            later_coverage=cov["later"],
        )
        out.update(worth)
        out["all_later_sectors"] = [s["sector"] for s in cov["later"]]
        out["existing_sectors_count"] = len(cov["existing"])
        out["coverage_source"] = "mast_live"

    if known.get("status") == "found":
        cks = known.get("checks") or {}
        dv = cks.get("dv_reports") or {}
        sg = known.get("spoiler_guard") or {}
        pipeline_done = dv.get("status") == "matched"
        spoiler_held = int(sg.get("held_count") or 0)
        spoiler_risk = "high" if spoiler_held > 0 else ("low" if known["counts"].get("could_not_check", 0) == 0 else "unknown")
        out.update({
            "archives_checked": True,
            "known_checked": known.get("checked"),
            "known_counts": known.get("counts"),
            "known_statuses": known.get("statuses"),
            "pipeline_search_done": pipeline_done,
            "pipeline_sectors_searched": list(dv.get("sectors_searched") or []),
            "spoiler_risk": spoiler_risk,
            "spoiler_held_count": spoiler_held,
            "spoiler_warnings": list(sg.get("warnings") or []),
            "gaia_neighbours_42arcsec": (known.get("counts") or {}).get("gaia_neighbours_42arcsec"),
            "what_youd_contribute": dossier.contribution_line(known, out),
        })
    else:
        out.update({
            "archives_checked": False,
            "known_checked": known.get("checked"),
            "known_counts": None,
            "known_statuses": None,
            "pipeline_search_done": None,
            "pipeline_sectors_searched": [],
            "spoiler_risk": "unknown",
            "spoiler_held_count": 0,
            "spoiler_warnings": [],
            "what_youd_contribute": dossier.contribution_line(None, out),
        })
    return out


def two_dip_targets(
    count: int = 3,
    skip: list[str] | None = None,
    *,
    check_archives: bool = False,
    tics: list[str] | None = None,
) -> list[dict]:
    """Candidates ranked by surviving possible orbits that can still be tested in later TESS sectors.
    When `check_archives=True`, enriches candidates with live MAST coverage (including S61–S69),
    Item 3 archive counts, pipeline DV search flags, and Item 5 spoiler risk before final ranking."""
    import concurrent.futures

    skip_set = {str(s).removeprefix("TIC").strip() for s in (skip or []) if str(s).strip()}
    wanted_tics = [str(s).removeprefix("TIC").strip() for s in (tics or []) if str(s).strip()]

    all_rows = duotransits()
    if wanted_tics:
        by_tic = {r["tic"]: r for r in all_rows}
        usable = [by_tic[t] for t in wanted_tics if t in by_tic and t not in skip_set]
    else:
        usable = [r for r in all_rows if r["later_sectors"] and r["tic"] not in skip_set]

    from . import dossier, null_index
    local_idx = null_index.rebuild_local_index(write_file=False)
    local_by_tic = local_idx.get("by_tic") or {}

    base: list[dict] = []
    for r in usable:
        orbits_list = lightcurves.orbits(*r["dips_btjd"], min_period_days=10)
        worth = reveal_worth_summary(r)
        local_rec = local_by_tic.get(r["tic"])
        entry = {
            **r,
            **worth,
            "name": f"TIC {r['tic']}",
            "gap_days": round(r["dips_btjd"][1] - r["dips_btjd"][0], 3),
            "orbits_of_10_days_or_more": len(orbits_list),
            "longest_period_days": round(orbits_list[0]["period_days"], 3),
            "source": SOURCE,
            "archives_checked": False,
            "known_counts": None,
            "known_statuses": None,
            "pipeline_search_done": None,
            "pipeline_sectors_searched": [],
            "spoiler_risk": "unknown",
            "spoiler_held_count": 0,
            "spoiler_warnings": [],
            "local_tested": bool(local_rec),
            "local_tested_orbits": list(local_rec.get("tested_orbits") or []) if local_rec else [],
            "local_null_summary": local_rec.get("summary", "") if local_rec else "",
        }
        entry["what_youd_contribute"] = dossier.contribution_line(None, entry)
        base.append(entry)

    base.sort(key=lambda r: (
        r["known_planet_host"],
        -r["testable_orbits_count"],
        -len(r["testable_sectors"]),
        -len(r["later_sectors"]),
        r["tic"],
    ))

    if not check_archives:
        return base[:count]

    # Enrich top pool concurrently (cap live network fan-out to keep suggestions fast)
    pool_size = len(base) if wanted_tics else min(len(base), max(count + 2, min(count, 8)), 8)
    head = base[:pool_size]
    tail = base[pool_size:]

    enriched: list[dict] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(4, max(1, len(head)))) as pool:
        futs = [pool.submit(_enrich_suggestion, item) for item in head]
        for fut in futs:
            enriched.append(fut.result())

    def _live_rank(r: dict) -> tuple:
        has_testable = r.get("testable_orbits_count", 0) > 0
        pipe_done = bool(r.get("pipeline_search_done"))
        high_spoiler = r.get("spoiler_risk") == "high"
        return (
            r["known_planet_host"],
            not has_testable,
            -r.get("testable_orbits_count", 0),
            pipe_done,
            high_spoiler,
            -len(r.get("testable_sectors") or []),
            r["tic"],
        )

    enriched.sort(key=_live_rank)
    combined = enriched + tail
    return combined[: len(wanted_tics) if wanted_tics else count]

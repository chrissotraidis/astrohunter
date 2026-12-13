"""Where to look: published lists a search can start from.

The first is Hawthorn et al. 2024's 85 TESS duotransit candidates: stars that dipped once, then again about two
years later, so many orbits fit. Each later TESS sector is a chance to test one of them with a saved prediction.
"""

from __future__ import annotations

import csv
import io
from pathlib import Path

from . import lightcurves

DUOTRANSITS = Path(__file__).with_name("catalogues") / "hawthorn2024_duotransits.csv"
SOURCE = "Hawthorn et al. 2024, MNRAS (arXiv:2310.17268), Table A2"


def duotransits() -> list[dict]:
    text = "".join(line for line in DUOTRANSITS.read_text(encoding="utf-8").splitlines(keepends=True) if not line.startswith("#"))
    rows = []
    for r in csv.DictReader(io.StringIO(text)):
        rows.append({"tic": r["tic"], "dips_btjd": [float(r["t1_btjd"]), float(r["t2_btjd"])],
                     "sectors": [int(r["sector1"]), int(r["sector2"])], "depth_ppt": float(r["depth1_ppt"]),
                     "duration_hours": float(r["duration_hours"]),
                     "later_sectors": [int(s) for s in r["later_sectors"].split()], "known_planet_host": r["known_planet_host"] == "True"})
    return rows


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
    row = next((r for r in duotransits() if r["tic"] == str(tic).removeprefix("TIC").strip()), None)
    if row is None:
        return None
    return {**row, **reveal_worth_summary(row)}


def two_dip_targets(count: int = 3, skip: list[str] | None = None) -> list[dict]:
    """Candidates whose later TESS sectors can test an orbit: most later sectors first, known planet hosts last."""
    skip = {str(s) for s in (skip or [])}
    usable = [r for r in duotransits() if r["later_sectors"] and r["tic"] not in skip]
    usable.sort(key=lambda r: (r["known_planet_host"], -len(r["later_sectors"]), r["tic"]))
    out = []
    for r in usable[:count]:
        orbits_list = lightcurves.orbits(*r["dips_btjd"], min_period_days=10)
        worth = reveal_worth_summary(r)
        out.append({
            **r,
            **worth,
            "name": f"TIC {r['tic']}",
            "gap_days": round(r["dips_btjd"][1] - r["dips_btjd"][0], 3),
            "orbits_of_10_days_or_more": len(orbits_list),
            "longest_period_days": round(orbits_list[0]["period_days"], 3),
            "source": SOURCE,
        })
    return out

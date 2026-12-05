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


def duotransit(tic: str) -> dict | None:
    return next((r for r in duotransits() if r["tic"] == str(tic).removeprefix("TIC").strip()), None)


def two_dip_targets(count: int = 3, skip: list[str] | None = None) -> list[dict]:
    """Candidates whose later TESS sectors can test an orbit: most later sectors first, known planet hosts last."""
    skip = {str(s) for s in (skip or [])}
    usable = [r for r in duotransits() if r["later_sectors"] and r["tic"] not in skip]
    usable.sort(key=lambda r: (r["known_planet_host"], -len(r["later_sectors"]), r["tic"]))
    out = []
    for r in usable[:count]:
        orbits = lightcurves.orbits(*r["dips_btjd"], min_period_days=10)
        out.append({**r, "name": f"TIC {r['tic']}", "gap_days": round(r["dips_btjd"][1] - r["dips_btjd"][0], 3),
                    "orbits_of_10_days_or_more": len(orbits), "longest_period_days": round(orbits[0]["period_days"], 3),
                    "source": SOURCE})
    return out

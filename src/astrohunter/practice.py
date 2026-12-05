"""Practice: real TESS windows, some with a dip added, to answer before being told.

Each practice set takes five quiet windows of the scorecard's real TESS light curve and adds a box-shaped dip to some
of them, at depths from easy to hard. The app is given only the points to draw. After a person answers dip or no dip,
the tool says what was added and what the code measured there, and keeps the answer in the person's history, so their
score can be followed over time. Nothing here touches a project's case record.
"""

from __future__ import annotations

import datetime as dt
import json
import random

from . import case, lightcurves, scorecard
from .sources import cache_dir

DEPTHS_PPM = (0, 0, 800, 1500, 3000, 6000)
HOURS = scorecard.WINDOW_HOURS


def _folder():
    folder = cache_dir() / "practice"
    folder.mkdir(parents=True, exist_ok=True)
    return folder


def _history_file():
    return _folder() / "history.json"


def history() -> list[dict]:
    f = _history_file()
    return json.loads(f.read_text()) if f.exists() else []


def _write(f, data) -> None:
    """Write through a temporary file and a rename, so a reader never sees half a file."""
    temporary = f.with_suffix(".tmp")
    temporary.write_text(json.dumps(data, indent=1))
    temporary.replace(f)


def new_set(count: int = 5) -> dict:
    """A new practice set: count windows to draw, without what was added to them."""
    base, spec = scorecard._injection_base()
    set_id = dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    pick = random.Random(set_id)
    start, stop = lightcurves.time_span(base)
    cases, secrets = [], {}
    for i in range(count):
        near = pick.uniform(start + 1.5, stop - 2.5)
        center = scorecard._quiet_window(base, spec, near)
        ppm = pick.choice(DEPTHS_PPM)
        path = scorecard._inject(base, ppm, center, HOURS) if ppm else base
        cid = f"P{i + 1}"
        cases.append({"id": cid, "points": lightcurves.points(path, spec["flux_field"], center), "duration_hours": HOURS})
        secrets[cid] = {"ppm": ppm, "center": round(center, 5), "path": str(path), "flux_field": spec["flux_field"]}
    _write(_folder() / f"{set_id}.json", {"set": set_id, "secrets": secrets, "answers": {}})
    return {"set": set_id, "cases": cases, "source": f"TESS sector {spec['sector']} SPOC light curve, the scorecard's injection star"}


def answer(set_id: str, case_id: str, saw_dip: bool, by: str) -> dict:
    """Score one answer: what was added, what the code measured, and whether the person was right. Kept in history."""
    f = _folder() / f"{set_id}.json"
    kept = json.loads(f.read_text())
    secret = kept["secrets"][case_id]
    rows = lightcurves.measure(secret["path"], secret["flux_field"], [secret["center"]], HOURS)
    state = case.window_states([{**r, "sector": "practice", "reduction": "SPOC"} for r in rows])[0]
    centre = next(r for r in rows if r["offset_hours"] == 0)
    truth = secret["ppm"] > 0
    result = {"set": set_id, "case": case_id, "saw_dip": saw_dip, "injected_ppm": secret["ppm"], "right": saw_dip == truth,
              "measured_ppt": centre["depth_ppt"], "noise_ppt": centre["noise_ppt"], "code_says": state["words"],
              "by": by, "answered": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")}
    kept["answers"][case_id] = result
    _write(f, kept)
    listed = [h for h in history() if not (h["set"] == set_id and h["case"] == case_id)] + [result]
    _write(_history_file(), listed)
    return result


def scorecard_over_time() -> dict:
    """A person's practice answers, set by set, and right answers by depth, easiest last."""
    listed = history()
    sets: dict[str, list[dict]] = {}
    for h in listed:
        sets.setdefault(h["set"], []).append(h)
    by_set = [{"set": s, "right": sum(h["right"] for h in rows), "answered": len(rows)} for s, rows in sorted(sets.items())]
    by_depth = {}
    for h in listed:
        row = by_depth.setdefault(h["injected_ppm"], {"ppm": h["injected_ppm"], "right": 0, "answered": 0})
        row["right"] += h["right"]
        row["answered"] += 1
    return {"sets": by_set, "by_depth": sorted(by_depth.values(), key=lambda r: r["ppm"]),
            "right": sum(h["right"] for h in listed), "answered": len(listed)}


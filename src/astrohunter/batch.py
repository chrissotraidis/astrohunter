"""Many stars at once: a screen of two-dip stars that uses no model.

For each star from Hawthorn et al. 2024's list, the screen makes the star's project, lists its TESS light curves,
fetches up to four later sectors held back, and saves one prediction before any flux is read: of the orbits of 10 days
or more that the two dips allow, the one that puts the most windows in those files, by their headers alone (ties go to
the longer orbit). Then it reveals the prediction and measures every window by code, as a person's reveal does.

Stars are ranked by the mean of what their windows showed: both reductions dim counts 2, one dims 1, reductions that
disagree half, no dip −1 and too little data nothing. A mean, so a star is not ranked higher for having more windows.
The ranking only orders the leads; it is not a probability.
"""

from __future__ import annotations

import json
from pathlib import Path

from . import case, lightcurves, server, targets
from .project import Project, commit, projects_home
from .system import cache_dir

WEIGHTS = {"both_dim": 2.0, "dims": 1.0, "disagree": 0.5, "within_noise": 0.0, "no_dip": -1.0, "too_little_data": 0.0}
LATER_SECTORS = 4
SAVED_BY_NOTE = ("Batch screen: of the orbits of 10 days or more, the one with the most predicted windows in the later "
                 "files, chosen from their headers before any flux was read.")


def _latest() -> "Path":
    return cache_dir() / "batch-latest.json"


def latest() -> dict:
    """The last batch, as it was kept, star by star."""
    f = _latest()
    return json.loads(f.read_text()) if f.exists() else {"stars": []}


def start(tics: list[str]) -> dict:
    """Begin a new batch for these stars, up to 24, forgetting the last one."""
    tics = [str(t).removeprefix("TIC").strip() for t in tics if str(t).strip()][:24]
    unknown = [t for t in tics if targets.duotransit(t) is None]
    if unknown:
        raise ValueError(f"Not in Hawthorn et al. 2024's list: TIC {', TIC '.join(unknown)}.")
    batch = {"tics": tics, "stars": []}
    _latest().parent.mkdir(parents=True, exist_ok=True)
    _latest().write_text(json.dumps(batch, indent=1))
    return batch


def _best_orbit(p: Project, spec: dict) -> tuple[int, int]:
    """The cycles of the orbit with the most windows in the held-back files, from their start and stop times only."""
    spans = [lightcurves.time_span(server._archive_file(p, o)) for o in case.observations(p) if o["held_back"]]
    best = (0, 0)
    for orbit in lightcurves.orbits(*spec["dips_btjd"], min_period_days=10):
        count = sum(len(lightcurves.windows_in(*spec["dips_btjd"], orbit["cycles"], *span)) for span in spans)
        if count > best[0]:
            best = (count, orbit["cycles"])
    return best


def screen_star(tic: str, by: str) -> dict:
    """Screen one star and keep its row in the latest batch. A star whose project already holds a revealed batch
    prediction is read back as it is."""
    spec = targets.duotransit(tic)
    if spec is None:
        raise ValueError(f"TIC {tic} is not in Hawthorn et al. 2024's list.")
    root = projects_home() / f"tic-{spec['tic']}"
    row = {"tic": spec["tic"], "name": f"TIC {spec['tic']}", "project": str(root)}
    try:
        row.update(_screen(root, spec, by))
    except (ValueError, OSError) as exc:
        row.update({"status": "could_not_screen", "words": str(exc), "score": None})
    batch = latest()
    batch["stars"] = [s for s in batch.get("stars", []) if s["tic"] != row["tic"]] + [row]
    ranked = sorted([s for s in batch["stars"] if s.get("score") is not None], key=lambda s: (-s["score"], s["tic"]))
    for rank, s in enumerate(ranked, 1):
        s["rank"] = rank
    _latest().write_text(json.dumps(batch, indent=1))
    return row


def _screen(root, spec: dict, by: str) -> dict:
    if root.exists() and any((root / "case" / "reveals").glob("P-*.json")):
        p = Project(str(root)).check()
    else:
        if not root.exists():
            Project.create(root, f"TIC {spec['tic']}", "Do the later TESS sectors show the dips one of its orbits predicts?")
        p = Project(str(root)).check()
        if case.target(p) is None:
            server.set_target(str(root), f"TIC {spec['tic']}")
        listed = server.list_observations(str(root), "tess")
        if listed["status"] != "found":
            raise ValueError(listed["detail"])
        later = sorted(set(spec["later_sectors"]))[:LATER_SECTORS]
        held = [o for o in listed["observations"] if int(o.get("sector", 0)) in later]
        if not held:
            raise ValueError("MAST lists no light curve for its later sectors yet.")
        for o in held:
            if not case.available(p, o["id"]) or o["id"] not in {x["id"] for x in case.observations(p)}:
                server.fetch_observation(str(root), o["id"], held_back=True)
        count, cycles = _best_orbit(p, spec)
        if not count:
            raise ValueError("No orbit of 10 days or more puts a window in the later files.")
        saved = server.save_transit_prediction(str(root), *spec["dips_btjd"], cycles, spec["duration_hours"], by=by,
                                               note=SAVED_BY_NOTE)
        server.reveal_prediction(str(root), saved["id"], by=by)
    reveal = case.reveals(p)[-1]
    saved = case.prediction(p, reveal["prediction"])
    if (p.path("case", "windows", saved["id"]) / f"{saved['windows'][0]['observation_ids'][0]}.json").exists():
        # Revealed before each window had a file of its own: draw them again, and keep that in the project's history.
        server.draw_windows(p, saved)
        commit(p.root, f"Light curves around each window of {saved['id']}, one file per window")
    windows = reveal.get("windows") or case.save_window_states(p, reveal["prediction"])
    score = round(sum(WEIGHTS.get(w["state"], 0) for w in windows) / max(len(windows), 1), 3)
    return {"status": "screened", "prediction": reveal["prediction"], "period_days": round(saved["basis"]["period_days"], 4),
            "cycles": saved["basis"]["cycles"], "depth_ppt": spec["depth_ppt"], "duration_hours": spec["duration_hours"],
            "windows": [{"sector": w["sector"], "center": w["center"], "state": w["state"], "words": w["words"]} for w in windows],
            "score": score}


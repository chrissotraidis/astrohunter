"""The scorecard: AstroHunter's screen run on cases whose answers are known, so its misses and false promotions can be
counted before it is trusted on stars whose answers are not.

Each case goes through the same steps as a search: the target is found, its observations listed and fetched from the
archives, the window to look at is fixed from a published ephemeris (or from the injection's time) before any
brightness is read, the window is measured, and the checks are run. The screen then says what it would do with the
case, from the measurements and checks alone:

- promoted: something happened in the window and nothing on record explains it, so it goes to a person;
- known: something happened and a catalogue already explains it (a TESS Object of Interest, an eclipsing binary, a
  variable star);
- artefact: something happened, but the spacecraft flagged the window;
- rejected: nothing happened where the prediction said;
- abstained: there is too little data, or no survey covers it, to say.

Only then is each case compared with its answer. The cases: known planets, eclipsing binaries, dips injected at 500,
1,500 and 5,000 ppm, a window with nothing injected, a window on a momentum dump, a position TESS never observed, a
known mover, and a track through a field where nothing moves.
"""

from __future__ import annotations

import datetime as dt
import json
import math
import re
import time
from pathlib import Path

import httpx
import numpy as np
from astropy.io import fits

from . import archives, case, images, lightcurves, skychecks, system
from .project import Project, projects_home

INPUTS = json.loads((Path(__file__).parent / "catalogues" / "scorecard_inputs.json").read_text())
EXOPLANET_TAP = "https://exoplanetarchive.ipac.caltech.edu/TAP/sync"
WINDOW_HOURS = 3.0   # for eclipses and injections, whose length the catalogue does not give

# Known planets: their ephemeris is read from the NASA Exoplanet Archive when the scorecard runs.
PLANETS = [("planet-wasp-126", "WASP-126 b"), ("planet-wasp-62", "WASP-62 b")]
# Eclipsing binaries from the TESS eclipsing binary catalogue (Prša et al. 2022, VizieR J/ApJS/258/16): TIC, BTJD of a
# primary eclipse, period in days.
BINARIES = [("eb-387178621", "387178621", 1548.193069, 8.1871258), ("eb-300560295", "300560295", 1603.567276, 20.5887760)]
INJECTIONS = [("inject-500", 500, 3721.0), ("inject-1500", 1500, 3724.0), ("inject-5000", 5000, 3737.0)]
CONTROL_TIME = 3741.0
UNCOVERED = "248.8398 +9.7227"   # TESS had not observed it by sector 110 (MAST TESScut, 5 December 2026)
WISE_CENTRE = (133.7795, -7.244)

SIGNAL = ("both_dim", "dims", "lands")
NOTHING = ("no_dip", "misses")
CASES = [
    *[{"id": cid, "kind": "Known planet", "about": name, "answer": "signal"} for cid, name in PLANETS],
    *[{"id": cid, "kind": "Eclipsing binary", "about": f"TIC {tic}", "answer": "signal"} for cid, tic, _, _ in BINARIES],
    *[{"id": cid, "kind": "Injected dip", "about": f"{ppm:,} ppm into TIC 1504460", "answer": "signal"} for cid, ppm, _ in INJECTIONS],
    {"id": "control", "kind": "Nothing injected", "about": "TIC 1504460, a quiet window", "answer": "nothing"},
    {"id": "artefact", "kind": "Artefact", "about": "A window on a momentum dump", "answer": "artefact"},
    {"id": "no-coverage", "kind": "Missing coverage", "about": "A position TESS never observed", "answer": "abstain"},
    {"id": "mover", "kind": "Known mover", "about": "WISE 0855-0714 in NEOWISE", "answer": "signal"},
    {"id": "wrong-track", "kind": "No mover", "about": "The field north-west of WISE 0855-0714", "answer": "nothing"},
]


def _cache() -> Path:
    return system.cache_dir() / "scorecard"


def _folder() -> Path:
    return projects_home() / "scorecards"


def screen(state: str, quality_matched: bool, on_record: bool) -> str:
    """What the screen does with a case, from what the window showed and the checks. It never sees the answer."""
    if state in SIGNAL:
        return "artefact" if quality_matched else "known" if on_record else "promoted"
    return "rejected" if state in NOTHING else "abstained"


def verdict(answer: str, outcome: str) -> str:
    """How the screen did on one case: found, missed, false promotion, abstained, or right."""
    if outcome == "abstained":
        # Holding back on a flagged window is what the screen should do with an artefact.
        return "right" if answer in ("abstain", "artefact") else "abstained"
    if answer == "signal":
        return "found" if outcome in ("promoted", "known") else "missed"
    return "false promotion" if outcome == "promoted" else "right"


def _light_curve_window(path: Path, field: str, sector: str, reduction: str, center: float, hours: float) -> dict:
    """Measure one window and say what it showed, as a search's reveal does, with the points to draw it."""
    rows = [{**r, "sector": sector, "reduction": reduction} for r in lightcurves.measure(path, field, [center], hours)]
    states = case.window_states(rows)
    return {"center": round(center, 5), "duration_hours": hours, "state": states[0]["state"] if states else "too_little_data",
            "words": states[0]["words"] if states else case.WINDOW_STATES["too_little_data"],
            "depth_ppt": next((r["depth_ppt"] for r in rows if r["offset_hours"] == 0), None),
            "points": lightcurves.points(path, field, center), "sector": sector, "reduction": reduction}


def _covered(path: Path, field: str, center: float, hours: float) -> bool:
    """Whether a window has cadences across it, from the times alone: no brightness is read."""
    t, _, _ = lightcurves.read(path, field)
    half = hours / 48
    return all(np.count_nonzero(np.abs(t - (center + shift)) < half / 2) >= 5 for shift in (-half, 0, half))


def _first_window(path: Path, field: str, t0: float, period: float, hours: float) -> float | None:
    """The first predicted centre in the file's time span whose window and surroundings have cadences."""
    start, stop = lightcurves.time_span(path)
    n = int(np.ceil((start + 1 - t0) / period))
    while t0 + n * period < stop - 1:
        center = t0 + n * period
        if _covered(path, field, center, hours * 3):
            return center
        n += 1
    return None


def _latest_spoc(tic: str, ra: float, dec: float) -> tuple[dict | None, str]:
    listed = archives.tess_light_curves(tic, ra, dec)
    if listed.get("status") == "failed":
        raise ValueError(listed["detail"])
    spoc = [o for o in listed.get("observations", []) if o["reduction"] == "SPOC"]
    return (spoc[-1] if spoc else None), listed["detail"]


def _on_record(tic: str, ra: float, dec: float) -> tuple[bool, list[dict]]:
    checks = [skychecks.tess_objects_of_interest(tic), skychecks.tess_eclipsing_binaries(tic), skychecks.variable_stars(ra, dec)]
    return any(c["status"] == "matched" for c in checks), checks


def _ephemeris(name: str) -> dict:
    query = f"select tic_id,ra,dec,pl_orbper,pl_tranmid,pl_trandur from pscomppars where pl_name='{name}'"
    r = httpx.get(EXOPLANET_TAP, params={"query": query, "format": "json"}, timeout=60)
    r.raise_for_status()
    row = r.json()[0]
    return {"tic": row["tic_id"].replace("TIC ", ""), "ra": row["ra"], "dec": row["dec"], "period": row["pl_orbper"],
            "t0": row["pl_tranmid"] - 2457000, "hours": row["pl_trandur"]}


def _periodic(tic: str, ra: float, dec: float, t0: float, period: float, hours: float) -> dict:
    """A known planet or binary: the latest SPOC sector, the first predicted window in it, measured and checked."""
    obs, detail = _latest_spoc(tic, ra, dec)
    if obs is None:
        return {"outcome": "abstained", "why": detail}
    got = archives.fetch(obs["url"], _cache(), obs["product"])
    path = Path(got["path"])
    center = _first_window(path, obs["flux_field"], t0, period, hours)
    if center is None:
        return {"outcome": "abstained", "why": f"No predicted window in sector {obs['sector']} has data around it."}
    window = _light_curve_window(path, obs["flux_field"], obs["sector"], "SPOC", center, hours)
    quality = skychecks.quality(path, center, hours)
    known, checks = _on_record(tic, ra, dec)
    return {"outcome": screen(window["state"], quality["status"] == "matched", known), "window": window,
            "checks": [quality, *checks], "observation": {"id": obs["id"], "sha256": got["sha256"]}}


def _injection_base() -> tuple[Path, dict]:
    spec = INPUTS["injection_light_curve"]
    got = archives.fetch(spec["url"], _cache(), spec["file"], expected_sha256=spec["sha256"])
    return Path(got["path"]), spec


def _inject(base: Path, ppm: int, center: float, hours: float) -> Path:
    """A copy of the light curve with a box-shaped dip of ppm at center, in both flux columns."""
    out = _cache() / f"injected-{ppm}ppm-{center:.2f}.fits"
    with fits.open(base) as h:
        t = h[1].data["TIME"]
        inside = np.abs(t - center) < hours / 48
        for column in ("PDCSAP_FLUX", "SAP_FLUX"):
            h[1].data[column][inside] *= 1 - ppm / 1e6
        h.writeto(out, overwrite=True)
    return out


def _quiet_window(base: Path, spec: dict, near: float) -> float:
    """The first time from near onwards with cadences across a window and its surroundings, by the times alone."""
    for step in range(40):
        center = near + 0.25 * step
        if _covered(base, spec["flux_field"], center, WINDOW_HOURS * 3):
            return center
    raise ValueError(f"No covered window near BTJD {near}.")


def _momentum_dump(base: Path) -> float:
    """The first momentum dump at least a day from either end of the sector, from the QUALITY flags."""
    with fits.open(base) as h:
        t = np.asarray(h[1].data["TIME"], dtype=float)
        flags = np.asarray(h[1].data["QUALITY"])
    dumps = t[((flags & skychecks.MOMENTUM_DUMP) != 0) & np.isfinite(t)]
    dumps = dumps[(dumps > np.nanmin(t) + 1) & (dumps < np.nanmax(t) - 1)]
    return float(dumps[0])


def _injected_or_quiet(ppm: int, near: float) -> dict:
    base, spec = _injection_base()
    center = _quiet_window(base, spec, near)
    path = _inject(base, ppm, center, WINDOW_HOURS) if ppm else base
    window = _light_curve_window(path, spec["flux_field"], spec["sector"], "SPOC", center, WINDOW_HOURS)
    quality = skychecks.quality(path, center, WINDOW_HOURS)
    known, checks = _on_record("1504460", 131.96578, -23.98953)
    return {"outcome": screen(window["state"], quality["status"] == "matched", known), "window": window, "checks": [quality, *checks]}


def _artefact() -> dict:
    base, spec = _injection_base()
    center = _momentum_dump(base)
    window = _light_curve_window(base, spec["flux_field"], spec["sector"], "SPOC", center, WINDOW_HOURS)
    quality = skychecks.quality(base, center, WINDOW_HOURS)
    return {"outcome": screen(window["state"], quality["status"] == "matched", False), "window": window, "checks": [quality]}


def _uncovered() -> dict:
    found = archives.find_target(UNCOVERED)
    t = found["target"]
    coverage = archives.tess_sectors(t["ra_deg"], t["dec_deg"])
    if coverage["status"] == "found":
        return {"outcome": "promoted", "why": "TESS has observed it since this case was chosen; the case needs a new position."}
    return {"outcome": "abstained", "why": coverage["detail"], "status": coverage["status"]}


def _blink(cid: str, ra: float, dec: float) -> dict:
    by_season: dict[int, list[Path]] = {}
    for f in INPUTS["wise0855_frames"]:
        name = f["url"].rsplit("/", 1)[-1]
        archives.fetch(f["url"], _cache() / "wise", name, expected_sha256=f["sha256"])
        by_season.setdefault(f["epoch"], []).append(_cache() / "wise" / name)
    mjd = INPUTS["wise0855_epochs_mjd"]
    _, sky = images.grid(ra, dec)
    stacks = np.asarray([images.stack(by_season[s], sky) for s in sorted(by_season)])
    proposed = images.propose_tracks(stacks[:3], mjd[:3], mjd[3])
    if not proposed["proposals"]:
        return {"outcome": "rejected", "why": "No point moves in a straight line through the three seasons."}
    checked = images.check_held_back(proposed["proposals"][:1], stacks[:3], stacks[3])[0]
    # The four seasons as pictures, for the person reviewing the case: the last one is the season held back.
    seasons = []
    for i, stack in enumerate(stacks):
        picture = _cache() / f"blink-{cid}-{i}.png"
        images.save_png(stack, picture)
        seasons.append(str(picture))
    state = "lands" if checked["lands"] else "misses" if checked["offset_pixels"] is not None else "nothing_there"
    # A moving point is checked against known asteroids, which neither field has.
    return {"outcome": screen(state, False, False),
            "window": {"state": state, "words": case.WINDOW_STATES[state], "offset_pixels": checked["offset_pixels"],
                       "speed_arcsec_yr": checked["speed_arcsec_yr"], "seasons": seasons, "predicted_xy": checked["predicted_xy"],
                       "shape": list(images.SHAPE), "years": [round(2000 + (m - 51544.5) / 365.25, 1) for m in mjd]}}


def _run_case(cid: str) -> dict:
    if cid.startswith("planet-"):
        e = _ephemeris(dict(PLANETS)[cid])
        return _periodic(e["tic"], e["ra"], e["dec"], e["t0"], e["period"], e["hours"])
    if cid.startswith("eb-"):
        _, tic, t0, period = next(b for b in BINARIES if b[0] == cid)
        t = archives.find_target(f"TIC {tic}")["target"]
        return _periodic(tic, t["ra_deg"], t["dec_deg"], t0, period, WINDOW_HOURS)
    if cid.startswith("inject-"):
        _, ppm, near = next(i for i in INJECTIONS if i[0] == cid)
        return _injected_or_quiet(ppm, near)
    if cid == "control":
        return _injected_or_quiet(0, CONTROL_TIME)
    if cid == "artefact":
        return _artefact()
    if cid == "no-coverage":
        return _uncovered()
    centre = WISE_CENTRE if cid == "mover" else (WISE_CENTRE[0] + 0.09 / np.cos(np.deg2rad(WISE_CENTRE[1])), WISE_CENTRE[1] - 0.09)
    return _blink(cid, *centre)


def tally(cases: list[dict], reviews: dict | None = None) -> dict:
    """The scorecard's counts, each with its denominator."""
    signal = [c for c in cases if c["answer"] == "signal"]
    negative = [c for c in cases if c["answer"] in ("nothing", "artefact")]
    put_to_person = [c for c in cases if c["outcome"] == "promoted"]
    seconds = sum(r["seconds"] for r in (reviews or {}).values())
    return {"found": [sum(c["verdict"] == "found" for c in signal), len(signal)],
            "missed": [sum(c["verdict"] == "missed" for c in signal), len(signal)],
            "false_promotions": [sum(c["verdict"] == "false promotion" for c in negative), len(negative)],
            "abstentions": [sum(c["outcome"] == "abstained" for c in cases), len(cases)],
            "put_to_a_person": len(put_to_person),
            "reviewed": [len(reviews or {}), len(put_to_person)],
            "review_minutes": round(seconds / 60, 1)}


def run(only: list[str] | None = None) -> dict:
    """Run every case through the screen, score it against its answer, and keep the run in the scorecards folder."""
    started = time.time()
    cases = []
    for spec in CASES:
        if only and spec["id"] not in only:
            continue
        try:
            result = _run_case(spec["id"])
        except (httpx.HTTPError, ValueError, KeyError, IndexError, OSError) as exc:
            result = {"outcome": "abstained", "status": "failed", "why": f"The case could not be run: {exc}"}
        cases.append({**spec, **result, "verdict": verdict(spec["answer"], result["outcome"])})
    when = dt.datetime.now().strftime("%Y-%m-%d-%H%M")
    record = {"run": when, "ran": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat(),
              "minutes_to_run": round((time.time() - started) / 60, 1), "cases": cases, "reviews": {}, "tally": tally(cases)}
    with Project(_folder()).locked("scorecards"):
        sequence = 0
        while (_folder() / f"{record['run']}.json").exists():
            sequence += 1
            record["run"] = f"{when}-{sequence:06d}"
        case._write(_folder() / f"{record['run']}.json", record)
    return {**record, "comparison": compare(record, case._read(_folder() / "baseline.json"))}


def _path(run_id: str) -> Path:
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}-\d{4}(-\d{6})?", run_id):
        raise ValueError("Choose a saved scorecard run.")
    f = _folder() / f"{run_id}.json"
    if not f.exists():
        raise ValueError(f"No scorecard run {run_id}.")
    return f


def review(run_id: str, case_id: str, decision: str, seconds: float, by: str) -> dict:
    """A person's review of a case the screen put to them: their decision and how long it took, in the run's record."""
    if not by.strip() or decision not in ("closer_look", "not") or not math.isfinite(seconds) or seconds < 0:
        raise ValueError("A review needs a name, a valid choice and a nonnegative elapsed time.")
    with Project(_folder()).locked("scorecards"):
        f = _path(run_id)
        record = case._read(f)
        if not any(c["id"] == case_id and c["outcome"] == "promoted" for c in record["cases"]):
            raise ValueError(f"{case_id} was not put to a person in run {run_id}.")
        if case_id in record["reviews"]:
            raise ValueError("This case has already been reviewed.")
        record["reviews"][case_id] = {"decision": decision, "seconds": round(seconds, 1), "by": by.strip()}
        record["tally"] = tally(record["cases"], record["reviews"])
        case._write(f, record)
        return record["tally"]


METRICS = ("found", "missed", "false_promotions", "abstentions")


def _complete(record: dict) -> bool:
    cases = record["cases"]
    answers = {c["id"]: c["answer"] for c in CASES}
    if len(cases) != len(answers) or {c["id"]: c["answer"] for c in cases} != answers:
        return False
    for c in cases:
        if (c["outcome"] not in ("known", "promoted", "artefact", "rejected", "abstained")
                or c["verdict"] != verdict(c["answer"], c["outcome"])
                or c.get("why", "").startswith("The case could not be run:")
                or c.get("status") in ("failed", "could_not_check")
                or any(check.get("status") in ("failed", "could_not_check") for check in c.get("checks", []))):
            return False
    counts = tally(cases)
    return all(counts[key] == record["tally"].get(key) for key in METRICS)


def compare(record: dict, baseline: dict | None) -> dict:
    """Compare each count separately. A gain on one cannot cancel a regression on another."""
    if not _complete(record):
        return {"status": "incomplete", "detail": "Incomplete run or failed checks. No comparison."}
    if not baseline:
        return {"status": "missing", "detail": "No saved baseline."}
    worse = []
    for key in METRICS:
        old = baseline.get("tally", {}).get(key)
        value, total = record["tally"][key]
        if (not isinstance(old, list) or len(old) != 2 or any(type(n) is not int for n in old)
                or old[1] != total or not 0 <= old[0] <= total):
            return {"status": "incompatible", "detail": "Baseline counts are missing or incompatible."}
        if (value < old[0] if key == "found" else value > old[0]):
            worse.append(f"{key.replace('_', ' ')} {value}/{total} vs {old[0]}/{total}")
    if worse:
        return {"status": "regressed", "detail": "Below baseline · " + " · ".join(worse)}
    return {"status": "passed", "detail": "All four counts met or improved on the baseline."}


def record_baseline(run_id: str) -> dict:
    """Keep a complete run as the baseline later runs are compared with."""
    with Project(_folder()).locked("scorecards"):
        record = case._read(_path(run_id))
        cases = record["cases"]
        if not _complete(record):
            raise ValueError("Only a complete scorecard without failed checks can become the baseline.")
        baseline = {"run": run_id, "kept": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat(),
                    "tally": tally(cases, record["reviews"])}
        case._write(_folder() / "baseline.json", baseline)
        return baseline


def runs() -> dict:
    """Every scorecard run, newest first, with the baseline."""
    folder = _folder()
    listed = sorted((f for f in folder.glob("*.json") if f.name != "baseline.json"),
                    key=lambda f: f.stem, reverse=True)
    baseline = case._read(folder / "baseline.json")
    records = [case._read(f) for f in listed]
    for record in records:
        record["comparison"] = compare(record, baseline)
    return {"runs": records, "baseline": baseline}

"""The case record of a target: what it is, which observations were used, what was predicted before the later
observations were opened, and what they showed.

The record lives in the project's case/ folder and is versioned with it. In astronomy a position is the target's
identity, and a colleague replays a case from it, so nothing here is private. Keys and sign-ins never come here.

A prediction is final once saved. It names the held-back observations it is about, and its contents are sealed with
a SHA-256 digest, so a prediction changed by hand afterwards is caught when the case is read. Revealing a prediction
opens its observations, and only then can results be recorded against it.
"""

from __future__ import annotations

import datetime as dt
import hashlib
import json
import os
import re
import threading
from pathlib import Path

from . import system
from .project import Project, commit

FOLDER = "case"
TIME_SYSTEMS = {
    "BTJD": "Barycentric TESS Julian Date: BJD minus 2457000, in TDB",
    "MJD": "Modified Julian Date, in UTC",
    "MJD_TAI": "Modified Julian Date, in TAI (37 s ahead of UTC since 2017)",
    "BJD_TDB": "Barycentric Julian Date, in TDB",
}
OBSERVATION_FIELDS = ("id", "instrument", "product", "url", "sha256", "time_system")
SHA256 = re.compile(r"^[0-9a-f]{64}$")


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def _path(p: Project, *parts: str) -> Path:
    return p.path(FOLDER, *parts)


def _read(path: Path, default=None):
    return json.loads(system.read_text(path)) if path.exists() else default


def _write(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.{os.getpid()}.{threading.get_ident()}.tmp")
    tmp.write_text(json.dumps(obj, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    system.swap(tmp, path)


def _digest(obj: dict) -> str:
    """The SHA-256 of a prediction's contents, written the same way on every computer."""
    sealed = {k: v for k, v in obj.items() if k != "digest"}
    return hashlib.sha256(json.dumps(sealed, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()


def set_target(p: Project, name: str, ra_deg: float, dec_deg: float, ids: dict[str, str], frame: str = "ICRS",
               epoch: float = 2000.0, source: str = "", radius_arcsec: float = 10.0) -> dict:
    """Name the star or field the project is about, with its position and the catalogue numbers people know it by.
    Catalogue numbers are kept as text, so a long Gaia number is never rounded. radius_arcsec is how far around the
    target catalogues are searched."""
    if not 0 <= ra_deg < 360 or not -90 <= dec_deg <= 90:
        raise ValueError("The position is out of range: RA runs from 0 to 360 degrees and Dec from -90 to 90.")
    if any(not isinstance(v, str) for v in ids.values()):
        raise ValueError("Catalogue numbers must be given as text, so none is rounded.")
    target = {"name": name, "ra_deg": ra_deg, "dec_deg": dec_deg, "frame": frame, "epoch": epoch, "ids": ids,
              "source": source, "radius_arcsec": radius_arcsec, "set": _now()}
    _write(_path(p, "target.json"), target)
    commit(p.root, f"Target: {name}")
    return target


def observations(p: Project) -> list[dict]:
    return _read(_path(p, "observations.json"), [])


def check_tess_images(p: Project, sector: int) -> None:
    """Opening full-frame pixels would expose every held-back light curve in this sector."""
    opened = _opened(p)
    for o in observations(p):
        if (o["instrument"] == "TESS" and int(o.get("sector") or 0) == sector
                and o["held_back"] and o["id"] not in opened):
            raise ValueError(f"Sector {sector} is held back. Reveal its prediction before opening pixels.")


def add_observation(p: Project, observation: dict, *, image_bytes: bytes | None = None) -> dict:
    """Add one dated product from one instrument, with the SHA-256 of the file it came from. A held-back observation
    stays unopened until a prediction about it is revealed."""
    missing = [k for k in OBSERVATION_FIELDS if not observation.get(k)]
    if missing:
        raise ValueError(f"An observation needs {', '.join(missing)}.")
    if not SHA256.match(observation["sha256"]):
        raise ValueError("sha256 must be 64 lowercase hexadecimal characters.")
    if observation["time_system"] not in TIME_SYSTEMS:
        raise ValueError(f"time_system must be one of {', '.join(TIME_SYSTEMS)}.")
    entry = {**observation, "held_back": bool(observation.get("held_back", False))}
    with p.locked("case-observations"):
        listed = observations(p)
        known = next((o for o in listed if o["id"] == entry["id"]), None)
        if known and known["sha256"] != entry["sha256"]:
            raise ValueError(f"{entry['id']} is already in the case with a different file. A changed file is a new observation.")
        if entry["held_back"] and entry["instrument"] == "TESS" and entry.get("sector") and not known:
            if any(o.get("full_frame") and int(o["sector"]) == int(entry["sector"]) for o in listed):
                raise ValueError("Full-frame pixels from this sector are already open.")
        if image_bytes is not None:
            check_tess_images(p, int(entry["sector"]))
            if Path(entry["product"]).name != entry["product"] or hashlib.sha256(image_bytes).hexdigest() != entry["sha256"]:
                raise ValueError("Invalid image filename or checksum.")
            dest = p.path("data", "archive", entry["product"])
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.exists():
                if hashlib.sha256(dest.read_bytes()).hexdigest() != entry["sha256"]:
                    raise ValueError("Existing image differs from its recorded SHA-256.")
            else:
                tmp = dest.with_suffix(".tmp")
                tmp.write_bytes(image_bytes)
                system.swap(tmp, dest)
        if not known:
            listed.append(entry)
            listed.sort(key=lambda o: o["id"])
            _write(_path(p, "observations.json"), listed)
    return known or entry


def _opened(p: Project) -> dict[str, str]:
    """Each opened held-back observation, with the prediction whose reveal opened it."""
    opened = {}
    for reveal in reveals(p):
        for oid in reveal["opened"]:
            opened[oid] = reveal["prediction"]
    return opened


def predictions(p: Project) -> list[dict]:
    return [prediction(p, f.stem) for f in sorted(_path(p, "predictions").glob("P-*.json"))]


def prediction(p: Project, pid: str) -> dict:
    """A saved prediction, after checking that it is exactly as it was saved."""
    saved = _read(_path(p, "predictions", f"{pid}.json"))
    if saved is None:
        raise ValueError(f"No prediction {pid}.")
    if saved.get("id") != pid or saved.get("digest") != _digest(saved):
        raise ValueError(f"{pid} was changed after it was saved. A saved prediction is final: save a new one instead.")
    return saved


def save_prediction(p: Project, kind: str, basis: dict, windows: list[dict], by: str, note: str = "") -> dict:
    """Write down, before the later observations are opened, when or where the next event should be.

    Each window names the held-back observations it is about, its centre and its half width, in a time system the
    case knows. The prediction is sealed and cannot be changed."""
    if not by.strip():
        raise ValueError("A prediction needs the name of whoever saved it.")
    if not windows:
        raise ValueError("A prediction needs at least one window.")
    with p.locked("case-predictions"):
        known = {o["id"]: o for o in observations(p)}
        opened = _opened(p)
        for w in windows:
            for oid in w.get("observation_ids", []):
                if oid not in known:
                    raise ValueError(f"{oid} is not an observation in this case.")
                if not known[oid]["held_back"]:
                    raise ValueError(f"{oid} is not held back, so it was available when the prediction was made.")
                if oid in opened:
                    raise ValueError(f"{oid} was already opened by the reveal of {opened[oid]}. A prediction must come before the data it is about.")
            if not w.get("observation_ids"):
                raise ValueError("Each window must name the held-back observations it is about.")
            if w.get("time_system") not in TIME_SYSTEMS:
                raise ValueError(f"Each window needs a time_system, one of {', '.join(TIME_SYSTEMS)}.")
        existing = (int(f.stem[2:]) for f in _path(p, "predictions").glob("P-*.json") if f.stem[2:].isdigit())
        n = max(existing, default=0) + 1
        saved = {"id": f"P-{n:03d}", "kind": kind, "basis": basis, "windows": windows, "note": note,
                 "saved_by": by, "saved": _now()}
        saved["digest"] = _digest(saved)
        _write(_path(p, "predictions", f"{saved['id']}.json"), saved)
        commit(p.root, f"Prediction {saved['id']}, saved before its observations were opened")
    return saved


def _read_reveal(p: Project, pid: str) -> dict:
    done = _read(_path(p, "reveals", f"{pid}.json"))
    if done is None:
        raise ValueError(f"{pid} has not been revealed. Reveal it before recording what its observations showed.")
    saved = prediction(p, pid)
    expected = sorted({oid for w in saved["windows"] for oid in w["observation_ids"]})
    if done.get("prediction") != pid or done.get("prediction_digest") != saved["digest"] or done.get("opened") != expected:
        raise ValueError(f"The reveal of {pid} does not match the sealed prediction.")
    return done


def reveals(p: Project) -> list[dict]:
    return [_read_reveal(p, f.stem) for f in sorted(_path(p, "reveals").glob("P-*.json"))]


def reveal(p: Project, pid: str, by: str) -> dict:
    """Open the held-back observations a prediction is about. Only then can results be recorded against it."""
    if not by.strip():
        raise ValueError("A reveal needs a name.")
    with p.locked("case-predictions"):
        saved = prediction(p, pid)
        f = _path(p, "reveals", f"{pid}.json")
        if f.exists():
            raise ValueError(f"{pid} has already been revealed.")
        opened = sorted({oid for w in saved["windows"] for oid in w["observation_ids"]})
        done = {"prediction": pid, "prediction_digest": saved["digest"], "opened": opened, "revealed_by": by,
                "revealed": _now(), "results": []}
        _write(f, done)
        commit(p.root, f"Reveal {pid}: open {len(opened)} held-back observation{'' if len(opened) == 1 else 's'}")
    return done


def record_results(p: Project, pid: str, results: list[dict], method: str) -> dict:
    """Add what the code measured in each window of a revealed prediction, with the method that measured it."""
    with p.locked("case-predictions"):
        f = _path(p, "reveals", f"{pid}.json")
        done = _read_reveal(p, pid)
        opened = set(done["opened"])
        for r in results:
            if r.get("observation_id") not in opened:
                raise ValueError(f"{r.get('observation_id')} was not opened by the reveal of {pid}.")
        done["results"].extend({**r, "method": method, "recorded": _now()} for r in results)
        _write(f, done)
        commit(p.root, f"Results for {pid}: {len(results)} measurement{'' if len(results) == 1 else 's'}")
    return done


def load(p: Project) -> dict:
    """The whole case, with every prediction checked against its seal."""
    return {"target": _read(_path(p, "target.json")), "observations": observations(p),
            "predictions": predictions(p), "reveals": reveals(p), "decisions": decisions(p), "marks": marks(p),
            "follow_up": _read(_path(p, "follow-up.json"), [])}


WINDOW_STATES = {
    "both_dim": "Both reductions dim",
    "disagree": "Reductions disagree",
    "no_dip": "No dip",
    "dims": "Dims",
    "too_little_data": "Too little data",
    "lands": "Lands where predicted",
    "misses": "Misses the prediction",
    "nothing_there": "Nothing there",
    "within_noise": "Within the noise",
}

# A dip counts when it is deeper than this many times the noise around its window (lightcurves.measure's noise_ppt).
SIGNIFICANCE = 3.0


def window_states(results: list[dict]) -> list[dict]:
    """What each predicted window showed, from the measurements at its centre. Two reductions of one sector are one
    observation of the sky, so they are compared, never counted twice. A window that dims, but by less than
    SIGNIFICANCE times the noise around it in every reduction, is within the noise. No false-alarm probability is
    estimated."""
    groups: dict[tuple, list[dict]] = {}
    if results and "predicted_xy" in results[0]:
        return [_motion_state(r) for r in results]
    for r in results:
        if r.get("offset_hours") == 0:
            groups.setdefault((r.get("sector"), r["center"]), []).append(r)
    out = []
    for (sector, center), rows in sorted(groups.items(), key=lambda kv: kv[0][1]):
        depths = [r["depth_ppt"] for r in rows if r.get("depth_ppt") is not None]
        if not depths:
            state = "too_little_data"
        elif len(depths) == 1:
            state = "dims" if depths[0] > 0 else "no_dip"
        elif all(x > 0 for x in depths):
            state = "both_dim"
        elif all(x <= 0 for x in depths):
            state = "no_dip"
        else:
            state = "disagree"
        noise = [r.get("noise_ppt") for r in rows if r.get("depth_ppt") is not None]
        if state in ("dims", "both_dim") and all(n is not None for n in noise) and \
                all(d < SIGNIFICANCE * n for d, n in zip(depths, noise)):
            state = "within_noise"
        out.append({"sector": sector, "center": center, "state": state, "words": WINDOW_STATES[state],
                    "reductions": {r.get("reduction"): r.get("depth_ppt") for r in rows},
                    "noise": {r.get("reduction"): r.get("noise_ppt") for r in rows}})
    return out


def _motion_state(r: dict) -> dict:
    """What the held-back season showed for one predicted track."""
    if r.get("offset_pixels") is None:
        state = "nothing_there"
    else:
        state = "lands" if r["lands"] else "misses"
    return {"state": state, "words": WINDOW_STATES[state], "predicted_xy": r["predicted_xy"], "found_xy": r.get("found_xy"),
            "offset_pixels": r.get("offset_pixels")}


def save_window_states(p: Project, pid: str) -> list[dict]:
    """Keep what each window of a revealed prediction showed in its reveal record, for the app to show."""
    with p.locked("case-predictions"):
        f = _path(p, "reveals", f"{pid}.json")
        done = _read_reveal(p, pid)
        done["windows"] = window_states(done["results"])
        _write(f, done)
    return done["windows"]


DECISIONS = {
    "artefact": "Artefact",
    "known_object": "Known object",
    "other_star": "Other star",
    "closer_look": "Worth a closer look",
}


def decision_history(p: Project) -> list[dict]:
    return _read(_path(p, "decisions.json"), [])


def decisions(p: Project) -> list[dict]:
    return [d for d in decision_history(p) if "undone_at" not in d]


def checks(p: Project) -> list[dict]:
    return _read(_path(p, "checks.json"), [])


def add_checks(p: Project, results: list[dict]) -> list[dict]:
    """Keep check results with the case. A later run of the same check on the same thing replaces the earlier one,
    unless the later one could not be done: an archive that did not answer, or a Mac offline, leaves the earlier answer."""
    with p.locked("case-checks"):
        kept = {(c["check"], c.get("about", "")): c for c in checks(p)}
        for r in results:
            key = (r["check"], r.get("about", ""))
            if r["status"] == "could_not_check" and key in kept and kept[key]["status"] != "could_not_check":
                continue
            kept[key] = r
        listed = sorted(kept.values(), key=lambda c: (c.get("about", ""), c["check"]))
        _write(_path(p, "checks.json"), listed)
    from . import verify
    verify.refresh_gates(p)
    return listed


def opinions(p: Project) -> list[dict]:
    return _read(_path(p, "opinions.json"), [])


CATALOGUES = ("simbad", "vsx", "tess_eb", "toi")


def reasons(p: Project, windows: bool = True) -> dict:
    """The reasons for and against the target's find, from what the reveals and checks recorded, and the checks still
    open. Shown beside Decide, as Dighouse shows a find's For and Against. With windows off, only the checks and
    opinions are listed, for a page that lists each window already."""
    pro, con, open_ = [], [], []
    revealed = reveals(p) if windows else []
    # The sectors whose windows dimmed: flagged cadences there could have made the dip, so they count against it.
    dimmed = {str(w.get("sector")) for r in reveals(p) for w in r.get("windows", []) if w["state"] in ("both_dim", "dims", "lands")}
    for reveal in revealed:
        # With more than one prediction, each window says which prediction it tested.
        which = f" ({reveal['prediction']})" if len(revealed) > 1 else ""
        sectors = [w.get("sector") for w in reveal.get("windows", [])]
        for w in reveal.get("windows", []):
            # A sector with several windows names each by its time, so two reasons never read the same.
            when = f", BTJD {w['center']:.1f}" if w.get("sector") and sectors.count(w.get("sector")) > 1 else ""
            where = (f"sector {w['sector']}{when}" if w.get("sector") else "the held-back season") + which
            if w["state"] in ("both_dim", "dims", "lands"):
                pro.append(f"{w['words']} in {where}")
            elif w["state"] in ("disagree", "no_dip", "misses"):
                con.append(f"{w['words']} in {where}")
            else:
                open_.append(f"{w['words']} in {where}")
    for c in checks(p):
        about = c.get("about", "")
        label = f"{c['words']} ({c['source']}{', ' + about if about and about != 'target' else ''})"
        if c["status"] == "could_not_check":
            open_.append(label)
        elif c["check"] == "quality" and c["status"] == "matched":
            # Flags on a window that did not dim explain nothing about a dip; they say why it could not be read.
            sector = about.split(" ")[1] if about.startswith("sector ") else ""
            (con if sector in dimmed else open_).append(label)
        elif c["check"] in CATALOGUES + ("skybot",) and c["status"] == "matched":
            con.append(label)
        elif c["check"] == "pixels":
            (pro if c["status"] == "matched" else con).append(label)
        elif c["check"] == "literature" and c["status"] == "matched":
            con.append(label)
    for o in opinions(p):
        (pro if o.get("agrees") else con).append(f"Second opinion from {o.get('model', 'a second model')}: {o.get('summary', '')}")
    return {"for": pro, "against": con, "open": open_}


def blockers(p: Project, decision: str) -> list[str]:
    """What still stands between the target's find and a decision. Only Worth a closer look has conditions."""
    if decision != "closer_look":
        return []
    done = {c["check"] for c in checks(p) if c["status"] != "could_not_check"}
    kinds = {s["kind"] for s in predictions(p)}
    missing = []
    if "transit_windows" in kinds and "pixels" not in done:
        missing.append("the pixels have not shown which star dimmed")
    if "motion_track" in kinds and "skybot" not in done:
        missing.append("known asteroids have not been checked")
    if not done & set(CATALOGUES):
        missing.append("no catalogue has been searched")
    if not opinions(p):
        missing.append("no second model has given its opinion")
    return missing


def save_reasons(p: Project) -> dict:
    """Keep the reasons and what stands before Worth a closer look beside the case, for the app to show."""
    out = {**reasons(p), "before_closer_look": blockers(p, "closer_look")}
    _write(_path(p, "reasons.json"), out)
    return out


def decide(p: Project, decision: str, reason: str, by: str) -> dict:
    """A person's decision on what the target's find is, with their name and reason. The latest one stands; earlier
    ones stay in the record."""
    if decision not in DECISIONS:
        raise ValueError(f"decision must be one of {', '.join(DECISIONS)}.")
    if not reason.strip():
        raise ValueError("A decision needs a reason.")
    if not by.strip():
        raise ValueError("A decision needs the name of the person making it.")
    missing = blockers(p, decision)
    if missing:
        raise ValueError(f"Not yet {DECISIONS[decision]}: " + "; ".join(missing) + ".")
    entry = {"decision": decision, "words": DECISIONS[decision], "reason": reason.strip(), "by": by.strip(), "decided": _now()}
    with p.locked("case-decisions"):
        listed = decision_history(p)
        listed.append(entry)
        _write(_path(p, "decisions.json"), listed)
    commit(p.root, f"Decision: {entry['words']}, by {entry['by']}")
    return entry


def _review(p: Project, history: list[dict]) -> dict:
    star = target(p) or {}
    tic = str(star.get("ids", {}).get("TIC", "")).strip().lstrip("0")
    saved, opened, evidence = predictions(p), reveals(p), checks(p)
    latest = next((d for d in reversed(history) if "undone_at" not in d), None)
    complete = bool(saved) and {s["id"]: s["digest"] for s in saved} == {
        r["prediction"]: r["prediction_digest"] for r in opened if r.get("results") or r.get("windows")}
    matches = []
    for c in evidence:
        field = {"tess_eb": "TIC", "toi": "tid"}.get(c.get("check"))
        if field and tic and c.get("status") == "matched" and c.get("about") == "target":
            if any(str(row.get(field, "")).strip().lstrip("0") == tic for row in c.get("rows", [])):
                matches.append(f"{c['source']} · {c['words']}")
    revision = _digest(dict(project=str(p.root), target=star, checks=evidence, history=history,
                            predictions=saved, reveals=opened, opinions=opinions(p)))
    return {"revision": revision, "name": star.get("name") or p.root.name, "latest": latest,
            "suggestion": "known_object" if matches and complete and not latest else "",
            "evidence": matches, "revealed": len(opened), "predictions": len(saved)}


def review_target(p: Project, action: str, revision: str, by: str, reason: str) -> dict:
    """Apply one explicitly selected review to the same evidence the person saw."""
    by, reason = by.strip(), reason.strip()
    with p.locked("case-decisions"), p.locked("case-checks"), p.locked("case-predictions"):
        history = decision_history(p)
        state = _review(p, history)
        if action == "read":
            return state
        if not by:
            raise ValueError("Set your name in Settings first.")
        if state["revision"] != revision:
            raise ValueError("The case changed. Review the current evidence again.")
        if action == "undo":
            last = state["latest"]
            if not last or last["by"] != by:
                raise ValueError("Only the name on the latest decision can undo it.")
            last.update(undone_by=by, undone_at=_now())
        elif action == "agree":
            if not state["suggestion"]:
                raise ValueError("This target is not eligible for bulk agreement.")
            if not reason:
                raise ValueError("A decision needs a reason.")
            history.append(dict(decision="known_object", words=DECISIONS["known_object"], by=by, decided=_now(),
                                reason=reason, evidence=state["evidence"], reviewed_revision=revision))
        else:
            raise ValueError("Choose read, agree or undo.")
        _write(_path(p, "decisions.json"), history)
    commit(p.root, f"Review: {action} by {by}")
    return _review(p, history)


def target(p: Project) -> dict | None:
    return _read(_path(p, "target.json"))


def save_available(p: Project, survey: str, listed: dict) -> None:
    """Keep what an archive said it holds for the target, so a later fetch can name an observation by its ID."""
    _write(_path(p, f"available-{survey}.json"), {**listed, "listed": _now()})


def available(p: Project, observation_id: str) -> dict | None:
    for f in sorted(_path(p).glob("available-*.json")):
        for o in (_read(f) or {}).get("observations", []):
            if o["id"] == observation_id:
                return o
    return None

def openable(p: Project, observation_id: str) -> bool:
    """Whether an observation may be read: fetched open, or opened by a reveal."""
    o = next((o for o in observations(p) if o["id"] == observation_id), None)
    return o is not None and (not o.get("held_back") or observation_id in _opened(p))


def marks(p: Project) -> list[dict]:
    return _read(_path(p, "marks.json"), [])


def append_marks(p: Project, entries: list[dict]) -> None:
    with p.locked("case-marks"):
        _write(_path(p, "marks.json"), marks(p) + entries)


def time_mark(time_btjd: float, note: str, by: str, observation_id: str = "", phase: float | None = None) -> dict:
    """A person's own mark on a light curve: where they see a dip, in BTJD (and its phase when folded), with their note.
    It is their reading, kept beside the code's measurements, never in place of them."""
    if not by.strip():
        raise ValueError("A mark needs the name of the person making it.")
    return {"time_btjd": round(float(time_btjd), 5), "phase": None if phase is None else round(float(phase), 4),
             "observation_id": observation_id, "note": note.strip(), "by": by.strip(), "marked": _now()}


def add_mark(p: Project, time_btjd: float, note: str, by: str, observation_id: str = "", phase: float | None = None) -> dict:
    entry = time_mark(time_btjd, note, by, observation_id, phase)
    append_marks(p, [entry])
    commit(p.root, f"Mark at BTJD {entry['time_btjd']:.3f}, by {entry['by']}")
    return entry


def blink_mark(prediction_id: str, season_index: int, xy: list[float], note: str, by: str,
                   track_xy: list[float] | None, offset_pixels: float | None) -> dict:
    """A person's own mark on a blink season, in grid pixels, beside the nearest saved track and its distance, which
    the tool computed. It is their reading, kept beside the code's measurements."""
    if not by.strip():
        raise ValueError("A mark needs the name of the person making it.")
    return {"kind": "blink", "prediction": prediction_id, "season_index": int(season_index),
             "xy": [round(float(v), 2) for v in xy], "track_xy": None if track_xy is None else [round(float(v), 2) for v in track_xy],
             "offset_pixels": None if offset_pixels is None else round(float(offset_pixels), 2),
             "note": note.strip(), "by": by.strip(), "marked": _now()}


def follow_up(p: Project, action: str, file: str, sha256: str, by: str, note: str, revision: str) -> dict:
    """Log what a person did elsewhere. A reply stays tied to the version they submitted."""
    path = _path(p, "follow-up.json")
    with p.locked("case-follow-up"):
        history = _read(path, [])
        reports = []
        folder = p.path("reports")
        if folder.is_dir() and folder.resolve() == folder:
            for f in sorted(folder.iterdir()):
                if f.suffix.lower() in {".md", ".psv", ".json", ".txt"} and not f.is_symlink() and f.is_file():
                    with f.open("rb") as stream:
                        reports.append({"file": f.name, "sha256": hashlib.file_digest(stream, "sha256").hexdigest()})
        state = {"reports": reports, "history": history, "revision": _digest({"history": history})}
        if action == "read":
            return state
        if revision != state["revision"]:
            raise ValueError("Project history changed. Reopen the follow-up to see it.")
        if action not in ("submitted", "reply", "observed", "undo"):
            raise ValueError("Choose an event to record locally.")
        if not by.strip() or not note.strip():
            raise ValueError("A follow-up needs your name and a note.")
        active = [e for e in history if e["file"] == file and e["sha256"] == sha256 and "undone_at" not in e]
        submitted = any(e["action"] == "submitted" for e in active)
        if action == "undo":
            if not active or active[-1]["by"] != by.strip():
                raise ValueError("Only the name on the last entry can undo it.")
            active[-1].update(undone_at=_now(), undo_reason=note.strip())
        elif action == "reply":
            if not submitted:
                raise ValueError("Record the submission first.")
        elif {"file": file, "sha256": sha256} not in reports:
            raise ValueError("The report changed or is missing. Reopen the follow-up before recording it.")
        elif action == "submitted" and submitted:
            raise ValueError("This report version already has a submission.")
        if action != "undo":
            history.append(dict(action=action, file=file, sha256=sha256, by=by.strip(), note=note.strip(), recorded=_now()))
        state["revision"] = _digest({"history": history})
        _write(path, history)
    commit(p.root, f"Report follow-up: {action} by {by.strip()}")
    return state

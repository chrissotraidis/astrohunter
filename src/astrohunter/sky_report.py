"""The search report for a star's project: what a person reads when Find and report back ends.

It is built from the case record (target, observations, predictions, reveals, checks, opinions and decisions), so it
cannot say more than they do. What needs the person's decision comes first. The only words not taken from the record
are the agent's advice on what to try next. Positions are the target's identity in astronomy, so they are kept.
"""

from __future__ import annotations

import datetime as dt

from . import case
from .project import Project

LIMIT = 400  # words, as Dighouse's report


def _s(n: int, word: str, plural: str = "") -> str:
    return f"{n} {word if n == 1 else (plural or word + 's')}"


def _prediction_line(saved: dict, revealed: dict | None) -> str:
    basis = saved.get("basis", {})
    # A window is named once per reduction, so windows are counted by their centres.
    windows = len({w["center"] for w in saved["windows"]}) if saved["kind"] == "transit_windows" else len(saved["windows"])
    if saved["kind"] == "transit_windows":
        what = f"an orbit of {basis.get('period_days', 0):.3f} days, {_s(windows, 'window')}"
    else:
        what = f"where the moving point should be in the held-back season, {_s(windows, 'track')}"
    line = f"- **{saved['id']}**, saved by {saved.get('saved_by', 'someone')} on {saved.get('saved', '')[:10]} before its observations were opened: {what}."
    if revealed is None:
        return line + " Not revealed yet."
    shown = []
    for w in revealed.get("windows", []):
        where = f"sector {w['sector']}" if w.get("sector") else "the held-back season"
        extra = f", {w['offset_pixels']:.2f} pixel off" if w.get("offset_pixels") is not None else ""
        shown.append(f"{where}: {w['words'].lower()}{extra}")
    return line + " Revealed: " + ("; ".join(shown) if shown else "no window could be measured") + "."


def _build(p: Project, advice: str, items: int) -> tuple[str, bool]:
    t = case.target(p) or {}
    info = p.load("project", {}) or {}
    # Each window's result is under its prediction, so these lists hold the checks and opinions.
    reasons = case.reasons(p, windows=False)
    before = case.blockers(p, "closer_look")
    decided = case.decisions(p)
    predictions = case.predictions(p)
    reveals = {r["prediction"]: r for r in case.reveals(p)}
    observations = case.observations(p)
    name = info.get("name") or t.get("name") or p.root.name

    L = [f"# Search report: {name}", "",
         f"{dt.datetime.now():%Y-%m-%d %H:%M}. Written by AstroHunter from the case record. Nothing here is called new.", ""]

    L += ["## What needs your decision", ""]
    if decided:
        last = decided[-1]
        L.append(f"- Decided **{last['words']}** by {last['by']} on {last['decided'][:10]}: {last['reason']}")
    else:
        L.append(f"- **{t.get('name', name)}** waits for your decision: Artefact, Known object, Other star or Worth a closer look.")
        L.append("- Before Worth a closer look: " + ("; ".join(before) + "." if before else "nothing is missing."))
    if predictions and not reveals:
        L.append("- No prediction has been revealed, so there is nothing yet to decide on.")
    L.append("")

    L += ["## What was asked", "", info.get("question") or "No question was written down.", ""]

    L += ["## Predictions and what the reveal showed", ""]
    L += [_prediction_line(s, reveals.get(s["id"])) for s in predictions] or ["No prediction was saved."]
    L.append("")

    for title, key in (("For", "for"), ("Against", "against"), ("Still open", "open")):
        listed = reasons[key]
        if not listed:
            continue
        L += [f"## {title}", ""]
        L += [f"- {line}" for line in listed[:items]]
        if len(listed) > items:
            L.append(f"- And {len(listed) - items} more in case/reasons.json.")
        L.append("")

    surveys = sorted({o.get("instrument", "") for o in observations if o.get("instrument")})
    held = sum(bool(o.get("held_back")) for o in observations)
    L += ["## Data used", "",
          f"{_s(len(observations), 'observation')} from {', '.join(surveys) or 'no survey'}, {held} of them held back until a reveal, "
          "each with its SHA-256 in case/observations.json." if observations else "No observation was fetched.", ""]

    if advice:
        L += ["## What to try next", "", f"**The agent adds:** {advice}", ""]
    text = "\n".join(L).rstrip() + "\n"
    return text, any(len(reasons[k]) > items for k in reasons)


def compose(p: Project, advice: str) -> tuple[str, list[dict]]:
    """The report's text, under LIMIT words, and the target when it waits for a person. The For, Against and Still
    open lists are shortened until the report fits."""
    from .report import count
    for items in (8, 6, 4, 3, 2, 1):
        text, cut = _build(p, advice, items)
        if count(text) <= LIMIT or not cut:
            break
    t = case.target(p) or {}
    waiting = [] if case.decisions(p) else [{"id": t.get("name", p.root.name)}]
    return text, waiting

def research_record(p: Project) -> str:
    """RESEARCH.md for a star's project: what it asks, where the case stands and how to carry it on, then the case record
    itself, so anyone opening the folder can check it without the app."""
    from . import system
    t = case.target(p) or {}
    info = p.load("project", {}) or {}
    name = info.get("name") or t.get("name") or p.root.name
    observations, predictions = case.observations(p), case.predictions(p)
    reveals = {r["prediction"]: r for r in case.reveals(p)}
    checks, opinions, decisions = case.checks(p), case.opinions(p), case.decisions(p)
    held = sum(bool(o.get("held_back")) for o in observations)
    surveys = sorted({o.get("instrument", "") for o in observations if o.get("instrument")})
    status = {k: sum(c["status"] == k for c in checks) for k in ("matched", "no_match", "could_not_check")}
    before = case.blockers(p, "closer_look")

    if not predictions:
        next_step = "fetch the later observations, held back, and save a prediction about them before opening them."
    elif len(reveals) < len(predictions):
        waiting = [s["id"] for s in predictions if s["id"] not in reveals]
        next_step = f"reveal {', '.join(waiting)} on the Sky page. A prediction cannot change once its data is opened."
    elif not decisions:
        next_step = ("decide on the Sky page: Artefact, Known object, Other star or Worth a closer look. "
                     + ("Before Worth a closer look: " + "; ".join(before) + "." if before else "Nothing stands before Worth a closer look."))
    else:
        next_step = "nothing waits. A later TESS sector or NEOWISE season can test the predictions again."

    short = [f"This project asks: {info.get('question') or 'no question was written down'}",
             f"{_s(len(observations), 'observation')} from {', '.join(surveys) or 'no survey yet'}, {held} of them held back until a reveal; "
             f"{_s(len(predictions), 'prediction')} saved, {len(reveals)} revealed; {_s(len(checks), 'check')} "
             f"({status['matched']} matched, {status['no_match']} no match, {status['could_not_check']} could not be done); "
             f"{_s(len(opinions), 'second opinion')}.",
             f"Decided {decisions[-1]['words']} by {decisions[-1]['by']}." if decisions else "Not decided yet."]
    ra, dec = t.get("ra_deg"), t.get("dec_deg")
    L = [f"# Research record: {name}", "",
         "**In short.** " + " ".join(short), "",
         f"**How to continue.** Open this folder in AstroHunter (File, then Open Project Folder). Next: {next_step}", "",
         f"Updated {dt.datetime.now():%Y-%m-%d %H:%M}.", "",
         "## The target", "",
         f"{t.get('name', name)}, RA {ra:.5f}°, Dec {dec:+.5f}° ({t.get('frame', 'ICRS')}, J{t.get('epoch', 2000):.0f}), from {t.get('source', '?')}."
         if ra is not None and dec is not None else "No target set yet.", ""]
    L += [f"- {k} {v}" for k, v in sorted((t.get("ids") or {}).items())] + [""]

    # The checksums are shortened here; the whole of each is in case/observations.json and case/predictions/.
    L += ["## Observations", ""]
    L += [f"- {o['id']}: {'held back until a reveal' if o.get('held_back') else 'open'}, SHA-256 {o.get('sha256', '')[:12]}…"
          for o in observations] or ["None fetched yet."]
    if observations:
        L += ["", "The file names and whole checksums are in case/observations.json."]
    L += ["", "## Predictions and what the reveal showed", ""]
    L += [_prediction_line(s, reveals.get(s["id"])) + f" Seal {s.get('digest', '')[:12]}…" for s in predictions] or ["No prediction saved yet."]
    L += ["", "## Checks", ""]
    L += [f"- {c.get('source', c['check'])}{', ' + c['about'] if c.get('about') and c['about'] != 'target' else ''}: "
          f"{ {'matched': 'matched', 'no_match': 'no match', 'could_not_check': 'could not be done'}[c['status']]}. {c.get('words', '')}"
          for c in checks] or ["No checks run yet."]
    L += ["", "## Second opinions", ""]
    L += [f"- {o.get('model', '?')}: {'agrees' if o.get('agrees') else 'does not agree'}. {o.get('summary', '')}" for o in opinions] or ["None yet."]
    L += ["", "## Decisions", ""]
    L += [f"- {d['words']}, by {d['by']} on {d['decided'][:10]}: {d['reason']}" for d in decisions] or ["Not decided yet."]

    index = p.path("notes", "INDEX.md")
    runs = [l for l in index.read_text(encoding="utf-8").splitlines() if l.startswith("- [")] if index.exists() else []
    L += ["", "## History", ""] + ([l.replace("](", "](notes/", 1) if "](notes/" not in l else l for l in runs[:8]] or ["No runs yet."])
    L += ["", "The full history is in [notes/INDEX.md](notes/INDEX.md), the dated notes, and the project's git log.", "",
          "## How this project keeps its record", "",
          "AstroHunter rebuilds this file from the case record whenever a run ends or a decision is recorded, so do not edit it "
          "by hand: write in notes/ instead.", "",
          "- [PROJECT.md](PROJECT.md): the question and the rules.",
          "- case/: the target, the observations with their SHA-256, each prediction with its seal, each reveal, the window "
          "measurements, the checks, the second opinions and the decisions.",
          "- data/archive/: the archive files the case measured, as MAST and IRSA serve them.",
          "- notes/: a summary of each run and a dated log of every step.",
          "- reports/: the search report, and drafts only a person sends.",
          f"- private/: keys and app state. It stays on this {system.COMPUTER} and out of an export.", ""]
    return "\n".join(L)

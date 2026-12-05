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

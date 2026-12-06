"""The search report: the two-minute read a person gets when a search ends, written in reports/ from the case record."""

from __future__ import annotations

import datetime as dt
import re

from . import record
from .project import Project, commit

ADVICE = "**The agent adds:** "
# The line under a report's title that says when it was written. A report that differs only here is unchanged.
STAMP = re.compile(r"^\d{4}-\d{2}-\d{2} \d{2}:\d{2}\. Written by AstroHunter")


def count(text: str) -> int:
    """Words a person reads: link addresses do not count."""
    return len(re.findall(r"[\w'’-]+", re.sub(r"\]\([^)]*\)", "]", text)))


def _compose(p: Project, advice: str) -> tuple[str, list[dict]]:
    from . import sky_report
    return sky_report.compose(p, advice)


def write(p: Project, advice: str = "") -> dict:
    """Write today's search report in reports/ and bring the research record up to date with it."""
    advice = " ".join(advice.split())
    f = p.path("reports", f"{dt.date.today().isoformat()}-search-report.md")
    if not advice and f.exists():
        # Rebuilt after more work the same day: keep what the agent advised.
        advice = next((l[len(ADVICE):] for l in f.read_text(encoding="utf-8").splitlines() if l.startswith(ADVICE)), "")
    text, waiting = _compose(p, advice)
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text, encoding="utf-8", newline="\n")
    p.note(f"Wrote the search report {f.name}")
    record.document(p, commit_it=False)
    commit(p.root, f"Search report {dt.date.today().isoformat()}")
    return {"written": f"reports/{f.name}", "words": count(text), "waiting_for_a_person": [m["id"] for m in waiting]}


def refresh(p: Project) -> bool:
    """Bring the newest search report up to date with the case record, keeping its file and the agent's advice, so it
    never asks for what is already done. Returns whether it changed; the caller commits."""
    files = sorted(p.path("reports").glob("*-search-report.md")) if p.path("reports").exists() else []
    if not files:
        return False
    f = files[-1]
    old = f.read_text(encoding="utf-8")
    advice = next((l[len(ADVICE):] for l in old.splitlines() if l.startswith(ADVICE)), "")
    text, _ = _compose(p, advice)
    same = lambda s: [l for l in s.splitlines() if not STAMP.match(l)]
    if same(old) == same(text):
        return False
    f.write_text(text, encoding="utf-8", newline="\n")
    return True

"""The project's research record, RESEARCH.md, rebuilt from the case record whenever a run ends or a person decides.

It says what has been fetched, predicted, revealed, checked and decided, so the next person or agent builds on it
instead of repeating it.
"""

from __future__ import annotations

import re

from .project import Project, commit

# How a stop by the person is written in the dated notes. The stage the run was on follows it.
STOPPED = "The run was stopped during: "


def document(p: Project, commit_it: bool = True) -> dict:
    """Write RESEARCH.md from the case record, and bring the newest search report up to date with it."""
    from . import report, sky_report
    f = p.path("RESEARCH.md")
    text = sky_report.research_record(p)
    old = f.read_text(encoding="utf-8") if f.exists() else ""
    changed = re.sub(r"Updated .*?\.", "", old) != re.sub(r"Updated .*?\.", "", text)
    if changed:
        f.write_text(text, encoding="utf-8", newline="\n")
    try:
        changed = report.refresh(p) or changed
    except Exception as exc:  # the record must always rebuild, whatever the report's state
        p.note(f"The search report could not be brought up to date: {exc}")
    if changed and commit_it:
        commit(p.root, "Update the research record")
    return {"written": "RESEARCH.md", "changed": changed}

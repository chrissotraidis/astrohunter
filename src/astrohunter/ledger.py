"""The project's log of sources: every paper and page the agent read, could not open, or set aside, with what it says.

sources/project.json holds the latest word on each source, by title. sources/read-log.md keeps every entry in order.
"""

from __future__ import annotations

import json
import re
from urllib.parse import unquote, urlparse

from .project import Project, today

SOURCE_STATUSES = ("read", "could_not_open", "not_relevant")


def readable_link(link: str) -> str:
    """The page a person reads, for a link copied from a data service: DataCite and Crossref API addresses for a
    DOI become https://doi.org/..., an OpenAlex API work becomes its openalex.org page. Anything else is kept."""
    link = (link or "").strip()
    try:
        u = urlparse(link)
    except ValueError:
        return link
    host, path = (u.hostname or "").lower(), unquote(u.path)
    for api, prefix in (("api.datacite.org", "/dois/"), ("api.crossref.org", "/works/")):
        if host == api and path.startswith(prefix) and path[len(prefix):].startswith("10."):
            return "https://doi.org/" + path[len(prefix):]
    if host == "api.openalex.org" and path.startswith("/works/"):
        work = path[len("/works/"):]
        if re.match(r"(?i)https?://doi\.org/", work):
            return work
        if work.lower().startswith("doi:"):
            return "https://doi.org/" + work[4:]
        return "https://openalex.org/" + work
    return link


def project_sources(p: Project) -> dict:
    path = p.path("sources", "project.json")
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}


def log_source(p: Project, title: str, status: str, finding: str, link: str = "") -> None:
    """Record what a source says, replacing any earlier word on the same title, and add the entry to the log."""
    if status not in SOURCE_STATUSES:
        raise ValueError(f"status must be one of {SOURCE_STATUSES}")
    link = readable_link(link)
    with p.locked("project_sources"):
        sources = project_sources(p)
        sources[title] = {"title": title, "status": status, "finding": finding, "link": link}
        path = p.path("sources", "project.json")
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_suffix(".tmp")
        tmp.write_text(json.dumps(sources, indent=2), encoding="utf-8", newline="\n")
        tmp.replace(path)
    log = p.path("sources", "read-log.md")
    if not log.exists():
        log.write_text("# Sources read\n\n", encoding="utf-8", newline="\n")
    with log.open("a", encoding="utf-8", newline="\n") as fh:
        fh.write(f"- {today()} · project · {status} · {title}" + (f" · {link}" if link else "") + f" · {finding}\n")

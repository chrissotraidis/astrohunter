"""A project's folder, its history and publishing, and reading what is published: offline."""

import subprocess
from pathlib import Path

import pytest

from astrohunter import checks, server, system
from astrohunter.ledger import readable_link
from astrohunter.project import Project, commit, new_folder


def test_every_new_project_gets_its_own_folder_and_repository(tmp_path, monkeypatch):
    """A bare name goes in the projects folder, a used folder is never reused, and each project starts as a git repo
    laid out for its case record."""
    monkeypatch.setenv("ASTROHUNTER_PROJECTS_HOME", str(tmp_path / "home"))
    first = Project.create(new_folder("tic-1"), "TIC 1", "What changed?").root
    second = Project.create(new_folder("tic-1"), "TIC 1 again", "And now?").root
    assert first == (tmp_path / "home" / "tic-1").resolve() and second.name == "tic-1-2"
    for root in (first, second):
        for part in ("PROJECT.md", "METHODOLOGY.md", "case/README.md", "notes/INDEX.md", "sources", "reports", "data/archive", ".gitignore"):
            assert (root / part).exists(), part
        assert not (root / "candidates").exists()
        log = subprocess.run(["git", "-C", str(root), "log", "--oneline"], capture_output=True, text=True, encoding="utf-8").stdout.splitlines()
        tracked = subprocess.run(["git", "-C", str(root), "ls-files"], capture_output=True, text=True, encoding="utf-8").stdout
        assert len(log) == 1 and "private/" not in tracked and "data/" not in tracked


def test_never_inside_a_repository_or_icloud(tmp_path, monkeypatch):
    """A folder inside an existing repository, in iCloud or in OneDrive is refused."""
    subprocess.run(["git", "init", "-q", str(tmp_path / "repo")], check=True)
    with pytest.raises(ValueError, match="inside the repository"):
        new_folder(tmp_path / "repo" / "sub")
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.setenv("USERPROFILE", str(tmp_path))   # the home folder's name on Windows
    (tmp_path / "Library" / "Mobile Documents" / "com~apple~CloudDocs" / "Documents").mkdir(parents=True)
    with pytest.raises(ValueError, match="iCloud"):
        new_folder(tmp_path / "Documents" / "tic")
    # Windows names the person's OneDrive folder in a variable; Documents moves inside it when it is synced.
    monkeypatch.setenv("OneDrive", str(tmp_path / "OneDrive"))
    with pytest.raises(ValueError, match="OneDrive"):
        new_folder(tmp_path / "OneDrive" / "Documents" / "tic")


def test_a_chat_becomes_the_projects_first_records(tmp_path):
    """What the chat settled is written into the layout and committed. A star's position is public, so it stays."""
    root = str(Project.create(tmp_path / "tic", "TIC 1504460", "Do the later sectors dip?").root)
    server.start_from_chat(root, "Choosing a star", "Two dips 733 days apart and little on record.",
                           ["Hawthorn et al. 2024, https://doi.org/10.1093/mnras/stae1234: lists the two dips"],
                           ["TIC 2: already a TESS Object of Interest"],
                           "**Person:** What about RA 131.96578, Dec -23.98953?\n\n**Agent:** That is TIC 1504460.")
    project_md = (Path(root) / "PROJECT.md").read_text(encoding="utf-8")
    assert "## Why this target" in project_md and project_md.index("## Why this target") < project_md.index("## Rules for agents")
    note = next((Path(root) / "notes").glob("*-started-from-chat.md")).read_text(encoding="utf-8")
    assert "TIC 2" in note and "Hawthorn" in note and "131.96578" in note
    assert "Hawthorn" in (Path(root) / "sources" / "read-log.md").read_text(encoding="utf-8")
    assert "started-from-chat" in (Path(root) / "notes" / "INDEX.md").read_text(encoding="utf-8")
    log = subprocess.run(["git", "-C", root, "log", "--format=%s"], capture_output=True, text=True, encoding="utf-8").stdout
    assert log.splitlines()[0] == "Started from chat: Choosing a star"


def test_publishing_keeps_private_and_data_out(tmp_path):
    """A project is ready to publish when private/ and data/ stay out of its history. Positions in its records are fine."""
    p = Project.create(tmp_path / "tic", "TIC 1504460", "q")
    (p.root / "notes" / "position.md").write_text("RA 131.96578, Dec -23.98953\n", encoding="utf-8", newline="\n")
    commit(p.root, "A note with the star's position")
    assert server.check_before_publishing(str(p.root)) == {"ready": True, "problems": [], "remote": ""}
    (p.root / ".gitignore").write_text("private/\n", encoding="utf-8", newline="\n")
    assert server.check_before_publishing(str(p.root))["problems"] == ["data/ is not listed in .gitignore."]


def test_records_read_the_same_on_every_system(tmp_path):
    """Text is written as UTF-8 with plain line ends, and paths in records use /, whatever the system's own habits."""
    p = Project.create(tmp_path / "same", "Ross 128 × 2", "Does the 40° field change?")
    p.note("Measured 3 ppt × 2")
    for f in (p.path("PROJECT.md"), p.path("case", "README.md"), p.path("notes", "INDEX.md"),
              next(p.path("notes").glob("20*.md")), p.path("private", "state", "project.json"), p.path(".gitignore")):
        raw = f.read_bytes()
        assert b"\r" not in raw, f.name
        raw.decode("utf-8")
    assert "Ross 128 × 2" in p.path("PROJECT.md").read_text(encoding="utf-8")
    assert p.rel(p.path("case", "windows", "P-001", "x.json")) == "case/windows/P-001/x.json"


def test_a_source_is_logged_once_by_title(tmp_path):
    p = Project.create(tmp_path / "tic", "TIC 1", "q")
    server.log_source(str(p.root), "Hawthorn et al. 2024", "could_not_open", "Behind a paywall.", "https://api.crossref.org/works/10.1/x")
    server.log_source(str(p.root), "Hawthorn et al. 2024", "read", "Lists the two dips.", "https://api.crossref.org/works/10.1/x")
    from astrohunter.ledger import project_sources
    assert project_sources(p) == {"Hawthorn et al. 2024": {"title": "Hawthorn et al. 2024", "status": "read",
                                                           "finding": "Lists the two dips.", "link": "https://doi.org/10.1/x"}}
    assert (p.root / "sources" / "read-log.md").read_text(encoding="utf-8").count("Hawthorn") == 2
    with pytest.raises(ValueError):
        server.log_source(str(p.root), "X", "skimmed", "?")


def test_readable_link_turns_api_addresses_into_pages():
    assert readable_link("https://api.datacite.org/dois/10.6067/xcv808676b") == "https://doi.org/10.6067/xcv808676b"
    assert readable_link("https://api.crossref.org/works/10.1016/j.jas.2020.105123") == "https://doi.org/10.1016/j.jas.2020.105123"
    assert readable_link("https://api.openalex.org/works/W2741809807") == "https://openalex.org/W2741809807"
    assert readable_link("https://api.openalex.org/works/https://doi.org/10.1/x") == "https://doi.org/10.1/x"
    assert readable_link("https://example.org/a.pdf#page=7") == "https://example.org/a.pdf#page=7"
    assert readable_link("") == ""


def test_sources_refuse_this_mac_and_private_networks():
    for url in ("http://127.0.0.1:8080/", "http://localhost/", "http://10.0.0.1/", "http://169.254.169.254/", "file:///etc/passwd"):
        with pytest.raises(RuntimeError):
            checks._source_response(url)


def test_literature_search_falls_back_when_openalex_refuses(monkeypatch):
    """OpenAlex meters requests that carry no key. When it turns one away, Crossref is asked, and the result says which answered."""
    asked = []

    class Reply:
        def __init__(self, status, body):
            self.status_code, self._body = status, body

        def json(self):
            return self._body

        def raise_for_status(self):
            assert self.status_code == 200

    def get(url, params=None, **kwargs):
        asked.append(url)
        if url == checks.OPENALEX:
            return Reply(429, {"error": "Rate limit exceeded", "retryAfter": 3600})
        return Reply(200, {"message": {"items": [{"title": ["A TESS survey"], "DOI": "10.1/x", "issued": {"date-parts": [[2024, 5]]},
                                                  "author": [{"given": "A.", "family": "Observer"}],
                                                  "abstract": "<jats:p>Two  dips.</jats:p>", "is-referenced-by-count": 4}]}})

    monkeypatch.setattr(checks._client, "get", get)
    got = checks.search_literature("two dips", 5)
    assert asked == [checks.OPENALEX, checks.CROSSREF]  # a spent budget is not waited for
    assert got == [{"title": "A TESS survey", "year": 2024, "authors": ["A. Observer"], "doi": "https://doi.org/10.1/x", "open_copy": None,
                    "cited_by": 4, "abstract": "Two dips.", "index": "Crossref"}]


def test_a_refused_page_says_to_log_it(monkeypatch):
    """A publisher that refuses a program gives a message the agent can act on, not a stack of library errors."""
    class Refused:
        status_code = 403
        headers = {"content-type": "text/html"}
        text = "Forbidden"
        content = b"Forbidden"
        url = "https://example.org/paper"

    monkeypatch.setattr(checks, "_fetch_source", lambda *args, **kwargs: Refused())
    with pytest.raises(RuntimeError, match="could_not_open"):
        checks.read_source("https://example.org/paper")


def test_the_free_key_comes_from_the_environment_or_the_keys_file(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(tmp_path / "keys.json"))
    monkeypatch.delenv("ASTROHUNTER_OPENALEX_TOKEN", raising=False)
    assert system.access_key("openalex") == ""
    (tmp_path / "keys.json").write_text('{"openalex": " abc "}', encoding="utf-8")
    assert system.access_key("openalex") == "abc"
    monkeypatch.setenv("ASTROHUNTER_OPENALEX_TOKEN", "env")
    assert system.access_key("openalex") == "env"


def test_concurrent_summaries_survive_the_same_minute(tmp_path, monkeypatch):
    import datetime
    from concurrent.futures import ThreadPoolExecutor
    from astrohunter import project

    class Fixed(datetime.datetime):
        @classmethod
        def now(cls, tz=None):
            return cls(2026, 12, 11, 12, 30, tzinfo=tz)

    p = Project.create(tmp_path / "summaries", "Test", "Test")
    monkeypatch.setattr(project.dt, "datetime", Fixed)
    with ThreadPoolExecutor(max_workers=2) as pool:
        files = list(pool.map(p.summary, ["First observation.", "Second observation."]))
    assert len(set(files)) == 2
    index = p.path("notes", "INDEX.md").read_text()
    for name, text in zip(files, ("First observation.", "Second observation.")):
        assert text in p.path("notes", name).read_text()
        assert index.count(f"({name})") == 1

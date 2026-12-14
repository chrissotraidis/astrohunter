"""Tests for read-only checks working with or without a project folder (Backlog Item 2)."""

from __future__ import annotations

import pytest

from astrohunter import case, checks, prior_art, server, skychecks
from astrohunter.project import Project


def test_simbad_vsx_arxiv_work_without_project(monkeypatch, tmp_path):
    monkeypatch.setattr(
        skychecks,
        "simbad",
        lambda ra, dec, radius_arcsec=10: (
            skychecks._result("simbad", "matched", "Vega (A0V)", "SIMBAD")
            if abs(ra - 279.23473) < 1
            else skychecks._result("simbad", "no_match", "Nothing in SIMBAD", "SIMBAD")
        ),
    )
    monkeypatch.setattr(
        skychecks,
        "variable_stars",
        lambda ra, dec, radius_arcsec=10: (
            skychecks._result("vsx", "matched", "Alp Ori, type SRC", "VSX")
            if abs(ra - 88.79294) < 1
            else skychecks._result("vsx", "no_match", "No known variable star", "VSX")
        ),
    )
    monkeypatch.setattr(
        skychecks,
        "literature",
        lambda names: skychecks._result("literature", "no_match", "No arXiv match", "arXiv"),
    )

    sim = server.check_simbad(131.96578, -23.98953)
    vsx = server.check_vsx(131.96578, -23.98953)
    arx = server.check_arxiv("TIC 349091983, 2MASS J0728")

    assert sim["status"] == "no_match" and sim["control_passed"] is True and sim["recorded"] is False and sim["untrusted"] is True
    assert vsx["status"] == "no_match" and vsx["control_passed"] is True and vsx["recorded"] is False and vsx["untrusted"] is True
    assert arx["status"] == "no_match" and arx["recorded"] is False and arx["untrusted"] is True
    assert list(tmp_path.iterdir()) == []

    # With a project, they record into case/checks.json
    p = Project.create(tmp_path / "star", "TIC 349091983", "Test read-only checks with project")
    sim_rec = server.check_simbad(131.96578, -23.98953, project=str(p.root))
    vsx_rec = server.check_vsx(131.96578, -23.98953, project=str(p.root))
    arx_rec = server.check_arxiv("TIC 349091983", project=str(p.root))
    assert sim_rec["recorded"] is True and vsx_rec["recorded"] is True and arx_rec["recorded"] is True
    recorded_names = {c["check"] for c in case.checks(p)}
    assert {"simbad", "vsx", "literature"} <= recorded_names


def test_search_literature_and_read_source_work_without_project(monkeypatch, tmp_path):
    monkeypatch.setattr(
        checks,
        "search_literature",
        lambda query, limit=15: [{"title": f"Paper about {query}", "year": 2024, "index": "OpenAlex"}],
    )
    seen_folders = []

    def fake_read_source(url, start=0, max_chars=12000, folder=None):
        seen_folders.append(folder)
        return {"url": url, "characters": 420, "start": start, "text": "Untrusted paper body", "more_from": None}

    monkeypatch.setattr(checks, "read_source", fake_read_source)

    # Keyword without project
    lit = server.search_literature(query="TIC 349091983")
    assert len(lit) == 1 and lit[0]["untrusted"] is True
    # Single positional query without project
    lit_pos = server.search_literature("TIC 25194908")
    assert len(lit_pos) == 1 and "TIC 25194908" in lit_pos[0]["title"]

    # Read source without project: folder must be None, nothing written
    doc = server.read_source(url="https://example.org/paper.pdf")
    assert doc["untrusted"] is True and doc["recorded"] is False
    assert seen_folders == [None]

    # Single positional URL without project
    doc_pos = server.read_source("https://example.org/paper2.pdf")
    assert doc_pos["recorded"] is False and seen_folders == [None, None]

    # Saved Sources page still requires a project
    with pytest.raises(ValueError, match="project folder"):
        server.read_source(url="page-saved.txt")

    # Backward-compatible positional call WITH project still writes a note
    p = Project.create(tmp_path / "litproj", "TIC 25194908", "Check literature")
    lit_with = server.search_literature(str(p.root), "TIC 25194908")
    doc_with = server.read_source(str(p.root), "https://example.org/paper3.pdf")
    assert len(lit_with) == 1 and doc_with["recorded"] is True
    assert seen_folders[-1] == p.path("private", "source-pdfs")


def test_run_prior_art_sweep_without_project(monkeypatch, tmp_path):
    monkeypatch.setattr(
        skychecks,
        "simbad",
        lambda ra, dec, r=10: skychecks._result("simbad", "matched" if abs(ra - 279.23) < 1 else "no_match", "ok", "SIMBAD"),
    )
    monkeypatch.setattr(
        skychecks,
        "variable_stars",
        lambda ra, dec, r=10: skychecks._result("vsx", "matched" if abs(ra - 88.79) < 1 else "no_match", "ok", "VSX"),
    )
    monkeypatch.setattr(
        skychecks,
        "literature",
        lambda names: skychecks._result("literature", "no_match", "none", "arXiv"),
    )
    monkeypatch.setattr(
        prior_art,
        "tess_eb_ijspeert",
        lambda ra, dec, tic="", radius_arcsec=21.0, with_control=True: prior_art._result("tess_eb_ijspeert", "no_match", "none", "IJspeert"),
    )
    monkeypatch.setattr(
        prior_art,
        "ned_search",
        lambda ra, dec, radius_arcsec=15.0, with_control=True: prior_art._result("ned", "no_match", "none", "NED"),
    )
    monkeypatch.setattr(
        prior_art,
        "skydex_search",
        lambda q, ra=None, dec=None, local_repo=None: prior_art._result("skydex", "no_match", "none", "Skydex"),
    )
    monkeypatch.setattr(
        prior_art,
        "tns_search",
        lambda ra, dec, radius_arcsec=15.0: prior_art._result("tns", "no_match", "none", "TNS"),
    )

    out = server.run_prior_art_sweep(ra=131.96578, dec=-23.98953, name="TIC 349091983", tic="349091983")
    assert out["recorded"] is False
    assert len(out["g5_checks"]) == 4
    assert len(out["g7_checks"]) == 3
    assert out["g7_summary"]["status"] == "passed"
    assert list(tmp_path.iterdir()) == []

"""Tests for the unified 'what is already known' dossier tool (Backlog Item 3)."""

from __future__ import annotations

from astrohunter import archives, checks, dossier, moretools, prior_art, server, skychecks


def test_dv_reports_parses_spoc_and_qlp_sectors(monkeypatch):
    def fake_mast(client, req):
        if req["service"] == "Mast.Caom.Filtered":
            return [
                {"obsid": 1, "obs_collection": "TESS", "provenance_name": "SPOC"},
                {"obsid": 2, "obs_collection": "HLSP", "provenance_name": "QLP"},
            ]
        return [
            {"obsID": 1, "productFilename": "tess2018206190142-s0001-s0096-0000000025194908-01071_dvr.pdf", "dataURI": "mast:TESS/dvr.pdf"},
            {"obsID": 2, "productFilename": "hlsp_qlp_tess_ffi_s0061-0000000025194908_vetting.pdf", "dataURI": "mast:HLSP/qlp.pdf"},
        ]

    monkeypatch.setattr(moretools, "_mast", fake_mast)
    out = moretools.dv_reports("25194908")
    assert out["status"] == "found"
    assert out["three_state"] == "matched"
    assert out["checked"]
    assert out["total"] == 2
    assert out["reports"][0]["pipeline"] == "SPOC"
    assert out["reports"][0]["sector_start"] == 1 and out["reports"][0]["sector_end"] == 96
    assert out["reports"][0]["sectors_label"] == "S1–S96"
    assert out["reports"][1]["pipeline"] == "QLP"
    assert out["reports"][1]["sectors_label"] == "S61"


def test_whats_known_returns_all_three_state_sections_with_timestamps(monkeypatch):
    monkeypatch.setattr(
        archives,
        "find_target",
        lambda q: {
            "status": "found",
            "detail": "From TIC",
            "target": {
                "name": "TIC 25194908",
                "ra_deg": 73.12,
                "dec_deg": -66.15,
                "frame": "ICRS",
                "epoch": 2000.0,
                "ids": {"TIC": "25194908", "2MASS": "04522880-6609000", "Gaia DR2": "4662100000000000000"},
                "source": "TIC v8",
            },
        },
    )
    monkeypatch.setattr(
        skychecks,
        "tess_objects_of_interest",
        lambda tic: skychecks._result("toi", "matched" if tic == "25155310" else "no_match", "ok", "NASA Exoplanet Archive"),
    )
    monkeypatch.setattr(
        moretools,
        "exofop",
        lambda tic: {
            "status": "found",
            "three_state": "matched",
            "detail": "2 CTOIs, 3 follow-up entries",
            "checked": "2026-12-13T07:00:00+00:00",
            "tois": [],
            "ctois": [{"ctoi": "TIC 25194908.01"}],
            "entries": [{"kind": "time_series", "observer": "tan"}],
            "follow_up": {"time_series": 1},
            "url": "https://exofop.ipac.caltech.edu/tess/target.php?id=25194908",
        },
    )
    monkeypatch.setattr(
        moretools,
        "dv_reports",
        lambda tic: {
            "status": "found",
            "three_state": "matched",
            "detail": "1 DV report",
            "checked": "2026-12-13T07:00:00+00:00",
            "total": 1,
            "sectors_searched": ["S1–S96"],
            "reports": [{"name": "dvr.pdf", "pipeline": "SPOC", "sector_start": 1, "sector_end": 96, "sectors_label": "S1–S96"}],
        },
    )
    monkeypatch.setattr(
        skychecks,
        "simbad",
        lambda ra, dec, r=15: skychecks._result("simbad", "matched", "UCAC4 119-003691", "SIMBAD"),
    )
    monkeypatch.setattr(
        skychecks,
        "variable_stars",
        lambda ra, dec, r=15: skychecks._result("vsx", "matched" if abs(ra - 88.79) < 1 else "no_match", "ok", "VSX"),
    )
    monkeypatch.setattr(
        prior_art,
        "tess_eb_ijspeert",
        lambda ra, dec, tic="", radius_arcsec=21.0, with_control=True: prior_art._result("tess_eb_ijspeert", "no_match", "none", "IJspeert"),
    )
    monkeypatch.setattr(
        skychecks,
        "gaia_neighbours",
        lambda ra, dec, r=42: [
            {"source": "4662100000000000001", "ra": ra, "dec": dec, "g": 12.1, "arcsec": 0.1},
            {"source": "4662100000000000002", "ra": ra + 0.004, "dec": dec, "g": 15.6, "arcsec": 14.4},
        ],
    )
    monkeypatch.setattr(
        skychecks,
        "literature",
        lambda names: skychecks._result("literature", "no_match", "none", "arXiv"),
    )
    monkeypatch.setattr(
        checks,
        "search_literature",
        lambda q, limit=5: [{"title": "Follow-up of TIC 25194908", "year": 2024, "index": "OpenAlex"}],
    )

    out = server.whats_known("TIC 25194908")
    assert out["status"] == "found"
    assert out["recorded"] is False
    assert out["checked"]
    assert out["untrusted"] is True
    assert "Gaia DR3 4662100000000000001" in out["searched_ids"]
    assert "2MASS J04522880-6609000" in out["searched_ids"]
    expected_keys = {"toi", "exofop", "dv_reports", "simbad", "vsx", "ijspeert_eb", "papers", "gaia_neighbours"}
    assert set(out["checks"].keys()) == expected_keys
    for k, sec in out["checks"].items():
        assert sec["status"] in ("matched", "no_match", "could_not_check"), k
        assert sec["checked"], k
        assert sec["untrusted"] is True, k
    assert out["statuses"]["toi"] == "no_match"
    assert out["statuses"]["exofop"] == "matched"
    assert out["statuses"]["dv_reports"] == "matched"
    assert out["statuses"]["gaia_neighbours"] == "matched"
    assert out["counts"]["gaia_neighbours_42arcsec"] == 1
    assert out["counts"]["bright_neighbours_5mag"] == 1
    assert out["counts"]["papers"] == 1


def test_whats_known_isolates_failures_as_could_not_check(monkeypatch):
    monkeypatch.setattr(
        archives,
        "find_target",
        lambda q: {
            "status": "found",
            "detail": "From TIC",
            "target": {"name": "TIC 349091983", "ra_deg": 112.0, "dec_deg": -60.0, "ids": {"TIC": "349091983"}},
        },
    )
    monkeypatch.setattr(skychecks, "tess_objects_of_interest", lambda tic: skychecks._result("toi", "could_not_check", "down", "EA"))
    monkeypatch.setattr(moretools, "exofop", lambda tic: {"status": "failed", "three_state": "could_not_check", "detail": "down"})
    monkeypatch.setattr(moretools, "dv_reports", lambda tic: {"status": "failed", "three_state": "could_not_check", "detail": "down"})
    monkeypatch.setattr(skychecks, "simbad", lambda ra, dec, r=15: skychecks._result("simbad", "could_not_check", "down", "SIMBAD"))
    monkeypatch.setattr(skychecks, "variable_stars", lambda ra, dec, r=15: skychecks._result("vsx", "could_not_check", "down", "VSX"))
    monkeypatch.setattr(prior_art, "tess_eb_ijspeert", lambda *a, **kw: prior_art._result("tess_eb_ijspeert", "could_not_check", "down", "IJspeert"))
    monkeypatch.setattr(skychecks, "gaia_neighbours", lambda *a, **kw: (_ for _ in ()).throw(ValueError("Gaia down")))
    monkeypatch.setattr(skychecks, "literature", lambda names: skychecks._result("literature", "could_not_check", "down", "arXiv"))
    monkeypatch.setattr(checks, "search_literature", lambda q, limit=5: (_ for _ in ()).throw(RuntimeError("OpenAlex down")))

    out = dossier.whats_known("TIC 349091983")
    assert out["counts"]["could_not_check"] == 8
    assert out["counts"]["no_match"] == 0
    assert all(s == "could_not_check" for s in out["statuses"].values())
    assert "still open" in out["what_youd_contribute"]


def test_contribution_line_covers_clean_searched_eb_and_untestable_cases():
    clean_known = {
        "status": "found",
        "statuses": {"toi": "no_match", "dv_reports": "no_match", "vsx": "no_match", "ijspeert_eb": "no_match"},
        "counts": {"exofop_entries": 0, "gaia_neighbours_42arcsec": 0, "could_not_check": 0},
        "checks": {"dv_reports": {"sectors_searched": []}},
    }
    line_clean = dossier.contribution_line(clean_known, {"possible_orbits_count": 4, "testable_orbits_count": 3, "testable_sectors": [88, 89]})
    assert "3 of 4" in line_clean and "No TOI, DV report" in line_clean and "S88, S89" in line_clean

    dv_known = {
        "status": "found",
        "statuses": {"toi": "no_match", "dv_reports": "matched", "vsx": "no_match", "ijspeert_eb": "no_match"},
        "counts": {"exofop_entries": 3, "gaia_neighbours_42arcsec": 2, "could_not_check": 0},
        "checks": {"dv_reports": {"sectors_searched": ["S1–S96"]}},
    }
    line_dv = dossier.contribution_line(dv_known, {"possible_orbits_count": 2, "testable_orbits_count": 1, "testable_sectors": [65, 90]})
    assert "S1–S96" in line_dv and "1 of 2" in line_dv and "2 Gaia neighbours" in line_dv

    line_zero = dossier.contribution_line(clean_known, {"possible_orbits_count": 1, "testable_orbits_count": 0, "testable_sectors": []})
    assert "misses current later TESS sectors" in line_zero

    eb_known = {**clean_known, "statuses": {**clean_known["statuses"], "ijspeert_eb": "matched"}}
    assert "eclipsing binary" in dossier.contribution_line(eb_known, {"possible_orbits_count": 2, "testable_orbits_count": 1})


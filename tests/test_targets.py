"""Where to look: the published two-dip list, and a project started straight from a star."""

from astrohunter import server, targets


def test_the_published_list_has_85_stars_with_their_dips():
    rows = targets.duotransits()
    assert len(rows) == 85
    tic = targets.duotransit("TIC 1504460")
    assert tic["dips_btjd"] == [1528.39739, 2261.1199] and tic["duration_hours"] == 3.78 and tic["later_sectors"] == [88, 89, 99]


def test_suggestions_rank_by_testable_orbits_and_skip_what_is_asked():
    first = targets.two_dip_targets(3)
    assert len(first) == 3 and all(t["later_sectors"] for t in first)
    assert first[0]["testable_orbits_count"] >= first[-1]["testable_orbits_count"]
    for item in first:
        assert "Flat data at the predicted times would rule out" in item["reveal_worth"]
        assert 0 <= item["testable_orbits_count"] <= item["possible_orbits_count"]
    again = targets.two_dip_targets(3, skip=[first[0]["tic"]])
    assert first[0]["tic"] not in [t["tic"] for t in again]


def test_suggestions_with_archive_enrichment_ranks_and_flags_spoilers(monkeypatch):
    from astrohunter import dossier, orbits

    def fake_cov(tic):
        # Make 25194908 have 1 testable orbit (S65), 349091983 have 0 testable orbits
        if tic == "25194908":
            return {
                "status": "found",
                "existing": [{"sector": s, "start_btjd": orbits.sector_span(s)[0], "stop_btjd": orbits.sector_span(s)[1], "role": "existing"} for s in range(1, 14)],
                "later": [{"sector": 65, "start_btjd": 3068.73, "stop_btjd": 3096.59, "role": "later", "has_light_curve": True}],
            }
        return {
            "status": "found",
            "existing": [{"sector": s, "start_btjd": orbits.sector_span(s)[0], "stop_btjd": orbits.sector_span(s)[1], "role": "existing"} for s in list(range(1, 14)) + list(range(27, 40))],
            "later": [{"sector": 61, "start_btjd": 2962.79, "stop_btjd": 2988.22, "role": "later", "has_light_curve": True}],
        }

    def fake_known(query, apply_spoiler_guard=True):
        if "25194908" in query:
            return {
                "status": "found",
                "checked": "2026-12-13T07:15:00+00:00",
                "counts": {"matched": 4, "no_match": 4, "could_not_check": 0, "dv_reports": 3, "exofop_entries": 3, "gaia_neighbours_42arcsec": 2},
                "statuses": {"dv_reports": "matched", "exofop": "matched"},
                "checks": {"dv_reports": {"status": "matched", "sectors_searched": ["S1–S96"]}},
                "spoiler_guard": {"status": "held", "held_count": 6, "warnings": ["DV S1–S96 covers held-back sectors"]},
            }
        return {
            "status": "found",
            "checked": "2026-12-13T07:15:00+00:00",
            "counts": {"matched": 2, "no_match": 6, "could_not_check": 0, "dv_reports": 0, "exofop_entries": 0, "gaia_neighbours_42arcsec": 1},
            "statuses": {"dv_reports": "no_match", "exofop": "matched"},
            "checks": {"dv_reports": {"status": "no_match", "sectors_searched": []}},
            "spoiler_guard": {"status": "clear", "held_count": 0, "warnings": []},
        }

    monkeypatch.setattr(orbits, "fetch_star_coverage", fake_cov)
    monkeypatch.setattr(dossier, "whats_known", fake_known)

    got = server.suggest_two_dip_targets(count=2, check_archives=True, tics="349091983,25194908")["targets"]
    assert len(got) == 2
    # 25194908 has testable orbits > 0 so it must rank ahead of 349091983 (0 testable orbits)
    assert got[0]["tic"] == "25194908"
    assert got[0]["pipeline_search_done"] is True
    assert got[0]["pipeline_sectors_searched"] == ["S1–S96"]
    assert got[0]["spoiler_risk"] == "high"
    assert got[0]["known_counts"]["dv_reports"] == 3
    assert got[1]["tic"] == "349091983"
    assert got[1]["pipeline_search_done"] is False
    assert got[1]["spoiler_risk"] == "low"


def test_start_target_makes_a_project_with_its_case(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_PROJECTS_HOME", str(tmp_path))
    monkeypatch.setattr(server.archives, "find_target", lambda q: {"status": "found", "target": {
        "name": "TIC 1504460", "ra_deg": 131.97, "dec_deg": -23.99, "frame": "ICRS", "epoch": 2000.0, "ids": {"TIC": "1504460"}, "source": "test"}})
    made = server.start_target("TIC 1504460", "q")
    assert made["project"].endswith("tic-1504460")
    assert made["published_two_dips"]["dips_btjd"] == [1528.39739, 2261.1199]
    assert (tmp_path / "tic-1504460" / "case" / "target.json").exists()
    monkeypatch.setattr(server.archives, "find_target", lambda q: {"status": "empty", "detail": "nothing"})
    assert server.start_target("nowhere", "q")["status"] == "empty"

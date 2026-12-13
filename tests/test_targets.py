"""Where to look: the published two-dip list, and a project started straight from a star."""

from astrohunter import server, targets


def test_the_published_list_has_85_stars_with_their_dips():
    rows = targets.duotransits()
    assert len(rows) == 85
    tic = targets.duotransit("TIC 1504460")
    assert tic["dips_btjd"] == [1528.39739, 2261.1199] and tic["duration_hours"] == 3.78 and tic["later_sectors"] == [88, 89, 99]


def test_suggestions_favour_later_sectors_and_skip_what_is_asked():
    first = targets.two_dip_targets(3)
    assert len(first) == 3 and all(t["later_sectors"] for t in first)
    assert len(first[0]["later_sectors"]) >= len(first[-1]["later_sectors"])
    for item in first:
        assert "Flat data at the predicted times would rule out" in item["reveal_worth"]
        assert 0 <= item["testable_orbits_count"] <= item["possible_orbits_count"]
    again = targets.two_dip_targets(3, skip=[first[0]["tic"]])
    assert first[0]["tic"] not in [t["tic"] for t in again]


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

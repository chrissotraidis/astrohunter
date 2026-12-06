"""Checks against the real services. Run with: pytest -m live"""


import pytest

from astrohunter import server

pytestmark = pytest.mark.live


def test_sources_can_be_found_and_read(tmp_path):
    from astrohunter.project import Project
    root = str(Project.create(tmp_path / "reading", "Reading check", "Can a source be opened?").root)
    found = server.search_literature(root, "TESS duotransit candidates")
    assert found and any(work["abstract"] for work in found)
    page = server.read_source(root, "https://en.wikipedia.org/wiki/Transiting_Exoplanet_Survey_Satellite")
    assert "TESS" in page["text"] and page["more_from"]
    paper = server.read_source(root, "https://arxiv.org/pdf/1706.03762")
    assert paper["characters"] > 10_000 and "attention" in paper["text"].lower()


@pytest.mark.live
def test_the_archives_list_and_fetch_tic_1504460(tmp_path):
    """MAST lists the light curves the research replay used, and one of them fetches with its recorded SHA-256."""
    import json as _json
    from pathlib import Path
    from astrohunter import archives
    manifest = _json.loads((Path(__file__).parent / "fixtures" / "tic1504460.json").read_text())
    found = archives.find_target("TIC 1504460")
    assert found["status"] == "found"
    t = found["target"]
    listed = archives.tess_light_curves("1504460", t["ra_deg"], t["dec_deg"])
    assert listed["status"] == "found"
    by_id = {o["id"]: o for o in listed["observations"]}
    for product in manifest["products"]:
        assert by_id[product["id"]]["url"] == product["url"]
    qlp99 = next(p for p in manifest["products"] if p["id"] == "TESS-S0099-QLP")
    got = archives.fetch(qlp99["url"], tmp_path, qlp99["file"], expected_sha256=qlp99["sha256"])
    assert got["sha256"] == qlp99["sha256"]


@pytest.mark.live
def test_the_archives_find_wise_0855():
    from astrohunter import archives
    found = archives.find_target("WISE J085510.83-071442.5")
    assert found["status"] == "found"
    frames = archives.wise_frames(found["target"]["ra_deg"], found["target"]["dec_deg"])
    assert frames["status"] == "found" and len(frames["observations"]) > 36

@pytest.mark.live
def test_the_blink_lands_on_wise_0855_and_a_neighbouring_track_misses(tmp_path):
    """The 36 NEOWISE exposures the research used: three seasons predict WISE 0855-0714 within 0.45 pixel in the
    fourth, and in the field one step north-west of it the one possible track misses (research: 23.7 pixels)."""
    import json as _json
    from pathlib import Path
    import numpy as np
    from astrohunter import archives, images
    here = Path(__file__).parent / "fixtures" / "wise"
    frames = _json.loads((here / "wise0855_frames.json").read_text())
    cache = Path(__file__).parents[1] / ".cache" / "wise"
    by_epoch = {}
    for row in frames:
        name = row["url"].rsplit("/", 1)[-1]
        archives.fetch(row["url"], cache, name, expected_sha256=row["sha256"])
        by_epoch.setdefault(row["epoch"], []).append(cache / name)
    mjd = _json.loads((here / "wise0855_motion.json").read_text())["epochs_mjd"]

    def blink(ra, dec):
        _, sky = images.grid(ra, dec)
        stacks = np.asarray([images.stack(by_epoch[e], sky) for e in sorted(by_epoch)])
        proposed = images.propose_tracks(stacks[:3], mjd[:3], mjd[3])
        return images.check_held_back(proposed["proposals"], stacks[:3], stacks[3])

    centre = (133.7795, -7.244)
    found = blink(*centre)
    assert len(found) == 1 and found[0]["lands"] and abs(found[0]["offset_pixels"] - 0.447) < 0.01

    neighbour = blink(centre[0] + 0.09 / np.cos(np.deg2rad(centre[1])), centre[1] - 0.09)
    assert len(neighbour) == 1 and not neighbour[0]["lands"] and neighbour[0]["offset_pixels"] > 20

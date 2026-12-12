"""The archive tools on recorded answers: finding a target, listing TESS light curves and NEOWISE exposures, and
telling found, off coverage, empty and failed apart. scripts/record_archive_fixtures.py recorded the answers."""

import json
from pathlib import Path

import httpx
import pytest

from astrohunter import archives, case
from astrohunter.project import Project

RECORDED = Path(__file__).parent / "fixtures" / "archives"


def answer(name: str) -> httpx.Response:
    return httpx.Response(200, text=(RECORDED / name).read_text())


def recorded(request: httpx.Request) -> httpx.Response:
    url = str(request.url)
    if "invoke" in url:
        service = json.loads(dict(httpx.QueryParams(request.content.decode()))["request"])["service"]
        return answer({"Mast.Catalogs.Filtered.Tic": "tic_1504460.json", "Mast.Caom.Filtered": "caom_1504460.json",
                       "Mast.Caom.Products": "products_1504460.json"}[service])
    if "tesscut" in url:
        return answer("tesscut_1504460.json")
    if "sesame" in url:
        return answer("sesame_wise0855.xml")
    if "ibe" in url:
        return answer("ibe_wise0855.tbl")
    raise AssertionError(f"unexpected request {url}")


@pytest.fixture
def archive(monkeypatch):
    def use(handler):
        monkeypatch.setattr(archives, "_client", lambda: httpx.Client(transport=httpx.MockTransport(handler)))
    use(recorded)
    return use


def test_positions_are_read_in_both_forms():
    assert archives.parse_position("131.9658 -23.9895") == (131.9658, -23.9895)
    ra, dec = archives.parse_position("08h47m51.786s -23d59m22.30s")
    assert abs(ra - 131.965775) < 1e-5 and abs(dec + 23.989528) < 1e-5
    assert archives.parse_position("400 10") is None
    assert archives.parse_position("Vega") is None


def test_a_tic_number_gives_its_star(archive):
    found = archives.find_target("TIC 1504460")
    assert found["status"] == "found"
    t = found["target"]
    assert t["ids"]["TIC"] == "1504460" and t["ids"]["Gaia DR2"] == "5653790563570017280"
    assert abs(t["ra_deg"] - 131.965775) < 1e-5 and t["frame"] == "ICRS"


def test_a_name_goes_to_sesame_with_its_motion(archive):
    found = archives.find_target("WISE J085510.83-071442.5")
    assert found["status"] == "found"
    assert found["target"]["kind"] == "BD*"
    assert found["target"]["proper_motion_mas_yr"]["ra_cosdec"] < -8000


def test_the_light_curves_of_tic_1504460(archive):
    listed = archives.tess_light_curves("1504460", 131.965775173441, -23.9895276581871)
    assert listed["status"] == "found"
    ids = [o["id"] for o in listed["observations"]]
    for wanted in ["TESS-S0088-SPOC", "TESS-S0088-QLP", "TESS-S0089-SPOC", "TESS-S0089-QLP", "TESS-S0099-QLP"]:
        assert wanted in ids
    manifest = json.loads((Path(__file__).parent / "fixtures" / "tic1504460.json").read_text())
    by_id = {o["id"]: o for o in listed["observations"]}
    for product in manifest["products"]:
        assert by_id[product["id"]]["url"] == product["url"], "the URL the research replay used"
    assert by_id["TESS-S0088-SPOC"]["cadence_s"] == 120 and by_id["TESS-S0088-QLP"]["cadence_s"] == 200
    assert all(o["time_system"] == "BTJD" for o in listed["observations"])


def test_neowise_exposures_come_in_seasons(archive):
    listed = archives.wise_frames(133.81890825, -7.247048)
    assert listed["status"] == "found"
    frames = listed["observations"]
    assert frames and all(f["band"] == "W2" and f["url"].endswith("-w2-int-1b.fits") for f in frames)
    seasons = [f["season"] for f in frames]
    assert seasons == sorted(seasons)


def test_off_coverage_empty_and_failed_are_three_answers(archive):
    archive(lambda r: httpx.Response(200, json={"results": []}))
    off = archives.tess_light_curves("1", 10.0, 10.0)
    assert off["status"] == "off_coverage" and "has not observed" in off["detail"]

    def observed_but_no_light_curve(request):
        if "tesscut" in str(request.url):
            return answer("tesscut_1504460.json")
        return httpx.Response(200, json={"data": []})
    archive(observed_but_no_light_curve)
    empty = archives.tess_light_curves("1", 10.0, 10.0)
    assert empty["status"] == "empty" and "no SPOC or QLP light curve" in empty["detail"]

    archive(lambda r: httpx.Response(503, text="down for maintenance"))
    failed = archives.tess_light_curves("1", 10.0, 10.0)
    assert failed["status"] == "failed" and "Nothing is known yet" in failed["detail"]
    assert archives.find_target("TIC 1")["status"] == "failed"
    assert archives.wise_frames(10.0, 10.0)["status"] == "failed"


def test_coverage_names_the_survey_that_misses_a_position(archive):
    """New project shows one row per survey, so a position TESS never looked at says so while NEOWISE is found."""
    from astrohunter import server

    def tess_never_looked(request):
        if "tesscut" in str(request.url):
            return httpx.Response(200, json={"results": []})
        return recorded(request)
    archive(tess_never_looked)
    covered = server.target_coverage("133.8189 -7.2470")
    assert covered["tess"] == {"status": "off_coverage", "detail": "TESS has not observed this position.", "sectors": []}
    assert covered["neowise"]["status"] == "found" and covered["neowise"]["exposures"] > 0


def test_a_fetched_file_keeps_its_checksum(tmp_path, archive):
    archive(lambda r: httpx.Response(200, content=b"SIMPLE  = T"))
    got = archives.fetch("https://example.org/a.fits", tmp_path, "a.fits")
    assert got["bytes"] == 11 and len(got["sha256"]) == 64
    again = archives.fetch("https://example.org/a.fits", tmp_path, "a.fits", expected_sha256=got["sha256"])
    assert again == got
    with pytest.raises(ValueError, match="does not match"):
        archives.fetch("https://example.org/a.fits", tmp_path, "a.fits", expected_sha256="0" * 64)
    assert (tmp_path / "a.fits.mismatch").exists()


def test_irsa_invalid_replies_are_not_missing_coverage(archive):
    sample = (RECORDED / "ibe_wise0855.tbl").read_text()
    header = "\n".join(line for line in sample.splitlines() if line.startswith(("\\", "|")))
    empty = header.replace("RowsRetrieved = 80", "RowsRetrieved = 0")
    for body in ("<html>Unavailable</html>", header, empty.replace("'OK'", "'ERROR'"), sample + "\nbad row"):
        archive(lambda r: httpx.Response(200, text=body))
        assert archives.wise_frames(10, 10)["status"] == "failed"
    archive(lambda r: httpx.Response(200, text=empty))
    assert archives.wise_frames(10, 10)["status"] == "off_coverage"

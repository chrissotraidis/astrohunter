"""Checks on a target: catalogues with a mirror, known asteroids, quality flags, and the rules they feed."""

import json

import httpx
import numpy as np
import pytest

from astrohunter import case, server, skychecks
from astrohunter.project import Project

SIMBAD_EB = {"metadata": [{"name": "main_id"}, {"name": "otype"}, {"name": "sep"}], "data": [["UCAC3 56-8629", "EB*", 0.01]]}
VSX_TSV = "#\n#Coosys\tJ2000\nName\tType\tPeriod\n\t\td\n---\t---\t---\nASASSN-V J041621.65-620046.4\tEA\t0.55564\n"
EB_TSV = "#\nTIC\tPer\tMorph\n\td\t\n---\t---\t---\n0038586438\t1.1112853\t0.368\n"


@pytest.fixture
def answers(monkeypatch):
    def use(handler):
        monkeypatch.setattr(skychecks, "_client", lambda: httpx.Client(transport=httpx.MockTransport(handler)))
    return use


def test_a_known_eclipsing_binary_is_flagged_through_the_mirror(answers):
    def mirror_only(request):
        url = str(request.url)
        if "unistra" in url:
            return httpx.Response(404, text="Page unavailable")
        if "sim-tap" in url:
            return httpx.Response(200, json=SIMBAD_EB)
        if "B%2Fvsx" in url or "B/vsx" in url:
            return httpx.Response(200, text=VSX_TSV)
        return httpx.Response(200, text=EB_TSV)
    answers(mirror_only)
    s = skychecks.simbad(64.09, -62.01)
    assert s["status"] == "matched" and "EB*" in s["words"] and "cfa.harvard.edu" in s["url"]
    v = skychecks.variable_stars(64.09, -62.01)
    assert v["status"] == "matched" and "type EA" in v["words"]
    eb = skychecks.tess_eclipsing_binaries("38586438")
    assert eb["status"] == "matched" and "1.1112853" in eb["words"]


def test_a_source_that_does_not_answer_leaves_the_check_open(answers):
    answers(lambda r: httpx.Response(503))
    for result in (skychecks.simbad(1, 1), skychecks.variable_stars(1, 1), skychecks.tess_eclipsing_binaries("1"),
                   skychecks.tess_objects_of_interest("1"), skychecks.literature(["TIC 1"])):
        assert result["status"] == "could_not_check"


def test_no_asteroid_is_an_answer(answers):
    answers(lambda r: httpx.Response(204))
    assert skychecks.known_asteroids(133.79, -7.24, 60416.06)["status"] == "no_match"


def test_closer_look_waits_for_pixels_a_catalogue_and_a_second_opinion(tmp_path):
    p = Project.create(tmp_path / "t", "t", "q", [])
    case.set_target(p, "TIC 1", 10.0, 10.0, {"TIC": "1"})
    case.add_observation(p, {"id": "TESS-S0001-SPOC", "instrument": "TESS", "product": "x", "url": "x", "sha256": "a" * 64,
                             "time_system": "BTJD", "held_back": True})
    case.save_prediction(p, "transit_windows", {}, [{"observation_ids": ["TESS-S0001-SPOC"], "center": 1.0, "time_system": "BTJD"}], by="T")
    with pytest.raises(ValueError) as refused:
        case.decide(p, "closer_look", "dims", "T")
    assert "pixels" in str(refused.value) and "catalogue" in str(refused.value) and "second model" in str(refused.value)

    case.add_checks(p, [{"check": "pixels", "status": "matched", "words": "on target", "source": "SPOC target pixels", "about": "sector 1"},
                        {"check": "simbad", "status": "could_not_check", "words": "SIMBAD did not answer", "source": "SIMBAD", "about": "target"}])
    assert case.blockers(p, "closer_look") == ["no catalogue has been searched", "no second model has given its opinion"]
    case.add_checks(p, [{"check": "simbad", "status": "no_match", "words": "Nothing in SIMBAD", "source": "SIMBAD", "about": "target"}])
    assert case.blockers(p, "closer_look") == ["no second model has given its opinion"]
    assert case.decide(p, "artefact", "noise", "T")["words"] == "Artefact"   # other decisions have no conditions


def test_reasons_sort_checks_into_for_against_and_open(tmp_path):
    p = Project.create(tmp_path / "r", "r", "q", [])
    case.add_checks(p, [{"check": "pixels", "status": "matched", "words": "Most light lost 0.3 pixel (6″) from the target", "source": "SPOC target pixels", "about": "sector 89"},
                        {"check": "tess_eb", "status": "matched", "words": "A known eclipsing binary", "source": "Prša et al. 2022", "about": "target"},
                        {"check": "vsx", "status": "could_not_check", "words": "The variable star index did not answer", "source": "VSX", "about": "target"},
                        {"check": "toi", "status": "no_match", "words": "No TOI", "source": "NASA Exoplanet Archive", "about": "target"}])
    r = case.reasons(p)
    assert any("0.3 pixel" in x for x in r["for"])
    assert any("eclipsing binary" in x for x in r["against"])
    assert any("did not answer" in x for x in r["open"])
    assert not any("No TOI" in x for x in r["for"] + r["against"] + r["open"])


def test_a_check_that_could_not_be_done_leaves_the_earlier_answer(tmp_path):
    """Run again offline, or while an archive is down, a check keeps what it found before."""
    p = Project.create(tmp_path / "o", "o", "q", [])
    case.add_checks(p, [{"check": "toi", "status": "matched", "words": "TOI-114", "source": "NASA Exoplanet Archive", "about": "target"}])
    case.add_checks(p, [{"check": "toi", "status": "could_not_check", "words": "did not answer", "source": "NASA Exoplanet Archive", "about": "target"},
                        {"check": "vsx", "status": "could_not_check", "words": "did not answer", "source": "VSX", "about": "target"}])
    kept = {c["check"]: c["status"] for c in case.checks(p)}
    assert kept == {"toi": "matched", "vsx": "could_not_check"}


def test_a_momentum_dump_in_the_window_is_flagged(tmp_path):
    from astropy.io import fits
    time = np.arange(0, 2, 2 / 1440)
    quality = np.zeros(time.size, dtype=np.int32)
    quality[np.argmin(abs(time - 1.0))] = skychecks.MOMENTUM_DUMP
    path = tmp_path / "lc.fits"
    fits.HDUList([fits.PrimaryHDU(), fits.BinTableHDU.from_columns([fits.Column("TIME", "D", array=time),
                                                                    fits.Column("QUALITY", "J", array=quality)])]).writeto(path)
    assert skychecks.quality(path, 1.0, 3.0)["status"] == "matched"
    assert skychecks.quality(path, 0.5, 3.0)["status"] == "no_match"

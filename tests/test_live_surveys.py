"""Small live controls. An unavailable archive is never a passing empty cone."""

import pytest

from astrohunter import precovery, prior_art, roman, spectra_radio, surveys

pytestmark = pytest.mark.live
TARGET = (131.96578, -23.98953)


def test_roman_public_product():
    listed = roman.roman_list("1083", "L2", max_keys=1)
    assert listed["status"] == "ok" and listed["count"] == 1, listed
    header = roman.roman_get(listed["files"][0]["key"], byte_range=(0, 127))
    assert header["status"] == "ok" and header["bytes"] == 128, header


@pytest.mark.parametrize("query,field", [
    (surveys.gaia_dr4_tap, "sources"),
    (precovery.ps1_cutout, "cutouts"),
    (spectra_radio.spherex_spectral_image, "observations"),
    (prior_art.ned_search, "rows"),
])
def test_known_target(query, field):
    answer = query(*TARGET)
    assert answer["status"] == "matched" and answer[field], answer


def test_ijspeert_binary():
    answer = prior_art.tess_eb_ijspeert(305.55469, 39.97939, tic="13433235")
    assert answer["status"] == "matched", answer
    assert answer["rows"][0]["TIC"].strip() == "13433235"


@pytest.mark.parametrize("survey,ra,dec", [("lotss", 170.42784, 46.92836), ("racs", 10.15932, -6.52124)])
def test_radio_source(survey, ra, dec):
    answer = spectra_radio.lotss_cone(ra, dec, survey=survey)
    assert answer["status"] == "matched" and answer["sources"], answer


def test_desi_target_id_preserves_all_digits():
    answer = spectra_radio.desi_spectrum(251.535903, 25.290052, radius_arcsec=1.8)
    assert answer["status"] == "matched", answer
    assert "39628379988689587" in {row["targetid"] for row in answer["spectra"]}


def test_decam_measurements():
    answer = precovery.decam_precovery(270.623441, -37.294578, radius_arcsec=1.8, limit=3)
    assert answer["status"] == "matched" and answer["detections"], answer
    assert all(row["mjd"] > 0 for row in answer["detections"])


def test_spherex_range_is_a_fits_header():
    import hashlib
    url = ("https://nasa-irsa-spherex.s3.amazonaws.com/dr1/level2/2025W17_4B/l2b-v27-2026-196/2/"
           "level2_2025W17_4B_0044_1D2_spx_l2b-v27-2026-196.fits")
    answer = spectra_radio.spherex_spectral_image(*TARGET, s3_url=url, byte_range=(0, 7))
    assert answer["status"] == "ok" and answer["sha256"] == hashlib.sha256(b"SIMPLE  ").hexdigest(), answer


def test_toi_returns_exact_target_for_review():
    from astrohunter import skychecks
    answer = skychecks.tess_objects_of_interest("307210830")
    assert answer["status"] == "matched", answer
    assert all(str(row["tid"]) == "307210830" for row in answer["rows"])

"""Offline tests for second-epoch precovery, Pan-STARRS1, DECam/NSC, Gaia DR4, Rubin brokers, ZTF,
and same-field control-star photometry (WAVE_LOOP W5)."""

from __future__ import annotations

import httpx

from astrohunter import case, precovery, surveys, verify
from astrohunter.project import Project


def _resp(status: int, *, text: str = "", json_data=None) -> httpx.Response:
    req = httpx.Request("GET", "https://example.test/")
    if json_data is not None:
        return httpx.Response(status, json=json_data, request=req)
    return httpx.Response(status, text=text, request=req)


def test_propagate_short_arc_builds_branches_and_depth_warning():
    out = precovery.propagate_short_arc(
        ra_deg=303.0,
        dec_deg=-20.0,
        mjd_0=61018.0,
        rate_ra_arcsec_hr=-3.0,
        rate_dec_arcsec_hr=-0.5,
        target_mjd=60650.0,
        sigma_rate_arcsec_hr=0.05,
        claimed_mag=25.2,
    )
    assert len(out["inferred"]["branches"]) == 2
    assert out["inferred"]["branches"][0]["label"] == "inner_centaur"
    assert out["inferred"]["branches"][1]["label"] == "outer_tno"
    assert out["inferred"]["search_radius_3sigma_arcsec"] > 2.0
    assert any("too faint" in w for w in out["depth_warnings"])


def test_ps1_cutout_and_decam_precovery_log_egress(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "precov", "TNO-1", "Precover short arc")
    case.set_target(p, "TNO-1", 303.0, -20.0, {}, source="test")

    class FakeClient:
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def get(self, url, params=None, **kwargs):
            if "ps1filenames.py" in url:
                return _resp(200, text="projcell subcell ra dec filter mjd type filename shortname\n1 2 303 -20 r 56000 stack /rings.v3/skycell.fits sc.fits\n")
            if url.endswith("/query/query"):
                return _resp(200, text="objectid,ra,dec,mjd,filter,mag_auto,magerr_auto,exposure\nnsc1,303,-20,58400.2,r,23.1,0.1,abc\n")
            if "datalab.noirlab.edu" in url:
                return _resp(200, json_data={"metadata": [{"name": "objectid"}, {"name": "mjd"}, {"name": "mag_auto"}], "data": [["nsc1", 58400.2, 23.1]]})
            return _resp(404)

    monkeypatch.setattr(precovery, "_client", lambda timeout=30.0: FakeClient())
    ps1 = precovery.ps1_cutout(303.0, -20.0, project=p)
    assert ps1["status"] == "matched"
    assert ps1["cutouts"][0]["filter"] == "r"
    assert "fitscut.cgi" in ps1["cutouts"][0]["fits_url"]

    decam = precovery.decam_precovery(303.0, -20.0, mjd_min=58000.0, project=p)
    assert decam["status"] == "matched"
    assert decam["detections"][0]["objectid"] == "nsc1"

    eg = verify.egress_summary(p)
    assert "ps1-mast" in eg["by_source"]
    assert "noirlab-nsc" in eg["by_source"]


def test_gaia_dr4_tap_rubin_broker_and_ztf_query(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "surveys", "GrayDipper", "Check Gaia DR4 and brokers")
    case.set_target(p, "GD-1", 150.0, 20.0, {}, source="test")

    class FakeClient:
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def get(self, url, params=None, **kwargs):
            if "gea.esac.esa.int" in url:
                return _resp(200, json_data={"metadata": [{"name": "source_id"}, {"name": "phot_g_mean_mag"}], "data": [[728670102601913728, 14.8]]})
            if "alerce.online" in url:
                return _resp(200, json_data={"items": [{"oid": "ZTF24aaaa"}]})
            if "nph_light_curves" in url:
                return _resp(200, text="oid,mjd,mag,filtercode\n1,59000.1,14.8,zg\n1,59005.2,16.1,zg\n1,59010.3,14.9,zr\n")
            return _resp(404)

    monkeypatch.setattr(surveys, "_client", lambda timeout=35.0: FakeClient())

    g4 = surveys.gaia_dr4_tap(150.0, 20.0, project=p)
    assert g4["status"] == "matched"
    assert g4["sources"][0]["source_id"] == "728670102601913728"  # kept as exact string
    assert "Gaia DR3" in g4["mpc_astcat_warning"]

    br = surveys.rubin_broker_search(150.0, 20.0, broker="alerce", project=p)
    assert br["status"] == "matched"
    assert br["alerts"][0]["oid"] == "ZTF24aaaa"

    ztf = surveys.ztf_hats_query(150.0, 20.0, project=p)
    assert ztf["status"] == "matched"
    assert ztf["epochs"] == 3
    assert ztf["by_filter"] == {"zg": 2, "zr": 1}


def test_control_star_photometry_separates_real_dip_from_field_artefact():
    # Real dip on target (2 magnitudes fainter on 2 nights), flat controls -> passed
    target = [14.8, 14.81, 14.79, 16.7, 16.5, 14.82, 14.80]
    controls_flat = [
        [13.5, 13.51, 13.49, 13.52, 13.50, 13.48, 13.51],
        [14.1, 14.11, 14.09, 14.10, 14.12, 14.08, 14.11],
    ]
    ok = surveys.control_star_photometry(target, controls_flat, dip_threshold_mag=0.30)
    assert ok["status"] == "passed"
    assert ok["measured"]["target_dip_points"] == 2
    assert ok["measured"]["control_dip_points"] == 0

    # Cloud / zero-point drop hitting both target and controls -> failed
    controls_cloudy = [
        [13.5, 13.51, 13.49, 15.2, 15.1, 13.48, 13.51],
        [14.1, 14.11, 14.09, 15.8, 15.7, 14.08, 14.11],
    ]
    bad = surveys.control_star_photometry(target, controls_cloudy, dip_threshold_mag=0.30)
    assert bad["status"] == "failed"
    assert bad["measured"]["control_dip_points"] == 4

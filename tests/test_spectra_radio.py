"""Offline tests for SPHEREx DR1, ice-absorption screening, NEOWISE TAP, DESI, and LoTSS/RACS radio (WAVE_LOOP W6)."""

from __future__ import annotations

import httpx
import numpy as np

from astrohunter import case, skychecks, spectra_radio, verify
from astrohunter.project import Project


def _resp(status: int, *, text: str = "", content: bytes | None = None, json_data=None) -> httpx.Response:
    req = httpx.Request("GET", "https://example.test/")
    if json_data is not None:
        return httpx.Response(status, json=json_data, request=req)
    if content is not None:
        return httpx.Response(status, content=content, request=req)
    return httpx.Response(status, text=text, request=req)


def test_spherex_byte_range_and_tap_carry_doi_and_log_egress(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "spherex", "YSO-1", "Screen ice absorption")
    case.set_target(p, "YSO-1", 83.8, -5.4, {}, source="test")

    class FakeClient:
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def stream(self, method, url, headers):
            from contextlib import nullcontext
            response = self.get(url, headers=headers)
            if response.status_code == 206:
                response.headers["Content-Range"] = "bytes 0-12/100"
            return nullcontext(response)
        def get(self, url, params=None, headers=None):
            if headers and "Range" in headers:
                return _resp(206, content=b"SPHEREX_SLICE")
            return _resp(200, json_data={"metadata": [{"name": "obs_id"}, {"name": "access_url"}], "data": [["sp1", "https://irsa.example/sp1.fits"]]})

    monkeypatch.setattr(spectra_radio, "_client", lambda timeout=40.0: FakeClient())

    tap = spectra_radio.spherex_spectral_image(83.8, -5.4, project=p)
    assert tap["status"] == "matched"
    assert tap["observatory_code"] == "288"
    assert "10.26131/IRSA678" in tap["dois"]

    br = spectra_radio.spherex_spectral_image(83.8, -5.4, s3_url="https://irsa.example/sp1.fits", byte_range=(0, 12), project=p)
    assert br["status"] == "ok"
    assert br["bytes"] == 13

    eg = verify.egress_summary(p)
    assert "spherex" in eg["by_source"]
    assert "spherex-irsa" in eg["by_source"]


def test_spherex_ice_absorption_screen_detects_h2o_and_co2():
    w = np.linspace(2.0, 5.0, 100)
    f = np.ones_like(w) * 10.0
    # Inject strong 3.0 um H2O and 4.27 um CO2 absorption troughs
    f[(w >= 2.90) & (w <= 3.15)] *= 0.45
    f[(w >= 4.20) & (w <= 4.35)] *= 0.55

    res = spectra_radio.spherex_ice_absorption_screen(w, f)
    assert res["status"] == "passed"
    assert res["measured"]["tau_h2o_3_0um"] > 0.5
    assert res["measured"]["tau_co2_4_27um"] > 0.4
    assert "water_ice_3.0um_candidate" in res["inferred"]["candidate_flags"]
    assert "co2_ice_4.27um_candidate" in res["inferred"]["candidate_flags"]


def test_neowise_desi_and_lotss_racs_queries(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "radio", "RG-1", "Check radio and DESI")
    case.set_target(p, "RG-1", 180.0, 35.0, {}, source="test")

    class FakeClient:
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def get(self, url, params=None, **kwargs):
            if "irsa.ipac.caltech.edu" in url:
                return _resp(200, json_data={"metadata": [{"name": "mjd"}, {"name": "w1mpro"}], "data": [[59000.5, 14.2]]})
            if url.endswith("/query/query"):
                return _resp(200, text="targetid,mean_fiber_ra,mean_fiber_dec,z,zerr,spectype,zwarn\n39627781234,180,35,0.312,0.01,GALAXY,0\n")
            if "datalab.noirlab.edu" in url:
                return _resp(200, json_data={"metadata": [{"name": "targetid"}, {"name": "z"}, {"name": "spectype"}], "data": [[39627781234, 0.312, "GALAXY"]]})
            return _resp(500)

    monkeypatch.setattr(spectra_radio, "_client", lambda timeout=40.0: FakeClient())

    nw = spectra_radio.neowise_parquet_query(180.0, 35.0, project=p)
    assert nw["status"] == "matched"
    assert nw["count"] == 1

    desi = spectra_radio.desi_spectrum(180.0, 35.0, project=p)
    assert desi["status"] == "matched"
    assert desi["spectra"][0]["targetid"] == "39627781234"

    tsv = "# lotss\nSource\tRAJ2000\tDEJ2000\tSint\tSpeak\n---\tdeg\tdeg\tmJy\tmJy/beam\n---\t---\t---\t---\t---\nILTJ1200\t180.0\t35.0\t45.2\t12.1\n"
    monkeypatch.setattr(skychecks, "_first_answer", lambda urls, params: (_resp(200, text=tsv), urls[0]))
    rad = spectra_radio.lotss_cone(180.0, 35.0, survey="lotss", project=p)
    assert rad["status"] == "matched"
    assert rad["sources"][0]["Source"] == "ILTJ1200"


def test_desi_selected_coadd_and_failed_products(tmp_path, monkeypatch):
    import json
    import pytest

    p = Project.create(tmp_path / "desi", "DESI", "Check the spectrum")
    target = "39628379988689587"
    uid = "d0120983-89f3-11ef-90fd-525400f334e1"
    row = {"sparcl_id": uid, "data_release": "DESI-DR1", "targetid": int(target)}
    head = {"status": {"success": True}, "UNITS": {"DESI-DR1": {"wavelength": "AA", "flux": "f", "ivar": "i"}}}
    data = {**row, "wavelength": [3600., 3600.8], "flux": [0., -2.], "ivar": [1., 1.], "mask": [1, 0]}
    found = [{"META": {"endpoint": "sparc/find"}}, row]
    product = [head, data]

    def reply(request):
        assert request.method == "POST"
        if request.url.path.endswith("/find/"):
            assert json.loads(request.content)["search"][0] == ["targetid", int(target)]
            return httpx.Response(200, json=found)
        assert request.url.params["format"] == "json" and json.loads(request.content) == [uid]
        return httpx.Response(200, json=product)

    monkeypatch.setattr(spectra_radio.tap, "datalab", lambda *args: (b"test", [{"targetid": int(target)}]))
    monkeypatch.setattr(spectra_radio, "_client", lambda **kw: httpx.Client(transport=httpx.MockTransport(reply)))

    def query(**kw):
        return spectra_radio.desi_spectrum(251., 25., project=p, **kw)

    assert "coadd" not in query()
    with pytest.raises(ValueError, match="catalogue"):
        query(targetid="42")
    found.append({**row, "sparcl_id": uid[:-1]+"2"})
    assert query(targetid=target)["coadd"]["status"] == "choose"
    saved = query(targetid=target, sparcl_id=uid)["coadd"]
    assert saved["status"] == "ok" and saved["unmasked_positive_weight"] == 1
    assert json.loads(p.path(saved["path"]).read_text())["flux"] == [0., -2.]
    found.pop()
    for change in ({"targetid": 4}, {"sparcl_id": "wrong"}, {"data_release": "DESI-EDR"}, {"ivar": [-1., 2.]},
                   {"mask": [0]}, {"wavelength": [1, 1]}, {"flux": [1, None]}):
        product[1] = {**data, **change}
        result = query(targetid=target)
        assert result["status"] == "matched" and result["coadd"]["status"] == "could_not_check"
    found.pop()
    assert query(targetid=target)["coadd"]["status"] == "no_match"
    found.clear()
    assert query(targetid=target)["coadd"]["status"] == "could_not_check"
    assert len(list(p.path("data", "archive").glob("desi-*.json"))) == 1

import httpx
import pytest

from astrohunter import spectra_radio, surveys, skychecks
from astrohunter.tap import rows


def test_irsa_votable_json():
    table = {"FIELD_ARRAY": [{"<xmlattr>": {"name": "obs_id"}}], "DATA": {"TABLEDATA": [["image1"]]}}
    resource = {"TABLE": table, "INFO_ARRAY": [{"<xmlattr>": {"name": "QUERY_STATUS", "value": "OK"}}]}
    data = {"VOTABLE": {"RESOURCE_ARRAY": [resource]}}
    assert rows(httpx.Response(200, json=data), "obs_id") == [{"obs_id": "image1"}]
    resource["INFO_ARRAY"][0]["<xmlattr>"]["value"] = "ERROR"
    with pytest.raises(ValueError):
        rows(httpx.Response(200, json=data), "obs_id")


def test_malformed_results_never_count_as_empty():
    for payload in ({}, {"data": []}, {"metadata": [{"name": "obs_id"}], "data": [[]]}):
        with pytest.raises(ValueError):
            rows(httpx.Response(200, json=payload), "obs_id")
    assert rows(httpx.Response(200, json={"metadata": [{"name": "obs_id"}], "data": []}), "obs_id") == []


def test_archive_errors_are_not_empty_cones(monkeypatch):
    def client(**kwargs):
        return httpx.Client(transport=httpx.MockTransport(lambda req: httpx.Response(200, json={"error": "down"})))
    monkeypatch.setattr(surveys, "_client", client)
    assert surveys.rubin_broker_search(1, 2)["status"] == "could_not_check"
    assert surveys.ztf_hats_query(1, 2)["status"] == "could_not_check"
    monkeypatch.setattr(skychecks, "_first_answer", lambda urls, params: (httpx.Response(200, text="#INFO\tError=Table or Catalog not found"), urls[0]))
    assert spectra_radio.lotss_cone(1, 2)["status"] == "could_not_check"


def test_lasair_requires_a_configured_token_and_stays_on_api_host(monkeypatch):
    calls = []
    def respond(req):
        calls.append(req)
        return httpx.Response(200, json=[{"diaObjectId": "123"}])
    monkeypatch.setattr(surveys, "_client", lambda: httpx.Client(transport=httpx.MockTransport(respond)))
    monkeypatch.setattr(surveys.system, "access_key", lambda name: "")
    assert surveys.rubin_broker_search(1, 2, broker="lasair")["status"] == "could_not_check"
    assert not calls
    monkeypatch.setattr(surveys.system, "access_key", lambda name: "test-only")
    result = surveys.rubin_broker_search(1, 2, broker="lasair")
    assert result["status"] == "matched"
    assert calls[0].url.host == "api.lasair.lsst.ac.uk"
    assert calls[0].headers["Authorization"] == "Token test-only"
    assert "test-only" not in str(calls[0].url) and "test-only" not in str(result)


def test_datalab_requires_complete_rows():
    pytest.importorskip("dl.Util")
    from astrohunter.tap import datalab
    for table in ("", "Error: unavailable", "targetid,z\n123\n", "targetid,z\n,1.0\n"):
        with httpx.Client(transport=httpx.MockTransport(lambda req: httpx.Response(200, text=table))) as client:
            with pytest.raises(ValueError):
                datalab(client, "FROM example", "targetid, z", 1)

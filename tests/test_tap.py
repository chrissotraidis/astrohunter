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

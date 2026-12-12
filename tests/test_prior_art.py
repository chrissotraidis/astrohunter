"""Offline tests for G5 paired control queries, IJspeert 2024 EBs, and G7 prior-art sweep (WAVE_LOOP W2)."""

from __future__ import annotations

import httpx

from astrohunter import case, prior_art, skychecks, verify
from astrohunter.project import Project


def _resp(status: int, *, text: str = "", json_data=None) -> httpx.Response:
    req = httpx.Request("GET", "https://example.test/")
    if json_data is not None:
        return httpx.Response(status, json=json_data, request=req)
    return httpx.Response(status, text=text, request=req)


def test_paired_control_downgrades_silent_empty_to_could_not_check():
    empty = {"check": "ned", "status": "no_match", "words": "Nothing in NED", "source": "NED"}

    # Control query fails (returns empty) -> target downgraded to could_not_check
    downgraded = prior_art.verify_empty_with_control(
        empty,
        lambda: {"status": "no_match"},
        control_label="M31 in NED",
    )
    assert downgraded["status"] == "could_not_check"
    assert downgraded["control_passed"] is False
    assert "M31 in NED" in downgraded["words"]

    # Control query succeeds -> target stays no_match with control_passed=True
    verified = prior_art.verify_empty_with_control(
        empty,
        lambda: {"status": "matched"},
        control_label="M31 in NED",
    )
    assert verified["status"] == "no_match"
    assert verified["control_passed"] is True


def test_tess_eb_ijspeert_matches_and_controls(monkeypatch):
    tsv_hit = "# comment\nTIC\tPer\tRA_ICRS\tDE_ICRS\n---\td\tdeg\tdeg\n---\t---\t---\t---\n1504460\t3.214\t131.96\t-23.98\n"
    monkeypatch.setattr(skychecks, "_first_answer", lambda urls, params: (_resp(200, text=tsv_hit), urls[0]))
    hit = prior_art.tess_eb_ijspeert(131.96, -23.98, tic="1504460", with_control=True)
    assert hit["status"] == "matched"
    assert hit["untrusted"] is True
    assert "3.214" in hit["words"]

    # Empty target + live control row -> no_match with control_passed=True
    calls = []
    def fake_first(urls, params):
        calls.append(params)
        if params.get("TIC"):
            return (_resp(200, text="# empty\nTIC\tPer\n---\td\n---\t---\n"), urls[0])
        return (_resp(200, text="# ctrl\nTIC\tPer\n---\td\n---\t---\n9999\t1.5\n"), urls[0])
    monkeypatch.setattr(skychecks, "_first_answer", fake_first)
    clear = prior_art.tess_eb_ijspeert(131.96, -23.98, tic="1504460", with_control=True)
    assert clear["status"] == "no_match"
    assert clear["control_passed"] is True
    assert len(calls) == 2


def test_skydex_local_repo_search_detects_overlap_and_marks_untrusted(tmp_path):
    repo = tmp_path / "skydex"
    (repo / "findings").mkdir(parents=True)
    (repo / "findings" / "tess-decam-dtn0001.md").write_text(
        "---\ntitle: Large TNO DTN0001\nstatus: candidate\n---\nRA 131.97 Dec -23.99 TIC 1504460\n",
        encoding="utf-8",
    )
    hit = prior_art.skydex_search("DTN0001", local_repo=repo)
    assert hit["status"] == "matched"
    assert hit["untrusted"] is True
    assert hit["hits"][0]["slug"] == "tess-decam-dtn0001"
    assert hit["hits"][0]["url"] == "https://skydex.org/tess-decam-dtn0001"

    miss = prior_art.skydex_search("NONEXISTENT_OBJ_999", local_repo=repo)
    assert miss["status"] == "no_match"
    assert miss["control_passed"] is True


def test_mpc_tns_ned_and_horizons_parsing(monkeypatch):
    class FakeClient:
        def __init__(self, handler):
            self.handler = handler
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def get(self, url, params=None):
            return self.handler("GET", url, params)
        def post(self, url, data=None):
            return self.handler("POST", url, data)

    def handler(method, url, payload):
        if "mpcheck.cgi" in url:
            return _resp(200, text="<html><pre>No known minor planets, brighter than V = 26.0, were found</pre></html>")
        if "wis-tns.org" in url:
            return _resp(200, text='"ID","Name","RA","DEC"\n"1","AT 2026amvp","303.1","-20.1"\n')
        if "horizons.api" in url:
            return _resp(200, json_data={"result": "header\n$$SOE\n2026-Dec-10 00:00 20 12 00.0 -20 00 00\n$$EOE\nfooter"})
        if "ned.ipac.caltech.edu" in url:
            q = payload.get("QUERY", "")
            if "10.68471" in q:
                return _resp(200, json_data={"metadata": [{"name": "prefname"}, {"name": "pretype"}], "data": [["MESSIER 031", "G"]]})
            return _resp(200, json_data={"metadata": [{"name": "prefname"}, {"name": "pretype"}], "data": []})
        return _resp(404)

    monkeypatch.setattr(prior_art, "_client", lambda timeout=30.0: FakeClient(handler))

    mpc_res = prior_art.mpc_known(303.0, -20.0, 61018.5)
    assert mpc_res["status"] == "no_match"
    assert mpc_res["untrusted"] is True

    tns_res = prior_art.tns_search(303.1, -20.1)
    assert tns_res["status"] == "matched"
    assert "AT 2026amvp" in tns_res["words"]

    ned_res = prior_art.ned_search(131.96, -23.98, with_control=True)
    assert ned_res["status"] == "no_match"
    assert ned_res["control_passed"] is True

    hor_res = prior_art.horizons_ephemeris("433", "2026-12-10", "2026-12-11", center="roman")
    assert hor_res["status"] == "matched"
    assert hor_res["center"] == "500@-211"
    assert len(hor_res["rows"]) == 1


def test_run_prior_art_sweep_updates_g5_and_g7_gates(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "star-sweep", "TIC 1504460", "Sweep prior art")
    case.set_target(p, "TIC 1504460", 131.96578, -23.98953, {"TIC": "1504460"}, source="test")
    repo = tmp_path / "skydex"
    (repo / "findings").mkdir(parents=True)

    monkeypatch.setattr(skychecks, "simbad", lambda ra, dec, r=10: {"check": "simbad", "status": "matched" if abs(ra - 279.23) < 1 else "no_match", "words": "ok", "source": "SIMBAD"})
    monkeypatch.setattr(skychecks, "variable_stars", lambda ra, dec, r=10: {"check": "vsx", "status": "matched" if abs(ra - 88.79) < 1 else "no_match", "words": "ok", "source": "VSX"})
    monkeypatch.setattr(skychecks, "literature", lambda names: {"check": "literature", "status": "no_match", "words": "none", "source": "arXiv"})
    monkeypatch.setattr(prior_art, "tess_eb_ijspeert", lambda *a, **kw: {"check": "tess_eb_ijspeert", "status": "no_match", "words": "none", "source": "IJspeert", "control_passed": True})
    monkeypatch.setattr(prior_art, "ned_search", lambda *a, **kw: {"check": "ned", "status": "no_match", "words": "none", "source": "NED", "control_passed": True})
    monkeypatch.setattr(prior_art, "tns_search", lambda *a, **kw: {"check": "tns", "status": "no_match", "words": "none", "source": "TNS"})

    out = prior_art.run_prior_art_sweep(p, 131.96578, -23.98953, name="TIC 1504460", tic="1504460", local_skydex_repo=repo)
    assert out["gates"]["G5"]["status"] == "passed"
    assert out["gates"]["G7"]["status"] == "passed"
    assert verify.evaluate_case(p)["counts"]["passed"] == 2


def test_skydex_matches_whole_identifiers(tmp_path):
    folder = tmp_path / "findings"
    folder.mkdir()
    assert prior_art.skydex_search("TIC 1504460", local_repo=tmp_path)["status"] == "could_not_check"
    (folder / "other.md").write_text("TIC 9999999, TIC 15044601, DTN00011")
    for name in ("TIC 1504460", "DTN0001"):
        assert prior_art.skydex_search(name, local_repo=tmp_path)["status"] == "no_match"
    (folder / "correct.md").write_text("Target tic   1504460.")
    result = prior_art.skydex_search("TIC 1504460", local_repo=tmp_path)
    assert [h["slug"] for h in result["hits"]] == ["correct"]

"""Offline tests for the Roman WFI S3 client, parallax check, and PID 1083 benchmark (WAVE_LOOP W4)."""

from __future__ import annotations

import httpx
import pytest

from astrohunter import case, roman, verify
from astrohunter.project import Project


def _resp(status: int, *, text: str = "", content: bytes | None = None) -> httpx.Response:
    req = httpx.Request("GET", "https://stpubdata.s3.amazonaws.com/")
    if content is not None:
        return httpx.Response(status, content=content, request=req)
    return httpx.Response(status, text=text, request=req)


def test_roman_visits_metadata_and_non_recommended_warning():
    j = roman.roman_visits("1054")
    assert j["recommended"] is True
    assert j["dataset"] == "Dataset J"
    assert j["observatory_code"] == "289"
    assert j["horizons_center"] == "500@-211"

    other = roman.roman_visits("9999")
    assert other["recommended"] is False
    assert "warning" in other


def test_roman_list_and_byte_range_get_log_egress_and_register_observation(tmp_path, monkeypatch):
    p = Project.create(tmp_path / "roman-m", "Roman Dataset M", "Check LMC time series")
    case.set_target(p, "LMC-M", 80.894, -69.756, {"PID": "1018"}, source="test")

    xml_body = """<?xml version="1.0" encoding="UTF-8"?>
    <ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/">
      <IsTruncated>false</IsTruncated>
      <Contents>
        <Key>roman/public/1018/L4/r00001_cat.parquet</Key>
        <LastModified>2026-12-08T00:00:00.000Z</LastModified>
        <ETag>"abc123"</ETag>
        <Size>4096</Size>
      </Contents>
    </ListBucketResult>"""

    seen_headers = []

    class FakeClient:
        def __enter__(self):
            return self
        def __exit__(self, *args):
            return False
        def stream(self, method, url, headers):
            from contextlib import nullcontext
            response = self.get(url, headers=headers)
            if response.status_code == 206:
                response.headers["Content-Range"] = "bytes 0-11/100"
            return nullcontext(response)
        def get(self, url, params=None, headers=None):
            seen_headers.append(headers or {})
            if params:
                return _resp(200, text=xml_body)
            if (headers or {}).get("Range"):
                return _resp(206, content=b"HEADER_SLICE")
            return _resp(200, content=b"FULL_ROMAN_ASDF_PAYLOAD")

    monkeypatch.setattr(roman, "_client", lambda timeout=45.0: FakeClient())

    listed = roman.roman_list("1018", level="L4", project=p)
    assert listed["status"] == "ok"
    assert listed["count"] == 1
    assert listed["files"][0]["key"] == "roman/public/1018/L4/r00001_cat.parquet"

    part = roman.roman_get("roman/public/1018/L4/r00001_cat.parquet", byte_range=(0, 11), project=p)
    assert part["status"] == "ok"
    assert part["bytes"] == 12
    assert seen_headers[-1]["Range"] == "bytes=0-11"
    assert part["observation"] is None  # byte-range slices are not full registered observations

    full = roman.roman_get("roman/public/1018/L4/r00001_cat.parquet", project=p, held_back=True)
    assert full["status"] == "ok"
    assert full["observation"]["time_system"] == "MJD_TAI"
    assert full["observation"]["held_back"] is True

    eg = verify.egress_summary(p)
    assert eg["queries"] == 3
    assert eg["by_source"]["roman-s3"]["bytes"] > 0

    with pytest.raises(ValueError):
        roman.roman_get("other-bucket/secret.bin")


def test_roman_parallax_check_flags_short_arc_degeneracy():
    short = roman.roman_parallax_check(rate_arcsec_per_hr=3.5, arc_hours=13.8, measured_curvature_arcsec=0.04, astrometric_sigma_arcsec=0.05)
    assert short["status"] == "failed"
    assert short["inferred"]["degenerate"] is True

    strong = roman.roman_parallax_check(rate_arcsec_per_hr=3.5, arc_hours=13.8, measured_curvature_arcsec=0.25, astrometric_sigma_arcsec=0.05)
    assert strong["status"] == "passed"
    assert strong["inferred"]["regime"] == "tno_consistent"


def test_roman_benchmark_1083_records_g2_g3_g6(tmp_path):
    p = Project.create(tmp_path / "roman-1083", "Roman 1083", "Replicate Pinho benchmark")
    case.set_target(p, "PID 1083", 303.0, -20.0, {"PID": "1083"}, source="test")

    # Partial pixel checking (18/128) fails G6
    partial = roman.roman_benchmark_1083(
        known_recovered=45, known_total=45, pixel_checked=18, claimed_total=128,
        shuffled_false_tracks=0, shuffled_trials=20, project=p,
    )
    assert partial["g2_status"] == "passed"
    assert partial["g3_status"] == "passed"
    assert partial["g6_status"] == "failed"
    assert partial["all_passed"] is False

    # Counts alone cannot establish two independent exposures and a difference image.
    assert roman.roman_benchmark_1083(45, 45, 18, 18, 0, 20)["g6_status"] == "untested"
    full = roman.roman_benchmark_1083(
        known_recovered=45, known_total=45, pixel_checked=18, claimed_total=18, verified_images=18,
        shuffled_false_tracks=0, shuffled_trials=20, project=p,
    )
    assert full["all_passed"] is True
    gates = verify.load_gates(p)
    assert gates["G2"]["status"] == "passed"
    assert gates["G3"]["status"] == "passed"
    assert gates["G6"]["status"] == "passed"


def test_ignored_or_incomplete_range_cannot_register_a_full_download(tmp_path, monkeypatch):
    from astrohunter import server
    p = Project.create(tmp_path / "test", "Test", "Check")
    key = "roman/public/1018/L4/file.parquet"
    for code, span, raw in [(200, "", b"whole"), (206, "bytes 1-3/9", b"123"), (206, "bytes 0-2/9", b"12")]:
        def respond(req):
            return httpx.Response(code, headers={"Content-Range": span}, content=raw)
        monkeypatch.setattr(roman, "_client", lambda **kw: httpx.Client(transport=httpx.MockTransport(respond)))
        assert roman.roman_get(key, project=p, byte_range=(0, 2))["status"] == "could_not_check"
    with pytest.raises(ValueError):
        server.roman_get(key, project=str(p.root), byte_start=10, byte_end=2)
    with pytest.raises(ValueError):
        server.spherex_spectral_image(0, 1, byte_start=10, byte_end=2)
    assert case.observations(p) == []

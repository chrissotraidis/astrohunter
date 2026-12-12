import io
import zipfile

import httpx
import numpy as np
import pytest
from astropy.io import fits

from astrohunter import archives, case, server, verify
from astrohunter.project import Project


@pytest.fixture
def star(tmp_path):
    p = Project.create(tmp_path / "case", "Test", "Test")
    case.set_target(p, "Test", 131.965775, -23.98953, {})
    return p


def test_missing_or_malformed_coverage_is_not_empty(monkeypatch):
    for value in ({}, {"results": [{}]}, {"results": None}, {"results": [{"camera":9,"ccd":2,"sector":2}]}):
        monkeypatch.setattr(archives, "_client", lambda: httpx.Client(
            transport=httpx.MockTransport(lambda r: httpx.Response(200, json=value))))
        assert archives.tess_sectors(1, 2)["status"] == "failed"


def test_held_back_sector_cannot_be_opened_via_pixels(star, monkeypatch):
    case.add_observation(star, dict(id="a", instrument="TESS", sector="008", product="a", url="test",
                                    held_back=True, sha256="a"*64, time_system="BTJD"))
    monkeypatch.setattr(archives, "_client", lambda: pytest.fail("protected request"))
    for tool, args in [(server.tess_cut, (8, 5)), (server.tess_ffi, (8, 2019, 33))]:
        with pytest.raises(ValueError, match="held back"):
            tool(str(star.root), *args)


def package(sector=8):
    data = fits.BinTableHDU.from_columns([
        fits.Column(name="TIME", array=[1.,2.], format="D"),
        fits.Column(name="QUALITY", array=[0,0], format="J"),
        fits.Column(name="FLUX", array=np.ones((2,5,5)), format="25E", dim="(5,5)")])
    primary = fits.PrimaryHDU()
    primary.header.update(SECTOR=sector, CAMERA=2, CCD=4, RA_OBJ=131.965775, DEC_OBJ=-23.98953)
    data.header.update(BJDREFI=2457000, TIMESYS="TDB", TSTART=1., TSTOP=2.)
    stream = io.BytesIO()
    fits.HDUList([primary, data, fits.ImageHDU(np.ones((5,5)))]).writeto(stream, checksum=True)
    out = io.BytesIO()
    with zipfile.ZipFile(out,"w") as z:
        z.writestr("test.fits",stream.getvalue())
    return out.getvalue()


def test_cutout_records_a_checked_file_and_prevents_retroactive_holdback(star, monkeypatch):
    payload = package()
    def respond(req):
        if req.url.path.endswith("/sector"):
            return httpx.Response(200,json={"results":[{"sector":8,"camera":2,"ccd":4}]})
        return httpx.Response(200,content=payload)
    monkeypatch.setattr(archives, "_client", lambda: httpx.Client(transport=httpx.MockTransport(respond)))
    path = str(star.root)
    assert server.tess_cut(path, 9, 5)["status"] == "off_coverage"
    for payload in (b"not a zip", package(9)):
        assert server.tess_cut(path, 8, 5)["status"] == "failed"
        assert not case.observations(star)
    payload = package()
    result = server.tess_cut(path, 8, 5)
    assert result["status"] == "found" and result["cadences"] == 2
    entry, = case.observations(star)
    assert star.path("data", "archive", entry["product"]).is_file()
    assert verify.egress_summary(star)["total_bytes"] >= len(payload)
    with pytest.raises(ValueError, match="already open"):
        case.add_observation(star, dict(id="later", instrument="TESS", sector="8", product="a", url="test",
                                        held_back=True, sha256="a"*64, time_system="BTJD"))


def test_full_frame_refuses_unlisted_names_and_damaged_data(star, monkeypatch):
    name = "tess2019033235935-s0008-2-4-0136-s_ffic.fits"
    prefix = "tess/public/ffi/s0008/2019/033/2-4/"
    calls = []
    def respond(req):
        calls.append(req.url.path)
        if req.url.path.endswith("/sector"):
            return httpx.Response(200, json={"results": [{"sector": 8, "camera": 2, "ccd": 4}]})
        if req.url.path == "/":
            return httpx.Response(200, text=f"""<ListBucketResult><Prefix>{prefix}</Prefix>
                <IsTruncated>false</IsTruncated><KeyCount>1</KeyCount><Contents>
                <Key>{prefix}{name}</Key><Size>4</Size><ETag>wrong</ETag></Contents></ListBucketResult>""")
        return httpx.Response(200, content=b"data")
    monkeypatch.setattr(archives, "_client", lambda: httpx.Client(transport=httpx.MockTransport(respond)))
    path = str(star.root)
    assert server.tess_ffi(path, 8, 2019, 33, "other.fits")["status"] == "failed"
    assert len(calls) == 2
    result = server.tess_ffi(path, 8, 2019, 33, name)
    assert result["status"] == "failed" and "ETag" in result["detail"]
    assert not case.observations(star)
    assert verify.egress_summary(star)["queries"] == 5

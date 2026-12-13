"""Tests for pre-project published dip previews (Backlog Item 11)."""

from __future__ import annotations

import numpy as np
from astropy.io import fits
from astropy.wcs import WCS

from astrohunter import archives, previews, server, skychecks


def _write_synthetic_lc(path, sector: int, dip_btjd: float, depth_frac: float = 0.008):
    t = np.arange(dip_btjd - 2.0, dip_btjd + 2.0, 10.0 / 1440.0)
    flux = np.full(len(t), 1000.0, dtype=float)
    in_dip = np.abs(t - dip_btjd) < 0.15
    flux[in_dip] *= (1.0 - depth_frac)
    qual = np.zeros(len(t), dtype=np.int32)
    hdu0 = fits.PrimaryHDU()
    hdu0.header["SECTOR"] = sector
    hdu0.header["TICID"] = "349091983"
    hdu1 = fits.BinTableHDU.from_columns([
        fits.Column(name="TIME", format="D", array=t),
        fits.Column(name="PDCSAP_FLUX", format="E", array=flux),
        fits.Column(name="QUALITY", format="J", array=qual),
    ])
    hdu1.header["TIMESYS"] = "TDB"
    hdu1.header["BJDREFI"] = 2457000
    fits.HDUList([hdu0, hdu1]).writeto(path, overwrite=True)


def _write_synthetic_tpf(path, ra: float, dec: float, dip_btjd: float):
    t = np.arange(dip_btjd - 1.5, dip_btjd + 1.5, 30.0 / 1440.0)
    n = len(t)
    cube = np.full((n, 11, 11), 100.0, dtype=float)
    cube[:, 5, 5] = 1000.0
    in_dip = np.abs(t - dip_btjd) < 0.15
    cube[in_dip, 5, 5] = 920.0
    qual = np.zeros(n, dtype=np.int32)

    w = WCS(naxis=2)
    w.wcs.crpix = [6.0, 6.0]
    w.wcs.crval = [ra, dec]
    w.wcs.cdelt = [-21.0 / 3600.0, 21.0 / 3600.0]
    w.wcs.ctype = ["RA---TAN", "DEC--TAN"]

    hdu0 = fits.PrimaryHDU()
    hdu1 = fits.BinTableHDU.from_columns([
        fits.Column(name="TIME", format="D", array=t),
        fits.Column(name="FLUX", format="121E", dim="(11,11)", array=cube),
        fits.Column(name="QUALITY", format="J", array=qual),
    ])
    hdu2 = fits.ImageHDU(data=np.ones((11, 11), dtype=np.int32), header=w.to_header())
    fits.HDUList([hdu0, hdu1, hdu2]).writeto(path, overwrite=True)


def test_dip_previews_returns_light_curve_and_pixel_cutout_without_project(tmp_path, monkeypatch):
    monkeypatch.setattr(previews, "PREVIEW_CACHE", tmp_path / "cache")
    ra, dec = 107.705, -61.352
    lc1 = tmp_path / "cache" / "s11_lc.fits"
    lc2 = tmp_path / "cache" / "s31_lc.fits"
    tpf1 = tmp_path / "tpf11.fits"
    tpf2 = tmp_path / "tpf31.fits"
    lc1.parent.mkdir(parents=True, exist_ok=True)
    _write_synthetic_lc(lc1, 11, 1603.10253)
    _write_synthetic_lc(lc2, 31, 2152.16754)
    _write_synthetic_tpf(tpf1, ra, dec, 1603.10253)
    _write_synthetic_tpf(tpf2, ra, dec, 2152.16754)

    monkeypatch.setattr(
        archives,
        "find_target",
        lambda q: {"status": "found", "detail": "ok", "target": {"name": "TIC 349091983", "ra_deg": ra, "dec_deg": dec, "ids": {"TIC": "349091983"}}},
    )
    monkeypatch.setattr(
        archives,
        "tess_light_curves",
        lambda tic, r, d: {
            "status": "found",
            "observations": [
                {"id": "TESS-S0011-SPOC", "sector": 11, "reduction": "SPOC", "product": "s11_lc.fits", "url": "https://example/s11", "flux_field": "PDCSAP_FLUX"},
                {"id": "TESS-S0031-SPOC", "sector": 31, "reduction": "SPOC", "product": "s31_lc.fits", "url": "https://example/s31", "flux_field": "PDCSAP_FLUX"},
            ],
        },
    )
    monkeypatch.setattr(archives, "fetch", lambda url, folder, name, **kw: {"sha256": "a" * 64, "bytes": 100})
    monkeypatch.setattr(previews, "_fetch_tesscut_tpf", lambda r, d, sec, size_px=11: tpf1 if sec == 11 else tpf2)
    monkeypatch.setattr(skychecks, "gaia_neighbours", lambda r, d, rad=42: [{"source": "1", "ra": ra + 0.005, "dec": dec, "g": 15.0, "arcsec": 10.0}])

    out = server.dip_previews("TIC 349091983")
    assert out["status"] == "found"
    assert out["recorded"] is False
    assert len(out["dips"]) == 2
    for dip in out["dips"]:
        assert dip["light_curve"]["status"] == "found"
        assert len(dip["light_curve"]["points"]) > 10
        assert dip["light_curve"]["measured_depth_ppt"] > 5.0
        assert dip["pixels"]["status"] == "found"
        assert dip["pixels"]["shape"] == [11, 11]
        assert dip["pixels"]["dimmest_xy"] == [5, 5]
        assert dip["pixels"]["offset_pixels"] < 0.5
        assert len(dip["pixels"]["neighbours"]) == 1


def test_nearby_stars_sky_image_projects_gaia_neighbours_on_tess_grid(tmp_path, monkeypatch):
    monkeypatch.setattr(previews, "PREVIEW_CACHE", tmp_path / "cache")

    class _FakeResp:
        status_code = 200
        content = b"\x89PNG\r\n\x1a\n" + b"\x00" * 240

    class _FakeClient:
        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

        def get(self, url, params=None):
            return _FakeResp()

    monkeypatch.setattr(archives, "_client", lambda: _FakeClient())
    monkeypatch.setattr(
        archives,
        "find_target",
        lambda q: {"status": "found", "detail": "ok", "target": {"name": "TIC 25194908", "ra_deg": 63.903, "dec_deg": -66.352, "ids": {"TIC": "25194908"}}},
    )
    monkeypatch.setattr(
        skychecks,
        "gaia_neighbours",
        lambda ra, dec, rad: [
            {"source": "target", "ra": ra, "dec": dec, "g": 11.5, "arcsec": 0.1},
            {"source": "nbr1", "ra": ra, "dec": dec + 10.5 / 3600.0, "g": 14.5, "arcsec": 10.5},
        ],
    )

    out = server.nearby_stars_sky_image("TIC 25194908")
    assert out["status"] == "found"
    assert out["recorded"] is False
    assert out["tess_pixel_arcsec"] == 21.0
    assert out["sky_image"]["status"] == "matched"
    assert out["sky_image"]["image_path"].endswith(".png")
    assert out["gaia"]["status"] == "matched"
    assert out["gaia"]["neighbour_count"] == 1
    nbr = next(s for s in out["gaia"]["stars"] if not s["is_target"])
    assert nbr["within_1_tess_px"] is True
    assert nbr["delta_g"] == 3.0
    assert abs(nbr["dy_north_arcsec"] - 10.5) < 0.2
    assert nbr["v"] < 0.5  # North is UP


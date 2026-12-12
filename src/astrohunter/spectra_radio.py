"""SPHEREx DR1 spectral screening (including 3.0/4.27 um ice absorption), NEOWISE single-exposure
photometry, DESI spectra, and LoTSS / RACS radio cone cross-matching (WAVE_LOOP W6)."""

from __future__ import annotations

import csv
import hashlib
import math
from pathlib import Path
from typing import Sequence

import httpx
import numpy as np

from . import skychecks, verify
from .project import Project
from . import tap

IRSA_TAP = "https://irsa.ipac.caltech.edu/TAP/sync"
IRSA_SIA_SPHEREX = "https://irsa.ipac.caltech.edu/SIA"
NOIRLAB_TAP = "https://datalab.noirlab.edu/tap/sync"

SPHEREX_OBSERVATORY_CODE = "288"
SPHEREX_HORIZONS_CENTER = "500@-288"
SPHEREX_DOIS = ("10.26131/IRSA678", "10.26131/IRSA679")


def _client(timeout: float = 40.0) -> httpx.Client:
    return httpx.Client(timeout=timeout, follow_redirects=True, headers={"User-Agent": "AstroHunter/0.5"})


def spherex_spectral_image(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 15.0,
    s3_url: str | None = None,
    byte_range: tuple[int, int] | None = None,
    project: Project | Path | str | None = None,
) -> dict:
    """Query SPHEREx DR1 spectral images at IRSA or fetch a byte-range slice from a public HTTPS/S3 URL.

    Always returns observatory code 288, Horizons center 500@-288, and IRSA DOI attribution."""
    meta = {
        "observatory_code": SPHEREX_OBSERVATORY_CODE,
        "horizons_center": SPHEREX_HORIZONS_CENTER,
        "dois": list(SPHEREX_DOIS),
        "source": "NASA/IPAC IRSA SPHEREx DR1",
        "untrusted": True,
    }
    if s3_url:
        if not s3_url.startswith("https://"):
            raise ValueError("s3_url must be an HTTPS URL.")
        headers = {}
        if byte_range is not None:
            start, end = int(byte_range[0]), int(byte_range[1])
            if start < 0 or end < start:
                raise ValueError("Invalid byte_range.")
            headers["Range"] = f"bytes={start}-{end}"
        try:
            with _client(timeout=90.0) as client:
                r = client.get(s3_url, headers=headers)
                if r.status_code not in (200, 206):
                    return {**meta, "status": "could_not_check", "error": f"SPHEREx fetch answered HTTP {r.status_code}"}
                raw = r.content
        except httpx.HTTPError as exc:
            return {**meta, "status": "could_not_check", "error": f"SPHEREx fetch failed: {exc}"}
        if project is not None:
            p = project if isinstance(project, Project) else Project(project)
            if p.path("PROJECT.md").exists():
                verify.record_egress(p, "spherex", len(raw), queries=1)
        return {
            **meta,
            "status": "ok",
            "url": s3_url,
            "bytes": len(raw),
            "byte_range": list(byte_range) if byte_range is not None else None,
            "sha256": hashlib.sha256(raw).hexdigest(),
        }

    adql = (
        f"SELECT TOP 50 obs_id, access_url, t_min, t_max, em_min, em_max "
        f"FROM spherex.obscore "
        f"WHERE INTERSECTS(s_region, CIRCLE('ICRS', {ra:.6f}, {dec:.6f}, {radius_arcsec / 3600.0:.6f}))=1"
    )
    try:
        with _client() as client:
            r = client.get(IRSA_TAP, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": adql})
            if r.status_code != 200:
                return {**meta, "status": "could_not_check", "error": f"IRSA SPHEREx TAP answered HTTP {r.status_code}"}
            raw = r.content
            rows = tap.rows(r, "obs_id")
    except (httpx.HTTPError, ValueError) as exc:
        return {**meta, "status": "could_not_check", "error": f"IRSA SPHEREx TAP request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "spherex-irsa", len(raw), queries=1)

    return {**meta, "status": "matched" if rows else "no_match", "count": len(rows), "observations": rows}


def spherex_ice_absorption_screen(
    wavelengths_um: Sequence[float],
    fluxes: Sequence[float],
) -> dict:
    """Screen a 0.75–5.0 um SPHEREx spectrum for H2O ice (3.0 um) and CO2 ice (4.27 um) absorption bands
    relative to neighbouring continuum windows (Sec. 10.2 niche #3 beyond methane)."""
    w = np.asarray(wavelengths_um, dtype=float)
    f = np.asarray(fluxes, dtype=float)
    good = np.isfinite(w) & np.isfinite(f) & (f > 0)
    w, f = w[good], f[good]
    if len(w) < 10:
        return {"status": "untested", "reason": "Too few positive spectral channels (need >=10)."}

    def _band_tau(center_lo: float, center_hi: float, cont_lo: tuple[float, float], cont_hi: tuple[float, float]) -> float | None:
        in_band = (w >= center_lo) & (w <= center_hi)
        left = (w >= cont_lo[0]) & (w <= cont_lo[1])
        right = (w >= cont_hi[0]) & (w <= cont_hi[1])
        if not in_band.any() or not left.any() or not right.any():
            return None
        f_band = float(np.nanmedian(f[in_band]))
        f_cont = 0.5 * (float(np.nanmedian(f[left])) + float(np.nanmedian(f[right])))
        if f_cont <= 0 or f_band <= 0:
            return None
        return round(-math.log(f_band / f_cont), 4)

    tau_h2o = _band_tau(2.90, 3.15, (2.20, 2.60), (3.55, 3.85))
    tau_co2 = _band_tau(4.20, 4.35, (3.70, 4.00), (4.55, 4.85))
    if tau_h2o is None and tau_co2 is None:
        return {"status": "untested", "reason": "Spectrum does not cover both band and continuum windows for 3.0 or 4.27 um."}

    flags = []
    if tau_h2o is not None and tau_h2o >= 0.25:
        flags.append("water_ice_3.0um_candidate")
    if tau_co2 is not None and tau_co2 >= 0.20:
        flags.append("co2_ice_4.27um_candidate")

    return {
        "status": "passed" if flags else "failed",
        "measured": {
            "channels": int(len(w)),
            "tau_h2o_3_0um": tau_h2o,
            "tau_co2_4_27um": tau_co2,
        },
        "inferred": {
            "candidate_flags": flags,
            "note": "Optical-depth screening indices only; follow up with full SED/extinction fitting.",
        },
    }


def neowise_parquet_query(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 10.0,
    limit: int = 200,
    project: Project | Path | str | None = None,
) -> dict:
    """Query IRSA NEOWISE single-exposure W1/W2 photometry (`neowiser_p1bs_psd`) around `(ra, dec)`."""
    adql = (
        f"SELECT TOP {int(limit)} mjd, ra, dec, w1mpro, w1sigmpro, w2mpro, w2sigmpro, qual_frame "
        f"FROM neowiser_p1bs_psd "
        f"WHERE CONTAINS(POINT('ICRS', ra, dec), CIRCLE('ICRS', {ra:.6f}, {dec:.6f}, {radius_arcsec / 3600.0:.6f}))=1 "
        f"ORDER BY mjd"
    )
    try:
        with _client() as client:
            r = client.get(IRSA_TAP, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": adql})
            if r.status_code != 200:
                return {"status": "could_not_check", "error": f"IRSA NEOWISE TAP answered HTTP {r.status_code}"}
            raw = r.content
            rows = tap.rows(r, "mjd")
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "error": f"IRSA NEOWISE request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "irsa-neowise", len(raw), queries=1)

    return {"status": "matched" if rows else "no_match", "count": len(rows), "epochs": rows, "source": "IRSA NEOWISE-R"}


def desi_spectrum(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 5.0,
    table: str = "desi_dr1.zpix",
    project: Project | Path | str | None = None,
) -> dict:
    """Query NOIRLab Data Lab DESI spectroscopic redshift catalogue around `(ra, dec)`."""
    if not table.replace("_", "").replace(".", "").isalnum():
        raise ValueError("Invalid DESI table name.")
    rad_deg = float(radius_arcsec) / 3600.0
    adql = (
        f"SELECT TOP 10 targetid, mean_fiber_ra, mean_fiber_dec, z, zerr, spectype, zwarn "
        f"FROM {table} "
        f"WHERE q3c_radial_query(mean_fiber_ra, mean_fiber_dec, {ra:.6f}, {dec:.6f}, {rad_deg:.6f})"
    )
    try:
        with _client() as client:
            r = client.get(NOIRLAB_TAP, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": adql})
            if r.status_code != 200:
                return {"status": "could_not_check", "table": table, "error": f"DESI TAP answered HTTP {r.status_code}"}
            raw = r.content
            rows = tap.rows(r, "targetid")
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "table": table, "error": f"DESI TAP request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "noirlab-desi", len(raw), queries=1)

    for rec in rows:
        if rec.get("targetid") is not None:
            rec["targetid"] = str(rec["targetid"])
    return {
        "status": "matched" if rows else "no_match",
        "table": table,
        "count": len(rows),
        "spectra": rows,
        "source": f"DESI via NOIRLab Data Lab ({table})",
        "untrusted": True,
    }


def lotss_cone(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 30.0,
    survey: str = "lotss",
    project: Project | Path | str | None = None,
) -> dict:
    """Radio cone cross-match in LoTSS (VizieR J/A+A/659/A1) or RACS-low2 (CASDA)."""
    s = survey.strip().lower()
    if s == "lotss":
        label = "LoTSS via VizieR"
        r, url = skychecks._first_answer(
            skychecks.VIZIER_ASU,
            {"-source": "J/A+A/659/A1/catalog", "-c": f"{ra} {dec}", "-c.rs": radius_arcsec,
             "-out": "Source,RAJ2000,DEJ2000,SpeakTot,Speak", "-out.max": 25},
        )
        if r is None or "#INFO\tError=" in r.text or not r.text.lstrip().startswith("#"):
            return {"status": "could_not_check", "survey": s, "source": label, "error": "Invalid VizieR response"}
        rows = skychecks._tsv(r.text)
    elif s == "racs":
        label = "RACS-low2 via CASDA"
        url = "https://casda.csiro.au/casda_vo_tools/tap/sync"
        query = ("SELECT TOP 25 source_id,ra,dec,total_flux,peak_flux FROM AS110.racs_low2_v02 "
                 f"WHERE 1=CONTAINS(POINT('ICRS',ra,dec), CIRCLE('ICRS',{ra:.7f},{dec:.7f},{radius_arcsec/3600:.9f}))")
        try:
            with _client() as client:
                r = client.get(url, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "csv", "QUERY": query})
                r.raise_for_status()
            reader = csv.DictReader(r.text.splitlines())
            if reader.fieldnames != ["source_id", "ra", "dec", "total_flux", "peak_flux"]:
                raise ValueError("Missing RACS columns")
            rows = list(reader)
        except (httpx.HTTPError, csv.Error, ValueError) as exc:
            return {"status": "could_not_check", "survey": s, "source": label, "error": str(exc)}
    else:
        raise ValueError("survey must be 'lotss' or 'racs'.")
    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, f"radio-{s}", len(r.content), queries=1)
    return {
        "status": "matched" if rows else "no_match",
        "survey": s,
        "count": len(rows),
        "sources": rows,
        "url": url,
        "source": label,
        "untrusted": True,
    }

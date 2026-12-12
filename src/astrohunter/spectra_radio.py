"""SPHEREx DR1 spectral screening (including 3.0/4.27 um ice absorption), NEOWISE single-exposure
photometry, DESI spectra, and LoTSS / RACS radio cone cross-matching (WAVE_LOOP W6)."""

from __future__ import annotations

import csv
import hashlib
import json
import math
from pathlib import Path
from typing import Sequence
from uuid import UUID

import httpx
import numpy as np

from . import case, skychecks, verify
from .project import Project
from . import downloads
from . import tap

IRSA_TAP = "https://irsa.ipac.caltech.edu/TAP/sync"
IRSA_SIA_SPHEREX = "https://irsa.ipac.caltech.edu/SIA"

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
        if byte_range is not None:
            downloads.requested_range(*byte_range)
        try:
            with _client(timeout=90.0) as client:
                raw = downloads.read(client, s3_url, byte_range)
        except (httpx.HTTPError, ValueError) as exc:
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


SPARCL = "https://astrosparcl.datalab.noirlab.edu/api"
DESI_DR1 = "DESI-DR1"


def _sparcl(client, project, endpoint, params, payload):
    with client.stream("POST", f"{SPARCL}/{endpoint}/", params=params, json=payload) as response:
        response.raise_for_status()
        body = bytearray()
        for chunk in response.iter_bytes():
            body.extend(chunk)
            if len(body) > 2_000_000:
                raise ValueError("SPARCL response exceeded 2 MB.")
    verify.record_egress(project, "sparcl", len(body))
    rows = json.loads(body)
    if not isinstance(rows, list) or not rows or not all(isinstance(row, dict) for row in rows):
        raise ValueError("Invalid SPARCL response.")
    return rows


def _desi_coadd(project, targetid, selected):
    """Fetch a single public DESI DR1 spectrum. Only JSON is accepted."""
    with _client(timeout=60.0) as client:
        head, *rows = _sparcl(client, project, "find", {"limit": 10, "units": False},
                              {"outfields": ["sparcl_id", "targetid", "data_release"],
                               "search": [["targetid", int(targetid)], ["data_release", DESI_DR1]]})
        if head.get("META", {}).get("endpoint") != "sparc/find":
            raise ValueError("Missing SPARCL search metadata.")
        if not rows:
            return {"status": "no_match", "targetid": targetid}
        ids = []
        for row in rows:
            if str(row.get("targetid")) != targetid or row.get("data_release") != DESI_DR1:
                raise ValueError("Unexpected DESI target or release.")
            ids.append(str(UUID(row["sparcl_id"])))
        if not selected and len(ids) > 1:
            return {"status": "choose", "targetid": targetid, "sparcl_ids": ids}
        uid = selected or ids[0]
        if uid not in ids:
            raise ValueError("Choose a SPARCL ID returned for this DESI target.")
        header, data = _sparcl(client, project, "spectras",
                              {"format": "json", "dataset_list": DESI_DR1,
                               "include": "sparcl_id,specid,targetid,wavelength,flux,ivar,mask,data_release"}, [uid])
    if (header["status"]["success"] is not True or data.get("sparcl_id") != uid
            or str(data.get("targetid")) != targetid or data.get("data_release") != DESI_DR1):
        raise ValueError("SPARCL returned a different spectrum.")
    units = header["UNITS"][DESI_DR1]
    if units.get("wavelength") != "AA" or not units.get("flux") or not units.get("ivar"):
        raise ValueError("Missing or unexpected spectrum units.")
    columns = {key: data[key] for key in ("wavelength", "flux", "ivar", "mask")}
    wave, flux, ivar, mask = (np.asarray(v) for v in columns.values())
    if (wave.ndim != 1 or len(wave) < 2 or any(a.shape != wave.shape or a.dtype.kind not in "iuf"
            or not np.isfinite(a).all() for a in (wave, flux, ivar, mask))
            or not np.all(wave[1:] > wave[:-1]) or wave[0] <= 0 or mask.dtype.kind not in "iu" or np.any(ivar < 0)):
        raise ValueError("Invalid wavelength, flux, inverse variance or mask arrays.")
    meta = {"source": "DESI DR1 via NOIRLab SPARCL", "targetid": targetid, "sparcl_id": uid,
            "acknowledgments": "https://data.desi.lbl.gov/doc/acknowledgments/", "units": units,
            "samples": len(wave), "unmasked_positive_weight": int(np.count_nonzero((mask == 0) & (ivar > 0))),
            "wavelength_range": [float(wave[0]), float(wave[-1])]}
    contents = {**meta, **columns}
    digest = hashlib.sha256(json.dumps(contents, sort_keys=True).encode()).hexdigest()
    path = project.path("data", "archive", f"desi-dr1-{uid}-{digest[:16]}.json")
    relative = project.rel(path)
    case._write(path, contents)
    return {**meta, "status": "ok", "path": relative, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}


def desi_spectrum(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 5.0,
    table: str = "desi_dr1.zpix",
    targetid: str = "",
    sparcl_id: str = "",
    project: Project | Path | str | None = None,
) -> dict:
    """Query NOIRLab Data Lab DESI spectroscopic redshift catalogue around `(ra, dec)`."""
    if not table.replace("_", "").replace(".", "").isalnum():
        raise ValueError("Invalid DESI table name.")
    if sparcl_id and not targetid:
        raise ValueError("Supply the DESI target ID for the selected spectrum.")
    p = project if isinstance(project, Project) else Project(project) if project else None
    if targetid:
        if table != "desi_dr1.zpix" or not project or not targetid.isascii() or not targetid.isdecimal():
            raise ValueError("For a spectrum provide a project and a DESI DR1 target ID as text.")
        p.check()
    rad_deg = float(radius_arcsec) / 3600.0
    columns = "targetid, mean_fiber_ra, mean_fiber_dec, z, zerr, spectype, zwarn"
    query = f"FROM {table} WHERE q3c_radial_query(mean_fiber_ra, mean_fiber_dec, {ra:.6f}, {dec:.6f}, {rad_deg:.6f})"
    try:
        with _client(timeout=100.0) as client:
            raw, rows = tap.datalab(client, query, columns, 10)
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "table": table, "error": f"DESI query failed: {exc}"}

    if p and p.path("PROJECT.md").exists():
        verify.record_egress(p, "noirlab-desi", len(raw), queries=1)

    for rec in rows:
        if rec.get("targetid") is not None:
            rec["targetid"] = str(rec["targetid"])
    result = {
        "status": "matched" if rows else "no_match",
        "table": table,
        "count": len(rows),
        "spectra": rows,
        "source": f"DESI via NOIRLab Data Lab ({table})",
        "untrusted": True,
    }
    if targetid:
        if not any(row.get("targetid") == targetid for row in rows):
            raise ValueError("Choose a DESI target ID from the returned catalogue rows.")
        try:
            result["coadd"] = _desi_coadd(p, targetid, sparcl_id)
        except (httpx.HTTPError, ValueError, TypeError, KeyError, AttributeError, OverflowError) as exc:
            result["coadd"] = {"status": "could_not_check", "error": f"SPARCL retrieval failed. {exc}"}
    return result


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

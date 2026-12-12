"""Second-epoch archival precovery tools: short-arc branch propagation, Pan-STARRS1 cutouts,
and NOIRLab Data Lab DECam / NSC single-epoch queries (WAVE_LOOP W5)."""

from __future__ import annotations

import math
from pathlib import Path

import httpx

from . import verify
from .project import Project
from . import tap

PS1_FILENAMES_URL = "https://ps1images.stsci.edu/cgi-bin/ps1filenames.py"
PS1_FITSCUT_URL = "https://ps1images.stsci.edu/cgi-bin/fitscut.cgi"


def _client(timeout: float = 30.0) -> httpx.Client:
    return httpx.Client(timeout=timeout, follow_redirects=True, headers={"User-Agent": "AstroHunter/0.5"})


def propagate_short_arc(
    ra_deg: float,
    dec_deg: float,
    mjd_0: float,
    rate_ra_arcsec_hr: float,
    rate_dec_arcsec_hr: float,
    target_mjd: float,
    *,
    sigma_rate_arcsec_hr: float = 0.05,
    claimed_mag: float | None = None,
    branches_au: tuple[float, ...] = (20.0, 42.0),
) -> dict:
    """Propagate a short-arc moving-object tracklet to a precovery or recovery epoch (`target_mjd`),
    returning a linear prediction, growing 3-sigma search cone, and rough inner/outer reflex branches."""
    dt_days = float(target_mjd) - float(mjd_0)
    dt_hours = dt_days * 24.0
    cos_dec = max(math.cos(math.radians(dec_deg)), 1e-4)

    dra_deg = (rate_ra_arcsec_hr * dt_hours) / (3600.0 * cos_dec)
    ddec_deg = (rate_dec_arcsec_hr * dt_hours) / 3600.0
    pred_ra = (ra_deg + dra_deg) % 360.0
    pred_dec = max(-90.0, min(90.0, dec_deg + ddec_deg))

    # 3-sigma angular search radius from rate uncertainty (plus 2 arcsec floor)
    sigma_3_arcsec = max(2.0, 3.0 * abs(sigma_rate_arcsec_hr * dt_hours))

    # Reflex parallax shift across Earth's orbit (~1 AU baseline) for inner (Centaur) vs outer (TNO) branches
    earth_phase_diff = math.sin(2.0 * math.pi * (dt_days / 365.25))
    branches = []
    for r_au in branches_au:
        parallax_arcsec = (206265.0 / max(1.0, float(r_au))) * earth_phase_diff
        b_ra = (pred_ra + (parallax_arcsec / 3600.0) / cos_dec) % 360.0
        branches.append({
            "branch_au": float(r_au),
            "label": "inner_centaur" if r_au < 30.0 else "outer_tno",
            "ra_deg": round(b_ra, 6),
            "dec_deg": round(pred_dec, 6),
            "parallax_shift_arcsec": round(parallax_arcsec, 1),
        })

    depth_warnings = []
    if claimed_mag is not None:
        if claimed_mag > 24.5:
            depth_warnings.append(f"Magnitude {claimed_mag:.1f} is likely too faint for single-epoch PS1 (~22.5) and ZTF (~21); check DECam/Rubin stacks.")
        elif claimed_mag > 22.5:
            depth_warnings.append(f"Magnitude {claimed_mag:.1f} is fainter than single-epoch PS1/ZTF limits; prefer DECam/NSC or Rubin.")

    return {
        "measured": {
            "epoch_0_mjd": float(mjd_0),
            "target_mjd": float(target_mjd),
            "dt_days": round(dt_days, 4),
            "rate_ra_arcsec_hr": float(rate_ra_arcsec_hr),
            "rate_dec_arcsec_hr": float(rate_dec_arcsec_hr),
        },
        "inferred": {
            "linear_ra_deg": round(pred_ra, 6),
            "linear_dec_deg": round(pred_dec, 6),
            "search_radius_3sigma_arcsec": round(sigma_3_arcsec, 2),
            "branches": branches,
        },
        "depth_warnings": depth_warnings,
    }


def ps1_cutout(
    ra: float,
    dec: float,
    *,
    size_px: int = 120,
    filters: str = "grizy",
    project: Project | Path | str | None = None,
) -> dict:
    """Query Pan-STARRS1 (MAST) image index at `(ra, dec)` and return FITS/JPEG cutout URLs."""
    params = {"ra": f"{ra:.6f}", "dec": f"{dec:.6f}", "filters": filters}
    try:
        with _client() as client:
            r = client.get(PS1_FILENAMES_URL, params=params)
            if r.status_code != 200:
                return {"status": "could_not_check", "error": f"PS1 image service answered HTTP {r.status_code}"}
            text = r.text
    except httpx.HTTPError as exc:
        return {"status": "could_not_check", "error": f"PS1 request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "ps1-mast", len(text.encode("utf-8")), queries=1)

    lines = [l.strip() for l in text.splitlines() if l.strip()]
    if not lines or "filename" not in lines[0].split():
        return {"status": "could_not_check", "error": "Missing PS1 filename column"}
    if len(lines) < 2:
        return {"status": "no_match", "ra": ra, "dec": dec, "cutouts": [], "words": "No Pan-STARRS1 stack covers this position (PS1 covers Dec > -30°)."}

    headers = lines[0].split()
    cutouts = []
    for row_line in lines[1:]:
        parts = row_line.split()
        if len(parts) < len(headers):
            continue
        row = dict(zip(headers, parts))
        fname = row.get("filename", "")
        flt = row.get("filter", "")
        if not fname:
            continue
        cutouts.append({
            "filter": flt,
            "filename": fname,
            "fits_url": f"{PS1_FITSCUT_URL}?ra={ra:.6f}&dec={dec:.6f}&size={int(size_px)}&format=fits&red={fname}",
            "jpeg_url": f"{PS1_FITSCUT_URL}?ra={ra:.6f}&dec={dec:.6f}&size={int(size_px)}&format=jpg&red={fname}",
        })
    return {
        "status": "matched" if cutouts else "no_match",
        "ra": ra,
        "dec": dec,
        "count": len(cutouts),
        "cutouts": cutouts,
        "source": "Pan-STARRS1 via MAST",
    }


def decam_precovery(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 30.0,
    mjd_min: float | None = None,
    mjd_max: float | None = None,
    limit: int = 100,
    project: Project | Path | str | None = None,
) -> dict:
    """Query linked NSC DR2 measurements. Both object and measurement must fall in the cone. Unlinked and moving sources can be missed."""
    rad_deg = float(radius_arcsec) / 3600.0
    where = [f"q3c_radial_query(ra, dec, {ra:.6f}, {dec:.6f}, {rad_deg:.6f})"]
    if mjd_min is not None:
        where.append(f"mjd >= {float(mjd_min):.5f}")
    if mjd_max is not None:
        where.append(f"mjd <= {float(mjd_max):.5f}")
    columns = "objectid, ra, dec, mjd, filter, mag_auto, magerr_auto, exposure"
    # Search indexed object positions first, then require each measurement to lie in the requested cone.
    objects = f"SELECT id FROM nsc_dr2.object WHERE q3c_radial_query(ra, dec, {ra:.6f}, {dec:.6f}, {rad_deg:.6f})"
    query = f"FROM nsc_dr2.meas WHERE objectid IN ({objects}) AND {' AND '.join(where)} ORDER BY mjd"
    try:
        with _client(timeout=100.0) as client:
            raw, rows = tap.datalab(client, query, columns, int(limit))
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "error": f"NOIRLab Data Lab request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "noirlab-nsc", len(raw), queries=1)

    return {
        "status": "matched" if rows else "no_match",
        "count": len(rows),
        "detections": rows,
        "coverage_limit": "Both the NSC object and its measurement must lie in the cone. Unlinked detections and moving sources with a mean position outside it may be missed.",
        "source": "DECam / NSC DR2 via NOIRLab Data Lab",
        "untrusted": True,
    }

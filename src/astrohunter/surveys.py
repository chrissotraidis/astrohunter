"""Multi-archive survey tools: Gaia DR4 TAP (with MPC astCat DR3 safety guard), Rubin/ZTF alert brokers
(ALeRCE / Lasair), ZTF light curves, and same-field control-star photometry verification (WAVE_LOOP W5)."""

from __future__ import annotations

from pathlib import Path
from typing import Sequence

import httpx
import numpy as np

from . import system, verify
from .project import Project
from . import tap

GAIA_TAP = "https://gea.esac.esa.int/tap-server/tap/sync"
ALERCE_API = "https://api.alerce.online/ztf/v1/objects/"
LASAIR_LSST_API = "https://api.lasair.lsst.ac.uk/api/cone/"
ZTF_LC_API = "https://irsa.ipac.caltech.edu/cgi-bin/ZTF/nph_light_curves"

MPC_GAIA_DR4_WARNING = (
    "Gaia DR4 is not yet an accepted MPC astCat code; use Gaia DR4 for internal checks and "
    "Gaia DR3 (`Gaia3`) for MPC / ADES astrometry submissions."
)


def _client(timeout: float = 35.0) -> httpx.Client:
    return httpx.Client(timeout=timeout, follow_redirects=True, headers={"User-Agent": "AstroHunter/0.5"})


def gaia_dr4_tap(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 15.0,
    table: str = "gaiadr4.gaia_source",
    limit: int = 20,
    project: Project | Path | str | None = None,
) -> dict:
    """Query ESA Gaia TAP (DR4 by default, or DR3) around `(ra, dec)` and attach the MPC DR4 `astCat` guard."""
    if not table.replace("_", "").replace(".", "").isalnum():
        raise ValueError("Invalid Gaia TAP table name.")
    adql = (
        f"SELECT TOP {int(limit)} source_id, ra, dec, parallax, pmra, pmdec, phot_g_mean_mag, bp_rp, ruwe "
        f"FROM {table} "
        f"WHERE 1=CONTAINS(POINT('ICRS', ra, dec), CIRCLE('ICRS', {ra:.6f}, {dec:.6f}, {radius_arcsec / 3600.0:.6f}))"
    )
    try:
        with _client() as client:
            r = client.get(GAIA_TAP, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": adql})
            if r.status_code != 200:
                return {
                    "status": "could_not_check",
                    "table": table,
                    "error": f"Gaia TAP answered HTTP {r.status_code} (verify table name '{table}')",
                    "mpc_astcat_warning": MPC_GAIA_DR4_WARNING,
                }
            raw = r.content
            rows = tap.rows(r, "source_id")
    except (httpx.HTTPError, ValueError) as exc:
        return {
            "status": "could_not_check",
            "table": table,
            "error": f"Gaia TAP request failed: {exc}",
            "mpc_astcat_warning": MPC_GAIA_DR4_WARNING,
        }

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "gaia-tap", len(raw), queries=1)

    for rec in rows:
        if "source_id" in rec and rec["source_id"] is not None:
            rec["source_id"] = str(rec["source_id"])  # never round 64-bit Gaia IDs

    return {
        "status": "matched" if rows else "no_match",
        "table": table,
        "count": len(rows),
        "sources": rows,
        "mpc_astcat_warning": MPC_GAIA_DR4_WARNING,
        "source": f"ESA Gaia TAP ({table})",
        "untrusted": True,
    }


def rubin_broker_search(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 10.0,
    broker: str = "alerce",
    project: Project | Path | str | None = None,
) -> dict:
    """Query a public alert broker (ALeRCE or Lasair-LSST) around `(ra, dec)`."""
    name = broker.strip().lower()
    if name not in ("alerce", "lasair"):
        raise ValueError("broker must be 'alerce' or 'lasair'.")
    try:
        with _client() as client:
            if name == "alerce":
                r = client.get(ALERCE_API, params={"ra": ra, "dec": dec, "radius": radius_arcsec, "page_size": 20})
            else:
                token = system.access_key("lasair")
                if not token:
                    return {"status": "could_not_check", "broker": name, "error": "Set ASTROHUNTER_LASAIR_TOKEN for Lasair."}
                r = client.get(LASAIR_LSST_API, headers={"Authorization": f"Token {token}"}, follow_redirects=False,
                               params={"ra": ra, "dec": dec, "radius": radius_arcsec, "requestType": "all"})
            if r.status_code != 200:
                return {"status": "could_not_check", "broker": name, "error": f"{name} answered HTTP {r.status_code}"}
            raw = r.content
            data = r.json()
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "broker": name, "error": f"{name} request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, f"broker-{name}", len(raw), queries=1)

    items = data.get("items") if isinstance(data, dict) else data
    if not isinstance(items, list):
        return {"status": "could_not_check", "broker": name, "error": "Unexpected broker response"}
    return {
        "status": "matched" if items else "no_match",
        "broker": name,
        "count": len(items),
        "alerts": items[:25],
        "untrusted": True,
    }


def ztf_hats_query(
    ra: float,
    dec: float,
    *,
    radius_arcsec: float = 5.0,
    project: Project | Path | str | None = None,
) -> dict:
    """Query IRSA ZTF light curves around `(ra, dec)` in CSV format and return summary epoch counts per filter."""
    params = {
        "POS": f"CIRCLE {ra:.6f} {dec:.6f} {radius_arcsec / 3600.0:.6f}",
        "FORMAT": "CSV",
        "BAD_CATFLAGS_MASK": "32768",
    }
    try:
        with _client(timeout=45.0) as client:
            r = client.get(ZTF_LC_API, params=params)
            if r.status_code != 200:
                return {"status": "could_not_check", "error": f"IRSA ZTF answered HTTP {r.status_code}"}
            text = r.text
    except httpx.HTTPError as exc:
        return {"status": "could_not_check", "error": f"IRSA ZTF request failed: {exc}"}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "irsa-ztf", len(text.encode("utf-8")), queries=1)

    lines = [l.strip() for l in text.splitlines() if l.strip() and not l.startswith("#")]
    if not lines or "mjd" not in lines[0].split(","):
        return {"status": "could_not_check", "error": "Missing ZTF time column"}
    if len(lines) < 2:
        return {"status": "no_match", "epochs": 0, "by_filter": {}, "source": "IRSA ZTF"}

    headers = [h.strip() for h in lines[0].split(",")]
    by_filter: dict[str, int] = {}
    mjds = []
    for row_line in lines[1:]:
        parts = row_line.split(",")
        if len(parts) < len(headers):
            continue
        rec = dict(zip(headers, parts))
        fc = rec.get("filtercode") or rec.get("filter") or "?"
        by_filter[fc] = by_filter.get(fc, 0) + 1
        try:
            mjds.append(float(rec.get("mjd", "")))
        except ValueError:
            pass
    return {
        "status": "matched" if mjds else "no_match",
        "epochs": len(mjds),
        "mjd_min": round(min(mjds), 4) if mjds else None,
        "mjd_max": round(max(mjds), 4) if mjds else None,
        "by_filter": by_filter,
        "source": "IRSA ZTF",
    }


def control_star_photometry(
    target_mags: Sequence[float],
    control_mags_list: Sequence[Sequence[float]],
    *,
    dip_threshold_mag: float = 0.30,
) -> dict:
    """Compare target dimming events against same-field control stars (ATLAS, ASAS-SN, Catalina, GALEX;
    Sec. 3E gray-dipper lesson).

    A dimming night counts when the star is fainter than its baseline (30th percentile magnitude) by
    at least `dip_threshold_mag` while same-field controls stay steady."""
    tgt = np.asarray(target_mags, dtype=float)
    tgt = tgt[np.isfinite(tgt)]
    if len(tgt) < 5 or not control_mags_list:
        return {"status": "untested", "reason": "Need at least 5 valid target points and at least 1 control star."}

    tgt_base = float(np.percentile(tgt, 30))
    tgt_dips = int(np.sum((tgt - tgt_base) >= dip_threshold_mag))
    max_dim = float(np.max(tgt - tgt_base))

    ctrl_total_pts = 0
    ctrl_dip_pts = 0
    for c_series in control_mags_list:
        c = np.asarray(c_series, dtype=float)
        c = c[np.isfinite(c)]
        if len(c) < 3:
            continue
        c_base = float(np.percentile(c, 30))
        ctrl_total_pts += len(c)
        ctrl_dip_pts += int(np.sum((c - c_base) >= dip_threshold_mag))

    if ctrl_total_pts == 0:
        return {"status": "untested", "reason": "Control stars had too few valid points."}

    ctrl_rate = ctrl_dip_pts / ctrl_total_pts
    tgt_rate = tgt_dips / len(tgt)
    passed = tgt_dips >= 1 and ctrl_rate < 0.05 and tgt_rate > 3.0 * max(ctrl_rate, 0.005)
    return {
        "status": "passed" if passed else "failed",
        "measured": {
            "target_points": int(len(tgt)),
            "target_baseline_mag": round(tgt_base, 3),
            "target_dip_points": tgt_dips,
            "target_max_dimming_mag": round(max_dim, 3),
            "control_stars": len(control_mags_list),
            "control_points": ctrl_total_pts,
            "control_dip_points": ctrl_dip_pts,
            "control_false_dip_rate": round(ctrl_rate, 4),
            "dip_threshold_mag": dip_threshold_mag,
        },
    }

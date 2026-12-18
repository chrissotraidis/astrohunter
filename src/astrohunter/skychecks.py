"""Checks on a target and its finds: what the catalogues already know, known asteroids at a place and time, the
quality flags around a predicted window, and which star in the pixels dimmed.

Every check answers with one of three statuses, kept with the date, the source and what was asked:

- matched: the source knows something here, or the check found what it looks for
- no_match: the source was read and holds nothing here, or the check found nothing wrong
- could_not_check: the source did not answer, or the data to check is missing. The check stays open.

CDS (SIMBAD and VizieR) is asked first at Strasbourg and then at its Harvard mirror.
"""

from __future__ import annotations

import datetime as dt
import math

import httpx
import numpy as np
from astropy.io import fits
from astropy.wcs import WCS

SIMBAD_TAP = [
    "https://simbad.cfa.harvard.edu/simbad/sim-tap/sync",
    "https://simbad.idia.ac.za/simbad/sim-tap/sync",
    "https://simbad.cds.unistra.fr/simbad/sim-tap/sync",
]
VIZIER_ASU = [
    "https://vizier.cfa.harvard.edu/viz-bin/asu-tsv",
    "https://vizier.idia.ac.za/viz-bin/asu-tsv",
    "https://vizier.cds.unistra.fr/viz-bin/asu-tsv",
]
EXOPLANET_TAP = "https://exoplanetarchive.ipac.caltech.edu/TAP/sync"
SKYBOT = "https://ssp.imcce.fr/webservices/skybot/api/conesearch.php"
ARXIV = "https://export.arxiv.org/api/query"
TESS_PIXEL_ARCSEC = 21.0
MOMENTUM_DUMP = 32          # TESS QUALITY bit 6: reaction wheel desaturation


def _client():
    from . import http_pool
    return http_pool.pooled_client(timeout=30.0, headers={"User-Agent": "AstroHunter"})


def _result(check: str, status: str, words: str, source: str, **more) -> dict:
    return {"check": check, "status": status, "words": words, "source": source,
            "checked": dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat(), **more}


def _first_answer(urls: list[str], params: dict) -> tuple[httpx.Response | None, str]:
    """The first mirror that answers with 200, and which one it was."""
    with _client() as client:
        for url in urls:
            try:
                r = client.get(url, params=params)
            except httpx.HTTPError:
                continue
            if r.status_code == 200:
                return r, url
    return None, ""


def _tsv(text: str) -> list[dict]:
    """Rows of a VizieR tab-separated answer: comments start with #, then a header, units and dashes, then data."""
    lines = [l for l in text.splitlines() if l and not l.startswith("#")]
    if len(lines) < 3:
        return []
    names = lines[0].split("\t")
    return [dict(zip(names, (v.strip() for v in l.split("\t")))) for l in lines[3:] if l.strip()]


def simbad(ra: float, dec: float, radius_arcsec: float = 10) -> dict:
    """What SIMBAD records within a radius: the nearest objects with their types."""
    q = (f"SELECT TOP 5 main_id, otype, DISTANCE(POINT('ICRS', ra, dec), POINT('ICRS', {ra}, {dec}))*3600 AS sep "
         f"FROM basic WHERE CONTAINS(POINT('ICRS', ra, dec), CIRCLE('ICRS', {ra}, {dec}, {radius_arcsec / 3600}))=1 ORDER BY sep")
    r, url = _first_answer(SIMBAD_TAP, {"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": q})
    if r is None:
        return _result("simbad", "could_not_check", "SIMBAD did not answer", "SIMBAD")
    rows = [dict(zip([m["name"] for m in r.json()["metadata"]], row)) for row in r.json().get("data", [])]
    if not rows:
        return _result("simbad", "no_match", f"Nothing in SIMBAD within {radius_arcsec:g}″", "SIMBAD", url=url)
    near = rows[0]
    return _result("simbad", "matched", f"{near['main_id']} ({near['otype']}) at {near['sep']:.1f}″", "SIMBAD", url=url,
                   objects=[{"name": x["main_id"], "type": x["otype"], "arcsec": round(float(x["sep"]), 2)} for x in rows])


def variable_stars(ra: float, dec: float, radius_arcsec: float = 10) -> dict:
    """The AAVSO Variable Star Index (VSX, VizieR B/vsx/vsx) within a radius."""
    r, url = _first_answer(VIZIER_ASU, {"-source": "B/vsx/vsx", "-c": f"{ra} {dec}", "-c.rs": radius_arcsec, "-out": "Name,Type,Period"})
    if r is None:
        return _result("vsx", "could_not_check", "The variable star index did not answer", "VSX via VizieR")
    rows = _tsv(r.text)
    if not rows:
        return _result("vsx", "no_match", f"No known variable star within {radius_arcsec:g}″", "VSX via VizieR", url=url)
    v = rows[0]
    period = f", period {v['Period']} d" if v.get("Period") else ""
    return _result("vsx", "matched", f"{v['Name']}, type {v['Type']}{period}", "VSX via VizieR", url=url, rows=rows)


def tess_eclipsing_binaries(tic: str) -> dict:
    """The TESS eclipsing binary catalogue (Prša et al. 2022, VizieR J/ApJS/258/16)."""
    r, url = _first_answer(VIZIER_ASU, {"-source": "J/ApJS/258/16/tess-ebs", "TIC": tic, "-out": "TIC,Per,Morph"})
    if r is None:
        return _result("tess_eb", "could_not_check", "The TESS eclipsing binary catalogue did not answer", "Prša et al. 2022 via VizieR")
    rows = [row for row in _tsv(r.text) if row.get("TIC", "").lstrip("0") == str(tic).lstrip("0")]
    if not rows:
        return _result("tess_eb", "no_match", f"TIC {tic} is not in the TESS eclipsing binary catalogue", "Prša et al. 2022 via VizieR", url=url)
    return _result("tess_eb", "matched", f"A known eclipsing binary, period {rows[0].get('Per', '?')} days", "Prša et al. 2022 via VizieR",
                   url=url, rows=rows)


def tess_objects_of_interest(tic: str) -> dict:
    """TESS Objects of Interest for a TIC star, with what became of them, from the NASA Exoplanet Archive."""
    try:
        with _client() as client:
            r = client.get(EXOPLANET_TAP, params={"query": f"select tid,toi,tfopwg_disp,pl_orbper from toi where tid={int(tic)}", "format": "json"})
            r.raise_for_status()
            rows = r.json()
    except (httpx.HTTPError, ValueError):
        return _result("toi", "could_not_check", "The NASA Exoplanet Archive did not answer", "NASA Exoplanet Archive")
    if not rows:
        return _result("toi", "no_match", f"TIC {tic} has no TESS Object of Interest", "NASA Exoplanet Archive")
    words = "; ".join(f"TOI-{x['toi']} ({x.get('tfopwg_disp') or 'no disposition'}, {x.get('pl_orbper') or '?'} d)" for x in rows)
    return _result("toi", "matched", words, "NASA Exoplanet Archive", rows=rows)


def known_asteroids(ra: float, dec: float, mjd: float, radius_deg: float = 0.01) -> dict:
    """Known solar system objects at a place and time, from IMCCE's SkyBoT."""
    try:
        with _client() as client:
            r = client.get(SKYBOT, params={"-ep": mjd + 2400000.5, "-ra": ra, "-dec": dec, "-rd": radius_deg, "-mime": "json",
                                           "-output": "basic", "-loc": "500"})
    except httpx.HTTPError:
        return _result("skybot", "could_not_check", "SkyBoT did not answer", "IMCCE SkyBoT")
    if r.status_code == 204 or not r.text.strip():
        return _result("skybot", "no_match", f"No known asteroid or comet within {radius_deg * 3600:.0f}″ then", "IMCCE SkyBoT")
    if r.status_code != 200:
        return _result("skybot", "could_not_check", f"SkyBoT answered {r.status_code}", "IMCCE SkyBoT")
    try:
        rows = r.json()
    except ValueError:
        return _result("skybot", "could_not_check", "SkyBoT's answer could not be read", "IMCCE SkyBoT")
    names = [str(x.get("Name") or x.get("name") or "?") for x in (rows if isinstance(rows, list) else rows.get("data", []))]
    if not names:
        return _result("skybot", "no_match", f"No known asteroid or comet within {radius_deg * 3600:.0f}″ then", "IMCCE SkyBoT")
    return _result("skybot", "matched", f"Known solar system object(s) there: {', '.join(names[:5])}", "IMCCE SkyBoT", names=names)


def quality(path, center: float, duration_hours: float) -> dict:
    """Flagged cadences around a predicted window in a TESS light curve, and any momentum dump inside it."""
    with fits.open(path) as h:
        time = np.asarray(h[1].data["TIME"], dtype=float)
        flags = np.asarray(h[1].data["QUALITY"])
    near = np.abs(time - center) <= 1.5 * duration_hours / 24
    inside = np.abs(time - center) <= 0.5 * duration_hours / 24
    if not near.any():
        return _result("quality", "could_not_check", "No cadences near the window", "the light curve's QUALITY flags")
    flagged = int(np.count_nonzero(flags[near] != 0))
    dumps = int(np.count_nonzero(flags[inside] & MOMENTUM_DUMP))
    share = flagged / int(np.count_nonzero(near))
    if dumps or share > 0.2:
        dump_words = {0: "no momentum dump", 1: "a momentum dump"}.get(dumps, f"{dumps} momentum dumps")
        return _result("quality", "matched", f"{share:.0%} of nearby cadences flagged, and {dump_words} in the window",
                       "the light curve's QUALITY flags", flagged=flagged, momentum_dumps=dumps)
    return _result("quality", "no_match", f"No momentum dump in the window; {share:.0%} of nearby cadences flagged",
                   "the light curve's QUALITY flags", flagged=flagged, momentum_dumps=dumps)


def _light_lost(path, center: float, duration_hours: float):
    """Each pixel's light lost during a window (median flux around it minus median flux inside it, in e-/s), with the
    target's pixel position and the file's WCS. None when too few good cadences fall in or around the window."""
    with fits.open(path) as h:
        data = h[1].data
        flux = np.asarray(data["FLUX"], dtype=float)
        time = np.asarray(data["TIME"], dtype=float)
        good = np.isfinite(time) & (np.asarray(data["QUALITY"]) == 0)
        ra, dec = h[0].header["RA_OBJ"], h[0].header["DEC_OBJ"]
        wcs = WCS(h[2].header)
    tx, ty = wcs.all_world2pix([[ra, dec]], 0)[0]
    half = duration_hours / 48
    inside = good & (np.abs(time - center) < 0.8 * half)
    outside = good & (np.abs(time - center) > 1.5 * half) & (np.abs(time - center) < 3.5 * half)
    if inside.sum() < 5 or outside.sum() < 10:
        return None
    loss = np.nanmedian(flux[outside], axis=0) - np.nanmedian(flux[inside], axis=0)
    return loss, float(tx), float(ty), wcs


def pixels(path, center: float, duration_hours: float) -> dict:
    """Which pixel lost the most light during a window, from a SPOC target pixel file, against where the target is.

    matched means the dimming is centred on the target's pixel, within one pixel (21″); no_match means it is centred
    somewhere else, so a neighbouring star may be the one that dimmed."""
    found = _light_lost(path, center, duration_hours)
    if found is None:
        return _result("pixels", "could_not_check", "Too few good cadences in and around the window", "SPOC target pixels")
    loss, tx, ty, _ = found
    y, x = np.unravel_index(np.nanargmax(loss), loss.shape)
    off = math.hypot(x - tx, y - ty)
    words = f"Most light lost {off:.1f} pixel ({off * TESS_PIXEL_ARCSEC:.0f}″) from the target"
    return _result("pixels", "matched" if off <= 1 else "no_match", words, "SPOC target pixels",
                   offset_pixels=round(off, 2), target_xy=[round(tx, 2), round(ty, 2)], dimmest_xy=[int(x), int(y)])


def pixel_grid(path, center: float, duration_hours: float, neighbours: list[dict], size: int = 11) -> dict:
    """The light each pixel lost during a window, as a size × size grid around the target, for drawing. Positions are
    in grid pixels: the target, the pixel that lost most (found over the whole file, as the pixels check finds it),
    and each neighbour (with ra and dec) that falls on the grid."""
    found = _light_lost(path, center, duration_hours)
    if found is None:
        raise ValueError("Too few good cadences in and around the window to draw its pixels.")
    loss, tx, ty, wcs = found
    rows, cols = loss.shape
    x0 = min(max(0, round(tx) - size // 2), max(0, cols - size))
    y0 = min(max(0, round(ty) - size // 2), max(0, rows - size))
    grid = loss[y0:y0 + size, x0:x0 + size]
    y, x = np.unravel_index(np.nanargmax(loss), loss.shape)
    placed = []
    for n in neighbours:
        nx, ny = wcs.all_world2pix([[n["ra"], n["dec"]]], 0)[0]
        if 0 <= nx - x0 + 0.5 < grid.shape[1] and 0 <= ny - y0 + 0.5 < grid.shape[0]:
            placed.append({**n, "xy": [round(float(nx - x0), 2), round(float(ny - y0), 2)]})
    return {"units": "e-/s", "origin": [int(x0), int(y0)],
            "grid": [[None if not np.isfinite(v) else round(float(v), 3) for v in row] for row in grid],
            "target_xy": [round(tx - x0, 2), round(ty - y0, 2)], "dimmest_xy": [int(x - x0), int(y - y0)],
            "offset_pixels": round(math.hypot(x - tx, y - ty), 2), "neighbours": placed}


def gaia_neighbours(ra: float, dec: float, radius_arcsec: float) -> list[dict]:
    """Gaia DR3 sources brighter than G 18 within a radius (VizieR I/355/gaiadr3), nearest first, with their G magnitude
    and separation in arcseconds."""
    r, _ = _first_answer(VIZIER_ASU, {"-source": "I/355/gaiadr3", "-c": f"{ra} {dec}", "-c.rs": radius_arcsec,
                                      "-out": "Source,RA_ICRS,DE_ICRS,Gmag", "-out.add": "_r", "-sort": "_r", "-out.max": 200, "Gmag": "<18"})
    if r is None:
        raise ValueError("Gaia (via VizieR) did not answer.")
    out = []
    for row in _tsv(r.text):
        try:
            out.append({"source": row["Source"], "ra": float(row["RA_ICRS"]), "dec": float(row["DE_ICRS"]),
                        "g": float(row["Gmag"]) if row.get("Gmag") else None, "arcsec": round(float(row["_r"]), 1)})
        except (KeyError, ValueError):
            continue
    return out


def literature(names: list[str]) -> dict:
    """Papers on arXiv whose title or abstract names the target. Tables inside papers are not searched, so no match
    here does not mean no paper lists the star."""
    query = " OR ".join(f'abs:"{n}" OR ti:"{n}"' for n in names if n)
    try:
        with _client() as client:
            r = client.get(ARXIV, params={"search_query": query, "max_results": 5})
            r.raise_for_status()
    except httpx.HTTPError:
        return _result("literature", "could_not_check", "arXiv did not answer", "arXiv")
    import xml.etree.ElementTree as ET
    ns = {"a": "http://www.w3.org/2005/Atom"}
    entries = [{"title": " ".join((e.findtext("a:title", "", ns)).split()), "link": e.findtext("a:id", "", ns)}
               for e in ET.fromstring(r.text).findall("a:entry", ns)]
    if not entries:
        return _result("literature", "no_match", "No arXiv title or abstract names it (tables inside papers are not searched)", "arXiv")
    return _result("literature", "matched", f"{len(entries)} paper(s) on arXiv name it, first: {entries[0]['title']}", "arXiv", papers=entries)

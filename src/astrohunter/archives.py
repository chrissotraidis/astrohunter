"""Public telescope archives: find a target, list what has observed it, and fetch files with their checksums.

Every list answers with one of four statuses, so a person never mistakes one for another:

- found: the archive holds observations of the target
- off_coverage: the survey never looked at this part of the sky
- empty: the survey looked, but made nothing that can be used here (for example, no light curve was made)
- failed: the archive did not answer, so nothing is known yet

Sources: MAST (the TESS Input Catalog, CAOM and TESScut) at STScI, IRSA's image search for NEOWISE at IPAC,
and CDS Sesame for names.
"""

from __future__ import annotations

import hashlib
import json
import math
import re
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path

import httpx

MAST = "https://mast.stsci.edu/api/v0/invoke"
MAST_FILE = "https://mast.stsci.edu/api/v0.1/Download/file/?uri="
TESSCUT = "https://mast.stsci.edu/tesscut/api/v0.1"
SESAME = "https://cds.unistra.fr/cgi-bin/nph-sesame/-ox/SNV?"
IBE_NEOWISE = "https://irsa.ipac.caltech.edu/ibe/search/wise/neowiser/p1bm_frm"
NEOWISE_FILES = "https://nasa-irsa-wise.s3.us-west-2.amazonaws.com/wise/neowiser/images/p1bm_frm"
# One sector of TESS lasts about 27 days; NEOWISE passes over a part of the sky about every six months.
SEASON_GAP_DAYS = 60


def _client():
    from . import http_pool
    return http_pool.pooled_client(timeout=60.0, headers={"User-Agent": "AstroHunter"})


def _answer(status: str, detail: str, **more) -> dict:
    return {"status": status, "detail": detail, **more}


def _failed(service: str, exc: Exception) -> dict:
    return _answer("failed", f"{service} did not answer ({type(exc).__name__}). Nothing is known yet; try again later.")


def _mast(client: httpx.Client, request: dict) -> list[dict]:
    r = client.post(MAST, data={"request": json.dumps(request)})
    r.raise_for_status()
    return r.json().get("data", [])


# --- Finding a target -------------------------------------------------------------------------------------------

SEXAGESIMAL = re.compile(r"^\s*(\d{1,2})[h: ]\s*(\d{1,2})[m: ]\s*([\d.]+)s?\s+([+-]?)(\d{1,2})[d°: ]\s*(\d{1,2})['m: ]\s*([\d.]+)\"?s?\s*$")
DECIMAL = re.compile(r"^\s*([\d.]+)\s*[, ]\s*([+-]?[\d.]+)\s*$")
TIC = re.compile(r"^\s*TIC\s*(\d+)\s*$", re.IGNORECASE)
# A short designation as papers write it, such as "WISE 0855-0714": a survey name, then RA as hhmm and Dec as ±ddmm.
SHORT = re.compile(r"^\s*([A-Za-z0-9]+)\s+J?(\d{4})\s*([+\-−])\s*(\d{4})\s*$")
SIMBAD_TAP = [
    "https://simbad.cfa.harvard.edu/simbad/sim-tap/sync",
    "https://simbad.idia.ac.za/simbad/sim-tap/sync",
    "https://simbad.cds.unistra.fr/simbad/sim-tap/sync",
]


def _short_designation(client: httpx.Client, query: str) -> dict | None:
    """Find a short designation through SIMBAD's identifiers: "WISE 0855-0714" matches "WISE J085510.83-071442.5"."""
    m = SHORT.match(query)
    if not m:
        return None
    survey, ra, sign, dec = m.groups()
    sign = "-" if sign in "-−" else "+"
    pattern = f"{survey.upper()}% J{ra}%{sign}{dec}%"
    q = (f"SELECT TOP 5 b.main_id, b.ra, b.dec, b.otype, i.id FROM ident AS i JOIN basic AS b ON i.oidref = b.oid "
         f"WHERE i.id LIKE '{pattern}'")
    for url in SIMBAD_TAP:
        try:
            r = client.get(url, params={"REQUEST": "doQuery", "LANG": "ADQL", "FORMAT": "json", "QUERY": q})
        except httpx.HTTPError:
            continue
        if r.status_code != 200:
            continue
        names = [c["name"] for c in r.json()["metadata"]]
        rows = [dict(zip(names, row)) for row in r.json().get("data", [])]
        objects = {row["main_id"]: row for row in rows}
        if not objects:
            return _answer("empty", f"No catalogue Sesame or SIMBAD reads knows a target called {query.strip()!r}.")
        row = next(iter(objects.values()))
        note = "" if len(objects) == 1 else f" {len(objects)} objects match; the first is used: {', '.join(objects)}."
        return _answer("found", f"From SIMBAD's identifiers ({row['id']}).{note}", target={
            "name": " ".join(row["main_id"].split()), "ra_deg": float(row["ra"]), "dec_deg": float(row["dec"]), "frame": "ICRS",
            "epoch": 2000.0, "ids": {}, "kind": row.get("otype") or "", "source": f"SIMBAD identifier {row['id']}"})
    return _failed("SIMBAD", RuntimeError("no mirror answered"))


def parse_position(text: str) -> tuple[float, float] | None:
    """RA and Dec in degrees from "131.9658 -23.9895" or "08h47m51.8s -23d59m22s", or None if it is neither."""
    m = DECIMAL.match(text)
    if m:
        ra, dec = float(m.group(1)), float(m.group(2))
    else:
        m = SEXAGESIMAL.match(text)
        if not m:
            return None
        h, mi, s, sign, d, dm, ds = m.groups()
        ra = 15 * (int(h) + int(mi) / 60 + float(s) / 3600)
        dec = (int(d) + int(dm) / 60 + float(ds) / 3600) * (-1 if sign == "-" else 1)
    if not 0 <= ra < 360 or not -90 <= dec <= 90:
        return None
    return ra, dec


_TARGET_CACHE: dict[str, tuple[float, dict]] = {}
_TARGET_CACHE_TTL_S = 300.0
_TARGET_CACHE_LOCK = __import__("threading").Lock()


def find_target(query: str) -> dict:
    """Find a star or field by position, TIC number or name. Positions are ICRS, epoch J2000."""
    import copy
    import time

    position = parse_position(query)
    if position:
        ra, dec = position
        return _answer("found", "A position, used as given.", target={"name": query.strip(), "ra_deg": ra, "dec_deg": dec,
                                                                       "frame": "ICRS", "epoch": 2000.0, "ids": {}, "source": "typed"})
    cache_key = " ".join(query.strip().lower().split())
    now_mono = time.monotonic()
    with _TARGET_CACHE_LOCK:
        cached = _TARGET_CACHE.get(cache_key)
        if cached and (now_mono - cached[0]) < _TARGET_CACHE_TTL_S:
            return copy.deepcopy(cached[1])
    tic = TIC.match(query)
    with _client() as client:
        if tic:
            try:
                rows = _mast(client, {"service": "Mast.Catalogs.Filtered.Tic", "format": "json",
                                      "params": {"columns": "ID,ra,dec,Tmag,GAIA,TWOMASS",
                                                 "filters": [{"paramName": "ID", "values": [tic.group(1)]}]}})
            except (httpx.HTTPError, ValueError) as exc:
                return _failed("MAST's TESS Input Catalog", exc)
            if not rows:
                return _answer("empty", f"The TESS Input Catalog has no star TIC {tic.group(1)}.")
            row = rows[0]
            ids = {"TIC": str(row["ID"])}
            if row.get("GAIA"):
                ids["Gaia DR2"] = str(row["GAIA"])
            if row.get("TWOMASS"):
                ids["2MASS"] = str(row["TWOMASS"])
            ans = _answer("found", "From the TESS Input Catalog.", target={
                "name": f"TIC {row['ID']}", "ra_deg": row["ra"], "dec_deg": row["dec"], "frame": "ICRS", "epoch": 2000.0,
                "ids": ids, "tess_mag": row.get("Tmag"), "source": "MAST TESS Input Catalog v8"})
            with _TARGET_CACHE_LOCK:
                if len(_TARGET_CACHE) > 256:
                    _TARGET_CACHE.clear()
                _TARGET_CACHE[cache_key] = (time.monotonic(), copy.deepcopy(ans))
            return ans
        try:
            r = client.get(SESAME + urllib.parse.quote(query.strip()))
            r.raise_for_status()
            root = ET.fromstring(r.text)
        except (httpx.HTTPError, ET.ParseError) as exc:
            return _failed("CDS Sesame", exc)
    resolver = next((res for res in root.iter("Resolver") if res.find("jradeg") is not None), None)
    if resolver is None:
        with _client() as client:
            short = _short_designation(client, query)
        if short:
            return short
        return _answer("empty", f"No catalogue Sesame reads knows a target called {query.strip()!r}.")
    target = {"name": (resolver.findtext("oname") or query).strip(), "ra_deg": float(resolver.findtext("jradeg")),
              "dec_deg": float(resolver.findtext("jdedeg")), "frame": "ICRS", "epoch": 2000.0, "ids": {},
              "kind": resolver.findtext("otype") or "", "source": f"CDS Sesame ({resolver.get('name', '').split('=')[-1].strip()})"}
    pm = resolver.find("pm")
    if pm is not None and pm.findtext("pmRA") and pm.findtext("pmDE"):
        target["proper_motion_mas_yr"] = {"ra_cosdec": float(pm.findtext("pmRA")), "dec": float(pm.findtext("pmDE"))}
    return _answer("found", "From CDS Sesame.", target=target)


# --- TESS ---------------------------------------------------------------------------------------------------------

REDUCTIONS = {("TESS", "SPOC"): "SPOC", ("HLSP", "QLP"): "QLP"}
SINGLE_SECTOR = re.compile(r"-s(\d{4})-")


def nearest_star(ra: float, dec: float, radius_arcsec: float = 30) -> dict:
    """The TESS Input Catalog star nearest a position, within a radius, with its separation and TESS magnitude."""
    with _client() as client:
        try:
            rows = _mast(client, {"service": "Mast.Catalogs.Tic.Cone", "format": "json",
                                  "params": {"ra": ra, "dec": dec, "radius": radius_arcsec / 3600}})
        except (httpx.HTTPError, ValueError) as exc:
            return _failed("MAST's TESS Input Catalog", exc)
    if not rows:
        return _answer("empty", f"No TESS Input Catalog star within {radius_arcsec:g}″.")
    # MAST gives each row's distance in arcminutes.
    row = min(rows, key=lambda r: float(r.get("dstArcSec", 0) or 0) or float(r.get("distance", 0) or 0))
    separation = float(row.get("dstArcSec") or 60 * float(row.get("distance") or 0))
    return _answer("found", f"TIC {row['ID']} is {separation:.1f}″ away", name=f"TIC {row['ID']}",
                   arcsec=round(separation, 2), tmag=row.get("Tmag"), ra_deg=row.get("ra"), dec_deg=row.get("dec"))


def tess_sectors(ra: float, dec: float, *, account=None) -> dict:
    """The TESS sectors whose full-frame images cover a position, from TESScut."""
    try:
        with _client() as client:
            r = client.get(f"{TESSCUT}/sector", params={"ra": ra, "dec": dec, "radius": "0m"})
            if account:
                account(len(r.content))
            r.raise_for_status()
            rows = r.json()["results"]
            if not isinstance(rows, list):
                raise ValueError("Expected a list of detectors.")
            sectors = []
            for x in rows:
                sector, camera, ccd = (int(x[key]) for key in ("sector", "camera", "ccd"))
                if sector < 1 or not 1 <= camera <= 4 or not 1 <= ccd <= 4:
                    raise ValueError("Invalid detector.")
                sectors.append({"sector": sector, "camera": camera, "ccd": ccd})
    except (httpx.HTTPError, ValueError, TypeError, KeyError, OverflowError) as exc:
        return _failed("MAST TESScut", exc)
    if not sectors:
        return _answer("off_coverage", "TESS has not observed this position.", sectors=[])
    return _answer("found", f"TESS observed this position in {len(sectors)} sector(s).", sectors=sectors)


def tess_light_curves(tic: str, ra: float, dec: float) -> dict:
    """The SPOC and QLP light curves of a TIC star, one observation per sector and reduction, newest last."""
    coverage = tess_sectors(ra, dec)
    if coverage["status"] in ("failed", "off_coverage"):
        return {**coverage, "observations": []}
    try:
        with _client() as client:
            rows = _mast(client, {"service": "Mast.Caom.Filtered", "format": "json",
                                  "params": {"columns": "obsid,obs_collection,provenance_name,sequence_number,t_exptime,obs_id",
                                             "filters": [{"paramName": "target_name", "values": [str(tic)]},
                                                         {"paramName": "dataproduct_type", "values": ["timeseries"]}]}})
            wanted = [r for r in rows if (r["obs_collection"], r["provenance_name"]) in REDUCTIONS]
            # SPOC also files multi-sector validation reports as timeseries; only single-sector light curves are kept.
            wanted = [r for r in wanted if r["obs_collection"] == "HLSP" or SINGLE_SECTOR.search(r["obs_id"] + "-")]
            products = _mast(client, {"service": "Mast.Caom.Products", "format": "json",
                                      "params": {"obsid": ",".join(str(r["obsid"]) for r in wanted)}}) if wanted else []
    except (httpx.HTTPError, ValueError) as exc:
        return _failed("MAST", exc) | {"observations": []}
    by_obs = {}
    for prod in products:
        name = prod.get("productFilename", "")
        if name.endswith("_lc.fits") or name.endswith("_llc.fits"):
            by_obs[str(prod["obsID"])] = prod
    observations = []
    for r in sorted(wanted, key=lambda r: (int(r["sequence_number"]), REDUCTIONS[(r["obs_collection"], r["provenance_name"])])):
        prod = by_obs.get(str(r["obsid"]))
        if not prod:
            continue
        reduction = REDUCTIONS[(r["obs_collection"], r["provenance_name"])]
        sector = int(r["sequence_number"])
        observations.append({
            "id": f"TESS-S{sector:04d}-{reduction}", "instrument": "TESS", "sector": str(sector), "reduction": reduction,
            "product": prod["productFilename"], "url": MAST_FILE + prod["dataURI"], "time_system": "BTJD",
            "flux_field": "PDCSAP_FLUX" if reduction == "SPOC" else "DET_FLUX", "cadence_s": int(round(float(r["t_exptime"]))),
            "bytes": prod.get("size")})
    if not observations:
        sectors = ", ".join(str(s["sector"]) for s in coverage["sectors"])
        return _answer("empty", f"TESS observed this position in sector(s) {sectors}, but no SPOC or QLP light curve was made "
                                "for it. Its pixels can still be cut from the full-frame images.",
                       sectors=coverage["sectors"], observations=[])
    return _answer("found", f"{len(observations)} light curve(s) in {len({o['sector'] for o in observations})} sector(s).",
                   sectors=coverage["sectors"], observations=observations)


# --- WISE -----------------------------------------------------------------------------------------------------------

def _ipac_table(text: str) -> list[dict]:
    """Rows of an IPAC table: comment lines start with a backslash, then header lines between | marks, then data."""
    metadata = {}
    lines = []
    for line in text.splitlines():
        if line.startswith("\\"):
            key, _, value = line[1:].partition("=")
            metadata[key.strip()] = value.strip(" '\"")
        elif line.strip():
            lines.append(line)
    if metadata.get("QUERY_STATUS", "OK") != "OK" or not lines or not lines[0].startswith("|"):
        raise ValueError("Missing or failed IRSA table")
    bars = [i for i, ch in enumerate(lines[0]) if ch == "|"]
    names = [lines[0][a + 1:b].strip() for a, b in zip(bars, bars[1:])]
    if not {"band", "qual_frame", "mjd_obs", "scan_id", "frame_num"} <= set(names):
        raise ValueError("Incomplete NEOWISE columns")
    rows = []
    for line in lines:
        if line.startswith("|"):
            continue
        rows.append({n: line[a + 1:b].strip() for n, a, b in zip(names, bars, bars[1:])})
    if "RowsRetrieved" in metadata and int(metadata["RowsRetrieved"]) != len(rows):
        raise ValueError("Incomplete IRSA response")
    for row in rows:
        if not (row["band"].isdigit() and row["qual_frame"].isdigit() and row["scan_id"].isalnum()
                and row["frame_num"].isdigit() and math.isfinite(float(row["mjd_obs"]))):
            raise ValueError("Invalid NEOWISE frame")
    return rows


def wise_frames(ra: float, dec: float, band: int = 2) -> dict:
    """NEOWISE single exposures covering a position, grouped into seasons, from IRSA's image search."""
    try:
        with _client() as client:
            r = client.get(IBE_NEOWISE, params={"POS": f"{ra},{dec}"})
            r.raise_for_status()
            rows = _ipac_table(r.text)
    except (httpx.HTTPError, ValueError) as exc:
        return _failed("IRSA", exc) | {"observations": []}
    frames = [row for row in rows if row.get("band") == str(band) and row.get("qual_frame", "0") not in ("0", "")]
    if not rows:
        return _answer("off_coverage", "NEOWISE has no exposure covering this position.", observations=[])
    if not frames:
        return _answer("empty", f"NEOWISE covered this position, but no W{band} exposure passed its quality check.", observations=[])
    frames.sort(key=lambda row: float(row["mjd_obs"]))
    season, last = 0, None
    observations = []
    for row in frames:
        mjd = float(row["mjd_obs"])
        if last is not None and mjd - last > SEASON_GAP_DAYS:
            season += 1
        last = mjd
        scan, frame = row["scan_id"], f"{int(row['frame_num']):03d}"
        name = f"{scan}{frame}-w{band}-int-1b.fits"
        observations.append({"id": f"NEOWISE-{scan}{frame}-W{band}", "instrument": "NEOWISE", "season": season,
                             "mjd": mjd, "product": name, "url": f"{NEOWISE_FILES}/{scan[-2:]}/{scan}/{frame}/{name}",
                             "time_system": "MJD", "band": f"W{band}"})
    return _answer("found", f"{len(observations)} W{band} exposure(s) in {season + 1} season(s).", observations=observations)


# --- Fetching -------------------------------------------------------------------------------------------------------

def fetch(url: str, folder: Path, name: str, expected_sha256: str = "") -> dict:
    """Download a file into folder once, and return its path, SHA-256 and size. A file already there is checked,
    not fetched again. A file whose SHA-256 differs from the one expected is refused and set aside."""
    import tempfile

    folder.mkdir(parents=True, exist_ok=True)
    path = folder / name
    if not path.exists():
        part: Path | None = None
        try:
            with tempfile.NamedTemporaryFile(dir=folder, prefix=f".{name}.", suffix=".part", delete=False) as fh:
                part = Path(fh.name)
                with _client() as client, client.stream("GET", url) as r:
                    r.raise_for_status()
                    for chunk in r.iter_bytes(1 << 16):
                        fh.write(chunk)
            part.replace(path)
        except Exception:
            if part is not None and part.exists():
                part.unlink(missing_ok=True)
            raise
    with path.open("rb") as fh:
        digest = hashlib.file_digest(fh, "sha256").hexdigest()
    if expected_sha256 and digest != expected_sha256:
        aside = path.with_name(path.name + ".mismatch")
        path.replace(aside)
        raise ValueError(f"{name} does not match its recorded SHA-256. The archive file may have changed. It was set aside as {aside.name}.")
    return {"path": str(path), "sha256": digest, "bytes": path.stat().st_size}

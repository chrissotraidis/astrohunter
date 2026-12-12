"""Project-scoped TESScut series and calibrated TESS full frames from STScI."""

import calendar
import hashlib
import io
import math
import re
import xml.etree.ElementTree as ET
import zipfile

import httpx
from astropy.io import fits

from . import archives, case, verify
from .project import Project, commit

BUCKET = "https://stpubdata.s3.amazonaws.com/"
MAX_BYTES = 64 * 1024**2


def _get(client, url, params, account):
    raw = bytearray()
    try:
        with client.stream("GET", url, params=params, timeout=120) as r:
            if r.status_code != 200:
                raise ValueError(f"HTTP {r.status_code} from {r.url.host}")
            for chunk in r.iter_bytes(65536):
                if len(raw) + len(chunk) > MAX_BYTES:
                    raise ValueError("TESS response exceeds 64 MiB.")
                raw.extend(chunk)
            return bytes(raw), str(r.url)
    finally:
        account(len(raw))


def _frames(client, detector, year, day, account):
    sector, camera, ccd = (detector[k] for k in ("sector", "camera", "ccd"))
    prefix = f"tess/public/ffi/s{sector:04d}/{year}/{day:03d}/{camera}-{ccd}/"
    raw, _ = _get(client, BUCKET, {"list-type": 2, "prefix": prefix, "max-keys": 1000}, account)
    root = ET.fromstring(raw)
    if root.findtext("{*}Prefix") != prefix or root.findtext("{*}IsTruncated") != "false":
        raise ValueError("Unexpected or incomplete TESS file listing.")
    entries = root.findall("{*}Contents")
    if len(entries) != int(root.findtext("{*}KeyCount", "-1")):
        raise ValueError("Missing TESS file metadata.")
    files = []
    for row in entries:
        key = row.findtext("{*}Key", "")
        if not key.endswith("_ffic.fits"):
            continue
        name = key.removeprefix(prefix)
        if not key.startswith(prefix) or not re.fullmatch(
                rf"tess{year}{day:03d}[0-9]{{6}}-s{sector:04d}-{camera}-{ccd}-[0-9]+-s_ffic\.fits", name):
            raise ValueError("Unexpected calibrated frame name.")
        files.append(dict(filename=name, url=BUCKET + key, bytes=int(row.findtext("{*}Size", "0")),
                          etag=row.findtext("{*}ETag", "").strip('"')))
    return files


def _unzip(raw):
    with zipfile.ZipFile(io.BytesIO(raw)) as z:
        files = [f for f in z.infolist() if f.filename.endswith(".fits")]
        if len(files) != 1 or not 0 < files[0].file_size <= MAX_BYTES:
            raise ValueError("Expected one bounded FITS cutout.")
        return z.read(files[0])


def _inspect(raw, detector, target, size):
    with fits.open(io.BytesIO(raw), lazy_load_hdus=False) as hdus:
        hdus.verify("exception")
        header = hdus[1].header
        if header["TIMESYS"] != "TDB" or header["BJDREFI"] != 2457000 or not header["TSTART"] < header["TSTOP"]:
            raise ValueError("Unexpected time reference or span.")
        meta = dict(start_btjd=header["TSTART"], stop_btjd=header["TSTOP"])
        h = hdus[0].header if size else header
        if (h["CAMERA"], h["CCD"]) != (detector["camera"], detector["ccd"]):
            raise ValueError("Wrong TESS detector.")
        if size:
            if h["SECTOR"] != detector["sector"] or any(not math.isclose(h[key], target[field], abs_tol=1e-5)
                    for key, field in (("RA_OBJ", "ra_deg"), ("DEC_OBJ", "dec_deg"))):
                raise ValueError("Cutout does not match the requested sector and target.")
            rows = hdus[1].data
            if not len(rows) or rows["FLUX"].shape != (len(rows), size, size) or hdus[2].data.shape != (size, size):
                raise ValueError("Unexpected cutout dimensions.")
            if not {"TIME", "QUALITY"} <= set(rows.names):
                raise ValueError("Missing time or quality column.")
            meta.update(cadences=len(rows), size_px=size)
        else:
            if hdus[1].data.ndim != 2 or min(hdus[1].data.shape) < 2048:
                raise ValueError("Incomplete full frame.")
            meta.update(shape=list(hdus[1].data.shape))
        bad = [i for i, hdu in enumerate(hdus) if hdu.verify_checksum() == 0]
        if bad:
            if size or any(hdus[i].verify_datasum() == 0 for i in bad):
                raise ValueError("Invalid FITS checksum.")
            meta["warning"] = f"FITS CHECKSUM failed in HDUs {bad}. Download matched S3 MD5."
        return meta


def fetch(p: Project, sector: int, *, size_px=None, year=None, day=None, filename="") -> dict:
    target = case.target(p)
    if not target or sector < 1:
        raise ValueError("Set a project target and choose a positive sector.")
    if size_px is not None:
        if not 3 <= size_px <= 15:
            raise ValueError("Choose a cutout width from 3 to 15 pixels.")
    elif not 2018 <= year <= 9999 or not 1 <= day <= 365 + calendar.isleap(year):
        raise ValueError("Choose a TESS year and a valid day of year.")
    case.check_tess_images(p, sector)
    ra, dec = target["ra_deg"], target["dec_deg"]

    def account(n):
        verify.record_egress(p, "tess-images", n)

    coverage = archives.tess_sectors(ra, dec, account=account)
    if coverage["status"] != "found":
        return coverage
    matches = [s for s in coverage["sectors"] if s["sector"] == sector]
    if not matches:
        return {"status": "off_coverage", "detail": f"Target outside TESS sector {sector}."}
    if len(matches) != 1:
        return {"status": "failed", "detail": "Ambiguous detector for this sector."}
    detector = matches[0]
    try:
        with archives._client() as client:
            if size_px:
                params = dict(ra=ra, dec=dec, x=size_px, y=size_px, units="px", sector=sector)
                zipped, url = _get(client, archives.TESSCUT + "/astrocut", params, account)
                raw = _unzip(zipped)
                reduction = "TESScut"
            else:
                files = _frames(client, detector, year, day, account)
                if not filename:
                    return {"status": "found" if files else "empty", "files": files, **detector}
                item = next((f for f in files if f["filename"] == filename), None)
                if not item or not 0 < item["bytes"] <= MAX_BYTES:
                    raise ValueError("Choose one listed frame up to 64 MiB.")
                raw, url = _get(client, item["url"], {}, account)
                if len(raw) != item["bytes"] or hashlib.md5(raw, usedforsecurity=False).hexdigest() != item["etag"]:
                    raise ValueError("TESS frame length or S3 ETag mismatch.")
                reduction = "Calibrated FFI"
            meta = _inspect(raw, detector, target, size_px)
            if not size_px:
                meta.update(archive_file=filename, s3_etag=item["etag"])
    except (httpx.HTTPError, ET.ParseError, zipfile.BadZipFile, fits.verify.VerifyError, OSError,
            KeyError, IndexError, ValueError, TypeError, AttributeError, RuntimeError) as exc:
        return {"status": "failed", "detail": f"TESS image unavailable: {exc}"}
    digest = hashlib.sha256(raw).hexdigest()
    oid = f"TESS-S{sector:04d}-{digest[:16]}-PIXELS"
    entry = dict(id=oid, instrument="TESS", product=oid + ".fits", time_system="BTJD", full_frame=True,
                 reduction=reduction, sha256=digest, bytes=len(raw), url=url, held_back=False, **detector, **meta)
    entry["sector"] = str(sector)
    case.add_observation(p, entry, image_bytes=raw)
    commit(p.root, f"Open TESS image {oid}")
    return {"status": "found", **entry}

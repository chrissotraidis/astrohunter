"""Pre-project published dip previews: light-curve snippet + TESS pixel cutout at each published dip (Backlog Item 11).

Strictly reads ONLY published discovery sectors (never held-back later sectors) and writes nothing
to any project folder (uses an ephemeral cache directory under the OS temp folder).
"""

from __future__ import annotations

import datetime as dt
import hashlib
import io
import math
import tempfile
import zipfile
from pathlib import Path

import httpx
import numpy as np
from astropy.io import fits
from astropy.wcs import WCS

from . import archives, lightcurves, skychecks, targets

PREVIEW_CACHE = Path(tempfile.gettempdir()) / "astrohunter-previews"
PREVIEW_CACHE_MAX_BYTES = 500 * 1024 * 1024
PREVIEW_CACHE_MAX_AGE_DAYS = 7.0
TESS_PIXEL_ARCSEC = 21.0


def prune_preview_cache(
    cache_dir: Path | None = None,
    *,
    max_bytes: int = PREVIEW_CACHE_MAX_BYTES,
    max_age_days: float = PREVIEW_CACHE_MAX_AGE_DAYS,
) -> int:
    """Remove expired or oldest preview cache files so ephemeral disk usage stays bounded. Returns count deleted."""
    import time

    root = cache_dir if cache_dir is not None else PREVIEW_CACHE
    if not root.is_dir():
        return 0
    cutoff = time.time() - max(0.0, max_age_days) * 86400.0
    entries: list[tuple[float, int, Path]] = []
    removed = 0
    for child in root.iterdir():
        if not child.is_file() or child.name.endswith(".tmp"):
            continue
        try:
            st = child.stat()
        except OSError:
            continue
        if st.st_mtime < cutoff:
            try:
                child.unlink(missing_ok=True)
                removed += 1
            except OSError:
                pass
        else:
            entries.append((st.st_mtime, st.st_size, child))

    total = sum(sz for _, sz, _ in entries)
    if total > max_bytes:
        entries.sort(key=lambda item: item[0])  # oldest first
        for _, sz, child in entries:
            if total <= max_bytes:
                break
            try:
                child.unlink(missing_ok=True)
                total -= sz
                removed += 1
            except OSError:
                pass
    return removed


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def _fetch_tesscut_tpf(ra: float, dec: float, sector: int, size_px: int = 11) -> Path | None:
    """Fetch a TESScut TPF FITS for one sector into the ephemeral preview cache."""
    size_px = max(5, min(15, int(size_px)))
    key = hashlib.sha256(f"{ra:.5f}:{dec:.5f}:s{sector}:{size_px}".encode()).hexdigest()[:16]
    PREVIEW_CACHE.mkdir(parents=True, exist_ok=True)
    cached = PREVIEW_CACHE / f"tesscut-s{sector:04d}-{key}.fits"
    if cached.exists() and cached.stat().st_size > 2880:
        return cached
    with archives._client() as client:
        r = client.get(
            f"{archives.TESSCUT}/astrocut",
            params={"ra": ra, "dec": dec, "y": size_px, "x": size_px, "sector": sector},
        )
        r.raise_for_status()
        with zipfile.ZipFile(io.BytesIO(r.content)) as zf:
            fits_names = [n for n in zf.namelist() if n.lower().endswith(".fits")]
            if not fits_names:
                return None
            data = zf.read(fits_names[0])
    with tempfile.NamedTemporaryFile(dir=PREVIEW_CACHE, prefix=cached.stem, suffix=".tmp", delete=False) as tf:
        tf.write(data)
        tmp = Path(tf.name)
    tmp.replace(cached)
    prune_preview_cache()
    return cached


def extract_cutout_at_dip(
    tpf_path: str | Path,
    ra: float,
    dec: float,
    center_btjd: float,
    duration_hours: float,
    neighbours: list[dict] | None = None,
) -> dict:
    """Extract the median flux cutout and light-lost difference image around `center_btjd` from a TESScut/SPOC TPF."""
    with fits.open(tpf_path) as hdus:
        data = hdus[1].data
        flux = np.asarray(data["FLUX"], dtype=float)
        time = np.asarray(data["TIME"], dtype=float)
        qual = np.asarray(data["QUALITY"]) if "QUALITY" in data.names else np.zeros(len(time), dtype=int)
        wcs = WCS(hdus[2].header)

    good = np.isfinite(time) & (qual == 0)
    tx, ty = wcs.all_world2pix([[ra, dec]], 0)[0]
    tx, ty = float(tx), float(ty)

    half = max(0.02, duration_hours / 48.0)
    inside = good & (np.abs(time - center_btjd) <= 0.8 * half)
    outside = good & (np.abs(time - center_btjd) > 1.5 * half) & (np.abs(time - center_btjd) < 4.0 * half)
    near = good & (np.abs(time - center_btjd) <= max(0.5, 4.0 * half))

    if near.any():
        median_img = np.nanmedian(flux[near], axis=0)
    elif good.any():
        median_img = np.nanmedian(flux[good], axis=0)
    else:
        return {"status": "empty", "detail": "No valid cadences in pixel cutout."}

    diff_img = None
    dimmest_xy = None
    offset_px = None
    if inside.sum() >= 3 and outside.sum() >= 6:
        diff_img = np.nanmedian(flux[outside], axis=0) - np.nanmedian(flux[inside], axis=0)
        if np.isfinite(diff_img).any():
            y_max, x_max = np.unravel_index(int(np.nanargmax(diff_img)), diff_img.shape)
            dimmest_xy = [int(x_max), int(y_max)]
            offset_px = round(math.hypot(x_max - tx, y_max - ty), 2)

    rows, cols = median_img.shape
    placed = []
    for n in neighbours or []:
        try:
            nx, ny = wcs.all_world2pix([[float(n["ra"]), float(n["dec"])]], 0)[0]
        except Exception:
            continue
        if -0.5 <= nx < cols - 0.5 and -0.5 <= ny < rows - 0.5:
            placed.append({**n, "xy": [round(float(nx), 2), round(float(ny), 2)]})

    def _ser(arr: np.ndarray) -> list[list[float | None]]:
        return [[None if not np.isfinite(v) else round(float(v), 3) for v in row] for row in arr]

    return {
        "status": "found",
        "shape": [int(rows), int(cols)],
        "pixel_scale_arcsec": TESS_PIXEL_ARCSEC,
        "units": "e-/s",
        "median_grid": _ser(median_img),
        "diff_grid": _ser(diff_img) if diff_img is not None else None,
        "target_xy": [round(tx, 2), round(ty, 2)],
        "dimmest_xy": dimmest_xy,
        "offset_pixels": offset_px,
        "in_dip_cadences": int(inside.sum()),
        "out_of_dip_cadences": int(outside.sum()),
        "neighbours": placed,
    }


def extract_tpf_light_curve(
    tpf_path: str | Path,
    ra: float,
    dec: float,
    dip_btjd: float,
    duration_hours: float,
) -> dict:
    """Fallback deterministic 3×3 background-subtracted aperture light curve from a TESScut TPF."""
    with fits.open(tpf_path) as hdus:
        data = hdus[1].data
        flux = np.asarray(data["FLUX"], dtype=float)
        time = np.asarray(data["TIME"], dtype=float)
        qual = np.asarray(data["QUALITY"]) if "QUALITY" in data.names else np.zeros(len(time), dtype=int)
        wcs = WCS(hdus[2].header)

    tx, ty = wcs.all_world2pix([[ra, dec]], 0)[0]
    rows, cols = flux.shape[1], flux.shape[2]
    cx, cy = int(round(float(tx))), int(round(float(ty)))
    y0, y1 = max(0, cy - 1), min(rows, cy + 2)
    x0, x1 = max(0, cx - 1), min(cols, cx + 2)

    border = np.ones((rows, cols), dtype=bool)
    border[max(0, cy - 2):min(rows, cy + 3), max(0, cx - 2):min(cols, cx + 3)] = False
    ap_area = (y1 - y0) * (x1 - x0)
    bg = np.nanmedian(flux[:, border], axis=1) if border.any() else np.zeros(len(time))
    ap_flux = np.nansum(flux[:, y0:y1, x0:x1], axis=(1, 2)) - ap_area * bg

    good = np.isfinite(time) & np.isfinite(ap_flux) & (qual == 0) & (ap_flux > 0)
    t_g, f_g = time[good], ap_flux[good]
    span_days = max(0.6, min(2.5, 4.0 * duration_hours / 24.0))
    near = np.abs(t_g - dip_btjd) < span_days
    if not near.any():
        return {"status": "empty", "detail": f"No good TESScut cadences near BTJD {dip_btjd:.3f}.", "points": []}

    hours = (t_g[near] - dip_btjd) * 24.0
    med = float(np.median(f_g[near]))
    change = 1000.0 * (f_g[near] / med - 1.0)
    step = max(1, math.ceil(len(hours) / 240))
    pts = [[round(float(h), 4), round(float(c), 3)] for h, c in zip(hours[::step], change[::step])]

    depth = None
    if len(t_g) > 10:
        diffs = np.diff(np.sort(t_g))
        pos = diffs[diffs > 0]
        if len(pos) > 0:
            cadence = float(np.median(pos))
            dval = lightcurves.deficit(t_g, f_g, dip_btjd, duration_hours / 24.0, cadence)
            depth = None if dval is None else round(float(dval), 3)

    return {
        "status": "found",
        "detail": f"{len(pts)} points (TESScut 3×3 aperture)",
        "reduction": "TESScut 3×3 aperture",
        "measured_depth_ppt": depth,
        "duration_hours": duration_hours,
        "points": pts,
    }


def _preview_one_dip(
    tic: str,
    ra: float,
    dec: float,
    sector: int,
    dip_btjd: float,
    duration_hours: float,
    lc_by_sector: dict[int, dict],
    neighbours: list[dict],
    size_px: int = 11,
) -> dict:
    # 1. TESS pixel cutout at the dip time
    tpf: Path | None = None
    pixel_info: dict = {"status": "empty", "detail": f"No TESScut pixel cutout for S{sector}."}
    try:
        tpf = _fetch_tesscut_tpf(ra, dec, sector, size_px=size_px)
        if tpf is not None:
            pixel_info = extract_cutout_at_dip(tpf, ra, dec, dip_btjd, duration_hours, neighbours=neighbours)
        else:
            pixel_info = {"status": "empty", "detail": f"TESScut returned no FITS cutout for S{sector}."}
    except Exception as exc:
        pixel_info = {"status": "failed", "detail": f"TESScut did not answer for S{sector} ({type(exc).__name__})."}

    # 2. Light-curve snippet around the published dip (official SPOC/QLP preferred, TESScut 3×3 fallback)
    lc_info: dict = {"status": "empty", "detail": f"No SPOC or QLP light curve published for S{sector}.", "points": []}
    obs = lc_by_sector.get(sector)
    if obs:
        try:
            PREVIEW_CACHE.mkdir(parents=True, exist_ok=True)
            got = archives.fetch(obs["url"], PREVIEW_CACHE, obs["product"])
            fpath = PREVIEW_CACHE / obs["product"]
            span_days = max(0.6, min(2.5, 4.0 * duration_hours / 24.0))
            time_arr, flux_arr, _ = lightcurves.read(fpath, obs["flux_field"])
            near_mask = np.abs(time_arr - dip_btjd) < span_days
            pts = []
            if near_mask.any():
                hours = (time_arr[near_mask] - dip_btjd) * 24.0
                med = float(np.median(flux_arr[near_mask]))
                if med != 0:
                    change = 1000.0 * (flux_arr[near_mask] / med - 1.0)
                    step = max(1, math.ceil(len(hours) / 240))
                    pts = [[round(float(h), 4), round(float(c), 3)] for h, c in zip(hours[::step], change[::step])]
            depth = None
            if len(time_arr) > 10:
                diffs = np.diff(np.sort(time_arr))
                pos = diffs[diffs > 0]
                if len(pos) > 0:
                    cadence = float(np.median(pos))
                    dval = lightcurves.deficit(time_arr, flux_arr, dip_btjd, duration_hours / 24.0, cadence)
                    depth = None if dval is None else round(float(dval), 3)
            if pts:
                lc_info = {
                    "status": "found",
                    "detail": f"{len(pts)} points ({obs['reduction']}, S{sector})",
                    "reduction": obs["reduction"],
                    "sha256": got["sha256"],
                    "measured_depth_ppt": depth,
                    "duration_hours": duration_hours,
                    "points": pts,
                }
        except Exception as exc:
            lc_info = {"status": "failed", "detail": f"Could not load SPOC/QLP light curve for S{sector} ({type(exc).__name__}).", "points": []}

    if lc_info["status"] != "found" and tpf is not None:
        try:
            fallback = extract_tpf_light_curve(tpf, ra, dec, dip_btjd, duration_hours)
            if fallback["status"] == "found":
                lc_info = fallback
        except Exception:
            pass

    return {
        "sector": sector,
        "dip_btjd": round(float(dip_btjd), 5),
        "duration_hours": duration_hours,
        "time_system": "BTJD",
        "light_curve": lc_info,
        "pixels": pixel_info,
    }


def dip_previews(
    tic: str,
    *,
    sectors: list[int] | None = None,
    dip_times_btjd: list[float] | None = None,
    duration_hours: float | None = None,
    size_px: int = 11,
) -> dict:
    """Return small light-curve snippets and TESS pixel cutouts for each published dip of a star,
    before any project exists. Never opens held-back later sectors."""
    clean_tic = str(tic).removeprefix("TIC").strip()
    checked = _now()
    found = archives.find_target(f"TIC {clean_tic}")
    if found["status"] != "found":
        return {"status": found["status"], "detail": found["detail"], "checked": checked, "dips": [], "recorded": False}

    target = found["target"]
    ra, dec = float(target["ra_deg"]), float(target["dec_deg"])
    duot = targets.duotransit_raw(clean_tic)

    dip_times = list(dip_times_btjd or [])
    dip_secs = list(sectors or [])
    dur = float(duration_hours or 0.0)
    if not dip_times and duot:
        dip_times = list(duot["dips_btjd"])
        dip_secs = list(duot["sectors"])
        dur = dur or float(duot["duration_hours"])
    if not dip_times or len(dip_times) != len(dip_secs):
        raise ValueError("Provide matching dip_times_btjd and sectors, or a Hawthorn 2024 duotransit TIC.")
    # Science invariant: pre-project dip previews must never open held-back later sectors of a duotransit target.
    if duot:
        later_set = set(duot.get("later_sectors") or [])
        disc_max = max(duot.get("sectors") or [0])
        forbidden = sorted({int(s) for s in dip_secs if int(s) in later_set or (disc_max > 0 and int(s) > disc_max)})
        if forbidden:
            raise ValueError(
                f"dip_previews only opens published discovery dips; sector(s) {forbidden} are held-back later sectors for TIC {clean_tic}. "
                "Start a project and save a prediction before opening later sectors."
            )
    dur = dur or 4.0

    # List light curves for this star and pick the best reduction (SPOC preferred over QLP) per discovery sector.
    lc_listed = archives.tess_light_curves(clean_tic, ra, dec)
    lc_by_sector: dict[int, dict] = {}
    for o in lc_listed.get("observations") or []:
        sec = int(o.get("sector") or 0)
        if sec not in dip_secs:
            continue
        if sec not in lc_by_sector or o.get("reduction") == "SPOC":
            lc_by_sector[sec] = o

    try:
        neighbours = skychecks.gaia_neighbours(ra, dec, 42.0)
    except Exception:
        neighbours = []

    previews = [
        _preview_one_dip(clean_tic, ra, dec, int(sec), float(t_dip), dur, lc_by_sector, neighbours, size_px=size_px)
        for sec, t_dip in zip(dip_secs, dip_times)
    ]
    return {
        "status": "found",
        "checked": checked,
        "recorded": False,
        "target": target,
        "source": targets.SOURCE if duot else "user-specified published dips",
        "dips": previews,
    }


HIPS2FITS = "https://alasky.cds.unistra.fr/hips-image-services/hips2fits"


def tangent_plane_offsets(ra0: float, dec0: float, ra: float, dec: float, fov_arcsec: float) -> dict:
    """Tangent-plane offsets (East positive in arcsec, North positive in arcsec) and image (u, v) in [0, 1]
    for a North-up, East-left sky cutout of width `fov_arcsec`."""
    dra = ((ra - ra0 + 180.0) % 360.0) - 180.0
    dx_east = dra * math.cos(math.radians(dec0)) * 3600.0
    dy_north = (dec - dec0) * 3600.0
    u = 0.5 - dx_east / fov_arcsec
    v = 0.5 - dy_north / fov_arcsec
    return {
        "dx_east_arcsec": round(dx_east, 2),
        "dy_north_arcsec": round(dy_north, 2),
        "u": round(u, 4),
        "v": round(v, 4),
        "in_frame": 0.0 <= u <= 1.0 and 0.0 <= v <= 1.0,
    }


def nearby_stars_sky_image(
    query: str = "",
    *,
    ra: float | None = None,
    dec: float | None = None,
    fov_arcsec: float = 126.0,
    radius_arcsec: float = 63.0,
    size_px: int = 360,
) -> dict:
    """Return a DSS2 sky cutout centered on a target with Gaia DR3 neighbours projected onto a 21″ TESS pixel grid.
    North is up, East is left. Available before a project exists; writes nothing to any project folder."""
    checked = _now()
    target: dict | None = None
    if ra is None or dec is None:
        if not query.strip():
            raise ValueError("Provide a star query (e.g. TIC 25194908) or ra and dec.")
        found = archives.find_target(query)
        if found["status"] != "found":
            return {"status": found["status"], "detail": found["detail"], "checked": checked, "recorded": False}
        target = found["target"]
        ra, dec = float(target["ra_deg"]), float(target["dec_deg"])
    else:
        target = {"name": query.strip() or f"{ra:.4f} {dec:+.4f}", "ra_deg": float(ra), "dec_deg": float(dec), "ids": {}}

    fov_arcsec = max(42.0, min(420.0, float(fov_arcsec)))
    fov_deg = fov_arcsec / 3600.0
    params = {
        "hips": "CDS/P/DSS2/color",
        "ra": f"{ra:.6f}",
        "dec": f"{dec:.6f}",
        "fov": f"{fov_deg:.6f}",
        "width": int(size_px),
        "height": int(size_px),
        "projection": "TAN",
        "format": "png",
    }
    import urllib.parse

    hips_url = f"{HIPS2FITS}?{urllib.parse.urlencode(params)}"
    image_path = ""
    sky_status = "could_not_check"
    sky_detail = ""
    key = hashlib.sha256(hips_url.encode()).hexdigest()[:16]
    PREVIEW_CACHE.mkdir(parents=True, exist_ok=True)
    cached_png = PREVIEW_CACHE / f"sky-{key}.png"
    if cached_png.exists() and cached_png.stat().st_size > 200:
        image_path = str(cached_png)
        sky_status = "matched"
        sky_detail = "DSS2 colour cutout loaded from cache."
    else:
        try:
            with archives._client() as client:
                r = client.get(HIPS2FITS, params=params)
                if r.status_code == 200 and r.content.startswith(b"\x89PNG"):
                    with tempfile.NamedTemporaryFile(dir=PREVIEW_CACHE, prefix=cached_png.stem, suffix=".tmp", delete=False) as tf:
                        tf.write(r.content)
                        tmp = Path(tf.name)
                    tmp.replace(cached_png)
                    prune_preview_cache()
                    image_path = str(cached_png)
                    sky_status = "matched"
                    sky_detail = "DSS2 colour cutout from CDS HiPS2FITS."
                else:
                    sky_detail = f"CDS HiPS2FITS answered HTTP {r.status_code}."
        except httpx.HTTPError as exc:
            sky_detail = f"CDS HiPS2FITS did not answer ({type(exc).__name__})."

    # Gaia DR3 neighbours
    gaia_status = "could_not_check"
    gaia_detail = ""
    stars: list[dict] = []
    effective_radius = min(radius_arcsec, fov_arcsec * 0.72)
    try:
        raw_stars = skychecks.gaia_neighbours(ra, dec, effective_radius)
        target_match = next((s for s in raw_stars if s.get("arcsec", 99) <= 2.0), None)
        target_g = target_match.get("g") if target_match else None
        for s in raw_stars:
            pos = tangent_plane_offsets(ra, dec, float(s["ra"]), float(s["dec"]), fov_arcsec)
            is_target = s is target_match
            delta_g = round(s["g"] - target_g, 2) if (not is_target and target_g is not None and s.get("g") is not None) else None
            stars.append({
                **s,
                **pos,
                "is_target": is_target,
                "delta_g": delta_g,
                "within_1_tess_px": s["arcsec"] <= TESS_PIXEL_ARCSEC,
                "within_2_tess_px": s["arcsec"] <= 2.0 * TESS_PIXEL_ARCSEC,
            })
        neighbours = [s for s in stars if not s["is_target"]]
        gaia_status = "matched" if neighbours else "no_match"
        gaia_detail = f"{len(neighbours)} Gaia DR3 neighbour(s) within {effective_radius:g}″ (21″ TESS pixel grid)."
    except (ValueError, httpx.HTTPError) as exc:
        gaia_detail = f"Gaia DR3 neighbour lookup failed ({exc})."
        neighbours = []

    return {
        "status": "found",
        "checked": checked,
        "recorded": False,
        "target": target,
        "fov_arcsec": fov_arcsec,
        "tess_pixel_arcsec": TESS_PIXEL_ARCSEC,
        "tess_pixels_across": round(fov_arcsec / TESS_PIXEL_ARCSEC, 2),
        "orientation": "North up, East left",
        "sky_image": {
            "status": sky_status,
            "detail": sky_detail,
            "url": hips_url,
            "image_path": image_path,
            "source": "CDS HiPS2FITS (DSS2 color)",
        },
        "gaia": {
            "status": gaia_status,
            "detail": gaia_detail,
            "neighbour_count": len(neighbours),
            "stars": stars,
        },
    }

"""Nancy Grace Roman Space Telescope (WFI) public S3 access, commissioning dataset guide,
spacecraft parallax check, and PID 1083 replication benchmark (WAVE_LOOP W4).

Public Roman data live in the anonymous AWS S3 bucket `s3://stpubdata/roman/public/<PID>/{L2,L3,L4}/`
accessible over plain HTTPS without credentials. Every query and byte-range fetch logs egress to
`case/egress.json`, carries STScI commissioning caveats, and enforces TAI-vs-UTC timing discipline."""

from __future__ import annotations

import hashlib
import math
import xml.etree.ElementTree as ET
from pathlib import Path

import httpx

from . import case, verify
from .project import Project
from . import downloads

ROMAN_S3_HTTPS = "https://stpubdata.s3.amazonaws.com"
ROMAN_OBSERVATORY_CODE = "289"
ROMAN_HORIZONS_CENTER = "500@-211"
VALID_LEVELS = frozenset({"L1", "L2", "L3", "L4"})

COMMISSIONING_CAVEATS = (
    "Commissioning data can show pre-focus PSFs, a ~15 mas pointing oscillation, ice throughput drift, "
    "unguided frames, and thermal test artefacts; verify DQ flags and calibration lock (G1).",
    "Check exact Roman L2 ASDF time keywords (TAI vs UTC is a 37 s offset; never treat TAI as UTC).",
    "MPC SARC review contact for Roman code 289 is not yet listed; keep official submissions human-gated.",
)

# Subset of STScI's 18 recommended commissioning datasets highlighted for AstroHunter searches and benchmarks.
RECOMMENDED_DATASETS: dict[str, dict] = {
    "1054": {
        "dataset": "Dataset J",
        "pid": "1054",
        "title": "Galactic Bulge commissioning time series",
        "niche": "Variables, flares, eclipsing binaries, and short microlensing events (low wave crowding)",
        "caveats": ["Pre-focus PSF / AMS heating checks required", "Crowded bulge field: verify centroid and DQ flags"],
    },
    "1083": {
        "dataset": "Dataset K",
        "pid": "1083",
        "title": "Ecliptic-plane moving-object study (Pinho benchmark)",
        "niche": "Replication benchmark only (high crowding; built specifically for moving-object tests)",
        "caveats": ["Undithered visits: require explicit persistence and hot-pixel masks", "13.8 h single-night arc has Centaur/TNO distance degeneracy"],
    },
    "1055": {
        "dataset": "Dataset L",
        "pid": "1055",
        "title": "M13 globular cluster time series",
        "niche": "Variables, short-period binaries, and cluster transients (low wave crowding)",
        "caveats": ["Dense cluster core: check crowding and PSF wings"],
    },
    "1018": {
        "dataset": "Dataset M",
        "pid": "1018",
        "title": "LMC high-cadence time series (~795 x 66 s, ~2-min cadence over ~21 h)",
        "niche": "Rapid variables, flares, eclipsing binaries, and compact binaries (low wave crowding)",
        "caveats": ["Check ice throughput drift across the 21 h baseline"],
    },
    "1084": {
        "dataset": "PFAC",
        "pid": "1084",
        "title": "PFAC transient / supernova field",
        "niche": "Transients and supernovae (check TNS first to avoid duplicate AT reports)",
        "caveats": ["Medium wave crowding; verify pre-explosion empty sky and DQ masks"],
    },
    "1020": {
        "dataset": "Program 1020",
        "pid": "1020",
        "title": "Deep field with moving objects and strong-lens checks",
        "niche": "Outer solar system tracklets and lens-pair audits",
        "caveats": ["Exclude stationary-point / turnaround fields from distance claims"],
    },
    "1061": {
        "dataset": "Abell 3128",
        "pid": "1061",
        "title": "Abell 3128 cluster lensing / dropout field",
        "niche": "Lensing arcs and high-z dropouts (medium wave crowding)",
        "caveats": ["Check Gaia DR4 / Euclid overlap before claiming new lenses"],
    },
}


def _client(timeout: float = 45.0):
    from . import http_pool
    return http_pool.pooled_client(timeout=timeout, headers={"User-Agent": "AstroHunter/0.5"})


def roman_visits(dataset_or_pid: str) -> dict:
    """Return metadata, observatory codes, and STScI commissioning caveats for a Roman dataset or program ID."""
    key = dataset_or_pid.strip()
    match = RECOMMENDED_DATASETS.get(key)
    if match is None:
        low = key.lower()
        match = next(
            (v for v in RECOMMENDED_DATASETS.values() if v["dataset"].lower() == low or low in v["title"].lower()),
            None,
        )
    if match is None:
        return {
            "pid": key,
            "recommended": False,
            "observatory_code": ROMAN_OBSERVATORY_CODE,
            "horizons_center": ROMAN_HORIZONS_CENTER,
            "s3_prefix": f"s3://stpubdata/roman/public/{key}/",
            "warning": "Program ID is not in AstroHunter's indexed STScI recommended commissioning set; check STScI dataset docs before investing.",
            "caveats": list(COMMISSIONING_CAVEATS),
        }
    return {
        **match,
        "recommended": True,
        "observatory_code": ROMAN_OBSERVATORY_CODE,
        "horizons_center": ROMAN_HORIZONS_CENTER,
        "s3_prefix": f"s3://stpubdata/roman/public/{match['pid']}/",
        "caveats": list(match["caveats"]) + list(COMMISSIONING_CAVEATS),
    }


def _parse_s3_list_xml(xml_text: str) -> tuple[list[dict], bool]:
    """Parse an S3 ListObjectsV2 XML response into file entries and truncation flag."""
    root = ET.fromstring(xml_text)
    ns = ""
    if root.tag.startswith("{"):
        ns = root.tag.split("}", 1)[0] + "}"
    items = []
    for node in root.findall(f"{ns}Contents"):
        k = node.findtext(f"{ns}Key", "")
        sz = int(node.findtext(f"{ns}Size", "0") or 0)
        lm = node.findtext(f"{ns}LastModified", "")
        etag = (node.findtext(f"{ns}ETag", "") or "").strip('"')
        if k:
            items.append({"key": k, "size_bytes": sz, "last_modified": lm, "etag": etag})
    truncated = (root.findtext(f"{ns}IsTruncated", "false") or "").lower() == "true"
    return items, truncated


def roman_list(
    pid: str,
    level: str = "L4",
    *,
    prefix_extra: str = "",
    max_keys: int = 100,
    project: Project | Path | str | None = None,
) -> dict:
    """List public Roman files in `s3://stpubdata/roman/public/<PID>/<level>/` over anonymous HTTPS."""
    lvl = level.strip().upper()
    if lvl not in VALID_LEVELS:
        raise ValueError(f"Roman level must be one of {', '.join(sorted(VALID_LEVELS))}.")
    pid_clean = str(pid).strip().strip("/")
    prefix = f"roman/public/{pid_clean}/{lvl}/{prefix_extra.lstrip('/')}"
    params = {"list-type": "2", "prefix": prefix, "max-keys": str(max(1, min(1000, int(max_keys))))}
    try:
        with _client() as client:
            r = client.get(ROMAN_S3_HTTPS + "/", params=params)
            if r.status_code != 200:
                return {"status": "could_not_check", "error": f"Roman S3 answered HTTP {r.status_code}", "prefix": prefix}
            body = r.text
    except httpx.HTTPError as exc:
        return {"status": "could_not_check", "error": f"Roman S3 request failed: {exc}", "prefix": prefix}

    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "roman-s3", len(body.encode("utf-8")), queries=1)

    items, truncated = _parse_s3_list_xml(body)
    meta = roman_visits(pid_clean)
    return {
        "status": "ok",
        "pid": pid_clean,
        "level": lvl,
        "prefix": prefix,
        "recommended": meta["recommended"],
        "dataset": meta.get("dataset", ""),
        "caveats": meta["caveats"],
        "count": len(items),
        "truncated": truncated,
        "files": items,
    }


def roman_get(
    key: str,
    *,
    byte_range: tuple[int, int] | None = None,
    project: Project | Path | str | None = None,
    held_back: bool = True,
    dest_name: str | None = None,
) -> dict:
    """Fetch a Roman public S3 object (full or HTTP Range byte-range read), compute SHA-256,
    log egress bytes, and optionally register the observation in `case/observations.json`."""
    clean_key = key.strip().lstrip("/")
    if not clean_key.startswith("roman/public/"):
        raise ValueError("Roman S3 keys must start with 'roman/public/'.")
    url = f"{ROMAN_S3_HTTPS}/{clean_key}"
    fname = dest_name or Path(clean_key).name
    if not fname or fname in (".", "..") or "/" in fname or chr(92) in fname:
        raise ValueError("Choose a single archive filename.")
    if byte_range is not None:
        downloads.requested_range(*byte_range)
    try:
        with _client(timeout=120.0) as client:
            raw = downloads.read(client, url, byte_range)
    except (httpx.HTTPError, ValueError) as exc:
        return {"status": "could_not_check", "error": f"Roman S3 download failed: {exc}", "url": url}

    sha256 = hashlib.sha256(raw).hexdigest()
    saved_path = None
    obs_record = None
    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_egress(p, "roman-s3", len(raw), queries=1)
            if byte_range is not None:
                fname = f"{fname}.bytes-{byte_range[0]}-{byte_range[1]}"
            dest = p.path("data", "archive", "roman", fname)
            dest.parent.mkdir(parents=True, exist_ok=True)
            if dest.resolve().parent != p.root / "data" / "archive" / "roman":
                raise ValueError("Choose a file inside the Roman archive.")
            with p.locked("roman-download"):
                if dest.exists():
                    with dest.open("rb") as existing:
                        if hashlib.file_digest(existing, "sha256").hexdigest() != sha256:
                            raise ValueError("A different Roman file already uses this name.")
                else:
                    with dest.open("xb") as output:
                        output.write(raw)
            saved_path = p.rel(dest)
            if byte_range is None:
                obs_record = case.add_observation(
                    p,
                    {
                        "id": f"roman:{Path(clean_key).stem}",
                        "instrument": "Roman WFI",
                        "product": f"roman/{fname}",
                        "archive_key": clean_key,
                        "url": url,
                        "sha256": sha256,
                        "time_system": "MJD_TAI",
                        "held_back": held_back,
                        "file": saved_path,
                    },
                )

    return {
        "status": "ok",
        "key": clean_key,
        "url": url,
        "bytes": len(raw),
        "byte_range": list(byte_range) if byte_range is not None else None,
        "sha256": sha256,
        "saved_path": saved_path,
        "observation": obs_record,
        "time_system_note": "Verify exact TAI vs UTC keyword in L2 ASDF header before astrometric orbit fitting (37 s offset).",
    }


def roman_parallax_check(
    rate_arcsec_per_hr: float,
    arc_hours: float,
    measured_curvature_arcsec: float,
    *,
    astrometric_sigma_arcsec: float = 0.05,
) -> dict:
    """Evaluate whether a short Roman arc separates Centaur (~10–25 AU) from TNO (~30–60 AU) solutions
    using rate and reflex/spacecraft parallax curvature (Sec. 3D.9 & 7.1)."""
    if rate_arcsec_per_hr <= 0 or arc_hours <= 0:
        return {"status": "untested", "reason": "Rate and arc_hours must be positive."}
    # Approximate opposition reflex rate: ~148 arcsec/hr / (r_AU) for slow distant bodies
    inferred_r_au = 148.0 / rate_arcsec_per_hr
    curvature_snr = abs(measured_curvature_arcsec) / max(astrometric_sigma_arcsec, 1e-4)
    degenerate = arc_hours < 24.0 and curvature_snr < 3.0
    if degenerate:
        regime = "degenerate_short_arc"
        note = (
            f"Single-night arc ({arc_hours:.1f} h) with curvature S/N {curvature_snr:.1f} (<3): "
            "Centaur and TNO distance branches remain degenerate; do not label 'trans-Neptunian' without a second epoch."
        )
    elif inferred_r_au >= 30.0:
        regime = "tno_consistent"
        note = f"Rate and parallax curvature (S/N {curvature_snr:.1f}) are consistent with a TNO-distance branch (~{inferred_r_au:.1f} AU), still awaiting multi-night orbit confirmation."
    elif inferred_r_au >= 10.0:
        regime = "centaur_consistent"
        note = f"Rate and curvature favour a Centaur-range branch (~{inferred_r_au:.1f} AU)."
    else:
        regime = "inner_solar_system"
        note = f"Rate is consistent with a main-belt or inner solar system object (~{inferred_r_au:.1f} AU)."
    return {
        "status": "failed" if degenerate else "passed",
        "measured": {
            "rate_arcsec_per_hr": round(float(rate_arcsec_per_hr), 4),
            "arc_hours": round(float(arc_hours), 3),
            "measured_curvature_arcsec": round(float(measured_curvature_arcsec), 4),
            "curvature_snr": round(curvature_snr, 2),
        },
        "inferred": {
            "rough_heliocentric_au_assuming_opposition": round(inferred_r_au, 1),
            "regime": regime,
            "degenerate": degenerate,
        },
        "note": note,
    }


def roman_benchmark_1083(
    known_recovered: int,
    known_total: int,
    pixel_checked: int,
    claimed_total: int,
    shuffled_false_tracks: int,
    shuffled_trials: int,
    *,
    min_recall: float = 0.85,
    verified_images: int = 0,
    project: Project | Path | str | None = None,
) -> dict:
    """Evaluate a Roman PID 1083 replication run against Pinho's controls (45 known objects,
    shuffled-time null G3, and 100% G6 pixel coverage on claimed candidates) (Sec. 12.3)."""
    recall = known_recovered / known_total if known_total > 0 else 0.0
    g2_ok = known_total > 0 and recall >= min_recall
    g3_ok = shuffled_trials > 0 and shuffled_false_tracks == 0
    if not 0 <= verified_images <= pixel_checked <= claimed_total:
        raise ValueError("Verified image sets must be a subset of checked and claimed objects.")
    g6_ok = claimed_total > 0 and verified_images == claimed_total
    pixel_fraction = pixel_checked / claimed_total if claimed_total > 0 else 0.0

    result = {
        "benchmark": "Roman PID 1083 (Dataset K)",
        "g2_recall": round(recall, 4),
        "g2_status": "passed" if g2_ok else "failed",
        "g3_shuffled_false_tracks": int(shuffled_false_tracks),
        "g3_shuffled_trials": int(shuffled_trials),
        "g3_status": "passed" if g3_ok else "failed",
        "g6_pixel_fraction": round(pixel_fraction, 4),
        "g6_status": "passed" if g6_ok else "failed" if pixel_checked < claimed_total else "untested",
        "all_passed": g2_ok and g3_ok and g6_ok,
    }
    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            verify.record_gate(
                p,
                "G2",
                result["g2_status"],
                f"Roman 1083 known-object recall: {known_recovered}/{known_total} ({recall:.1%}).",
                measured={"known_recovered": known_recovered, "known_total": known_total, "recall": result["g2_recall"]},
                method="roman.roman_benchmark_1083",
                commit_change=False,
            )
            verify.record_gate(
                p,
                "G3",
                result["g3_status"],
                f"Roman 1083 time-shuffled null: {shuffled_false_tracks} false track(s) across {shuffled_trials} trial(s).",
                measured={"shuffled_false_tracks": shuffled_false_tracks, "shuffled_trials": shuffled_trials},
                method="roman.roman_benchmark_1083",
                commit_change=False,
            )
            verify.record_gate(
                p,
                "G6",
                result["g6_status"],
                f"Roman 1083 L2 pixel stamps checked for {pixel_checked}/{claimed_total} claimed objects. {verified_images} have two independent exposures and a difference image.",
                measured={"verified_images": verified_images, "pixel_checked": pixel_checked, "claimed_total": claimed_total, "pixel_fraction": result["g6_pixel_fraction"]},
                method="roman.roman_benchmark_1083",
                commit_change=True,
            )
    return result

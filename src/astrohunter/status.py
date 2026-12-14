"""Launch-time archive reachability status check (Backlog Item 6).

Probes each public astronomy archive concurrently with a short timeout and returns a plain-language
reason for any archive that cannot be reached (HTTP code, timeout, DNS/connection error).
"""

from __future__ import annotations

import concurrent.futures
import datetime as dt
import time

import httpx

ARCHIVE_PROBES: list[dict] = [
    {
        "name": "MAST (TESS / TESScut)",
        "urls": ["https://mast.stsci.edu/tesscut/api/v0.1/sector?ra=131.96578&dec=-23.98953&radius=0m"],
    },
    {
        "name": "IRSA (NEOWISE / ZTF / SPHEREx)",
        "urls": ["https://irsa.ipac.caltech.edu/TAP/availability"],
    },
    {
        "name": "SIMBAD",
        "urls": [
            "https://simbad.cds.unistra.fr/simbad/sim-tap/sync?REQUEST=doQuery&LANG=ADQL&FORMAT=json&QUERY=SELECT%20TOP%201%20main_id%20FROM%20basic",
            "https://simbad.cfa.harvard.edu/simbad/sim-tap/sync?REQUEST=doQuery&LANG=ADQL&FORMAT=json&QUERY=SELECT%20TOP%201%20main_id%20FROM%20basic",
        ],
    },
    {
        "name": "VizieR (VSX / Gaia / EBs)",
        "urls": [
            "https://vizier.cds.unistra.fr/viz-bin/asu-tsv?-source=B/vsx/vsx&-out.max=1",
            "https://vizier.cfa.harvard.edu/viz-bin/asu-tsv?-source=B/vsx/vsx&-out.max=1",
        ],
    },
    {
        "name": "NASA Exoplanet Archive",
        "urls": ["https://exoplanetarchive.ipac.caltech.edu/TAP/sync?query=select+top+1+toi+from+toi&format=json"],
    },
    {
        "name": "ExoFOP-TESS",
        "urls": ["https://exofop.ipac.caltech.edu/tess/target.php?id=1504460&json"],
    },
    {
        "name": "ESA Gaia Archive",
        "urls": ["https://gea.esac.esa.int/tap-server/tap/availability"],
    },
    {
        "name": "arXiv",
        "urls": ["https://export.arxiv.org/api/query?search_query=all:TESS&max_results=1"],
    },
    {
        "name": "OpenAlex",
        "urls": ["https://api.openalex.org/works?per-page=1"],
    },
    {
        "name": "Skydex",
        "urls": [
            "https://api.github.com/repos/macrogrants/skydex/contents/findings",
            "https://skydex.org/sitemap.xml",
        ],
    },
    {
        "name": "IMCCE SkyBoT",
        "urls": ["https://ssp.imcce.fr/webservices/skybot/api/conesearch.php?-ep=2460000.5&-ra=133.8&-dec=-7.2&-rd=0.01&-mime=json&-output=basic&-from=astrohunter"],
    },
    {
        "name": "NOIRLab Data Lab",
        "urls": ["https://datalab.noirlab.edu/tap/availability"],
    },
    {
        "name": "Pan-STARRS1",
        "urls": ["https://ps1images.stsci.edu/cgi-bin/ps1filenames.py?ra=131.96&dec=-23.98&filters=r"],
    },
    {
        "name": "Transient Name Server",
        "urls": ["https://www.wis-tns.org"],
    },
    {
        "name": "Minor Planet Center",
        "urls": ["https://minorplanetcenter.net"],
    },
]


def explain_http_status(code: int) -> str:
    if code == 401:
        return "HTTP 401 (authentication required)"
    if code == 403:
        return "HTTP 403 (access refused or bot challenge)"
    if code == 404:
        return "HTTP 404 (endpoint not found)"
    if code == 429:
        return "HTTP 429 (rate limited)"
    if code >= 500:
        return f"HTTP {code} (archive server error)"
    return f"HTTP {code}"


def explain_exception(exc: Exception, timeout: float) -> str:
    if isinstance(exc, httpx.TimeoutException):
        return f"Timed out after {timeout:g}s"
    if isinstance(exc, httpx.ConnectError):
        return "Could not connect (DNS or network unreachable)"
    return f"{type(exc).__name__}: {exc}"


def _probe_one(spec: dict, timeout: float = 8.0) -> dict:
    import os
    name = spec["name"]
    urls = spec["urls"]
    reasons: list[str] = []
    t0 = time.monotonic()
    headers = {"User-Agent": "AstroHunter/0.5"}
    if token := os.environ.get("GITHUB_TOKEN", "").strip():
        if any("api.github.com" in u for u in urls):
            headers["Authorization"] = f"Bearer {token}"
    from . import http_pool
    with http_pool.pooled_client(timeout=timeout, headers=headers) as client:
        for idx, url in enumerate(urls):
            try:
                r = client.get(url)
                if 200 <= r.status_code < 400:
                    ms = int((time.monotonic() - t0) * 1000)
                    return {
                        "name": name,
                        "status": "online",
                        "http_status": r.status_code,
                        "mirror_used": idx > 0,
                        "latency_ms": ms,
                        "reason": f"Answered via mirror ({reasons[0]})" if idx > 0 and reasons else "",
                    }
                reasons.append(explain_http_status(r.status_code))
            except httpx.HTTPError as exc:
                reasons.append(explain_exception(exc, timeout))
    ms = int((time.monotonic() - t0) * 1000)
    return {
        "name": name,
        "status": "unreachable",
        "http_status": None,
        "mirror_used": False,
        "latency_ms": ms,
        "reason": "; ".join(reasons) or "Did not answer",
    }


def check_archive_status(probes: list[dict] | None = None, timeout: float = 8.0) -> dict:
    """Probe all astronomy archives concurrently and list every archive that can't be reached and why."""
    specs = probes if probes is not None else ARCHIVE_PROBES
    checked = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()
    results: list[dict] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=min(8, max(1, len(specs)))) as pool:
        futs = [(spec, pool.submit(_probe_one, spec, timeout)) for spec in specs]
        for spec, fut in futs:
            try:
                results.append(fut.result())
            except Exception as exc:
                results.append({
                    "name": spec.get("name", "unknown"),
                    "status": "unreachable",
                    "http_status": None,
                    "mirror_used": False,
                    "latency_ms": 0,
                    "reason": f"{type(exc).__name__}: {exc}",
                })

    online = [r for r in results if r["status"] == "online"]
    unreachable = [{"name": r["name"], "reason": r["reason"]} for r in results if r["status"] != "online"]
    return {
        "checked": checked,
        "total": len(results),
        "online_count": len(online),
        "unreachable_count": len(unreachable),
        "all_online": len(unreachable) == 0,
        "unreachable": unreachable,
        "archives": results,
    }

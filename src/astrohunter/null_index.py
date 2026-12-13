"""Local index of stars and orbits already tested in AstroHunter projects (Backlog Item 17).

Strictly local only (stored in `<projects_home>/.astrohunter-null-index.json`): nothing is ever
uploaded or shared externally unless the user explicitly approves sharing.
"""

from __future__ import annotations

import datetime as dt
import json
import tempfile
from pathlib import Path

from . import project

INDEX_FILENAME = ".astrohunter-null-index.json"


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def _read_json(path: Path):
    if not path.exists():
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def _classify_reveal(reveal: dict) -> tuple[str, list[int]]:
    """Classify a revealed prediction as `null_result`, `dip_seen`, or `inconclusive`, with tested sectors."""
    windows = reveal.get("windows") or []
    sectors: set[int] = set()
    states: list[str] = []
    for w in windows:
        sec = w.get("sector")
        if sec is not None and str(sec).isdigit():
            sectors.add(int(sec))
        st = str(w.get("state") or "")
        if st:
            states.append(st)

    if any(s in ("both_dim", "dims", "lands") for s in states):
        return "dip_seen", sorted(sectors)
    measured = [s for s in states if s != "too_little_data"]
    if measured and all(s in ("no_dip", "within_noise", "misses") for s in measured):
        return "null_result", sorted(sectors)
    return "inconclusive", sorted(sectors)


def _scan_project(folder: Path) -> dict | None:
    case_dir = folder / "case"
    target = _read_json(case_dir / "target.json")
    if not isinstance(target, dict):
        return None
    tic = str((target.get("ids") or {}).get("TIC") or "").strip()
    name = str(target.get("name") or folder.name).strip()

    preds_dir = case_dir / "predictions"
    revs_dir = case_dir / "reveals"
    if not preds_dir.is_dir() or not revs_dir.is_dir():
        return None

    preds_by_id: dict[str, dict] = {}
    for fp in sorted(preds_dir.glob("*.json")):
        p = _read_json(fp)
        if isinstance(p, dict) and p.get("id"):
            preds_by_id[str(p["id"])] = p

    tested_orbits: list[dict] = []
    for fp in sorted(revs_dir.glob("*.json")):
        rev = _read_json(fp)
        if not isinstance(rev, dict):
            continue
        pid = str(rev.get("prediction") or "")
        pred = preds_by_id.get(pid)
        if not pred or pred.get("kind") != "transit_windows":
            continue
        basis = pred.get("basis") or {}
        outcome, sectors_tested = _classify_reveal(rev)
        tested_orbits.append({
            "prediction_id": pid,
            "cycles": basis.get("cycles"),
            "period_days": round(float(basis["period_days"]), 5) if basis.get("period_days") is not None else None,
            "dips_btjd": basis.get("dips_btjd") or [],
            "outcome": outcome,
            "sectors_tested": sectors_tested,
            "revealed_at": rev.get("revealed") or "",
            "project_name": folder.name,
            "project_path": str(folder),
        })

    if not tested_orbits:
        return None

    decisions = _read_json(case_dir / "decisions.json") or []
    active_decisions = [d for d in decisions if isinstance(d, dict) and not d.get("undone_at")]
    latest_decision = active_decisions[-1].get("decision") if active_decisions else None

    return {
        "tic": tic,
        "name": name,
        "project_name": folder.name,
        "project_path": str(folder),
        "latest_decision": latest_decision,
        "tested_orbits": tested_orbits,
    }


def _summarize_star_entry(entry: dict) -> str:
    orbits = entry.get("tested_orbits") or []
    if not orbits:
        return ""
    nulls = [o for o in orbits if o.get("outcome") == "null_result"]
    dips = [o for o in orbits if o.get("outcome") == "dip_seen"]
    projs = sorted({o.get("project_name", "") for o in orbits if o.get("project_name")})
    periods = [f"{o['period_days']:.2f} d" for o in orbits[:3] if o.get("period_days") is not None]
    p_str = f" ({', '.join(periods)}{'…' if len(orbits) > 3 else ''})" if periods else ""
    parts = []
    if nulls:
        parts.append(f"{len(nulls)} null result{'' if len(nulls) == 1 else 's'}")
    if dips:
        parts.append(f"{len(dips)} dip seen")
    inc = len(orbits) - len(nulls) - len(dips)
    if inc > 0:
        parts.append(f"{inc} inconclusive")
    return f"Already tested locally in {len(projs)} project{'' if len(projs) == 1 else 's'}: {', '.join(parts)}{p_str}."


def rebuild_local_index(projects_dir: Path | str | None = None, *, write_file: bool = True) -> dict:
    """Scan local AstroHunter projects and build the local-only index of tested stars and orbits."""
    root = Path(projects_dir).expanduser() if projects_dir is not None else project.projects_home()
    by_tic: dict[str, dict] = {}
    by_name: dict[str, dict] = {}
    scanned_projects = 0

    if root.is_dir():
        for child in sorted(root.iterdir()):
            if not child.is_dir() or child.name.startswith("."):
                continue
            scanned_projects += 1
            rec = _scan_project(child)
            if not rec:
                continue
            key_tic = rec["tic"]
            bucket = by_tic.setdefault(key_tic, {
                "tic": key_tic,
                "name": rec["name"],
                "projects": [],
                "tested_orbits": [],
            }) if key_tic else by_name.setdefault(rec["name"], {
                "tic": "",
                "name": rec["name"],
                "projects": [],
                "tested_orbits": [],
            })
            bucket["projects"].append({
                "name": rec["project_name"],
                "path": rec["project_path"],
                "latest_decision": rec["latest_decision"],
            })
            bucket["tested_orbits"].extend(rec["tested_orbits"])

    for bucket in list(by_tic.values()) + list(by_name.values()):
        bucket["null_orbits_count"] = sum(1 for o in bucket["tested_orbits"] if o.get("outcome") == "null_result")
        bucket["dip_orbits_count"] = sum(1 for o in bucket["tested_orbits"] if o.get("outcome") == "dip_seen")
        bucket["total_tested_orbits"] = len(bucket["tested_orbits"])
        bucket["summary"] = _summarize_star_entry(bucket)

    payload = {
        "updated": _now(),
        "local_only": True,
        "sharing_requires_approval": True,
        "projects_root": str(root),
        "scanned_projects": scanned_projects,
        "stars_count": len(by_tic) + len(by_name),
        "total_tested_orbits": sum(b["total_tested_orbits"] for b in by_tic.values()) + sum(b["total_tested_orbits"] for b in by_name.values()),
        "total_null_orbits": sum(b["null_orbits_count"] for b in by_tic.values()) + sum(b["null_orbits_count"] for b in by_name.values()),
        "by_tic": by_tic,
        "by_name": by_name,
    }

    if write_file and root.is_dir():
        idx_path = root / INDEX_FILENAME
        try:
            with tempfile.NamedTemporaryFile("w", dir=root, delete=False, encoding="utf-8") as tmp:
                json.dump(payload, tmp, indent=2)
                tmp_path = Path(tmp.name)
            tmp_path.replace(idx_path)
            payload["index_path"] = str(idx_path)
        except OSError:
            pass

    return payload


def read_local_index(projects_dir: Path | str | None = None) -> dict:
    """Read the persisted local-only index if present and valid; otherwise build it without writing."""
    root = Path(projects_dir).expanduser() if projects_dir is not None else project.projects_home()
    idx_path = root / INDEX_FILENAME
    if idx_path.is_file():
        try:
            data = json.loads(idx_path.read_text(encoding="utf-8"))
            if isinstance(data, dict) and isinstance(data.get("by_tic"), dict) and data.get("local_only") is True:
                data.setdefault("index_path", str(idx_path))
                return data
        except (OSError, ValueError):
            pass
    return rebuild_local_index(projects_dir=root, write_file=False)


def lookup_star(tic: str, projects_dir: Path | str | None = None) -> dict | None:
    """Return local tested-orbit record for `tic`, or None if never tested in local AstroHunter projects."""
    clean = str(tic).removeprefix("TIC").strip()
    if not clean:
        return None
    idx = read_local_index(projects_dir=projects_dir)
    return (idx.get("by_tic") or {}).get(clean)

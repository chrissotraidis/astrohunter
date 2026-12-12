"""Verification gate engine (G1–G8), dated corrections, exclusions, egress logging, candidate caps,
and single-source-of-truth verification reports (WAVE_LOOP W1).

Every gate records one of three explicit states: `passed`, `failed`, or `untested`. An untested gate
or a silent/failed query is never promoted to `passed`. Measured quantities and inferred quantities
are stored and rendered in separate sections so claim drift and unstated assumptions are caught early."""

from __future__ import annotations

import datetime as dt
import hashlib
import json
from pathlib import Path

from . import case, spend
from .project import Project, commit

VALID_STATUSES = frozenset({"passed", "failed", "untested"})
TAI_MINUS_UTC_SECONDS = 37.0
DEFAULT_CANDIDATE_CAP = 25

GATES: dict[str, dict[str, str]] = {
    "G1": {
        "title": "Calibration lock",
        "requirement": "Record astrometric offset against a reference catalogue, photometric zero point, and timing scale (TAI vs UTC guard).",
    },
    "G2": {
        "title": "Blind positive controls",
        "requirement": "Measure recall and residuals on known objects or signals hidden from the agent.",
    },
    "G3": {
        "title": "Null / scramble controls",
        "requirement": "Run the identical pipeline on time-shuffled epochs, rotated frames, inverted light curves, or decoy paths; report the false-positive rate.",
    },
    "G4": {
        "title": "Injection–recovery",
        "requirement": "Inject synthetic signals at the claimed S/N and measure completeness and parameter bias.",
    },
    "G5": {
        "title": "Known-catalogue clearance with control queries",
        "requirement": "Query at least 2 independent catalogues; every empty result is paired with a known-positive control query (zero silent empties).",
    },
    "G6": {
        "title": "Pixel / independent-exposure check",
        "requirement": "Inspect raw pixels in at least 2 independent exposures plus a difference image for 100% of claimed candidates.",
    },
    "G7": {
        "title": "Prior-art sweep",
        "requirement": "Search arXiv/ADS, Skydex, MPC/ITF, TNS, ExoFOP, and catalogues; uncatalogued is not new.",
    },
    "G8": {
        "title": "Reproducible package and independent replication",
        "requirement": "Sealed hashes, SHA-256 receipts, and an independent second model/vendor re-deriving the claim without seeing the first answer.",
    },
}


class CandidateCapReached(RuntimeError):
    """Raised when a search run exceeds its configured candidate cap (default 25)."""


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def _digest(obj: dict) -> str:
    body = {k: v for k, v in obj.items() if k != "digest"}
    return hashlib.sha256(json.dumps(body, sort_keys=True, ensure_ascii=False).encode("utf-8")).hexdigest()


def _default_gates() -> dict[str, dict]:
    return {
        gid: {
            "gate": gid,
            "title": meta["title"],
            "status": "untested",
            "summary": "Not run yet.",
            "measured": {},
            "inferred": {},
            "coverage_limit": "",
            "method": "",
            "recorded": "",
        }
        for gid, meta in GATES.items()
    }


def load_gates(p: Project) -> dict[str, dict]:
    """Read case/verification.json merged with all eight gates so every gate always has an explicit state."""
    saved = case._read(case._path(p, "verification.json"), {}) or {}
    stored_gates = saved.get("recorded_gates", saved.get("gates")) if isinstance(saved, dict) else {}
    gates = _default_gates()
    if isinstance(stored_gates, dict):
        for gid in GATES:
            if gid in stored_gates and isinstance(stored_gates[gid], dict):
                entry = {**gates[gid], **stored_gates[gid], "gate": gid, "title": GATES[gid]["title"]}
                if entry["status"] not in VALID_STATUSES:
                    entry["status"] = "untested"
                gates[gid] = entry
    return gates


def record_gate(
    p: Project,
    gate: str,
    status: str,
    summary: str,
    *,
    measured: dict | None = None,
    inferred: dict | None = None,
    coverage_limit: str = "",
    method: str = "",
    commit_change: bool = True,
) -> dict:
    """Record the outcome (`passed`, `failed`, or `untested`) of one verification gate G1–G8."""
    gid = gate.strip().upper()
    if gid not in GATES:
        raise ValueError(f"Unknown gate '{gate}'. Expected one of {', '.join(GATES)}.")
    st = status.strip().lower()
    if st not in VALID_STATUSES:
        raise ValueError(f"Gate status must be one of {', '.join(sorted(VALID_STATUSES))}, not '{status}'.")
    with p.locked("case-verification"):
        gates = load_gates(p)
        gates[gid] = {
            "gate": gid,
            "title": GATES[gid]["title"],
            "status": st,
            "summary": summary.strip() or f"{GATES[gid]['title']}: {st}",
            "measured": dict(measured or {}),
            "inferred": dict(inferred or {}),
            "coverage_limit": coverage_limit.strip(),
            "method": method.strip(),
            "recorded": _now(),
        }
        _save_snapshot(p, gates)
    if commit_change:
        commit(p.root, f"Verification {gid}: {st}")
    return gates[gid]


def record_calibration_lock(
    p: Project,
    *,
    time_scale: str,
    astrometric_offset_mas: float | None = None,
    reference_catalogue: str = "Gaia DR3",
    photometric_zp_mag: float | None = None,
    tai_converted_to_utc: bool | None = None,
    caveats: list[str] | None = None,
    method: str = "calibration_lock",
) -> dict:
    """Record Gate G1 (calibration lock) with an explicit TAI-vs-UTC 37 s timing guard.

    If `time_scale` is TAI and `tai_converted_to_utc` is False (meaning TAI timestamps would be
    treated as UTC without subtracting 37 s), G1 fails automatically."""
    scale = time_scale.strip().upper()
    measured: dict = {
        "time_scale": scale,
        "reference_catalogue": reference_catalogue,
    }
    if astrometric_offset_mas is not None:
        measured["astrometric_offset_mas"] = round(float(astrometric_offset_mas), 3)
    if photometric_zp_mag is not None:
        measured["photometric_zp_mag"] = round(float(photometric_zp_mag), 4)
    if caveats:
        measured["caveats"] = list(caveats)

    if scale in ("TAI", "MJD_TAI") and tai_converted_to_utc is False:
        return record_gate(
            p,
            "G1",
            "failed",
            f"TAI timestamps not converted to UTC ({TAI_MINUS_UTC_SECONDS:.0f} s offset would corrupt moving-object astrometry).",
            measured={**measured, "tai_minus_utc_s": TAI_MINUS_UTC_SECONDS, "tai_converted_to_utc": False},
            method=method,
        )
    if scale not in ("UTC", "TDB", "BTJD", "MJD", "BJD_TDB", "TAI", "MJD_TAI"):
        return record_gate(
            p,
            "G1",
            "failed",
            f"Unrecognized time scale '{time_scale}'; verify time keywords before searching.",
            measured=measured,
            method=method,
        )
    if scale in ("TAI", "MJD_TAI"):
        measured["tai_minus_utc_s"] = TAI_MINUS_UTC_SECONDS
        measured["tai_converted_to_utc"] = bool(tai_converted_to_utc)

    parts = [f"time scale {scale}"]
    if astrometric_offset_mas is not None:
        parts.append(f"astrometric floor {astrometric_offset_mas:.1f} mas vs {reference_catalogue}")
    if photometric_zp_mag is not None:
        parts.append(f"photometric ZP {photometric_zp_mag:.3f} mag")
    return record_gate(
        p,
        "G1",
        "passed",
        "Calibration locked: " + ", ".join(parts) + ".",
        measured=measured,
        coverage_limit="; ".join(caveats or []),
        method=method,
    )


def corrections(p: Project) -> list[dict]:
    """Read dated corrections and superseded conclusions."""
    return case._read(case._path(p, "corrections.json"), []) or []


def add_correction(
    p: Project,
    what_changed: str,
    *,
    previous_claim: str = "",
    updated_claim: str = "",
    supersedes: str = "",
    by: str = "",
) -> dict:
    """Append a dated correction so superseded conclusions stay visible in the record."""
    if not what_changed.strip():
        raise ValueError("A correction needs a description of what changed.")
    entry = {
        "recorded": _now(),
        "what_changed": what_changed.strip(),
        "previous_claim": previous_claim.strip(),
        "updated_claim": updated_claim.strip(),
        "supersedes": supersedes.strip(),
        "by": by.strip(),
    }
    with p.locked("case-corrections"):
        items = corrections(p)
        items.append(entry)
        case._write(case._path(p, "corrections.json"), items)
    commit(p.root, f"Correction: {entry['what_changed'][:72]}")
    return entry


def excluded(p: Project) -> list[dict]:
    """Read objects, windows, or exposures explicitly left out of a claim."""
    return case._read(case._path(p, "excluded.json"), []) or []


def add_exclusion(p: Project, item: str, reason: str, category: str = "candidate") -> dict:
    """Record an item left out of the claimed set (e.g. turning-point asteroid, detector seam, low coverage)."""
    if not item.strip() or not reason.strip():
        raise ValueError("An exclusion needs both an item name and a reason.")
    entry = {
        "item": item.strip(),
        "reason": reason.strip(),
        "category": category.strip() or "candidate",
        "recorded": _now(),
    }
    with p.locked("case-excluded"):
        items = excluded(p)
        items.append(entry)
        case._write(case._path(p, "excluded.json"), items)
    commit(p.root, f"Excluded {entry['item']}: {entry['reason'][:60]}")
    return entry


def _empty_egress(cap: int = DEFAULT_CANDIDATE_CAP) -> dict:
    return {
        "queries": 0,
        "total_bytes": 0,
        "by_source": {},
        "candidate_cap": cap,
        "candidates_recorded": 0,
        "updated": "",
    }


def egress_summary(p: Project) -> dict:
    """Read logged network egress (queries and bytes) and candidate-cap counts for this project."""
    data = case._read(case._path(p, "egress.json"), None)
    if not isinstance(data, dict):
        return _empty_egress()
    return {**_empty_egress(), **data}


def record_egress(p: Project, source: str, num_bytes: int, queries: int = 1) -> dict:
    """Log query count and byte volume downloaded from an archive or API."""
    src = source.strip() or "unknown"
    nbytes = max(0, int(num_bytes))
    nqueries = max(0, int(queries))
    with p.locked("case-egress"):
        data = egress_summary(p)
        data["queries"] = int(data.get("queries", 0)) + nqueries
        data["total_bytes"] = int(data.get("total_bytes", 0)) + nbytes
        by_src = dict(data.get("by_source") or {})
        cur = dict(by_src.get(src) or {"queries": 0, "bytes": 0})
        cur["queries"] = int(cur.get("queries", 0)) + nqueries
        cur["bytes"] = int(cur.get("bytes", 0)) + nbytes
        by_src[src] = cur
        data["by_source"] = by_src
        data["updated"] = _now()
        case._write(case._path(p, "egress.json"), data)
    return data


def set_candidate_cap(p: Project, cap: int) -> dict:
    """Configure the per-run candidate cap (default 25) to prevent unvetted catalogue dumps."""
    if cap < 1:
        raise ValueError("Candidate cap must be at least 1.")
    with p.locked("case-egress"):
        data = egress_summary(p)
        data["candidate_cap"] = int(cap)
        data["updated"] = _now()
        case._write(case._path(p, "egress.json"), data)
    return data


def check_candidate_cap(p: Project, proposed_count: int) -> dict:
    """Enforce the per-run candidate cap; raises CandidateCapReached if proposed_count exceeds cap."""
    data = egress_summary(p)
    cap = int(data.get("candidate_cap", DEFAULT_CANDIDATE_CAP))
    if proposed_count > cap:
        raise CandidateCapReached(
            f"Candidate count ({proposed_count}) exceeds the run cap of {cap}. "
            "Trim to the strongest fully vetted candidates or raise the cap explicitly."
        )
    with p.locked("case-egress"):
        data = egress_summary(p)
        data["candidates_recorded"] = int(proposed_count)
        data["updated"] = _now()
        case._write(case._path(p, "egress.json"), data)
    return data


def _save_snapshot(p: Project, recorded: dict) -> dict:
    # Records reads gates offline. Keep its calculated values separate from the inputs.
    gates = _evaluate_gates(p, recorded)
    payload = {"gates": gates, "recorded_gates": recorded, "updated": _now()}
    payload["digest"] = _digest(payload)
    case._write(case._path(p, "verification.json"), payload)
    return gates


def refresh_gates(p: Project) -> dict:
    with p.locked("case-verification"):
        return _save_snapshot(p, load_gates(p))


def _evaluate_gates(p: Project, recorded: dict) -> dict:
    gates = recorded.copy()
    checks = case.checks(p)
    preds = case.predictions(p)
    opinions = case.opinions(p)
    obs = case.observations(p)

    # A sweep is evidence, not a permanent override of later catalogue checks.
    if gates["G5"]["status"] == "untested" or gates["G5"]["method"] == "prior_art.run_prior_art_sweep":
        names = set(case.CATALOGUES) | {"tess_eb_ijspeert", "mpc", "ned", "skybot"}
        target = {c["check"]: c for c in checks if c.get("about") == "target" and c["check"] in names}
        if target:
            matched = sorted(k for k, c in target.items() if c["status"] == "matched")
            cleared = sorted(k for k, c in target.items() if c["status"] == "no_match" and c.get("control_passed") is True)
            status = "failed" if matched else "passed" if len(cleared) >= 2 else "untested"
            summary = (f"Matched known catalogue(s): {', '.join(matched)}." if matched else
                       f"{len(cleared)} independent target catalogues cleared with paired controls. Two required.")
            gates["G5"] = {**_default_gates()["G5"], "status": status, "summary": summary,
                           "measured": {"cleared": cleared, "matched": matched}}

    # Derive G6 from pixel checks if still untested
    if gates["G6"]["status"] == "untested":
        pix = [c for c in checks if c.get("check") == "pixels"]
        if pix:
            bad = [c for c in pix if c.get("status") == "no_match"]
            good = [c for c in pix if c.get("status") == "matched"]
            if bad:
                gates["G6"] = {**gates["G6"], "status": "failed", "summary": bad[0].get("words", "Off-target pixel shift detected.")}
            elif good:
                products = {c["exposure_id"] for c in good if c.get("exposure_id") and c.get("difference_image") is True}
                complete = len(products) >= 2 and all(c["status"] == "matched" and c.get("exposure_id")
                                                      and c.get("difference_image") is True for c in pix)
                gates["G6"] = {**gates["G6"], "status": "passed" if complete else "untested",
                               "summary": f"{len(products)} independent pixel products with difference images. "
                                          "Two required, with all windows checked."}

    # Derive G8 from sealed predictions + SHA-256 observations + independent second opinion if still untested
    if gates["G8"]["status"] == "untested" and preds and obs and opinions:
        agrees = [o for o in opinions if o.get("agrees")]
        disagrees = [o for o in opinions if not o.get("agrees")]
        if disagrees and not agrees:
            gates["G8"] = {
                **gates["G8"],
                "status": "failed",
                "summary": f"Independent second opinion ({disagrees[0].get('model', '?')}) did not agree.",
                "measured": {"predictions_sealed": len(preds), "observations_hashed": len(obs), "opinions": len(opinions)},
            }
        elif agrees:
            gates["G8"] = {
                **gates["G8"],
                "status": "passed",
                "summary": f"{len(preds)} sealed prediction(s), {len(obs)} SHA-256 observation(s), and independent agreement from {agrees[0].get('model', '?')}.",
                "measured": {"predictions_sealed": len(preds), "observations_hashed": len(obs), "opinions": len(opinions)},
            }

    return gates


def evaluate_case(p: Project, *, persist: bool = False) -> dict:
    """Use the same evidence for offline Records and the generated report."""
    gates = refresh_gates(p) if persist else _evaluate_gates(p, load_gates(p))
    counts = {st: sum(1 for g in gates.values() if g["status"] == st) for st in ("passed", "failed", "untested")}
    return {
        "gates": gates,
        "counts": counts,
        "ready_for_submission": counts["passed"] == len(GATES) and counts["failed"] == 0,
        "corrections": corrections(p),
        "excluded": excluded(p),
        "egress": egress_summary(p),
        "spend": spend.summary(p),
    }


def verification_report(p: Project, write_file: bool = True) -> dict:
    """Render one single-source-of-truth verification report (G1–G8, measured vs. inferred, left out,
    corrections, egress/spend, and cryptographic receipts) under `reports/verification-report.md`."""
    t = case.target(p) or {}
    ev = evaluate_case(p, persist=write_file)
    gates = ev["gates"]
    counts = ev["counts"]
    preds = case.predictions(p)
    obs = case.observations(p)
    decs = case.decisions(p)
    name = t.get("name") or p.root.name
    status_label = decs[-1]["words"] if decs else "Candidate, not confirmed"

    lines = [
        f"# Verification report: {name}",
        "",
        f"- **Status:** {status_label} (nothing here is called a discovery).",
        f"- **Generated:** {_now()}",
        f"- **Gate summary:** {counts['passed']} passed · {counts['failed']} failed · {counts['untested']} untested (of {len(GATES)}).",
    ]
    if t.get("ra_deg") is not None and t.get("dec_deg") is not None:
        lines.append(f"- **Target position:** RA {t['ra_deg']:.6f}°, Dec {t['dec_deg']:+.6f}° ({t.get('frame', 'ICRS')}, J{t.get('epoch', 2000):.0f})")
    lines += [
        "",
        "## Verification gates (G1–G8)",
        "",
        "| Gate | Name | Status | Summary | Coverage / caveats |",
        "|---|---|---|---|---|",
    ]
    for gid in GATES:
        g = gates[gid]
        cov = g.get("coverage_limit") or "—"
        lines.append(f"| **{gid}** | {g['title']} | `{g['status']}` | {g['summary']} | {cov} |")

    measured_rows = []
    inferred_rows = []
    for gid in GATES:
        g = gates[gid]
        for k, v in (g.get("measured") or {}).items():
            measured_rows.append((gid, k, v))
        for k, v in (g.get("inferred") or {}).items():
            inferred_rows.append((gid, k, v))

    lines += ["", "## Measured quantities", ""]
    if measured_rows:
        lines += ["| Gate | Quantity | Value |", "|---|---|---|"]
        for gid, k, v in measured_rows:
            lines.append(f"| {gid} | `{k}` | `{json.dumps(v, ensure_ascii=False) if isinstance(v, (dict, list)) else v}` |")
    else:
        lines.append("No gate measurements recorded yet.")

    lines += ["", "## Inferred quantities (model-dependent)", ""]
    if inferred_rows:
        lines += ["| Gate | Quantity | Value |", "|---|---|---|"]
        for gid, k, v in inferred_rows:
            lines.append(f"| {gid} | `{k}` | `{json.dumps(v, ensure_ascii=False) if isinstance(v, (dict, list)) else v}` |")
    else:
        lines.append("None recorded (no physical sizes or distances inferred without measured albedo or parallax).")

    lines += ["", "## Left out / excluded", ""]
    if ev["excluded"]:
        for item in ev["excluded"]:
            lines.append(f"- **{item['item']}** ({item['category']}, {item['recorded'][:10]}): {item['reason']}")
    else:
        lines.append("No items excluded.")

    lines += ["", "## Corrections and superseded conclusions", ""]
    if ev["corrections"]:
        for c in ev["corrections"]:
            extra = f" (supersedes {c['supersedes']})" if c.get("supersedes") else ""
            lines.append(f"- **{c['recorded'][:10]}**{extra}: {c['what_changed']}")
            if c.get("previous_claim") or c.get("updated_claim"):
                lines.append(f"  - Previous: {c.get('previous_claim') or '—'} → Updated: {c.get('updated_claim') or '—'}")
    else:
        lines.append("No corrections recorded.")

    eg = ev["egress"]
    sp = ev["spend"]
    lines += [
        "",
        "## Egress, candidate cap, and API spend",
        "",
        f"- **Archive queries:** {eg['queries']} ({eg['total_bytes'] / 1_000_000:.2f} MB logged)",
        f"- **Candidates recorded / cap:** {eg['candidates_recorded']} / {eg['candidate_cap']}",
        f"- **Direct API spend:** ${sp['usd']:.4f} across {sp['calls']} call(s)"
        + (f" (cap ${sp['cap_usd']:.2f})" if sp.get("cap_usd") is not None else " (no cap)"),
        "",
        "## Cryptographic receipts",
        "",
    ]
    if preds:
        for pr in preds:
            lines.append(f"- Prediction **{pr['id']}** (`{pr['kind']}`, {pr['saved'][:10]}): SHA-256 `{pr['digest']}`")
    else:
        lines.append("- No sealed predictions recorded yet.")
    if obs:
        for o in obs:
            lines.append(f"- Observation `{o['id']}` (`{o['time_system']}`): SHA-256 `{o['sha256']}`")
    else:
        lines.append("- No hashed observations recorded yet.")
    lines.append("")

    markdown = "\n".join(lines)
    written = None
    if write_file:
        out_path = p.path("reports", "verification-report.md")
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(markdown, encoding="utf-8", newline="\n")
        written = p.rel(out_path)
        commit(p.root, f"Verification report: {counts['passed']}/{len(GATES)} gates passed")

    return {
        "written": written,
        "markdown": markdown,
        "counts": counts,
        "ready_for_submission": ev["ready_for_submission"],
        "gates": gates,
    }

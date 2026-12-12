"""Human-gated clearing-house and Skydex draft writers with built-in local validators (WAVE_LOOP W7).

Every output is generated from a single sealed case record (`case/` + `verify.evaluate_case`) to prevent
claim drift, and is written ONLY as a local draft under `reports/`. AstroHunter never transmits anything
to the MPC, SARC, TNS, ExoFOP, VSX, or Skydex without the person reviewing and sending it themselves."""

from __future__ import annotations

import csv
import datetime as dt
import hashlib
import io
import json
import re
from pathlib import Path
from typing import Sequence

from . import case, verify
from .project import Project, commit

FORBIDDEN_MPC_ASTCATS = frozenset({"gaia4", "gaiadr4", "dr4"})
SPACE_CODES_NEEDING_SARC_CONTACT = frozenset({"289", "288"})
VALID_SKYDEX_KINDS = frozenset({"candidate", "null-result", "batch", "audit", "refutation", "recovery"})


def _now() -> str:
    return dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()


def _mjd_to_iso_utc(mjd: float) -> str:
    epoch = dt.datetime(1858, 11, 17, tzinfo=dt.timezone.utc) + dt.timedelta(days=float(mjd))
    return epoch.strftime("%Y-%m-%dT%H:%M:%S.%f")[:-4] + "Z"


def validate_ades_psv(text: str) -> list[str]:
    """Validate an ADES PSV draft locally (headers, space-observer columns, UTC suffix, no Gaia DR4 astCat)."""
    problems: list[str] = []
    lines = [l for l in text.splitlines() if l.strip()]
    if not lines or not lines[0].startswith("# version=2022"):
        problems.append("ADES PSV must begin with '# version=2022'.")
    for req in ("# observatory", "# submitter", "# observers", "# telescope"):
        if not any(l.startswith(req) for l in lines):
            problems.append(f"Missing required ADES header block: {req}")
    header_idx = next((i for i, l in enumerate(lines) if "|" in l and "obsTime" in l and any(k in l for k in ("trkSub", "permID", "provID"))), None)
    if header_idx is None:
        problems.append("Missing ADES PSV column header row.")
        return problems
    cols = [c.strip() for c in lines[header_idx].split("|")]
    data_rows = [l for l in lines[header_idx + 1:] if not l.startswith("#")]
    if not data_rows:
        problems.append("ADES PSV has no observation rows.")
    for idx, row in enumerate(data_rows, 1):
        vals = [v.strip() for v in row.split("|")]
        if len(vals) != len(cols):
            problems.append(f"Row {idx} has {len(vals)} columns, expected {len(cols)}.")
            continue
        rec = dict(zip(cols, vals))
        if not rec.get("obsTime", "").endswith("Z"):
            problems.append(f"Row {idx} obsTime '{rec.get('obsTime')}' must be UTC ending with 'Z'.")
        if rec.get("astCat", "").lower() in FORBIDDEN_MPC_ASTCATS:
            problems.append(f"Row {idx} uses astCat '{rec.get('astCat')}', which the MPC does not accept yet (use Gaia3).")
    return problems


def write_ades_psv(
    p: Project,
    detections: Sequence[dict],
    *,
    stn: str = "289",
    ast_cat: str = "Gaia3",
    space_observer: bool = True,
    observer_name: str = "C. Sotraidis",
    submitter_name: str = "C. Sotraidis",
    telescope_design: str = "Reflector",
    telescope_aperture_m: float = 2.4,
    tai_converted_to_utc: bool = True,
    filename: str = "ades-draft.psv",
) -> dict:
    """Write a validated IAU ADES PSV draft under `reports/` (never transmitted).

    Each detection dict needs: `trkSub`, `mjd_utc` (or `obsTime`), `ra`, `dec`, and optionally
    `rmsRA`, `rmsDec`, `mag`, `rmsMag`, `band`, `pos1`, `pos2`, `pos3`, `ctr`, `sys`."""
    if ast_cat.strip().lower() in FORBIDDEN_MPC_ASTCATS:
        raise ValueError("MPC does not accept Gaia DR4 as an astCat code yet; use Gaia3 for ADES astrometry.")
    if not tai_converted_to_utc:
        raise ValueError("Refusing to write ADES PSV from unconverted TAI timestamps (37 s offset from UTC).")
    if not detections:
        raise ValueError("At least one detection is required to write an ADES PSV draft.")

    lines = [
        "# version=2022",
        "# observatory",
        f"! mpcCode {stn}",
        "# submitter",
        f"! name {submitter_name}",
        "# observers",
        f"! name {observer_name}",
        "# measurers",
        f"! name {observer_name}",
        "# telescope",
        f"! design {telescope_design}",
        f"! aperture {telescope_aperture_m:.2f}",
        "! detector CCD",
        "# comment",
        "! line Draft generated locally by AstroHunter from sealed case record; human review required before sending.",
    ]

    if space_observer:
        cols = ["trkSub", "mode", "stn", "obsTime", "ra", "dec", "rmsRA", "rmsDec", "astCat", "mag", "rmsMag", "band", "sys", "ctr", "pos1", "pos2", "pos3"]
    else:
        cols = ["trkSub", "mode", "stn", "obsTime", "ra", "dec", "rmsRA", "rmsDec", "astCat", "mag", "rmsMag", "band"]
    lines.append(" | ".join(cols))

    for det in detections:
        obs_time = det.get("obsTime") or _mjd_to_iso_utc(float(det["mjd_utc"]))
        row_map = {
            "trkSub": str(det.get("trkSub") or "AH00001")[:7],
            "mode": str(det.get("mode") or "CCD"),
            "stn": stn,
            "obsTime": obs_time,
            "ra": f"{float(det['ra']):.6f}",
            "dec": f"{float(det['dec']):+.6f}",
            "rmsRA": f"{float(det.get('rmsRA', 0.10)):.3f}",
            "rmsDec": f"{float(det.get('rmsDec', 0.10)):.3f}",
            "astCat": ast_cat,
            "mag": f"{float(det['mag']):.2f}" if det.get("mag") is not None else "",
            "rmsMag": f"{float(det.get('rmsMag', 0.10)):.2f}" if det.get("mag") is not None else "",
            "band": str(det.get("band") or "Vj"),
            "sys": str(det.get("sys") or "ICRF_KM"),
            "ctr": str(det.get("ctr") or "399"),
            "pos1": f"{float(det.get('pos1', 0.0)):.3f}",
            "pos2": f"{float(det.get('pos2', 0.0)):.3f}",
            "pos3": f"{float(det.get('pos3', 0.0)):.3f}",
        }
        lines.append(" | ".join(row_map[c] for c in cols))

    psv_text = "\n".join(lines) + "\n"
    problems = validate_ades_psv(psv_text)
    out = p.path("reports", filename)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(psv_text, encoding="utf-8", newline="\n")
    sha256 = hashlib.sha256(psv_text.encode("utf-8")).hexdigest()
    commit(p.root, f"Draft ADES PSV ({len(detections)} detections, local only)")
    return {
        "written": p.rel(out),
        "sha256": sha256,
        "detections": len(detections),
        "valid": len(problems) == 0,
        "problems": problems,
        "transmitted": False,
    }


def validate_sarc_packet(packet: dict) -> list[str]:
    """Validate a local SARC archival submission packet for completeness and MPC etiquette."""
    problems: list[str] = []
    for key in ("target", "observatory_code", "ades_file", "ades_sha256", "gates_summary", "arc_nights"):
        if not packet.get(key) and packet.get(key) != 0:
            problems.append(f"Missing required SARC field: {key}")
    if not re.match(r"^[0-9a-f]{64}$", str(packet.get("ades_sha256") or "")):
        problems.append("ades_sha256 must be a 64-char lowercase hex SHA-256.")
    if int(packet.get("arc_nights") or 0) < 2:
        problems.append("Single-night arc (<2 nights): per MPC/Skydex 4c etiquette, obtain a second epoch before sending to MPC/SARC.")
    if str(packet.get("observatory_code") or "") in SPACE_CODES_NEEDING_SARC_CONTACT:
        problems.append(f"Observatory code {packet['observatory_code']} has no listed SARC contact yet; confirm review routing with MPC before submitting.")
    return problems


def write_sarc_packet(
    p: Project,
    ades_file: str,
    *,
    observatory_code: str = "289",
    arc_nights: int = 2,
    known_recall: float | None = None,
    false_linkage_rate: float | None = None,
    notes: str = "",
    filename: str = "sarc-packet.json",
) -> dict:
    """Build and validate a SARC-ready archival submission packet under `reports/` (local draft only)."""
    ades_path = p.path(ades_file)
    if not ades_path.is_file():
        raise ValueError(f"ADES file '{ades_file}' not found inside project.")
    ades_sha = hashlib.sha256(ades_path.read_bytes()).hexdigest()
    t = case.target(p) or {}
    ev = verify.evaluate_case(p)

    packet = {
        "schema": "astrohunter-sarc-packet-1",
        "generated": _now(),
        "status": "draft_for_human_review",
        "transmitted": False,
        "target": t.get("name") or p.root.name,
        "observatory_code": str(observatory_code),
        "arc_nights": int(arc_nights),
        "ades_file": ades_file,
        "ades_sha256": ades_sha,
        "measured_controls": {
            "g2_known_recall": known_recall,
            "g3_false_linkage_rate": false_linkage_rate,
        },
        "gates_summary": ev["counts"],
        "ready_for_submission": ev["ready_for_submission"],
        "notes": notes.strip(),
    }
    problems = validate_sarc_packet(packet)
    packet["validation_warnings"] = problems
    out = p.path("reports", filename)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(packet, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    commit(p.root, f"Draft SARC packet ({observatory_code}, local only)")
    return {"written": p.rel(out), "valid": len(problems) == 0, "problems": problems, "packet": packet, "transmitted": False}


def write_tns_report(
    p: Project,
    *,
    discovery_mjd: float,
    mag: float,
    mag_err: float = 0.1,
    filter_name: str = "F146",
    instrument: str = "Roman WFI",
    reporter: str = "Chris Sotraidis",
    remarks: str = "",
    filename: str = "tns-at-report.json",
) -> dict:
    """Write a local IAU TNS AT JSON draft from the sealed case record, checking prior TNS search status first."""
    t = case.target(p) or {}
    if t.get("ra_deg") is None or t.get("dec_deg") is None:
        raise ValueError("Target RA/Dec must be set before drafting a TNS report.")
    checks = case.checks(p)
    tns_checks = [c for c in checks if c.get("check") == "tns"]
    warnings: list[str] = []
    if not tns_checks:
        warnings.append("TNS has not been searched yet; run tns_search first to avoid duplicate AT names.")
    elif any(c.get("status") == "matched" for c in tns_checks):
        warnings.append("An existing TNS report matched this position; verify before submitting to avoid duplicates.")

    payload = {
        "status": "draft_for_human_review",
        "transmitted": False,
        "at_report": {
            "0": {
                "ra": {"value": round(float(t["ra_deg"]), 6)},
                "dec": {"value": round(float(t["dec_deg"]), 6)},
                "reporting_groupid": "",
                "discovery_datetime": _mjd_to_iso_utc(discovery_mjd).replace("T", " ").rstrip("Z"),
                "at_type": 1,
                "reporter": reporter,
                "remarks": remarks.strip() or "Draft prepared from AstroHunter sealed case record; candidate not yet confirmed.",
                "photometry": {
                    "photometry_group": {
                        "0": {
                            "obsdate": _mjd_to_iso_utc(discovery_mjd).replace("T", " ").rstrip("Z"),
                            "flux": round(float(mag), 3),
                            "fluxerr": round(float(mag_err), 3),
                            "flux_units": "ABMag",
                            "filter": filter_name,
                            "instrument": instrument,
                        }
                    }
                },
            }
        },
        "warnings": warnings,
    }
    out = p.path("reports", filename)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    commit(p.root, "Draft TNS AT report (local only)")
    return {"written": p.rel(out), "valid": len(warnings) == 0, "warnings": warnings, "payload": payload, "transmitted": False}


def validate_skydex_finding(markdown: str) -> list[str]:
    """Local hygiene validator modeled on Skydex's `check_finding.py` + AstroHunter non-discovery rules."""
    problems: list[str] = []
    if not markdown.startswith("---\n"):
        problems.append("Missing YAML frontmatter delimiter '---'.")
        return problems
    parts = markdown.split("---\n", 2)
    if len(parts) < 3:
        problems.append("Unclosed YAML frontmatter.")
        return problems
    fm, body = parts[1], parts[2]
    for field in ("title:", "kind:", "status:", "reported_to:"):
        if field not in fm:
            problems.append(f"Frontmatter missing required field '{field}'.")
    if re.search(r"\bconfirmed discovery\b|\bnew worlds\b|\bdyson swarm\b", body, re.I):
        problems.append("Draft contains overstated headline language ('confirmed discovery', 'new worlds', or 'Dyson swarm').")
    if "## Verification gates (G1–G8)" not in body:
        problems.append("Missing '## Verification gates (G1–G8)' section.")
    if "## Measured" not in body or "## Inferred" not in body:
        problems.append("Draft must separate '## Measured' and '## Inferred' sections.")
    if "## Left out" not in body or "## Corrections" not in body:
        problems.append("Draft must include '## Left out' and '## Corrections' sections.")
    return problems


def write_skydex_finding(
    p: Project,
    *,
    kind: str = "candidate",
    slug: str = "",
    author_github: str = "",
    coauthors: Sequence[str] | None = None,
    parent_slug: str = "",
    batch_objects: Sequence[dict] | None = None,
) -> dict:
    """Write a local Skydex finding or follow-up (audit/refutation/recovery) Markdown draft under `reports/`.

    Never opens a GitHub PR or pushes to Skydex — Chris reviews and submits manually if desired."""
    k = kind.strip().lower()
    if k not in VALID_SKYDEX_KINDS:
        raise ValueError(f"Skydex kind must be one of {', '.join(sorted(VALID_SKYDEX_KINDS))}.")
    if k in ("audit", "refutation", "recovery") and not parent_slug.strip():
        raise ValueError(f"Follow-up kind '{k}' requires parent_slug.")

    t = case.target(p) or {}
    ev = verify.evaluate_case(p)
    preds = case.predictions(p)
    obs = case.observations(p)
    name = t.get("name") or p.root.name
    clean_slug = slug.strip() or re.sub(r"[^a-z0-9-]+", "-", name.lower()).strip("-") or "finding"
    is_followup = k in ("audit", "refutation", "recovery")
    fname = f"skydex-followup-{clean_slug}.md" if is_followup else f"skydex-{clean_slug}.md"

    authors = [a.strip() for a in ([author_github] + list(coauthors or [])) if a.strip()]
    receipts = [pr["digest"] for pr in preds] + [o["sha256"] for o in obs]
    fm_lines = [
        "---",
        f'title: "{name} ({k})"',
        f"kind: {k}",
        "status: candidate",
        f"date: {_now()[:10]}",
        f'reported_to: "not yet (local draft; human approval required)"',
    ]
    if parent_slug.strip():
        fm_lines.append(f"parent: {parent_slug.strip()}")
    if authors:
        fm_lines.append("authors: [" + ", ".join(authors) + "]")
    if receipts:
        fm_lines.append("sha256_receipts:")
        for r in receipts[:20]:
            fm_lines.append(f"  - {r}")
    fm_lines.append("---")

    body = [
        "",
        f"# {name}",
        "",
        "**Claim type:** `candidate, not confirmed` (nothing here is called a discovery; official clearing-house submission is a separate human decision).",
        "",
        "## Verification gates (G1–G8)",
        "",
        "| Gate | Status | Summary | Coverage limit |",
        "|---|---|---|---|",
    ]
    for gid in verify.GATES:
        g = ev["gates"][gid]
        body.append(f"| {gid} ({g['title']}) | `{g['status']}` | {g['summary']} | {g.get('coverage_limit') or '—'} |")

    body += ["", "## Measured", ""]
    if t.get("ra_deg") is not None and t.get("dec_deg") is not None:
        body.append(f"- Position: RA {t['ra_deg']:.6f}°, Dec {t['dec_deg']:+.6f}° (ICRS)")
    for gid, g in ev["gates"].items():
        for mk, mv in (g.get("measured") or {}).items():
            body.append(f"- {gid} `{mk}`: `{mv}`")

    if batch_objects:
        body += ["", "### Batch table", "", "| ID | Measured RA | Measured Dec | Status |", "|---|---|---|---|"]
        for obj in batch_objects:
            body.append(f"| {obj.get('id', '?')} | {obj.get('ra', '?')} | {obj.get('dec', '?')} | candidate |")

    body += ["", "## Inferred", ""]
    inf_any = False
    for gid, g in ev["gates"].items():
        for ik, iv in (g.get("inferred") or {}).items():
            body.append(f"- {gid} `{ik}`: `{iv}`")
            inf_any = True
    if not inf_any:
        body.append("- None (no physical size or distance inferred without albedo or parallax).")

    body += ["", "## Left out", ""]
    if ev["excluded"]:
        for ex in ev["excluded"]:
            body.append(f"- **{ex['item']}** ({ex['category']}): {ex['reason']}")
    else:
        body.append("- None.")

    body += ["", "## Corrections", ""]
    if ev["corrections"]:
        for cor in ev["corrections"]:
            body.append(f"- {cor['recorded'][:10]}: {cor['what_changed']}")
    else:
        body.append("- None.")

    body += [
        "",
        "## Collegiality and attribution",
        "",
        "- Public archive data credited to the originating mission, program, and archive.",
        "- Single-night tracklets, null results, and audits stop at local/index records unless independently verified for clearing-house submission.",
        "",
    ]

    md = "\n".join(fm_lines + body)
    problems = validate_skydex_finding(md)
    out = p.path("reports", fname)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(md, encoding="utf-8", newline="\n")
    commit(p.root, f"Draft Skydex {k} ({clean_slug}, local only)")
    return {"written": p.rel(out), "valid": len(problems) == 0, "problems": problems, "markdown": md, "transmitted": False}


def _finding(p: Project) -> dict:
    t = case.target(p) or {}
    ev = verify.evaluate_case(p)
    preds = case.predictions(p)
    decs = case.decisions(p)
    status = decs[-1]["words"] if decs else "candidate, not confirmed"
    seal = preds[-1]["digest"] if preds else ""

    return {
        "target": t.get("name") or p.root.name,
        "status": status,
        "measured_ra_deg": t.get("ra_deg"),
        "measured_dec_deg": t.get("dec_deg"),
        "measured_gates_passed": ev["counts"]["passed"],
        "measured_gates_failed": ev["counts"]["failed"],
        "measured_gates_untested": ev["counts"]["untested"],
        "inferred_summary": "; ".join(
            f"{gid}.{k}={v}" for gid, g in ev["gates"].items() for k, v in (g.get("inferred") or {}).items()
        ) or "none",
        "sha256_seal": seal,
        "public_record": t.get("source") or "",
    }

def _csv(rows: list[dict]) -> str:
    def cell(value):
        if isinstance(value, str) and value.lstrip().startswith(("=", "+", "-", "@")):
            return "'" + value
        return value

    buf = io.StringIO()
    fields = list(dict.fromkeys(key for row in rows for key in row))
    writer = csv.DictWriter(buf, fieldnames=fields)
    writer.writeheader()
    for row in rows:
        writer.writerow({key: cell(value) for key, value in row.items()})
    return buf.getvalue()


def combined_findings(projects: Sequence[Project]) -> dict:
    """Return the table for a save dialog without adding other projects' data to a case."""
    unique = {p.root: p for p in projects}
    rows = [{"project": p.root.name, **_finding(p)} for p in unique.values()]
    return {"contents": _csv(rows), "row_count": len(rows), "transmitted": False}


def export_findings_table(
    p: Project,
    *,
    extra_rows: Sequence[dict] | None = None,
) -> dict:
    """Export one unified dataset table (`reports/findings-table.csv` and `.json`) separating measured
    vs. inferred columns, gate counts, public links, and plain `'candidate, not confirmed'` status."""
    rows = [_finding(p)] + [dict(r) for r in (extra_rows or [])]
    csv_path = p.path("reports", "findings-table.csv")
    json_path = p.path("reports", "findings-table.json")
    csv_path.parent.mkdir(parents=True, exist_ok=True)
    csv_path.write_text(_csv(rows), encoding="utf-8", newline="\n")
    json_path.write_text(json.dumps({"status_note": "Candidates only; nothing here is a confirmed discovery.", "rows": rows}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    commit(p.root, "Export findings table (CSV and JSON)")
    return {"csv": p.rel(csv_path), "json": p.rel(json_path), "row_count": len(rows), "transmitted": False}

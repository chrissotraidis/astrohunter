"""Spoiler guard: classify, hold, and release external sources that could leak a held-back answer (Backlog Item 5).

Predict-then-reveal only stays blind if pipeline searches covering held-back sectors (e.g. a multi-sector
SPOC/QLP DV report spanning S1–S96), TOI periods/epochs, or follow-up ephemeris notes are held back
before a prediction is saved and revealed, then released automatically once the reveal happens.
"""

from __future__ import annotations

import copy
import re

from . import case, moretools, targets
from .project import Project

_PERIOD_NOTE_RE = re.compile(
    r"(\b\d+(?:\.\d+)?\s*(?:d|day|days)\s*period\b"
    r"|\bperiod\s*(?:of|=|:)?\s*\d+(?:\.\d+)?"
    r"|\bephemeris\b"
    r"|\bTOI\s*-?\s*\d+(?:\.\d+)?"
    r"|\btransit\s*(?:time|epoch|midpoint|ingress|egress)\b)",
    re.I,
)
_DV_URL_RE = re.compile(r"(?:_dvr\.pdf|_dvs\.pdf|_dvm\.pdf|vetting\.pdf|_dv[^/]*\.pdf)", re.I)
_SPOILER_WEB_RE = re.compile(
    r"(?:exofop\.ipac\.caltech\.edu/tess/target\.php|exoplanetarchive\.ipac\.caltech\.edu/.*toi)",
    re.I,
)


def project_reveal_state(p: Project | None, *, held_back_sectors: set[int] | None = None, tic: str = "") -> dict:
    """Compute whether a project (or unstarted target) is pre-prediction, predicted-unrevealed, or revealed."""
    explicit = set(held_back_sectors or ())
    if p is None:
        duot = targets.duotransit_raw(tic) if tic else None
        later = set(duot.get("later_sectors") or []) if duot else set()
        discovery_max = max(duot["sectors"]) if (duot and duot.get("sectors")) else None
        return {
            "phase": "pre_prediction",
            "has_prediction": False,
            "has_reveal": False,
            "held_back_sectors": sorted(explicit or later),
            "unrevealed_sectors": sorted(explicit or later),
            "revealed_sectors": [],
            "discovery_max_sector": discovery_max,
        }

    obs = case.observations(p)
    preds = case.predictions(p)
    revs = case.reveals(p)
    opened_ids = {oid for r in revs for oid in r.get("opened") or []}

    hb_sectors = {int(o["sector"]) for o in obs if o.get("held_back") and o.get("sector") is not None} | explicit
    unrevealed = {
        int(o["sector"])
        for o in obs
        if o.get("held_back") and o.get("sector") is not None and o["id"] not in opened_ids
    }
    revealed = {
        int(o["sector"])
        for o in obs
        if o.get("held_back") and o.get("sector") is not None and o["id"] in opened_ids
    }
    # If explicit held_back_sectors were passed in addition to project observations, treat un-opened ones as unrevealed.
    unrevealed |= (explicit - revealed)

    t = case.target(p) or {}
    t_tic = tic or (t.get("ids") or {}).get("TIC", "")
    duot = targets.duotransit_raw(t_tic) if t_tic else None
    discovery_max = max(duot["sectors"]) if (duot and duot.get("sectors")) else None
    if not hb_sectors and duot:
        hb_sectors = set(duot.get("later_sectors") or [])
        if not revs:
            unrevealed = set(hb_sectors)

    if not preds:
        phase = "pre_prediction"
    elif not revs or unrevealed:
        phase = "predicted_unrevealed"
    else:
        phase = "revealed"

    return {
        "phase": phase,
        "has_prediction": bool(preds),
        "has_reveal": bool(revs),
        "held_back_sectors": sorted(hb_sectors),
        "unrevealed_sectors": sorted(unrevealed),
        "revealed_sectors": sorted(revealed),
        "discovery_max_sector": discovery_max,
    }


def classify_dv_report(report: dict, state: dict) -> dict:
    """Classify whether a SPOC/QLP DV report could leak a held-back sector's answer."""
    s1 = report.get("sector_start")
    s2 = report.get("sector_end")
    name = report.get("name", "")
    if s1 is None or s2 is None:
        s1, s2, _ = moretools._dv_sectors(name)

    hb = set(state.get("held_back_sectors") or [])
    unrev = set(state.get("unrevealed_sectors") or [])
    disc_max = state.get("discovery_max_sector")

    covered_hb: list[int] = []
    covered_unrev: list[int] = []
    if s1 is not None and s2 is not None:
        if hb:
            covered_hb = sorted(s for s in hb if s1 <= s <= s2)
        if unrev:
            covered_unrev = sorted(s for s in unrev if s1 <= s <= s2)

    is_spoiler = False
    reason = ""
    label = report.get("sectors_label") or (f"S{s1}–S{s2}" if s1 and s2 else "unknown sectors")
    pipeline = report.get("pipeline") or "SPOC"

    if covered_unrev:
        is_spoiler = True
        reason = f"{pipeline} DV report ({label}) covers held-back sector(s) {covered_unrev}."
    elif covered_hb and state.get("phase") != "revealed":
        is_spoiler = True
        reason = f"{pipeline} DV report ({label}) covers held-back sector(s) {covered_hb}."
    elif disc_max is not None and s2 is not None and s2 > disc_max:
        is_spoiler = True
        reason = f"{pipeline} DV report ({label}) extends beyond discovery sector S{disc_max}."
    elif not hb and s1 is not None and s2 is not None and s2 > s1:
        is_spoiler = True
        reason = f"Multi-sector {pipeline} DV report ({label}) may include later sectors not yet predicted."
    elif (s1 is None or s2 is None) and state.get("phase") != "revealed":
        is_spoiler = True
        reason = f"{pipeline} DV report ({label}) has an unknown sector range that may include held-back sectors."

    return {
        "is_spoiler": is_spoiler,
        "category": "dv_report",
        "source_label": f"{pipeline} {report.get('kind', 'DV report')} ({label})",
        "covered_held_back_sectors": covered_unrev or covered_hb,
        "reason": reason,
    }


def classify_toi_row(row: dict) -> dict:
    """Classify whether a TOI row exposes a solved period or transit epoch."""
    has_period = row.get("pl_orbper") not in (None, "", "?") or row.get("period_days") not in (None, "", "?")
    has_epoch = row.get("pl_tranmid") not in (None, "", "?") or row.get("epoch_bjd") not in (None, "", "?")
    toi_id = row.get("toi") or "?"
    if has_period or has_epoch:
        return {
            "is_spoiler": True,
            "category": "toi_ephemeris",
            "source_label": f"TOI-{toi_id}",
            "reason": f"TOI-{toi_id} contains a published orbital period/epoch that can reveal the held-back orbit.",
        }
    return {"is_spoiler": False, "category": "toi_ephemeris", "source_label": f"TOI-{toi_id}", "reason": ""}


def classify_exofop_entry(entry: dict) -> dict:
    """Classify whether an ExoFOP follow-up entry or planet parameter could leak the held-back orbit."""
    notes = str(entry.get("notes") or "")
    kind = str(entry.get("kind") or "")
    fname = str(entry.get("filename") or "")
    if kind == "file" and _DV_URL_RE.search(fname):
        return {
            "is_spoiler": True,
            "category": "exofop_dv_file",
            "source_label": f"ExoFOP file {fname}",
            "reason": f"ExoFOP file {fname} is a data-validation report that may reveal later-sector outcomes.",
        }
    if _PERIOD_NOTE_RE.search(notes):
        return {
            "is_spoiler": True,
            "category": "exofop_follow_up",
            "source_label": f"ExoFOP {kind or 'entry'} ({entry.get('observer') or 'observer'}, {entry.get('date') or 'undated'})",
            "reason": "ExoFOP follow-up notes mention a period, TOI, or transit timing that can leak the held-back orbit.",
        }
    return {"is_spoiler": False, "category": "exofop_follow_up", "source_label": kind, "reason": ""}


def _should_hold(state: dict, classification: dict) -> bool:
    if not classification.get("is_spoiler"):
        return False
    phase = state.get("phase")
    if phase == "pre_prediction":
        return True
    if phase == "predicted_unrevealed":
        # If this DV report only covers already-revealed sectors (none unrevealed), release it.
        if classification.get("category") == "dv_report":
            covered = set(classification.get("covered_held_back_sectors") or [])
            unrev = set(state.get("unrevealed_sectors") or [])
            if covered and unrev and not (covered & unrev):
                return False
        return True
    return False


def guard_dv_reports(raw: dict, state: dict, *, hold: bool = True) -> dict:
    """Apply spoiler guard to a `moretools.dv_reports` dict."""
    out = copy.deepcopy(raw)
    warnings: list[str] = []
    held_items: list[dict] = []
    released_count = 0
    guarded_reports: list[dict] = []

    for rep in out.get("reports") or []:
        cls = classify_dv_report(rep, state)
        if hold and _should_hold(state, cls):
            warning = f"Held by spoiler guard ({state['phase']}): {cls['reason']} Save and reveal a prediction to release."
            warnings.append(warning)
            stub = {
                "name": rep.get("name"),
                "kind": rep.get("kind"),
                "pipeline": rep.get("pipeline"),
                "sector_start": rep.get("sector_start"),
                "sector_end": rep.get("sector_end"),
                "sectors_label": rep.get("sectors_label"),
                "spoiler_guard": "held",
                "warning": warning,
            }
            held_items.append({"category": cls["category"], "source_label": cls["source_label"], "reason": cls["reason"]})
            guarded_reports.append(stub)
        else:
            status_tag = "released" if cls["is_spoiler"] else "clear"
            if cls["is_spoiler"]:
                released_count += 1
            guarded_reports.append({**rep, "spoiler_guard": status_tag})

    out["reports"] = guarded_reports
    out["spoiler_guard"] = {
        "phase": state["phase"],
        "status": "held" if held_items else ("released" if released_count else "clear"),
        "held_count": len(held_items),
        "released_count": released_count,
        "warnings": warnings,
        "held_items": held_items,
    }
    return out


def guard_exofop(raw: dict, state: dict, *, hold: bool = True) -> dict:
    """Apply spoiler guard to a `moretools.exofop` dict."""
    out = copy.deepcopy(raw)
    warnings: list[str] = []
    held_items: list[dict] = []
    released_count = 0

    # Guard TOI notes/ephemeris
    guarded_tois = []
    for t in out.get("tois") or []:
        cls = classify_exofop_entry({"kind": "toi", "notes": t.get("notes", ""), "observer": "TFOP", "date": t.get("updated", "")})
        if hold and _should_hold(state, cls):
            warning = f"Held by spoiler guard ({state['phase']}): TOI {t.get('toi')} notes withheld until reveal."
            warnings.append(warning)
            held_items.append({"category": "toi_ephemeris", "source_label": f"TOI {t.get('toi')}", "reason": cls["reason"]})
            guarded_tois.append({**t, "notes": "[held by spoiler guard until reveal]", "spoiler_guard": "held"})
        else:
            if cls["is_spoiler"]:
                released_count += 1
            guarded_tois.append({**t, "spoiler_guard": "released" if cls["is_spoiler"] else "clear"})
    out["tois"] = guarded_tois

    # Guard CTOI notes/ephemeris
    guarded_ctois = []
    for c in out.get("ctois") or []:
        cls = classify_exofop_entry({"kind": "ctoi", "notes": c.get("notes", ""), "observer": c.get("observer", ""), "date": c.get("date", "")})
        if hold and _should_hold(state, cls):
            warning = f"Held by spoiler guard ({state['phase']}): CTOI {c.get('ctoi')} notes withheld until reveal."
            warnings.append(warning)
            held_items.append({"category": cls["category"], "source_label": f"CTOI {c.get('ctoi')}", "reason": cls["reason"]})
            guarded_ctois.append({**c, "notes": "[held by spoiler guard until reveal]", "spoiler_guard": "held"})
        else:
            if cls["is_spoiler"]:
                released_count += 1
            guarded_ctois.append({**c, "spoiler_guard": "released" if cls["is_spoiler"] else "clear"})
    if "ctois" in out:
        out["ctois"] = guarded_ctois

    # Guard planet parameters (period / epoch)
    guarded_params = []
    for p in out.get("planet_parameters") or []:
        if p.get("period_days") or p.get("epoch_bjd"):
            cls = {"is_spoiler": True, "category": "toi_ephemeris", "source_label": "ExoFOP planet parameters",
                   "reason": "ExoFOP planet parameters list a solved period/epoch."}
            if hold and _should_hold(state, cls):
                warning = f"Held by spoiler guard ({state['phase']}): ExoFOP planet period/epoch withheld until reveal."
                warnings.append(warning)
                held_items.append({"category": cls["category"], "source_label": cls["source_label"], "reason": cls["reason"]})
                guarded_params.append({
                    "date": p.get("date", ""),
                    "observer": p.get("observer", ""),
                    "spoiler_guard": "held",
                    "warning": warning,
                })
                continue
            released_count += 1
        guarded_params.append({**p, "spoiler_guard": "released" if (p.get("period_days") or p.get("epoch_bjd")) else "clear"})
    if "planet_parameters" in out:
        out["planet_parameters"] = guarded_params

    # Guard per-entry follow-up notes & DV files
    guarded_entries = []
    for entry in out.get("entries") or []:
        cls = classify_exofop_entry(entry)
        if hold and _should_hold(state, cls):
            warning = f"Held by spoiler guard ({state['phase']}): {cls['reason']}"
            warnings.append(warning)
            held_items.append({"category": cls["category"], "source_label": cls["source_label"], "reason": cls["reason"]})
            redacted = {
                **entry,
                "notes": "[held by spoiler guard until reveal]",
                "spoiler_guard": "held",
                "warning": warning,
            }
            guarded_entries.append(redacted)
        else:
            if cls["is_spoiler"]:
                released_count += 1
            guarded_entries.append({**entry, "spoiler_guard": "released" if cls["is_spoiler"] else "clear"})
    out["entries"] = guarded_entries

    if held_items:
        # Ensure raw TOI/CTOI/follow-up notes cannot leak through top-level summary strings.
        summary_bits = []
        if guarded_tois:
            summary_bits.append(f"{len(guarded_tois)} TOI(s)")
        if guarded_ctois:
            summary_bits.append(f"{len(guarded_ctois)} CTOI(s)")
        if guarded_entries:
            summary_bits.append(f"{len(guarded_entries)} follow-up entry/entries")
        redacted_summary = (
            (", ".join(summary_bits) if summary_bits else "ExoFOP record")
            + f" ({len(held_items)} spoiler item(s) held until reveal)"
        )
        if "detail" in out:
            out["detail"] = redacted_summary
        if "words" in out:
            out["words"] = redacted_summary

    out["spoiler_guard"] = {
        "phase": state["phase"],
        "status": "held" if held_items else ("released" if released_count else "clear"),
        "held_count": len(held_items),
        "released_count": released_count,
        "warnings": warnings,
        "held_items": held_items,
    }
    return out


def guard_toi_check(toi_section: dict, state: dict, *, hold: bool = True) -> dict:
    """Apply spoiler guard to a NASA Exoplanet Archive TOI check section."""
    out = copy.deepcopy(toi_section)
    warnings: list[str] = []
    held_items: list[dict] = []
    released_count = 0
    rows = out.get("rows") or []
    guarded_rows = []
    for row in rows:
        cls = classify_toi_row(row)
        if hold and _should_hold(state, cls):
            warning = f"Held by spoiler guard ({state['phase']}): {cls['reason']}"
            warnings.append(warning)
            held_items.append({"category": cls["category"], "source_label": cls["source_label"], "reason": cls["reason"]})
            redacted = {k: v for k, v in row.items() if k not in ("pl_orbper", "pl_tranmid", "period_days", "epoch_bjd")}
            redacted["spoiler_guard"] = "held"
            redacted["warning"] = warning
            guarded_rows.append(redacted)
        else:
            if cls["is_spoiler"]:
                released_count += 1
            guarded_rows.append({**row, "spoiler_guard": "released" if cls["is_spoiler"] else "clear"})
    if rows:
        out["rows"] = guarded_rows
        if held_items:
            disps = "; ".join(f"TOI-{r.get('toi')} ({r.get('tfopwg_disp') or 'no disposition'}, period held until reveal)" for r in guarded_rows)
            out["words"] = disps
    out["spoiler_guard"] = {
        "phase": state["phase"],
        "status": "held" if held_items else ("released" if released_count else "clear"),
        "held_count": len(held_items),
        "released_count": released_count,
        "warnings": warnings,
        "held_items": held_items,
    }
    return out


def guard_dossier(dossier_result: dict, state: dict, *, hold: bool = True) -> dict:
    """Apply spoiler guard across all spoiler-capable sections of `dossier.whats_known`."""
    if dossier_result.get("status") != "found":
        return dossier_result
    out = copy.deepcopy(dossier_result)
    cks = out.get("checks") or {}
    if "dv_reports" in cks:
        cks["dv_reports"] = guard_dv_reports(cks["dv_reports"], state, hold=hold)
    if "exofop" in cks:
        cks["exofop"] = guard_exofop(cks["exofop"], state, hold=hold)
    if "toi" in cks:
        cks["toi"] = guard_toi_check(cks["toi"], state, hold=hold)

    warnings: list[str] = []
    held_items: list[dict] = []
    released_count = 0
    for key in ("dv_reports", "exofop", "toi"):
        sg = (cks.get(key) or {}).get("spoiler_guard") or {}
        warnings.extend(sg.get("warnings") or [])
        held_items.extend(sg.get("held_items") or [])
        released_count += int(sg.get("released_count") or 0)

    out["spoiler_guard"] = {
        "phase": state["phase"],
        "status": "held" if held_items else ("released" if released_count else "clear"),
        "held_count": len(held_items),
        "released_count": released_count,
        "held_back_sectors": state.get("held_back_sectors", []),
        "unrevealed_sectors": state.get("unrevealed_sectors", []),
        "warnings": warnings,
        "held_items": held_items,
    }
    return out


def check_source_url(url: str, state: dict) -> dict | None:
    """Check whether opening `url` with `read_source` or `view_source_page` would open a held-back spoiler."""
    if state.get("phase") == "revealed":
        return None
    if _SPOILER_WEB_RE.search(url):
        return {
            "url": url,
            "spoiler_guard": "held",
            "phase": state["phase"],
            "warning": f"Held by spoiler guard ({state['phase']}): ExoFOP/TOI target pages can expose solved periods and follow-up ephemerides. Save and reveal a prediction first, or use the guarded `whats_known` / `exofop_target` tools.",
            "characters": 0,
            "start": 0,
            "text": "",
            "more_from": None,
            "recorded": False,
        }
    if not _DV_URL_RE.search(url):
        return None
    s1, s2, label = moretools._dv_sectors(url)
    cls = classify_dv_report({"name": url, "sector_start": s1, "sector_end": s2, "sectors_label": label, "pipeline": "QLP" if "qlp" in url.lower() else "SPOC"}, state)
    if _should_hold(state, cls):
        return {
            "url": url,
            "spoiler_guard": "held",
            "phase": state["phase"],
            "warning": f"Held by spoiler guard ({state['phase']}): {cls['reason']} Save and reveal a prediction before opening this DV report.",
            "characters": 0,
            "start": 0,
            "text": "",
            "more_from": None,
            "recorded": False,
        }
    return None

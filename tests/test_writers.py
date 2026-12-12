"""Offline tests for human-gated ADES, SARC, TNS, Skydex, and unified table writers + validators (WAVE_LOOP W7)."""

from __future__ import annotations

import pytest

from astrohunter import case, verify, writers
from astrohunter.project import Project


def _project_with_target(tmp_path) -> Project:
    p = Project.create(tmp_path / "drafts", "Roman-KBO-01", "Package a vetted candidate")
    case.set_target(p, "Roman-KBO-01", 303.123456, -20.654321, {"PID": "1083"}, source="Roman S3")
    verify.record_calibration_lock(p, time_scale="MJD_TAI", astrometric_offset_mas=15.0, tai_converted_to_utc=True)
    return p


def test_ades_psv_enforces_gaia_dr3_and_tai_guards_and_validates(tmp_path):
    p = _project_with_target(tmp_path)
    dets = [
        {"trkSub": "AH0001", "mjd_utc": 61018.1, "ra": 303.123456, "dec": -20.654321, "mag": 23.4, "pos1": 100.0, "pos2": 200.0, "pos3": 300.0},
        {"trkSub": "AH0001", "mjd_utc": 61018.5, "ra": 303.122900, "dec": -20.654500, "mag": 23.5, "pos1": 101.0, "pos2": 201.0, "pos3": 301.0},
    ]

    with pytest.raises(ValueError, match="Gaia DR4"):
        writers.write_ades_psv(p, dets, ast_cat="GaiaDR4")

    with pytest.raises(ValueError, match="TAI"):
        writers.write_ades_psv(p, dets, tai_converted_to_utc=False)

    res = writers.write_ades_psv(p, dets, stn="289", ast_cat="Gaia3", space_observer=True)
    assert res["valid"] is True
    assert res["transmitted"] is False
    text = p.path(res["written"]).read_text(encoding="utf-8")
    assert "# version=2022" in text
    assert "! mpcCode 289" in text
    assert "pos1" in text and "Gaia3" in text


def test_sarc_packet_and_tns_report_flag_etiquette_and_prior_checks(tmp_path):
    p = _project_with_target(tmp_path)
    dets = [{"trkSub": "AH0001", "mjd_utc": 61018.1, "ra": 303.12, "dec": -20.65, "mag": 23.4}]
    ades = writers.write_ades_psv(p, dets, stn="289")

    # Single-night Roman 289 packet warns about both <2 nights and SARC contact
    sarc = writers.write_sarc_packet(p, ades["written"], observatory_code="289", arc_nights=1, known_recall=1.0, false_linkage_rate=0.0)
    assert sarc["transmitted"] is False
    assert any("Single-night" in w for w in sarc["problems"])
    assert any("289" in w for w in sarc["problems"])

    # TNS report warns when TNS has not been searched yet
    tns = writers.write_tns_report(p, discovery_mjd=61018.5, mag=21.2)
    assert tns["transmitted"] is False
    assert tns["valid"] is False
    assert any("tns_search" in w for w in tns["warnings"])

    # Once TNS check is recorded with no_match, TNS draft validates cleanly
    case.add_checks(p, [{"check": "tns", "about": "target", "status": "no_match", "words": "none", "source": "TNS"}])
    tns2 = writers.write_tns_report(p, discovery_mjd=61018.5, mag=21.2)
    assert tns2["valid"] is True


def test_skydex_finding_followup_and_unified_findings_table(tmp_path):
    p = _project_with_target(tmp_path)
    verify.add_exclusion(p, "Track-03", "Detector seam")
    verify.add_correction(p, "Narrowed period range after bootstrap")

    finding = writers.write_skydex_finding(p, kind="candidate", author_github="chrissotraidis")
    assert finding["valid"] is True
    assert finding["transmitted"] is False
    assert "candidate, not confirmed" in finding["markdown"]
    assert "## Verification gates (G1–G8)" in finding["markdown"]
    assert "Track-03" in finding["markdown"]

    followup = writers.write_skydex_finding(p, kind="audit", parent_slug="roman-1083-tnos-mpc-2026-12-10")
    assert followup["valid"] is True
    assert "parent: roman-1083-tnos-mpc-2026-12-10" in followup["markdown"]

    with pytest.raises(ValueError, match="parent_slug"):
        writers.write_skydex_finding(p, kind="refutation")

    table = writers.export_findings_table(p)
    assert table["row_count"] == 1
    assert table["transmitted"] is False
    csv_text = p.path(table["csv"]).read_text(encoding="utf-8")
    assert "measured_ra_deg" in csv_text
    assert "inferred_summary" in csv_text
    assert "candidate, not confirmed" in csv_text


def test_all_projects_csv_is_separate_and_deduplicated(tmp_path):
    import csv
    import io
    from astrohunter import server
    first = _project_with_target(tmp_path)
    other = Project.create(tmp_path / "two", "Second", "Test")
    case.set_target(other, "=example", 31, 12, {}, source="Test")
    reply = server.export_findings_table(str(first.root), [str(other.root), str(first.root)])
    rows = list(csv.DictReader(io.StringIO(reply["contents"])))
    assert reply["row_count"] == 2 and not reply["transmitted"]
    assert [row["target"] for row in rows] == ["Roman-KBO-01", "'=example"]
    assert rows[1]["measured_gates_untested"] == "8"
    assert not list(tmp_path.glob("*/reports/findings-table.*"))

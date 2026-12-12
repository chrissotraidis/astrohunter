"""Offline tests for the G1–G8 verification gate engine, corrections, exclusions, egress, and reports (WAVE_LOOP W1)."""

from __future__ import annotations

import pytest

from astrohunter import case, verify
from astrohunter.project import Project


def _make_project(tmp_path) -> Project:
    p = Project.create(tmp_path / "star-1", "TIC 1504460", "Verify a two-dip orbit")
    case.set_target(p, "TIC 1504460", 131.96578, -23.98953, {"TIC": "1504460"}, source="test")
    return p


def test_default_gates_are_all_untested(tmp_path):
    p = _make_project(tmp_path)
    ev = verify.evaluate_case(p)
    assert ev["counts"] == {"passed": 0, "failed": 0, "untested": 8}
    assert ev["ready_for_submission"] is False
    for gid in ("G1", "G2", "G3", "G4", "G5", "G6", "G7", "G8"):
        assert ev["gates"][gid]["status"] == "untested"


def test_calibration_lock_enforces_tai_vs_utc_guard(tmp_path):
    p = _make_project(tmp_path)
    bad = verify.record_calibration_lock(
        p, time_scale="TAI", astrometric_offset_mas=18.5, tai_converted_to_utc=False
    )
    assert bad["status"] == "failed"
    assert "37 s" in bad["summary"]

    good = verify.record_calibration_lock(
        p,
        time_scale="MJD_TAI",
        astrometric_offset_mas=18.5,
        photometric_zp_mag=26.12,
        tai_converted_to_utc=True,
        caveats=["Undithered commissioning visit"],
    )
    assert good["status"] == "passed"
    assert good["measured"]["tai_minus_utc_s"] == 37.0
    assert good["measured"]["astrometric_offset_mas"] == 18.5
    assert "Undithered" in good["coverage_limit"]


def test_g5_auto_derivation_requires_paired_controls_and_two_catalogues(tmp_path):
    p = _make_project(tmp_path)
    # Without paired controls, silent empties stay untested
    case.add_checks(p, [
        {"check": "simbad", "about": "target", "status": "no_match", "words": "none", "source": "SIMBAD"},
        {"check": "vsx", "about": "target", "status": "no_match", "words": "none", "source": "VSX"},
    ])
    ev = verify.evaluate_case(p)
    assert ev["gates"]["G5"]["status"] == "untested"

    # With control_passed=True on >=2 independent catalogues, G5 passes
    case.add_checks(p, [
        {"check": "simbad", "about": "target", "status": "no_match", "words": "none", "source": "SIMBAD", "control_passed": True},
        {"check": "vsx", "about": "target", "status": "no_match", "words": "none", "source": "VSX", "control_passed": True},
    ])
    ev2 = verify.evaluate_case(p)
    assert ev2["gates"]["G5"]["status"] == "passed"


def test_corrections_exclusions_egress_cap_and_verification_report(tmp_path):
    p = _make_project(tmp_path)
    verify.record_calibration_lock(p, time_scale="BTJD", astrometric_offset_mas=12.0)
    for gid in ("G2", "G3", "G4", "G5", "G6", "G7", "G8"):
        verify.record_gate(
            p,
            gid,
            "passed",
            f"{gid} passed cleanly",
            measured={"sample_count": 10},
            inferred={"orbit_hint_au": 42.5} if gid == "G2" else {},
            coverage_limit="G < 20" if gid == "G5" else "",
        )
    verify.add_correction(
        p,
        "Downgraded earlier aperiodic claim after 45-episode test",
        previous_claim="Aperiodic",
        updated_claim="Quasi-periodic (~109.2 d)",
        supersedes="Test A6",
        by="Chris",
    )
    verify.add_exclusion(p, "Track-09", "Detector column seam in exposure 4", category="track")
    verify.record_egress(p, "roman-s3", 1_500_000, queries=3)
    verify.set_candidate_cap(p, 25)
    verify.check_candidate_cap(p, 12)

    with pytest.raises(verify.CandidateCapReached):
        verify.check_candidate_cap(p, 26)

    rep = verify.verification_report(p, write_file=True)
    assert rep["ready_for_submission"] is True
    assert rep["counts"] == {"passed": 8, "failed": 0, "untested": 0}
    assert rep["written"] == "reports/verification-report.md"
    md = p.path("reports", "verification-report.md").read_text(encoding="utf-8")
    assert "Candidate, not confirmed" in md
    assert "## Measured quantities" in md
    assert "## Inferred quantities (model-dependent)" in md
    assert "orbit_hint_au" in md
    assert "Track-09" in md
    assert "Downgraded earlier aperiodic claim" in md
    assert "1.50 MB logged" in md
    assert "12 / 25" in md


def test_catalogues_must_check_same_target_and_be_distinct(tmp_path):
    p = _make_project(tmp_path)
    check = dict(check="simbad", status="no_match", control_passed=True, source="SIMBAD", words="none")
    case.add_checks(p, [{**check, "about": a} for a in ("target", "neighbour")])
    assert verify.evaluate_case(p)["gates"]["G5"]["status"] == "untested"
    case.add_checks(p, [{**check, "check": "vsx", "about": "neighbour"}])
    assert verify.evaluate_case(p)["gates"]["G5"]["status"] == "untested"


def test_pixels_require_distinct_products_and_difference_images(tmp_path):
    p = _make_project(tmp_path)
    hit = dict(check="pixels", status="matched", source="SPOC", words="on target",
               exposure_id="sector-1", difference_image=True, about="first")
    def status():
        return verify.evaluate_case(p)["gates"]["G6"]["status"]
    case.add_checks(p, [hit])
    assert status() == "untested"
    case.add_checks(p, [{**hit, "about": "second"}])
    assert status() == "untested"
    second = {**hit, "about": "second", "exposure_id": "sector-2"}
    case.add_checks(p, [{**second, "difference_image": False}])
    assert status() == "untested"
    case.add_checks(p, [second])
    assert status() == "passed"
    case.add_checks(p, [{**second, "status": "no_match"}])
    assert status() == "failed"


def test_records_reflect_report_and_later_evidence(tmp_path):
    p = _make_project(tmp_path)
    checks = [dict(check=c, about="target", status="no_match", source=c, words="none", control_passed=True)
              for c in ("simbad", "vsx")]
    case.add_checks(p, checks)
    verify.verification_report(p)
    def stored():
        return case._read(p.root / "case/verification.json", {})["gates"]
    assert stored() == verify.evaluate_case(p)["gates"]
    assert stored()["G5"]["status"] == "passed"
    verify.record_gate(p, "G2", "failed", "missed")
    case.add_checks(p, [{**checks[0], "status": "matched"}])
    assert stored()["G5"]["status"] == "failed"
    assert stored()["G2"]["status"] == "failed"

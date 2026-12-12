"""Integration tests verifying WAVE_LOOP W1–W7 tools are wired cleanly into the MCP server and agent (WAVE_LOOP W8)."""

from __future__ import annotations

import asyncio
import json

from astrohunter import agent, case, server
from astrohunter.project import Project


EXPECTED_WAVE_TOOLS = {
    "evaluate_verification_gates",
    "record_verification_gate",
    "record_calibration_lock",
    "record_correction",
    "record_exclusion",
    "write_verification_report",
    "check_tess_eb_ijspeert",
    "search_skydex",
    "check_mpc_known",
    "search_tns",
    "search_ned",
    "horizons_ephemeris",
    "run_prior_art_sweep",
    "run_transit_null_controls",
    "estimate_blend_fpp",
    "check_control_star_photometry",
    "roman_visits",
    "roman_list",
    "roman_get",
    "roman_parallax_check",
    "roman_benchmark_1083",
    "propagate_short_arc",
    "ps1_cutout",
    "decam_precovery",
    "gaia_dr4_tap",
    "rubin_broker_search",
    "ztf_hats_query",
    "spherex_spectral_image",
    "neowise_parquet_query",
    "desi_spectrum",
    "lotss_cone",
    "write_ades_psv",
    "write_sarc_packet",
    "write_tns_report",
    "write_skydex_finding",
    "export_findings_table",
}


def test_all_wave_tools_registered_in_mcp_and_agent():
    mcp_names = {t.name for t in asyncio.run(server.mcp.list_tools())}
    missing = EXPECTED_WAVE_TOOLS - mcp_names
    assert not missing, f"Missing MCP tools: {sorted(missing)}"

    agent_names = {s["name"] for s in agent.tool_specs()}
    assert EXPECTED_WAVE_TOOLS.issubset(agent_names)
    # Person-only tools remain hidden from the standalone agent
    for hidden in ("decide_target", "ask_sky_opinion", "run_scorecard"):
        assert hidden not in agent_names


def test_mcp_verification_and_writer_roundtrip(tmp_path):
    p = Project.create(tmp_path / "mcp-rt", "TIC 1504460", "Test MCP roundtrip")
    case.set_target(p, "TIC 1504460", 131.96578, -23.98953, {"TIC": "1504460"}, source="test")

    blocks, is_err = agent.execute_tool("record_calibration_lock", {
        "project": str(p.root),
        "time_scale": "BTJD",
        "astrometric_offset_mas": 10.0,
    })
    assert not is_err
    parsed = json.loads(blocks[0]["text"])
    assert parsed["status"] == "passed"

    blocks2, is_err2 = agent.execute_tool("write_verification_report", {"project": str(p.root)})
    assert not is_err2
    rep = json.loads(blocks2[0]["text"])
    assert rep["written"] == "reports/verification-report.md"
    assert rep["counts"]["passed"] == 1

    blocks3, is_err3 = agent.execute_tool("write_skydex_finding", {"project": str(p.root), "kind": "candidate"})
    assert not is_err3
    sk = json.loads(blocks3[0]["text"])
    assert sk["valid"] is True
    assert sk["transmitted"] is False

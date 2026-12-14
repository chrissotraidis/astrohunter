"""Long-running MCP stdio harness soak, spoiler-guard completeness, agent resilience, and edge-case tests."""

from __future__ import annotations

import json
import os
import shutil
import sys
import time
from pathlib import Path

import pytest

from astrohunter import agent, case, checks, dossier, moretools, null_index, orbits, previews, prior_art, server, skychecks, spoilers, tap
from astrohunter.project import Project

SCRIPTS = Path(__file__).resolve().parent.parent / "scripts"
if str(SCRIPTS) not in sys.path:
    sys.path.insert(0, str(SCRIPTS))
from fake_engine import Talk  # noqa: E402


def _tools_binary() -> str:
    repo = Path(__file__).resolve().parent.parent
    exe = repo / ".venv" / "bin" / "astrohunter-tools"
    if exe.exists():
        return str(exe)
    found = shutil.which("astrohunter-tools")
    assert found, "astrohunter-tools binary not found; run uv sync"
    return found


def test_mcp_stdio_multi_cycle_soak_and_schema_audit(tmp_path):
    """Spawn the real astrohunter-tools MCP server over stdio, audit all 90 tool schemas, run 10 full
    end-to-end offline workflow cycles + fault-injection inputs, and confirm clean shutdown & bounded latency."""
    env = {
        **os.environ,
        "ASTROHUNTER_PROJECTS_HOME": str(tmp_path / "projects"),
        "ASTROHUNTER_GITHUB_HOME": str(tmp_path / "github"),
        "PYTHONUTF8": "1",
    }
    (tmp_path / "projects").mkdir()
    talk = Talk([_tools_binary()], env=env)
    latencies_ms: list[float] = []
    try:
        init = talk.ask(
            "initialize",
            {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "soak-test", "version": "1.0"}},
            wait=30,
            jsonrpc="2.0",
        )
        assert "serverInfo" in init
        talk.send({"jsonrpc": "2.0", "method": "notifications/initialized"})

        listed = talk.ask("tools/list", wait=30, jsonrpc="2.0")["tools"]
        assert len(listed) == 90, f"Expected 90 shared MCP tools, got {len(listed)}"
        for spec in listed:
            assert spec.get("name"), f"Tool missing name: {spec}"
            assert (spec.get("description") or "").strip(), f"Tool {spec['name']} missing description"
            schema = spec.get("inputSchema")
            assert isinstance(schema, dict) and schema.get("type") == "object", f"Tool {spec['name']} invalid schema"

        # 10 rapid end-to-end tool cycles over one persistent MCP stdio connection
        for idx in range(10):
            t0 = time.monotonic()
            sugg = talk.ask("tools/call", {"name": "suggest_two_dip_targets", "arguments": {"count": 2, "check_archives": False, "tics": "25194908,349091983"}}, wait=30, jsonrpc="2.0")
            assert not sugg.get("isError")
            orb = talk.ask(
                "tools/call",
                {
                    "name": "two_dip_orbits",
                    "arguments": {
                        "first_dip_btjd": 1500.0,
                        "second_dip_btjd": 2175.0,
                        "min_period_days": 50.0,
                        "coverage_json": json.dumps([
                            {"sector": 1, "start_btjd": 1490.0, "stop_btjd": 1520.0, "role": "existing"},
                            {"sector": 20, "start_btjd": 1825.0, "stop_btjd": 1850.0, "role": "existing"},
                            {"sector": 65, "start_btjd": 2840.0, "stop_btjd": 2865.0, "role": "later", "has_light_curve": True},
                        ]),
                    },
                },
                wait=30,
                jsonrpc="2.0",
            )
            assert not orb.get("isError")
            plan = talk.ask(
                "tools/call",
                {
                    "name": "sector_test_plan",
                    "arguments": {
                        "first_dip_btjd": 1500.0,
                        "second_dip_btjd": 2175.0,
                        "min_period_days": 50.0,
                        "coverage_json": json.dumps([
                            {"sector": 65, "start_btjd": 2840.0, "stop_btjd": 2865.0, "role": "later", "has_light_curve": True},
                        ]),
                    },
                },
                wait=30,
                jsonrpc="2.0",
            )
            assert not plan.get("isError")
            tl = talk.ask(
                "tools/call",
                {
                    "name": "orbit_timeline",
                    "arguments": {
                        "first_dip_btjd": 1500.0,
                        "second_dip_btjd": 2175.0,
                        "min_period_days": 50.0,
                        "coverage_json": json.dumps([
                            {"sector": 65, "start_btjd": 2840.0, "stop_btjd": 2865.0, "role": "later", "has_light_curve": True},
                        ]),
                    },
                },
                wait=30,
                jsonrpc="2.0",
            )
            assert not tl.get("isError")
            nidx = talk.ask("tools/call", {"name": "local_null_index", "arguments": {"rebuild": idx == 0}}, wait=30, jsonrpc="2.0")
            assert not nidx.get("isError")
            latencies_ms.append((time.monotonic() - t0) * 1000.0)

        # Fault-injection: invalid inputs & huge orbit requests must return structured tool errors, never crash the server
        bad_calls = [
            ("two_dip_orbits", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "min_period_days": 0.0001}),
            ("orbit_timeline", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "coverage_json": '{"not":"a list"}'}),
            ("read_source", {"project": "", "url": "https://mast.stsci.edu/api/v0.1/Download/file/?uri=tess-s0001-s0096-0000000025194908_dvr.pdf"}),
            ("read_source", {"project": "", "url": "https://exofop.ipac.caltech.edu/tess/target.php?id=25194908"}),
        ]
        for tool_name, args in bad_calls:
            resp = talk.ask("tools/call", {"name": tool_name, "arguments": args}, wait=20, jsonrpc="2.0")
            text = "\n".join(c.get("text", "") for c in resp.get("content", []))
            assert resp.get("isError") or "spoiler_guard" in text

        # Verify server is still healthy after fault injection
        ok_after = talk.ask("tools/call", {"name": "local_null_index", "arguments": {"rebuild": False}}, wait=20, jsonrpc="2.0")
        assert not ok_after.get("isError")
        assert max(latencies_ms) < 5000.0, f"Unexpectedly slow MCP cycle: {latencies_ms}"
    finally:
        talk.close()


def test_spoiler_guard_closes_all_pre_reveal_bypasses(tmp_path, monkeypatch):
    """Verify no spoiler period/DV URL leaks via read_source, view_source_page, exofop_target,
    tess_dv_reports, dip_previews, or check_target before reveal."""
    p = Project.create(tmp_path / "tic25194908", "TIC 25194908", "Check spoiler guard completeness")
    case.set_target(p, "TIC 25194908", 63.903, -66.352, {"TIC": "25194908"}, "ICRS", 2000.0, "TIC")

    # 1. ExoFOP detail/words + CTOI redaction even when project=""
    ef_raw = {
        "status": "found",
        "three_state": "matched",
        "detail": "TOI 99.22 (PC): 337.46d period confirmed; 1 follow-up",
        "words": "TOI 99.22 (PC): 337.46d period confirmed",
        "tois": [{"toi": "99.22", "disposition": "PC", "notes": "337.46d period confirmed", "updated": "2026-03-01"}],
        "ctois": [{"ctoi": "TIC 25194908.01", "notes": "ephemeris 337.46 days period", "observer": "hawthorn", "date": "2023-11-24"}],
        "planet_parameters": [{"period_days": "337.46", "epoch_bjd": "2458400.1", "observer": "tan", "date": "2026-03-02"}],
        "entries": [{"kind": "time_series", "observer": "tan", "date": "2026-03-02", "notes": "337.46d period"}],
    }
    monkeypatch.setattr(moretools, "exofop", lambda tic: ef_raw)
    guarded_ef = server.exofop_target("TIC 25194908")
    assert guarded_ef["spoiler_guard"]["status"] == "held"
    assert "337.46" not in guarded_ef["detail"]
    assert "337.46" not in guarded_ef["words"]
    assert "337.46" not in guarded_ef["ctois"][0]["notes"]
    assert guarded_ef["ctois"][0]["spoiler_guard"] == "held"

    # 2. tess_dv_reports without project also holds unknown-sector and multi-sector DV reports
    dv_raw = {
        "status": "found",
        "three_state": "matched",
        "detail": "2 DV reports",
        "total": 2,
        "sectors_searched": ["S1–S96", "unknown sectors"],
        "reports": [
            {"name": "tess-s0001-s0096-0000000025194908_dvr.pdf", "kind": "full report", "pipeline": "SPOC", "sector_start": 1, "sector_end": 96, "url": "https://mast/a.pdf"},
            {"name": "custom_vetting.pdf", "kind": "DV report", "pipeline": "QLP", "sector_start": None, "sector_end": None, "url": "https://mast/b.pdf"},
        ],
    }
    monkeypatch.setattr(moretools, "dv_reports", lambda tic: dv_raw)
    guarded_dv = server.tess_dv_reports("TIC 25194908")
    assert guarded_dv["spoiler_guard"]["held_count"] == 2
    assert all("url" not in r for r in guarded_dv["reports"])

    # 3. read_source (without project AND saved page- file) & view_source_page block spoiler URLs
    dv_url = "https://mast.stsci.edu/api/v0.1/Download/file/?uri=tess-s0001-s0096-0000000025194908_dvr.pdf"
    ef_url = "https://exofop.ipac.caltech.edu/tess/target.php?id=25194908"
    assert server.read_source(url=dv_url)["spoiler_guard"] == "held"
    assert server.read_source(url=ef_url)["spoiler_guard"] == "held"
    saved_dir = p.path("sources", "pages")
    saved_dir.mkdir(parents=True, exist_ok=True)
    (saved_dir / "page-exofop.txt").write_text(f"Address: {ef_url}\n337.46d period secret\n", encoding="utf-8")
    assert server.read_source(str(p.root), "page-exofop.txt")["spoiler_guard"] == "held"
    vp = server.view_source_page(str(p.root), dv_url, 1)
    assert len(vp) == 1 and json.loads(vp[0])["spoiler_guard"] == "held"

    # 4. dip_previews refuses held-back later sectors of a Hawthorn duotransit
    monkeypatch.setattr(
        previews.archives,
        "find_target",
        lambda q: {"status": "found", "target": {"name": "TIC 25194908", "ra_deg": 63.903, "dec_deg": -66.352, "ids": {"TIC": "25194908"}}},
    )
    with pytest.raises(ValueError, match="held-back later sectors"):
        previews.dip_previews("25194908", sectors=[65], dip_times_btjd=[3080.0])

    # 5. check_target holds TOI periods pre-reveal
    monkeypatch.setattr(skychecks, "simbad", lambda *a, **k: {"check": "simbad", "status": "no_match", "words": "none", "source": "SIMBAD"})
    monkeypatch.setattr(skychecks, "variable_stars", lambda *a, **k: {"check": "vsx", "status": "no_match", "words": "none", "source": "VSX"})
    monkeypatch.setattr(skychecks, "literature", lambda *a, **k: {"check": "arxiv", "status": "no_match", "words": "none", "source": "arXiv"})
    monkeypatch.setattr(skychecks, "tess_eclipsing_binaries", lambda *a, **k: {"check": "tess_eb", "status": "no_match", "words": "none", "source": "Prsa"})
    monkeypatch.setattr(
        skychecks,
        "tess_objects_of_interest",
        lambda tic: {
            "check": "toi",
            "status": "matched",
            "words": "TOI-99.22 (PC, 337.46 d)",
            "source": "NASA Exoplanet Archive",
            "rows": [{"tid": 25194908, "toi": 99.22, "tfopwg_disp": "PC", "pl_orbper": 337.46}],
        },
    )
    chk = server.check_target(str(p.root))
    toi_row = next(c for c in chk["checks"] if c["check"] == "toi")
    assert "337.46" not in toi_row["words"]
    assert "held until reveal" in toi_row["words"]


def test_agent_resilience_helpers():
    """Verify agent argument validation, truncation budget, and compact untrusted-data detection."""
    parsed, err = agent._parse_tool_args('{"tic": "25194908"}')
    assert parsed == {"tic": "25194908"} and err is None
    bad, err = agent._parse_tool_args("{not valid json")
    assert bad is None and "Invalid JSON" in (err or "")
    bad2, err2 = agent._parse_tool_args("[1, 2, 3]")
    assert bad2 is None and "JSON object" in (err2 or "")

    big = "A" * 80_000
    clipped = agent._truncate_text(big, limit=2000)
    assert len(clipped) < 2200 and "truncated" in clipped
    assert agent._UNTRUSTED_RE.search('{"untrusted":true}')
    assert agent._UNTRUSTED_RE.search('{"untrusted": true}')


def test_edge_case_hardening_in_dossier_tap_orbits_prior_art_and_null_index(tmp_path, monkeypatch):
    """Regression checks for paper matching, TAP edge cases, orbit caps, MPC carry, and cached null index."""
    # Paper identifier matcher rejects bare 1-2 char tokens ("a", "12")
    assert not dossier._paper_mentions_target("a paper from 12 authors", ["Alpha Cen A", "WASP 12"])
    assert dossier._paper_mentions_target("Observations of TIC 25194908 in Sector 28", ["TIC 25194908"])
    assert dossier._paper_mentions_target("Star 25194908 shows two dips", ["TIC 25194908"])

    # TAP empty TABLEDATA returns [] instead of raising KeyError
    class _FakeResp:
        def json(self):
            return {
                "VOTABLE": {
                    "RESOURCE_ARRAY": [{
                        "INFO_ARRAY": [{"<xmlattr>": {"name": "QUERY_STATUS", "value": "OK"}}],
                        "TABLE": {"FIELD_ARRAY": [{"<xmlattr>": {"name": "ra"}}], "DATA": {}},
                    }]
                }
            }
    assert tap.rows(_FakeResp(), "ra") == []

    # Orbit evaluation rejects non-positive min_period_days and >10,000 orbits
    with pytest.raises(ValueError, match="at least 0.1"):
        orbits.evaluate_orbits(1500.0, 2175.0, min_period_days=0.0)
    with pytest.raises(ValueError, match="Too many candidate orbits"):
        orbits.evaluate_orbits(1500.0, 3500.0, min_period_days=0.1)

    # MPChecker sexagesimal carry (59.999s -> next minute, never 60.00) and requires <pre>
    captured = {}
    class _FakeMPCResp:
        status_code = 200
        text = "<html><body>Error without pre block</body></html>"
    class _FakeMPCClient:
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def post(self, url, data=None):
            captured.update(data or {})
            return _FakeMPCResp()
    monkeypatch.setattr(prior_art, "_client", lambda timeout=30.0: _FakeMPCClient())
    mpc_out = prior_art.mpc_known(ra=15.0 - 1e-6, dec=1.0 - 1e-6, mjd=60000.0)
    assert "60.00" not in captured["ra"] and "60.0" not in captured["decl"]
    assert mpc_out["status"] == "could_not_check"

    # Local null index reads cached file without rescanning when rebuild=False
    proj_root = tmp_path / "projects"
    proj_root.mkdir()
    built = null_index.rebuild_local_index(proj_root, write_file=True)
    assert (proj_root / null_index.INDEX_FILENAME).exists()
    monkeypatch.setattr(null_index, "rebuild_local_index", lambda *a, **k: (_ for _ in ()).throw(AssertionError("should use cache")))
    cached = null_index.read_local_index(proj_root)
    assert cached["local_only"] is True and cached["updated"] == built["updated"]

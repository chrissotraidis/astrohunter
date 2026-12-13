"""Extensive 5-stage testing and soak loop for AstroHunter's desktop harnesses and MCP tool server.

Usage:
    uv run python scripts/harness_soak.py --quick       # Fast full-stack soak (~60-90s)
    uv run python scripts/harness_soak.py --standard    # Standard extensive soak (~2-4m)
    uv run python scripts/harness_soak.py --long        # Extended multi-round stress & memory trend (~5-10m)
    uv run python scripts/harness_soak.py --quick --live  # Also run live archive checks (Stage 5)

See docs/testing-harness-loop.md for stage definitions and exit criteria.
"""

from __future__ import annotations

import argparse
import json
import os
import resource
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO / "scripts"))
from fake_engine import Talk  # noqa: E402

PROFILES = {
    "quick": {"mcp_cycles": 15, "fake_engine_turns": 4, "scroll_runs": 2, "soak_runs": 1},
    "standard": {"mcp_cycles": 40, "fake_engine_turns": 10, "scroll_runs": 3, "soak_runs": 2},
    "long": {"mcp_cycles": 100, "fake_engine_turns": 20, "scroll_runs": 5, "soak_runs": 3},
}


def _tools_binary() -> str:
    exe = REPO / ".venv" / "bin" / "astrohunter-tools"
    if exe.exists():
        return str(exe)
    found = shutil.which("astrohunter-tools")
    if not found:
        raise RuntimeError("astrohunter-tools not found; run `uv sync`")
    return found


def _pid_rss_kb(pid: int) -> int:
    try:
        out = subprocess.check_output(["ps", "-o", "rss=", "-p", str(pid)], text=True, timeout=5).strip()
        return int(out) if out.isdigit() else 0
    except Exception:
        return 0


def _run_cmd(name: str, cmd: list[str], *, cwd: Path = REPO, timeout: int = 300) -> dict:
    t0 = time.monotonic()
    r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, timeout=timeout)
    elapsed = round(time.monotonic() - t0, 2)
    tail = "\n".join((r.stdout + "\n" + r.stderr).strip().splitlines()[-12:])
    return {
        "name": name,
        "ok": r.returncode == 0,
        "exit_code": r.returncode,
        "elapsed_s": elapsed,
        "tail": tail,
    }


def stage1_static_and_parity() -> dict:
    t0 = time.monotonic()
    checks = [
        _run_cmd("human_authors", ["sh", "scripts/check_human_authors.sh"]),
        _run_cmd("parity_spacing_docs", ["uv", "run", "pytest", "tests/test_fake_engine.py", "tests/test_app_spacing.py", "tests/test_docs_links.py", "-q"]),
    ]
    return {
        "stage": "Stage 1 — Static, Parity & Authorship",
        "ok": all(c["ok"] for c in checks),
        "elapsed_s": round(time.monotonic() - t0, 2),
        "checks": checks,
    }


def stage2_python_and_mcp_soak(cycles: int) -> dict:
    t0 = time.monotonic()
    unit = _run_cmd("pytest_offline", ["uv", "run", "pytest", "-q"])
    soak_ok = True
    soak_detail: dict = {}
    with tempfile.TemporaryDirectory(prefix="ah-mcp-soak-") as td:
        tmp = Path(td)
        (tmp / "projects").mkdir()
        env = {
            **os.environ,
            "ASTROHUNTER_PROJECTS_HOME": str(tmp / "projects"),
            "ASTROHUNTER_GITHUB_HOME": str(tmp / "github"),
            "PYTHONUTF8": "1",
        }
        talk = Talk([_tools_binary()], env=env)
        pid = talk.p.pid
        latencies: list[float] = []
        rss_samples: list[int] = []
        try:
            talk.ask("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "soak", "version": "1"}}, wait=30, jsonrpc="2.0")
            talk.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
            tools = talk.ask("tools/list", wait=30, jsonrpc="2.0")["tools"]
            rss_start = _pid_rss_kb(pid)
            rss_samples.append(rss_start)

            cov_json = json.dumps([
                {"sector": 1, "start_btjd": 1490.0, "stop_btjd": 1520.0, "role": "existing"},
                {"sector": 20, "start_btjd": 1825.0, "stop_btjd": 1850.0, "role": "existing"},
                {"sector": 65, "start_btjd": 2840.0, "stop_btjd": 2865.0, "role": "later", "has_light_curve": True},
            ])
            for i in range(cycles):
                c0 = time.monotonic()
                for name, args in [
                    ("suggest_two_dip_targets", {"count": 3, "check_archives": False, "tics": "25194908,349091983"}),
                    ("two_dip_orbits", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "min_period_days": 30.0, "coverage_json": cov_json}),
                    ("sector_test_plan", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "min_period_days": 30.0, "coverage_json": cov_json}),
                    ("orbit_timeline", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "min_period_days": 30.0, "coverage_json": cov_json}),
                    ("local_null_index", {"rebuild": i == 0}),
                ]:
                    res = talk.ask("tools/call", {"name": name, "arguments": args}, wait=30, jsonrpc="2.0")
                    if res.get("isError"):
                        raise RuntimeError(f"Cycle {i} tool {name} failed: {res}")
                latencies.append((time.monotonic() - c0) * 1000.0)
                if (i + 1) % max(1, cycles // 5) == 0:
                    rss_samples.append(_pid_rss_kb(pid))

            # Fault injection: malformed/spoiler/OOM calls must be handled without killing server
            for name, args in [
                ("two_dip_orbits", {"first_dip_btjd": 1500.0, "second_dip_btjd": 2175.0, "min_period_days": 0.0001}),
                ("read_source", {"url": "https://exofop.ipac.caltech.edu/tess/target.php?id=25194908"}),
            ]:
                talk.ask("tools/call", {"name": name, "arguments": args}, wait=20, jsonrpc="2.0")

            rss_end = _pid_rss_kb(pid)
            rss_samples.append(rss_end)
            rss_delta_mb = round((rss_end - rss_start) / 1024.0, 2)
            latencies_sorted = sorted(latencies)
            p50 = round(latencies_sorted[len(latencies_sorted) // 2], 1)
            p95 = round(latencies_sorted[min(len(latencies_sorted) - 1, int(len(latencies_sorted) * 0.95))], 1)
            soak_ok = len(tools) == 90 and rss_delta_mb < 80.0
            soak_detail = {
                "tools_listed": len(tools),
                "cycles": cycles,
                "calls_total": cycles * 5 + 2,
                "cycle_p50_ms": p50,
                "cycle_p95_ms": p95,
                "rss_start_mb": round(rss_start / 1024.0, 1),
                "rss_end_mb": round(rss_end / 1024.0, 1),
                "rss_delta_mb": rss_delta_mb,
            }
        except Exception as exc:
            soak_ok = False
            soak_detail = {"error": str(exc)}
        finally:
            talk.close()
            time.sleep(0.1)
            still_alive = talk.p.poll() is None
            if still_alive:
                soak_ok = False
                soak_detail["orphan_process"] = True

    return {
        "stage": "Stage 2 — Python Suite & MCP Stdio Soak",
        "ok": unit["ok"] and soak_ok,
        "elapsed_s": round(time.monotonic() - t0, 2),
        "pytest": unit,
        "mcp_soak": soak_detail,
    }


def stage3_fake_engine_soak(turns: int) -> dict:
    t0 = time.monotonic()
    ok = True
    detail: dict = {}
    with tempfile.TemporaryDirectory(prefix="ah-fake-engine-soak-") as td:
        tmp = Path(td)
        projects = tmp / "projects"
        codex_home = tmp / "codex"
        work = tmp / "general"
        for d in (projects, codex_home, work):
            d.mkdir(parents=True, exist_ok=True)
        cmd = [
            sys.executable,
            str(REPO / "scripts" / "fake_engine.py"),
            "app-server",
            "-c", f'mcp_servers.astrohunter.command="{_tools_binary()}"',
            "-c", "mcp_servers.astrohunter.args=[]",
            "-c", f'mcp_servers.astrohunter.env={{ASTROHUNTER_PROJECTS_HOME="{projects}",PYTHONUTF8="1"}}',
        ]
        env = {**os.environ, "CODEX_HOME": str(codex_home), "ASTROHUNTER_FAKE_PAUSE": "0.001"}
        talk = Talk(cmd, env=env)
        try:
            talk.ask("initialize", {"clientInfo": {"name": "soak", "version": "1"}, "capabilities": {"experimentalApi": True}}, wait=20)
            talk.send({"method": "initialized"})
            svc = talk.ask("thread/start", {"cwd": str(work), "ephemeral": True, "approvalPolicy": "never"}, wait=20)
            svc_id = svc["thread"]["id"]
            listed = talk.ask("mcpServerStatus/list", wait=30)
            tool_count = len((listed["data"][0].get("tools") or {}))

            completed_turns = 0
            tool_calls = 0
            for i in range(turns):
                started = talk.ask("thread/start", {"cwd": str(work), "approvalPolicy": "never", "sandbox": "workspace-write"}, wait=20)
                tid = started["thread"]["id"]
                talk.ask("thread/goal/set", {"threadId": tid, "objective": f"Soak goal {i}", "status": "active"}, wait=20)
                t_start = talk.ask("turn/start", {"threadId": tid, "input": [{"type": "text", "text": f"Check TIC 1504460 turn {i}"}]}, wait=20)
                turn_id = t_start["turn"]["id"]
                if i % 4 == 3:
                    talk.ask("turn/interrupt", {"threadId": tid, "turnId": turn_id}, wait=20)
                done = talk.until(lambda m: m.get("method") == "turn/completed" and m.get("params", {}).get("threadId") == tid, wait=30)
                if not done:
                    raise RuntimeError(f"Turn {i} did not emit turn/completed")
                completed_turns += 1

                # Direct MCP bridge call through fake_engine
                out = talk.ask("mcpServer/tool/call", {
                    "threadId": svc_id,
                    "server": "astrohunter",
                    "tool": "local_null_index",
                    "arguments": {"rebuild": False},
                }, wait=30)
                if out.get("isError"):
                    raise RuntimeError(f"mcpServer/tool/call failed on turn {i}: {out}")
                tool_calls += 1

                # Fork + rollback stress
                forked = talk.ask("thread/fork", {"threadId": tid}, wait=20)
                talk.ask("thread/rollback", {"threadId": forked["thread"]["id"], "numTurns": 1}, wait=20)

            store_file = codex_home / "fake-threads.json"
            stored = json.loads(store_file.read_text(encoding="utf-8"))
            detail = {
                "tools_connected": tool_count,
                "turns_completed": completed_turns,
                "direct_tool_calls": tool_calls,
                "stored_threads": len(stored),
            }
            ok = tool_count == 90 and completed_turns == turns and tool_calls == turns
        except Exception as exc:
            ok = False
            detail = {"error": str(exc)}
        finally:
            talk.close()

    return {
        "stage": "Stage 3 — Fake Codex Engine End-to-End Soak",
        "ok": ok,
        "elapsed_s": round(time.monotonic() - t0, 2),
        "detail": detail,
    }


def stage4_swift_harness_soak(scroll_runs: int, soak_runs: int) -> dict:
    t0 = time.monotonic()
    checks = [_run_cmd("swift_test_full", ["swift", "test", "--package-path", "app"], timeout=240)]
    for i in range(1, soak_runs + 1):
        checks.append(_run_cmd(f"swift_harness_soak_run_{i}", ["swift", "test", "--package-path", "app", "--filter", "HarnessSoakTests"], timeout=120))
    for i in range(1, scroll_runs + 1):
        checks.append(_run_cmd(f"swift_scroll_run_{i}", ["swift", "test", "--package-path", "app", "--filter", "ChatScrollTests"], timeout=120))
    return {
        "stage": "Stage 4 — Swift Harness & Scroll Soak",
        "ok": all(c["ok"] for c in checks),
        "elapsed_s": round(time.monotonic() - t0, 2),
        "checks": checks,
    }


def stage5_live_archives() -> dict:
    t0 = time.monotonic()
    checks = [
        _run_cmd("pytest_live", ["uv", "run", "pytest", "-m", "live", "-q"], timeout=420),
    ]
    from astrohunter import status
    probe = status.check_archive_status()
    return {
        "stage": "Stage 5 — Live Archive Verification",
        "ok": all(c["ok"] for c in checks) and probe["online_count"] >= probe["total"] - 2,
        "elapsed_s": round(time.monotonic() - t0, 2),
        "checks": checks,
        "archive_status": {
            "online": probe["online_count"],
            "total": probe["total"],
            "unreachable": probe["unreachable"],
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="AstroHunter extensive harness & MCP soak testing loop.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--quick", action="store_true", help="Fast full-stack soak")
    mode.add_argument("--standard", action="store_true", help="Standard extensive soak (default)")
    mode.add_argument("--long", action="store_true", help="Extended multi-round stress & memory soak")
    parser.add_argument("--live", action="store_true", help="Include Stage 5 live archive verification")
    parser.add_argument("--report", help="Optional path to write JSON telemetry report")
    args = parser.parse_args()

    profile_name = "quick" if args.quick else ("long" if args.long else "standard")
    cfg = PROFILES[profile_name]
    print(f"=== AstroHunter Extensive Testing Loop ({profile_name}) ===", flush=True)

    started = time.monotonic()
    stages = [
        stage1_static_and_parity(),
        stage2_python_and_mcp_soak(cfg["mcp_cycles"]),
        stage3_fake_engine_soak(cfg["fake_engine_turns"]),
        stage4_swift_harness_soak(cfg["scroll_runs"], cfg["soak_runs"]),
    ]
    if args.live:
        stages.append(stage5_live_archives())

    total_s = round(time.monotonic() - started, 2)
    all_ok = all(s["ok"] for s in stages)
    print(f"\n=== Summary ({profile_name}, {total_s:.1f}s) ===")
    for s in stages:
        mark = "PASS" if s["ok"] else "FAIL"
        print(f"[{mark}] {s['stage']} ({s.get('elapsed_s', '-')}s)")
        if "mcp_soak" in s:
            m = s["mcp_soak"]
            print(f"       MCP soak: {m}")
        if "detail" in s:
            print(f"       Fake engine: {s['detail']}")
        if "archive_status" in s:
            print(f"       Archives: {s['archive_status']}")
        if not s["ok"]:
            for c in s.get("checks", []):
                if not c["ok"]:
                    print(f"       FAILED {c['name']} (exit {c['exit_code']}):\n{c['tail']}")

    report = {
        "profile": profile_name,
        "ok": all_ok,
        "elapsed_s": total_s,
        "max_rss_kb": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
        "stages": stages,
    }
    if args.report:
        Path(args.report).write_text(json.dumps(report, indent=2), encoding="utf-8")
        print(f"Report written to {args.report}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())

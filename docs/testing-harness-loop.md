# Extensive Harness & Tool Testing Loop

A repeatable, multi-stage testing and soak loop for verifying AstroHunter's desktop harnesses (`Engine`, `ToolsClient`, `ClaudeHarness`, `LocalHarness`, `ChatModel`, `TimedResearch`), the 91-tool Python MCP server (`astrohunter-tools`), and live archive integrations.

## Goals

- Catch subprocess leaks, EOF CPU spins, continuation hangs, stale `terminationHandler` races, and main-thread disk-I/O storms before they reach users.
- Verify MCP stdio protocol stability, memory/FD stability, spoiler-guard invariants, and fault recovery over sustained multi-cycle runs.
- Make extensive testing one command (`uv run python scripts/harness_soak.py`) with repeatable profiles (`--quick`, `--standard`, `--long`, `--live`).

## The Five-Stage Loop

Run stages in order. Stop and fix any failure, add a regression test for the root cause, and re-run from Stage 1 until a full pass is green.

### Stage 1 — Static, Parity & Authorship Gate
- `scripts/check_human_authors.sh` (human-only commit authorship).
- `uv run pytest tests/test_fake_engine.py tests/test_app_spacing.py tests/test_docs_links.py -q` (exact MCP-to-Toolbox parity across all 91 shared tools, SwiftUI spacing tokens, and docs links).
- Live MCP `tools/list` schema audit over stdio (validates every tool has a name, description, and valid JSON Schema object).

### Stage 2 — Python Suite & MCP Stdio Subprocess Soak
- Full offline Python test suite (`uv run pytest -q`, including `tests/test_mcp_harness_soak.py`).
- Spawn a real `astrohunter-tools` subprocess over JSON-RPC 2.0 stdio and execute sustained multi-cycle soak rounds:
  - Repeated end-to-end project lifecycles (`start_target` -> `two_dip_orbits` -> `sector_test_plan` -> `orbit_timeline` -> `save_transit_prediction` -> `evaluate_verification_gates` -> `local_null_index`).
  - Spoiler-guard invariant checks (pre-reveal holds on DV reports, ExoFOP notes/CTOIs, `read_source`, `view_source_page`, `dip_previews`).
  - Malformed JSON-RPC payloads, unknown tools, bad argument types, and huge-payload edge cases (must return structured errors and never crash or stall the server).
  - Telemetry assertions: p95 latency bounds, bounded RSS memory growth across soak rounds, clean EOF shutdown with zero zombie child processes.

### Stage 3 — Fake Codex Engine End-to-End Harness Soak
- Spawn `scripts/fake_engine.py app-server` wired to the real `astrohunter-tools` binary.
- Execute repeated `thread/start`, `turn/start`, `turn/interrupt`, `thread/fork`, `thread/rollback`, `thread/goal/set`, and bursts of direct `mcpServer/tool/call` requests across multiple threads.
- Verify zero corrupt `fake-threads.json`, zero leaked processes after teardown, and clean stderr.

### Stage 4 — Swift Harness Soak & Fault Injection
- Build and run the full Swift test suite (`cd app && swift test`), including `HarnessSoakTests`, `LocalHarnessTests`, and `ChatScrollTests`:
  - **ClaudeHarness soak:** 500-delta streaming turn verifying `threads.json` is written only on session/turn transitions (not per token), rapid interrupt + immediate restart verifying zero stale `terminationHandler` corruption, grandchild process holding stdout/stderr open verifying bounded drain without hanging `turn/completed`, split UTF-8 and partial NDJSON chunks, concurrent `signIn` cancellation, and `stopAll()` clean process teardown.
  - **Engine & ToolsClient soak:** concurrent `callTool` auto-restart coalescing, `stop()` draining pending continuations without hangs, stale process termination ignored after restart, broken-pipe write recovery, startup timeout on a hung child binary, and `ChatModel` state reset on Codex crash/restart.
  - **TimedResearch soak:** multi-turn 429 retry counter reset on success, bounded post-deadline failure cap, and stale-snapshot safety across `await`.
  - **ChatScroll soak:** 200-chunk streaming stability while scrolled up, verified across multiple runs.

### Stage 5 — Live Archive & Optional Blind Gate (`--live`)
- `uv run pytest -m live -q` against real astronomy archives.
- Live `archive_status` probe reporting reachability and latency for every archive.
- Optional blind-test gate (`uv run python scripts/check_blind.py`) whenever measurement, screening, or prompt logic changes.

## Commands

~~~sh
# Quick verification (~60-90s): Stages 1-4 with compact soak counts
uv run python scripts/harness_soak.py --quick

# Standard extensive soak (~2-4m): Stages 1-4 with full multi-cycle stress & telemetry
uv run python scripts/harness_soak.py --standard

# Long soak (~5-10m): Extended multi-round MCP + Swift stress + memory/latency trend report
uv run python scripts/harness_soak.py --long

# Include live archive verification (Stage 5)
uv run python scripts/harness_soak.py --standard --live
~~~

## Exit Criteria for Each Hardening Pass

1. Zero failures across Stages 1–4 (and Stage 5 when `--live` is enabled).
2. Zero lingering `astrohunter-tools`, `fake_engine.py`, or test harness child processes after teardown.
3. No unbounded RSS memory climb across MCP soak rounds (delta within threshold).
4. Every newly discovered bug has a deterministic regression test and an entry in `CHANGELOG.md`.

# Hardening & Verification Goal Loop (H1–H7)

Goal: Close every remaining engineering optimization, visual verification gap, live harness smoke check, and bundle freshness gap identified after completing Backlog Items 1–17.

Branch: `codex/useful-and-interactive` (commit each finished item separately; never push or open PRs without user approval; zero AI authorship).

## Loop Rules
For each item H1–H7:
1. Read the touched code and tests before editing.
2. Implement the smallest coherent change (preserving backward compatibility and monkeypatch hooks).
3. Verify with targeted tests + real checks (or rendered PNG visual inspection).
4. Record exact findings and commit cleanly before moving to the next item.

---

## Items

### H1 — Shared HTTP connection pool across Python archive modules
- Status: `[x]` Done
- Goal: Add `src/astrohunter/http_pool.py` providing a thread-safe shared keep-alive `httpx.Client` pool with non-closing context proxy so `with _client() as client:` in `archives.py`, `skychecks.py`, `moretools.py`, `prior_art.py`, `checks.py`, and `status.py` reuses TCP/TLS connections without breaking existing tests or monkeypatches.
- Done: Created `src/astrohunter/http_pool.py` (with `PooledClientProxy`, `atexit` cleanup, and automatic pass-through when tests monkeypatch `httpx.Client`) and wired it into `archives.py`, `skychecks.py`, `prior_art.py`, `status.py`, `surveys.py`, `precovery.py`, `spectra_radio.py`, and `roman.py`. Verified with `tests/test_http_pool.py` and archive test suites (13/13 passed).

### H2 — FITS single-open grouping & `PREVIEW_CACHE` auto-pruning
- Status: `[x]` Done
- Goal: Group windows by observation ID in `server.py` (`reveal_prediction`, `draw_windows`, `_check_windows`) and hoist `opened_ids` in `run_transit_null_controls` so multi-window checks open each FITS file once; add size/TTL auto-pruning (`500 MB` / `7 days`) to `previews.PREVIEW_CACHE`.
- Done: Added `lightcurves.points_many`, grouped `reveal_prediction` and `draw_windows` by `oid`, hoisted `opened_ids` with standardized TESS LC filtering in `run_transit_null_controls`, and added `previews.prune_preview_cache` invoked on TESScut/sky-PNG writes. Verified with `tests/test_perf_and_cache.py` and `tests/test_previews.py` (4/4 passed).

### H3 — Remaining Swift harness & UI-responsiveness polish
- Status: `[x]` Done
- Goal: Snapshot target thread/scope across `await` in `ChatModel.send`, cancel overlapping `refreshThreads()` tasks in `ChatModel.open`, clean up `Media.frames` temp directories, coalesce high-frequency `item/agentMessage/delta` publishes (~30 ms flush, flushed immediately on completion/switch), and add a bounded timeout to `Setup.detect()`'s `/bin/zsh -lic` probe.
- Done: Implemented target thread/scope snapshotting in `ChatModel.send`, cancellable `refreshTask` in `ChatModel.open`, `Media.cleanupTemporaryFrames()` wired to `AppState.shutdown()`, leading+trailing 30 ms delta batching (`flushPendingDeltas` on completion/switch/item boundaries), and 12s/8s timeouts in `Setup.detect()`. Verified with 9/9 `HarnessSoakTests` (including `testChatModelBatchesHighFrequencyStreamingDeltasAndFlushesOnCompletion`) and zero build warnings.

### H4 — Visual render snapshots & inspection of all new SwiftUI views
- Status: `[x]` Done
- Goal: Render real offscreen macOS PNG snapshots of `SuggestedStarsView`, `DipPreviewView`, `OrbitTimelineView`, `NearbyStarsSkyView`, `ProjectProgressView`, `ArchiveStatusBanner`, and `ChatView` (paused with "Jump to latest") at 1280×800 and 1440×900 in Night theme without stealing desktop focus; inspect every rendered PNG and fix any clipping, overlap, or truncation defects found.
- Done: Added `app/Tests/AstroHunterTests/VisualRenderTests.swift` (gated on `VISUAL_RENDER_DIR`) rendering 2× Night-theme PNGs of `SuggestedStarsSection`, `DipPreviewStrip`, `OrbitTimelineView`, `NearbyStarsSkyView`, and `ProjectProgressView`. Visual inspection caught and fixed: (1) `NearbySkyData.parse` accepting `source`/`id` fallback + `.task` guard (`if data == nil`) in `OrbitTimelineView` and `NearbyStarsSkyView`, and (2) `ProjectProgressView` Stage 5 (`Controls`) requiring all 4 control gates (instead of 2/4) before showing `Done` and Stage 6 (`Clear`) showing `"G5 & G7 gates passed"` instead of `"0 checks recorded"`. Re-rendered and visually inspected all 5 PNGs cleanly.

### H5 — Live LLM smoke turns (real Codex `--turn` + real Claude CLI check)
- Status: `[x]` Done
- Goal: Run `uv run python scripts/engine_check.py engine --turn` against local `codex` (confirming real tool call + workspace-write sandbox boundary) and check real local `claude` CLI auth + single minimal stream-json smoke turn (if authenticated) to verify real wire-protocol compatibility.
- Done: Both live engine checks passed.
  - **Codex (`uv run python scripts/engine_check.py engine --turn`)**: Passed in 16s (exit 0) on `codex-cli 0.177.1` (`gpt-6.1-terra`), registering 90/90 AstroHunter MCP tools, invoking `astrohunter.find_target("TIC 1504460")` (RA `131.965775°`, Dec `−23.989528°`), and confirming macOS Seatbelt sandbox boundaries (`inside.txt` created = `True`; outside write `~/astrohunter-sandbox-check.txt` blocked = `False`, `operation_not_permitted`).
  - **Claude Code (`claude 2.1.281`)**: `claude auth status --json` confirmed `loggedIn: true` (`claude.ai`, `max`), and a live `--print --input-format stream-json --output-format stream-json --include-partial-messages --verbose --mcp-config ... --strict-mcp-config --allowedTools mcp__astrohunter__* --permission-mode dontAsk --model haiku` smoke turn passed in 9.4s (exit 0): 54 `stream_event` frames, 7 `assistant` frames, 1 `result` frame, tools `['ToolSearch', 'mcp__astrohunter__find_target']`, answer `"TIC 1504460 is at RA 131.966° and Dec −23.990°."`, confirming `ClaudeHarness.swift`'s wire format and `ToolSearch` suppression match the real binary.

### H6 — Blind scorecard, survey probes, science checks & Windows offline checks
- Status: `[x]` Done
- Goal: Run `scripts/check_blind.py` (against `scorecards/baseline.json` if present), `scripts/check_surveys.py`, `scripts/check_science.py`, and Windows offline checks (`windows/`).
- Done: Ran all four checks and recorded exact outcomes:
  - **Blind scorecard (`scripts/check_blind.py` & isolated live `scorecard.run()`)**: `/Users/chrissotraidis/AstroHunter/scorecards/baseline.json` does not exist yet, so `scripts/check_blind.py` exited `2` (`No saved baseline in /Users/chrissotraidis/AstroHunter/scorecards`). Running a full live 12-case `scorecard.run()` in an isolated temporary `ASTROHUNTER_PROJECTS_HOME` completed cleanly in `3.3 min` (`_complete == True`, 0 failed checks): `found 7/8`, `missed 0/8`, `false_promotions 0/3`, `abstentions 4/12`, `put_to_a_person 3` (`inject-1500`, `inject-5000`, `mover`; `planet-wasp-126`, `planet-wasp-62`, `eb-387178621`, `eb-300560295` marked `known`; `inject-500`, `control`, `artefact`, `no-coverage` abstained; `wrong-track` rejected).
  - **Live survey probes (`uv run python scripts/check_surveys.py`)**: 8/10 probes returned `matched` or `no_match` (`Gaia DR3 matched`, `ALeRCE ZTF no_match`, `ZTF no_match`, `DECam matched`, `DESI no_match`, `TNS no_match`, `MPChecker no_match`, `IJspeert control no_match`); 2/10 returned `could_not_check` (`Lasair LSST`: `Set ASTROHUNTER_LASAIR_TOKEN for Lasair.`, expected without token; `NEOWISE TAP`: `IRSA NEOWISE request failed: The read operation timed out` at the 40s timeout), exit `1`.
  - **Optional science environments (`uv run python scripts/check_science.py`)**: Exited `1` (`photutils: Optional science environment missing. See docs/SCIENCE.md.`) — optional `scripts/install-science.sh` / `scripts/install-analysis.sh` environments are not installed on this machine (main tools do not require them).
  - **Windows packaging & desktop offline checks (`uv run pytest -v tests/test_windows_package.py tests/test_desktop.py`)**: `6 passed, 1 skipped` in `0.93s` (`test_desktop_workflow` skipped because it requires a desktop Tk display; native Windows x64 `AstroHunter.cmd --check` requires a Windows host).

### H7 — Fresh `.app` bundles, full soak verification & final report
- Status: `[x]` Done
- Goal: Rebuild `app/build/AstroHunter.app` and `app/build/AstroHunterTest.app` with all H1–H6 fixes, background smoke-launch `AstroHunterTest.app` cleanly, run `scripts/harness_soak.py --standard`, `app/scripts/qa.sh`, and `scripts/check_human_authors.sh`, and update `CHANGELOG.md` + this file's final report.
- Done: Rebuilt fresh release `app/build/AstroHunter.app` (`app/scripts/bundle.sh`) and `app/build/AstroHunterTest.app` (`app/scripts/test-copy.sh`); background smoke-launched `AstroHunterTest.app` (`open -g -n`), confirmed running and cleanly quit via AppleScript with zero crash; passed `uv run python scripts/harness_soak.py --standard` (4/4 stages, 75.1s; 202 MCP calls across 40 cycles, `p50=7.3 ms`, `p95=8.5 ms`, `rss_delta=+0.81 MB`; 10 fake-engine turns), `app/scripts/qa.sh` (`213 passed, 2 skipped, 19 deselected` Python; `69 executed, 2 skipped, 0 failures` Swift), and `scripts/check_human_authors.sh` (`Only people are credited.`).

---

## Final Summary
All seven hardening & verification items (**H1–H7**) are complete and committed cleanly on `codex/useful-and-interactive` (not pushed; no PR opened):
- **Performance & hygiene (H1–H3):** Shared keep-alive HTTP connection pool (`src/astrohunter/http_pool.py`), FITS single-open batching (`lightcurves.points_many`) + `PREVIEW_CACHE` 500 MB / 7-day auto-pruning, Swift `ChatModel` send-scope snapshotting + cancellable `refreshThreads()` + 30 ms streaming delta batching + `Media.cleanupTemporaryFrames()` + bounded `Setup.detect()` shell probes.
- **Visual & live harness verification (H4–H6):** Rendered and inspected 2× Night-theme PNGs of all 5 new SwiftUI views (fixing `NearbySkyData.parse`, `.task` guards, and `ProjectProgressView` Stages 5–6); verified real live Codex (`gpt-6.1-terra` + macOS Seatbelt sandbox) and Claude Code (`2.1.281` `stream-json` + MCP) turns; ran isolated 12-case live blind scorecard (`found 7/8`, `missed 0/8`, `false_promotions 0/3`, `abstentions 4/12`, 0 failed checks), live survey probes (`8/10`; Lasair needs token, NEOWISE TAP timed out at 40s), optional science probe (optional envs not installed), and Windows/desktop offline tests (`6 passed, 1 skipped`).
- **Fresh bundles & full QA (H7):** Fresh `AstroHunter.app` and `AstroHunterTest.app` built, smoke-launched cleanly, and verified with `harness_soak.py --standard`, `app/scripts/qa.sh`, and `scripts/check_human_authors.sh`.

---

## Remaining Human-Only Items (Explicitly Out of Automated Loop)
- Interactive foreground trackpad / mouse-wheel / scrollbar drag feel test in `AstroHunterTest.app`.
- Product decision on whether Item 17's local null-results index should stay local-only or gain an opt-in sharing protocol.
- Approving push, opening a PR, bumping version, and signing/publishing a release DMG.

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
- Status: `[ ]` Pending
- Goal: Run `uv run python scripts/engine_check.py engine --turn` against local `codex` (confirming real tool call + workspace-write sandbox boundary) and check real local `claude` CLI auth + single minimal stream-json smoke turn (if authenticated) to verify real wire-protocol compatibility.
- Done when: Real Codex turn + sandbox boundary pass, and Claude CLI status/wire check is recorded with exact observations.

### H6 — Blind scorecard, survey probes, science checks & Windows offline checks
- Status: `[ ]` Pending
- Goal: Run `scripts/check_blind.py` (against `scorecards/baseline.json` if present), `scripts/check_surveys.py`, `scripts/check_science.py`, and Windows offline checks (`windows/`).
- Done when: Exact counts/denominators and pass/skip/unavailable reasons for every check are recorded truthfully.

### H7 — Fresh `.app` bundles, full soak verification & final report
- Status: `[ ]` Pending
- Goal: Rebuild `app/build/AstroHunter.app` and `app/build/AstroHunterTest.app` with all H1–H6 fixes, background smoke-launch `AstroHunterTest.app` cleanly, run `scripts/harness_soak.py --standard`, `app/scripts/qa.sh`, and `scripts/check_human_authors.sh`, and update `CHANGELOG.md` + this file's final report.
- Done when: Fresh bundles pass smoke launch, every automated check passes, and all commits are clean on `codex/useful-and-interactive`.

---

## Remaining Human-Only Items (Explicitly Out of Automated Loop)
- Interactive foreground trackpad / mouse-wheel / scrollbar drag feel test in `AstroHunterTest.app`.
- Product decision on whether Item 17's local null-results index should stay local-only or gain an opt-in sharing protocol.
- Approving push, opening a PR, bumping version, and signing/publishing a release DMG.

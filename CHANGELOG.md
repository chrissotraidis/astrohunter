# Changelog

What changed in each version of AstroHunter, newest first. Versions follow [Semantic Versioning](https://semver.org/). The version is set in `app/Info.plist` and `pyproject.toml`.

## Unreleased

More useful and interactive AstroHunter (`BACKLOG.md`, Items 1–17): streaming chat scroll fix, pre-project read-only dossiers and spoiler guards, Skydex 401 fix + launch-time archive health, coverage-aware orbit filtering and sector test plans, visual dip previews / orbit timelines / TESS-grid sky cutouts / comparison cards, 10-stage progress views, contribution lines, and a local-only tested-orbits index.

- **Streaming chat scroll fix (P0).** Replaced unconditional scroll-to-bottom in `ChatView.swift` with `ChatScrollState` + `ChatScrollController` observing the enclosing `NSScrollView`: auto-scroll only follows within 40 pt of the bottom, any upward scroll (wheel, trackpad, keyboard, scrollbar drag) pauses immediately and keeps reading position stable as output streams, and a **Jump to latest** button appears while paused.
- **Pre-project checks, unified star dossier & ExoFOP detail (P1).** Made `search_literature`, `read_source`, and `run_prior_art_sweep` take an optional `project`, and added standalone `check_simbad`, `check_vsx`, and `check_arxiv` tools; upgraded `exofop_target` to return per-entry follow-up details (observer, date, instrument, observation type, notes) plus CTOIs; added `whats_known` querying TOIs, ExoFOP, SPOC/QLP DV reports (with searched sectors), SIMBAD, VSX, IJspeert EBs, TIC/2MASS/Gaia ID papers, and Gaia DR3 neighbours within 42″ in one three-state call with timestamps.
- **Spoiler guard, Skydex 401 fix & launch-time archive status (P1).** Added `spoilers.py` and `check_spoiler_guard` holding DV reports covering held-back sectors, TOI periods/epochs, and ExoFOP ephemeris notes before prediction/reveal and releasing them after reveal (also guarding `read_source` against spoiler DV PDFs); fixed `skydex_search` HTTP 401 by querying the public unauthenticated `macrogrants/skydex` contents index with `skydex.org/sitemap.xml` fallback; added `archive_status` MCP tool and a non-blocking launch-time archive banner in `MainView.swift` listing any unreachable archive and why.
- **Meaningful orbit tests & ranked suggestions (P2).** Added `orbits.py`, coverage/quality-flag gap filtering in `two_dip_orbits` (`ruled_out` with sector + time, `possible`, `untestable`), `sector_test_plan` covering every later sector including Cycle 5 (61–69) with explicit exclusion reasons, plain-words `"Flat data at the predicted times would rule out N of M possible orbits"` reveal-worth summaries, and upgraded `suggest_two_dip_targets` to rank by surviving testable orbits with pipeline search flags, spoiler risk, and Item 3 archive counts.
- **Visual star inspection & comparison cards (P3).** Added `dip_previews` + `DipPreviewView.swift` (published dip light-curve snippets + 11×11 TESScut cutouts before a project exists), `orbit_timeline` + `OrbitTimelineView.swift` (one row per orbit, shaded TESS watching bands, colour-coded clickable dip dots), `nearby_stars_sky_image` + `NearbyStarsSkyView.swift` (DSS2 sky cutout with Gaia DR3 neighbours and 21″ TESS pixel grid), and `SuggestedStarsView.swift` comparison cards with one-click **Start this one** project creation and filled-in questions.
- **Guidance & local-only null-results index (P4).** Added `ProjectProgressView.swift` displaying all 10 workflow stages and gates G1–G8 (`Done` / `Open` / `Failed`) with the next step; added plain-words `what_youd_contribute` lines generated from archive and orbit checks; added `null_index.py` + `local_null_index` maintaining a strictly local index of already-tested stars and orbits surfaced on suggestions to avoid duplicating work. Expanded the shared MCP server from 79 to **90** shared tools.

## 0.5.0, 11 December 2026

Verification as the product (`WAVE_LOOP`, `W1`–`W10`): G1–G8 stage gates, paired control queries, statistical nulls, Roman WFI, second-epoch archival precovery, Gaia DR4, SPHEREx DR1, DESI, LoTSS/RACS radio, human-gated Skydex/ADES/SARC/TNS writers, and Mac Verification UI.

- **Verification gate engine (G1–G8).** Added `verify.py` with three-state gate outcomes (`passed`, `failed`, `untested`), TAI-vs-UTC 37 s calibration guard (G1), dated corrections (`case/corrections.json`), exclusions (`case/excluded.json`), egress & query logging with per-run candidate cap (default 25, `case/egress.json`), and single-source-of-truth Markdown verification reports separating measured from inferred quantities.
- **G5 control queries & G7 prior-art sweep.** Added `prior_art.py` enforcing Barbaste's paired control-query check (downgrading silent empty catalogue responses to `could_not_check`), IJspeert et al. 2024 TESS eclipsing binaries, NED (paired with M31), local/GitHub Skydex overlap search, MPChecker, TNS prior-report check, and JPL Horizons (including space-observer centers `500@-211` Roman and `500@-288` SPHEREx).
- **Statistical controls & vetting suite.** Added Apache-2.0-clean `controls.py`: inverted light-curve null + odd/even & secondary-eclipse checks, multi-night episode collapsing + season-preserving permutation null + out-of-sample split test, decoy-path empirical noise calibration, time-shuffled tracklet null, synthetic transit injection–recovery, and deterministic blend FPP estimator.
- **Roman WFI module & PID 1083 benchmark.** Added `roman.py` with anonymous public S3 listing and HTTP `Range` byte-range reads (`s3://stpubdata/roman/public/<PID>/{L2,L3,L4}/`), STScI commissioning dataset catalogue & caveats (Datasets J/K/L/M, `1084`, `1020`, `1061`), short-arc Centaur/TNO parallax check, and the PID 1083 replication benchmark (requiring 100% G6 pixel coverage).
- **Second-epoch precovery & multi-archive surveys.** Added `precovery.py` and `surveys.py`: short-arc inner/outer branch propagation with ground-archive depth warnings, Pan-STARRS1 cutouts, NOIRLab Data Lab DECam/NSC DR2 precovery, ESA Gaia DR4 TAP (with explicit MPC `astCat` Gaia DR3 guard), ALeRCE/Lasair alert brokers, IRSA ZTF light curves, and same-field control-star photometry.
- **SPHEREx DR1, NEOWISE, DESI & LoTSS/RACS radio.** Added `spectra_radio.py`: SPHEREx DR1 IRSA TAP & byte-range reads with IRSA DOI citations and 3.0/4.27 um ice-absorption screening, NEOWISE TAP photometry, DESI redshifts, and LoTSS / RACS-low radio cone cross-matching.
- **Human-gated clearing-house & Skydex draft writers.** Added `writers.py` generating local-only validated drafts under `reports/` (never transmitting): IAU ADES PSV (`space_observer=True`, Gaia DR3 & UTC guards), SARC packets, TNS AT JSON, Skydex findings & `audit`/`refutation`/`recovery` follow-ups + hygiene validator, and unified measured-vs-inferred CSV/JSON findings tables.
- **MCP server, skill & Mac SwiftUI UI.** Expanded the shared MCP server (`astrohunter-tools`) to **79** shared tools plus **10** desktop-only actions (`89` total in the app's direct connection), updated `SKILL.md` with the 10-stage gated loop and Skydex 4c collegiality etiquette, added the **Verification gates (G1–G8)** panel (including inline exclusions and corrections) in `SkyRecordsView`, added one-click local draft/export buttons (**Verification report**, **Report follow-up**, **Skydex draft**, **Export findings CSV**, **All projects CSV**) in `SkyDataView`, and matched `ToolGuide.swift` to all 79 shared tools and 15 archives.
- **Mac workflows & parity (`PARITY_LOOP`, P1–P27).** Added **What is this star?** quick look without chat, UTF-8 CSV mark import (BTJD and blink coordinates), **Ask about this mark** editable drafts, enlarged light curves and pixel grids with contrast stretch, light-curve CSV export, multi-project **Review decisions** with Undo (preserving withdrawn history), **Data → Report follow-up** tied to report SHA-256, zoom/pan/layers on the Toolbox sky map, hardened problem reports (stripped of raw logs/paths), serialized prediction save/reveal locking, blink handover stack rebuilding, strict G8 independent-replication separation from model opinions, and blind-run baseline regression comparisons (`scripts/check_blind.py`).
- **Live-validated archives & optional science checks (`docs/SCIENCE.md`).** Verified 19 live archive controls (including Roman S3 byte ranges, SPHEREx footprints, Gaia DR4, Pan-STARRS1, NOIRLab SQL DECam & DESI DR1 SPARCL coadded spectra, TESS calibrated full-frame images & TESScut series, NED, IJspeert 2024 EBs, LoTSS, and CASDA RACS-low2) and added isolated optional environments for KBMOD, HelioLinC, LEO-Vetter, TRICERATOPS, TLS, Photutils, and `adam_core`.
- **Portable Windows x64 preview (`windows/`).** Added a Python/Tk desktop preview supporting shared projects, transit and NEOWISE motion predictions/reveals, blink playback, blind review and baseline comparison, catalogue decision review with Undo, Notes/Sources/Data exports, local chat, and an unsigned portable x64 ZIP packager (`windows/package.py`). Native Windows verification remains open.

## 0.4.0, 11 December 2026

Parity with Dighouse 0.3.0: official provider harnesses, direct API second opinions, spend caps, zero-Codex tools, native Claude Code chat, verified in-app updates, and security hygiene.

- **Drop OpenCodex and isolate Codex.** Removed all OpenCodex proxy detection, prompts, and port-10100 routing; AstroHunter keeps its own isolated `Codex/auth.json` (never symlinking `~/.codex/auth.json`), strips proxy providers and base URLs from `config.toml`, and adds `scripts/engine_check.py` to test the real Codex binary against `astrohunter-tools`.
- **No subscription scraping.** Removed `claude -p` CLI scraping for second opinions while keeping official Claude Code MCP setup (`Add to Terminal` / `Remove`).
- **Direct official APIs for second opinions.** `review.py` and `sky_review.py` call OpenAI's official Responses API (`openai/<model>`), Anthropic's official Messages API (`anthropic/<model>`), or an explicitly configured loopback local vision server (`local/<model>`, blocking port 10100), with retry/backoff (`post_with_retry`) and **Check** in Settings › Account and models.
- **Guard consumer ChatGPT plans.** Unattended multi-hour **Find something** sessions require Codex signed in with a pay-as-you-go OpenAI API key, showing an amber guard banner with **Open Settings** on consumer ChatGPT plans, and background second opinions no longer auto-flood consumer ChatGPT plans without a direct API key or local server.
- **Per-project token accounting and USD spend caps.** Added `spend.py` (`private/state/spend.json`) tracking uncached, cached read, and cached write tokens and estimated USD, with an **API spend limit** picker (`$1`, `$2`, `$5`, `$10`, `$25`, `No cap`, default `$5`) in Settings and `StartSheet` and a live spend readout with **Raise limit** on the project overview.
- **Zero-Codex local MCP `ToolsClient`.** `Engine.swift` speaks stdio JSON-RPC 2.0 directly to `astrohunter-tools`, so projects, records, scorecards, reports, and publishing work even without Codex installed.
- **Native Claude Code harness inside AstroHunter.** Added `ClaudeHarness.swift` (`claude auth login --claudeai` with inline browser code paste, `stream-json` interactive chats with AstroHunter's 47 MCP tools, local thread store with `.corrupt` backup preservation, multi-segment streaming, and Claude Sonnet/Haiku/Opus in the model picker alongside Codex).
- **One-click verified in-app updates.** `Updates` downloads `.dmg` assets only from GitHub HTTPS release hosts, verifies `codesign --verify --deep --strict` and matching Apple Team ID before atomic replace-and-relaunch, and adds **Check now** to Settings › About.
- **Security hygiene and CI audit.** Tagged `search_literature`, `read_source`, and `view_source_page` results with `untrusted: true` and `untrusted_note`; hardened `check_before_publishing` to catch untracked non-ignored `private/`, `data/`, secret files, and API keys while keeping star coordinates public; added `pip-audit` to CI.
- **Standalone agent and cost check.** Added `astrohunter-agent` (`src/astrohunter/agent.py`) running AstroHunter's agent-callable tools over official OpenAI, Anthropic, or local APIs with spend caps and untrusted-data banners, plus `scripts/measure_api_cost.py`.
- **Astronomy-only cleanup & UI polish** (since 0.3.0): removed all remaining Dighouse ground-search tools and views (47 astronomy tools total), added Toolbox **Start here** and **Tools**, redesigned Sky, Records, Data, Sources, Decide, Home, and Test it blind, and added Apache 2.0 community and security docs.

## 0.3.0, 5 December 2026

The first version ready for use.

- **Install** with `./install.sh`: it checks the Mac, prepares the tools, builds the app and puts it in /Applications.
- **A new icon:** a star with a planet crossing it, over the dip in its light. The same transit marks the app while the agent works.
- **A rewritten README** for people using the app: install, the first ten minutes, questions and troubleshooting.

## 0.2.0, 5 December 2026

The visual pass.

- **An interactive light curve** on each star's Sky page: zoom, pan, bin, fold on any period and mark your own dips.
- **The pixels behind each window,** coloured by light lost, with Gaia stars drawn on them.
- **Blink** NEOWISE seasons with contrast, zoom, a difference view and your own mark.
- **A sky of telescope images** (DSS2 through Aladin Lite) for New project, zooming from the whole sky to one star.
- **Screen many stars:** up to 24 two-dip stars at once, predicted first and measured by code, ranked in a grid.
- **More tools:** box least squares periodogram, TESS data validation reports, ExoFOP, Gaia neighbours, and Kepler, K2 and ZTF light curves. A dip shallower than three times the local noise is marked as within the noise.
- **Practice spotting dips,** a personal scorecard, and a share card for a case.

## 0.1.0, 4 December 2026

The first build, adapted from Dighouse's Mac app.

- **A star's project:** pick a target, list and fetch TESS and NEOWISE observations, and hold the later ones back.
- **Predict, then reveal:** a two-dip transit or a moving point is predicted and sealed with a checksum before the held-back data opens. Each window is measured by code.
- **Checks** against SIMBAD, the variable star index, TESS eclipsing binaries, TESS Objects of Interest, known asteroids and arXiv, and **a second opinion** from a different model.
- **Decide:** a person records the decision and the reason.
- **Test it blind:** twelve cases with known answers, scored against a saved baseline.
- **Hand a case over:** a project folder or zip that replays offline on another Mac.

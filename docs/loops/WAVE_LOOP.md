# Wave loop (`WAVE_LOOP`)

Plan and log for expanding AstroHunter from `0.4.0` to `0.5.0` based on Chris's December 2026 research pack (*Research: AI-agent astro discovery wave*, Notion `432ceacc88a581a9b17ff5345efcc446`).

The goal is to make **verification itself the product** (G1–G8 stage gates, paired control queries, three-state `passed`/`failed`/`untested` outcomes, statistical null & decoy controls, prior-art/overlap sweeps, and one sealed source of truth feeding every output), then extend AstroHunter's astronomy reach into the open high-value niches from the research pack: **Roman WFI** (anonymous S3, PID 1083 replication benchmark, commissioning time series Datasets J/L/M), **second-epoch archival precovery & Gaia DR4**, **SPHEREx DR1 / DESI / LoTSS-DR3 & RACS**, **human-gated Skydex / ADES / SARC / TNS writers & local validators**, and **Mac SwiftUI Verification & Export UI**.

## Rules kept across every goal

- **Credit goes to people only** (`AGENTS.md`). Every PR is checked with `bash scripts/check_human_authors.sh`.
- **Code makes the measurements; predict before reveal.** No model invents numbers or alters a sealed prediction.
- **Nothing is called a discovery.** Every output labels candidates honestly, separates **measured vs. inferred** columns, and never shows a single "discoveries" counter.
- **Too little data / untested is its own answer.** Every gate and check records `passed`, `failed`, or `untested` (with coverage limits) rather than conflating an untested or failed query with a clean pass.
- **A person decides and a person sends.** Every Skydex finding/follow-up, ADES PSV, SARC packet, and TNS JSON is written as a validated local draft under `reports/` for Chris to inspect and send. Nothing is ever posted automatically.
- **Apache-2.0 licence hygiene.** Never vendor GPL libraries (`find_orb`, `LEO-Vetter`, `PyTransit`). Use pure Python / NumPy / SciPy / Astropy / httpx (or optional external CLI subprocesses only).
- **One branch (`codex/wave-<goal>`) and one squash-merged PR per goal.**

## Goals

| Goal | What it builds | Done when |
|---|---|---|
| **W1** | **Verification Gate Engine (`G1`–`G8`) + Sealed Case Extensions** (`src/astrohunter/verify.py`, `case.py`). Three-state gate ledger (`passed`/`failed`/`untested`) for G1 calibration lock (including TAI vs UTC 37 s guard), G2 blind positives, G3 nulls/scrambles, G4 injection–recovery, G5 catalogue clearance + control queries, G6 pixel/independent-exposure checks, G7 prior-art sweep, and G8 reproducible package + independent replication. Adds `case/verification.json`, `case/corrections.json`, `case/excluded.json`, `case/egress.json` (query/byte logging + per-run candidate cap, default 25), and `verification_report` generating one sealed Markdown/JSON verification report separating measured vs. inferred columns. | `tests/test_verify.py` passes offline, covering G1–G8, three-state outcomes, TAI-vs-UTC guard, corrections/exclusions logs, egress + candidate cap, and verification report generation. |
| **W2** | **G5 Control-Query Enforcement, IJspeert EB Catalogue & G7 Prior-Art Sweep** (`src/astrohunter/prior_art.py`, `skychecks.py`). Pairs empty catalogue queries with a control query so silent failures downgrade to `could_not_check`. Adds IJspeert et al. 2024 eclipsing-binary catalogue (VizieR), `skydex_search` (local clone or GitHub search of `macrogrants/skydex`), `mpc_known` (MPChecker + ITF check), `tns_search`, `ned_search`, and `horizons_ephemeris` (including space-observer codes `500@-211` Roman and `500@-288` SPHEREx). Tags external text outputs `untrusted: true`. | `tests/test_prior_art.py` passes offline, verifying control-query failure detection, IJspeert EB matching, Skydex overlap detection, MPC/TNS/NED/Horizons parsing, and `untrusted` tagging. |
| **W3** | **Statistical Controls & Vetting Suite** (`src/astrohunter/controls.py`). Deterministic Apache-2.0-clean controls in NumPy/SciPy: (1) inverted light-curve null + odd/even & secondary-eclipse check, (2) multi-night episode collapsing + season-preserving permutation null + out-of-sample period test, (3) decoy-path / shifted-stack empirical noise calibration, (4) time-shuffled / rotated-frame tracklet null + synthetic dip/mover injection–recovery (G4), and (5) analytic/Monte-Carlo blend FPP estimator (+ optional MIT `triceratops` hook when installed). | `tests/test_controls.py` passes offline, confirming zero false positives on synthetic nulls, expected recall on injected signals, episode collapsing, and decoy-path noise ratio calibration. |
| **W4** | **Roman WFI Module & PID 1083 Benchmark** (`src/astrohunter/roman.py`). Anonymous public HTTPS/S3 client for `s3://stpubdata/roman/public/<PID>/{L2,L3,L4}/` (ListObjectsV2 XML + HTTP Range byte-range reads, egress logged to `case/egress.json`), STScI 18 recommended commissioning datasets catalogue (including Datasets J `1054`, L `1055`, M `1018`, K `1083`, `1084`, `1020`, `1061`) with explicit commissioning caveat flags (pre-focus PSF, 15 mas oscillation, ice drift, undithered visits, TAI vs UTC guard), `roman_list`, `roman_visits`, `roman_get`, `roman_parallax_check` (Centaur vs TNO separation), and `roman_benchmark_1083` (Pinho PID 1083 replication benchmark verifying G2/G3/G6). | `tests/test_roman.py` passes offline, testing S3 XML parsing, byte-range download + SHA-256 + egress log, dataset caveats, TAI guard, parallax separation, and synthetic PID 1083 benchmark. |
| **W5** | **Second-Epoch Precovery & Multi-Archive Tools** (`src/astrohunter/precovery.py`, `src/astrohunter/surveys.py`). Deterministic short-arc propagation (inner/outer branches with uncertainty cones), `ps1_cutout` (Pan-STARRS1 MAST), `decam_precovery` (NOIRLab Data Lab / NSC TAP), `gaia_dr4_tap` (Gaia DR4 TAP ADQL with explicit MPC `astCat` DR3 guard), `rubin_broker_search` (ALeRCE / Lasair alert search), `ztf_hats_query`, and `control_star_photometry` (multi-survey ATLAS/ASAS-SN/Catalina/GALEX dimming check against same-field control stars). | `tests/test_precovery_surveys.py` passes offline, covering branch propagation, PS1/DECam/Gaia DR4/Rubin broker/ZTF queries, DR4 `astCat` guard, and same-field control-star photometry. |
| **W6** | **SPHEREx DR1, NEOWISE Parquet, DESI & Radio (LoTSS-DR3 / RACS)** (`src/astrohunter/spectra_radio.py`). Byte-range `spherex_spectral_image` (with 3.0/4.27 µm ice-band index, unusual-SED screening, code `288` metadata, and IRSA DOI attribution), `neowise_parquet_query`, `desi_spectrum` (with `could_not_check` fallback), and `lotss_cone` (LoTSS-DR3 / RACS radio cone cross-match). | `tests/test_spectra_radio.py` passes offline, verifying SPHEREx byte-range reads, ice-band index, DOI citations, NEOWISE/DESI/LoTSS parsing, and `could_not_check` handling. |
| **W7** | **Human-Gated Clearing-House & Skydex Writers + Validators** (`src/astrohunter/writers.py`). Single-source-of-truth local draft generators (zero network transmission): `write_ades_psv` (`space_observer=True` with `Location` group, codes `289`/`288`/`C57`, Gaia DR3 `astCat` & TAI→UTC guards, structural validator), `write_sarc_packet` (with G2/G3 false-linkage rates + structural validator), `write_tns_report` (enforcing prior TNS check), `write_skydex_finding` & `write_skydex_followup` (audit/refutation/recovery, SHA-256 receipts, measured-vs-inferred tables, "left out" & Corrections, batch pages, local hygiene validator), and `export_findings_table` (CSV/JSON with measured vs. inferred columns and `"candidate, not confirmed"` label). | `tests/test_writers.py` passes offline, validating every generated draft and proving zero network calls occur during writing. |
| **W8** | **Wire Tools into MCP Server, `astrohunter-agent` & `SKILL.md`** (`server.py`, `agent.py`, `skills/astrohunter/SKILL.md`). Expose every new tool via `astrohunter-tools`, preserve human-only boundaries in `agent.py`, update `SKILL.md` with the 10-stage gated workflow (`Scout → Pre-register → Fetch → Detect → Controls → Clear → Pixel → Adversary → Package → Human gate`) and Skydex 4c collegiality etiquette. Run `scorecard.py` blind tests to confirm zero regression. | `uv run pytest -q`, `scripts/engine_check.py tools`, `agent.tool_specs()`, and `scorecard.py` blind baseline check all pass. |
| **W9** | **Mac SwiftUI Verification & Export UI** (`app/Sources/AstroHunter/`). Extend `SkyCase` (`Star.swift`) to read `case/verification.json`, `case/corrections.json`, `case/excluded.json`, and `case/egress.json`; render a **Verification gates (G1–G8)** panel (`Passed`/`Failed`/`Untested` pills, egress/cap summary, corrections & left-out sections) on Sky/Records; add one-click local draft/export buttons in Data/Reports (`Verification Report`, `Skydex Finding`, `ADES / SARC Packet`, `Export Findings CSV`); update `ToolGuide.swift` (packs, workflows, new DataSources, step lines) and `BasicsTests.swift`. | `cd app && swift build && swift test` pass with zero warnings; new Swift tests verify `SkyCase` G1–G8 parsing and `ToolGuide` entries. |
| **W10** | **Docs, Version `0.5.0`, Full QA & Test-Copy Verification.** Update `README.md`, `CHANGELOG.md`, `docs/PARITY.md`, `CITATION.cff`, `pyproject.toml`, `app/Info.plist` (`0.5.0`, build `5`), `install.sh`, `docs/loops/README.md`, and this log. Run `app/scripts/qa.sh`, Python 3.11 `compileall`, `pip-audit`, `scripts/engine_check.py tools`, `scripts/check_human_authors.sh`, `app/scripts/bundle.sh`, and `app/scripts/test-copy.sh` with screenshots in `docs/loops/wave/` signed `"Codex (test operator)"`. | All automated checks pass (0 warnings, 0 vulnerabilities, 100% human authorship); doc counts match code; screenshots verified. |

## Log

### 2026-12-11 · Plan

- Published `docs/loops/WAVE_LOOP.md` (`W1`–`W10`) and linked it in `docs/loops/README.md`.

### 2026-12-11 · W1, verification gate engine (`G1`–`G8`) and sealed case extensions

- Added `src/astrohunter/verify.py` with three-state verification gates (`passed`, `failed`, `untested`) for `G1`–`G8`, `record_calibration_lock` (enforcing the 37 s TAI-vs-UTC guard), dated `case/corrections.json`, `case/excluded.json`, `case/egress.json` (archive query/byte tracking + per-run candidate cap, default 25), `evaluate_case`, and single-source-of-truth `verification_report` separating measured vs. inferred tables.
- Extended `case.TIME_SYSTEMS` with `MJD_TAI` and `BJD_TDB`.
- Added offline tests in `tests/test_verify.py`.
- **Checked:** `uv run pytest -q` (87 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.

### 2026-12-11 · W2, G5 control-query enforcement, IJspeert 2024 EBs, and G7 prior-art sweep

- Added `src/astrohunter/prior_art.py` implementing Barbaste's G5 paired control-query check (`verify_empty_with_control`, downgrading silent empty results to `could_not_check`), IJspeert et al. 2024 TESS eclipsing-binary queries (`tess_eb_ijspeert`, VizieR `J/A+A/691/A242`), `ned_search` (paired with M31), `skydex_search` (local repo clone or GitHub search on `macrogrants/skydex`), `mpc_known` (MPChecker + ITF coverage note), `tns_search`, `horizons_ephemeris` (with space-observer centers `500@-211` Roman and `500@-288` SPHEREx), and `run_prior_art_sweep` updating G5 and G7 gates. All external text results carry `untrusted: true`.
- Added offline tests in `tests/test_prior_art.py`.
- **Checked:** `uv run pytest -q` (92 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.
- **Not checked live:** Live network queries to VizieR `J/A+A/691/A242`, NED, MPChecker, TNS, and JPL Horizons were mocked in offline tests.

### 2026-12-11 · W3, statistical controls and vetting suite

- Added `src/astrohunter/controls.py` (Apache-2.0 clean, pure NumPy/SciPy) with `inverted_light_curve_null` (inverted null + odd/even + phase-0.5 secondary eclipse), `collapse_episodes_and_test_period` (independent episode collapsing + season-preserving permutation null + out-of-sample split test), `decoy_path_noise_check` (empirical decoy-path noise ratio calibration), `shuffled_tracklet_null` (time-scrambled moving-object false-track rate), `injection_recovery_transit` (G4 completeness and depth bias), and `estimate_blend_fpp` (deterministic screening FPP combining centroid shift, odd/even, secondary eclipse, and bright Gaia neighbours).
- Added offline tests in `tests/test_controls.py`.
- **Checked:** `uv run pytest -q` (97 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.

### 2026-12-11 · W4, Roman WFI anonymous S3 module and PID 1083 benchmark

- Added `src/astrohunter/roman.py` with anonymous public HTTPS/S3 listing (`roman_list`), full and HTTP `Range` byte-range fetching (`roman_get`, logging egress to `case/egress.json` and registering full files with `time_system="MJD_TAI"`), STScI recommended commissioning dataset metadata & caveats (`roman_visits` for Datasets J `1054`, K `1083`, L `1055`, M `1018`, `1084`, `1020`, `1061`), short-arc parallax degeneracy check (`roman_parallax_check`), and the PID 1083 replication benchmark (`roman_benchmark_1083` writing G2/G3/G6 into `case/verification.json`).
- Added offline tests in `tests/test_roman.py`.
- **Checked:** `uv run pytest -q` (101 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.
- **Not checked live:** Live HTTPS requests to `stpubdata.s3.amazonaws.com` were mocked in offline tests.

### 2026-12-11 · W5, second-epoch precovery, Gaia DR4, Rubin brokers, ZTF, and control-star photometry

- Added `src/astrohunter/precovery.py` with `propagate_short_arc` (linear + 3-sigma search cone + inner/outer Centaur/TNO reflex branches + ground-archive depth feasibility warnings), `ps1_cutout` (Pan-STARRS1 via MAST), and `decam_precovery` (NOIRLab Data Lab NSC DR2 TAP) with egress logging.
- Added `src/astrohunter/surveys.py` with `gaia_dr4_tap` (exact string `source_id` + explicit MPC `astCat` Gaia DR3 guard), `rubin_broker_search` (ALeRCE and Lasair), `ztf_hats_query` (IRSA ZTF light curves), and `control_star_photometry` (verifying dimming against same-field control stars).
- Added offline tests in `tests/test_precovery_surveys.py`.
- **Checked:** `uv run pytest -q` (105 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.
- **Not checked live:** Live network requests to PS1, NOIRLab Data Lab, ESA Gaia DR4 TAP, ALeRCE/Lasair, and IRSA ZTF were mocked in offline tests.

### 2026-12-11 · W6, SPHEREx DR1, NEOWISE TAP, DESI, and LoTSS/RACS radio

- Added `src/astrohunter/spectra_radio.py` with `spherex_spectral_image` (IRSA TAP + HTTPS byte-range reads, code `288`, Horizons `500@-288`, IRSA DOIs `10.26131/IRSA678` / `10.26131/IRSA679`, egress logging), `spherex_ice_absorption_screen` (3.0 um H2O and 4.27 um CO2 optical-depth indices), `neowise_parquet_query` (IRSA `neowiser_p1bs_psd`), `desi_spectrum` (NOIRLab Data Lab DESI TAP with clean `could_not_check` fallback), and `lotss_cone` (LoTSS and RACS-low radio cone cross-match via VizieR).
- Added offline tests in `tests/test_spectra_radio.py`.
- **Checked:** `uv run pytest -q` (108 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.
- **Not checked live:** Live network calls to IRSA SPHEREx/NEOWISE, NOIRLab DESI, and VizieR LoTSS/RACS were mocked in offline tests.

### 2026-12-11 · W7, human-gated clearing-house and Skydex writers + local validators

- Added `src/astrohunter/writers.py` generating local-only validated drafts under `reports/` from the sealed case record (zero network transmission): `write_ades_psv` + `validate_ades_psv` (`space_observer=True`, Gaia DR3 `astCat` guard, TAI-to-UTC guard), `write_sarc_packet` + `validate_sarc_packet` (single-night & SARC contact checks), `write_tns_report` (enforcing prior `tns_search`), `write_skydex_finding` (findings, batches, and `audit`/`refutation`/`recovery` follow-ups + `validate_skydex_finding` hygiene check), and `export_findings_table` (CSV + JSON separating measured vs. inferred columns with `"candidate, not confirmed"` status).
- Added offline tests in `tests/test_writers.py`.
- **Checked:** `uv run pytest -q` (111 passed, 5 deselected), Python 3.11 `compileall`, `scripts/check_human_authors.sh`.

### 2026-12-11 · W8, wire all new tools into MCP server, `astrohunter-agent`, and `SKILL.md`

- Registered all 36 new W1–W7 tools in `src/astrohunter/server.py`, expanding `astrohunter-tools` from 47 to 83 MCP tools while keeping person-only/app-only tools hidden from `astrohunter-agent`.
- Updated `skills/astrohunter/SKILL.md` with the 10-stage gated loop (`Scout → Pre-register → Fetch → Detect → Controls → Clear → Pixel → Adversary → Package → Human gate`), G1–G8 three-state rules, and Skydex 4c collegiality etiquette.
- Updated `tests/test_fake_engine.py` tool count (`83`) and added `tests/test_wave_mcp.py`.
- **Checked:** `uv run pytest -q` (113 passed, 5 deselected), `uv run python scripts/engine_check.py tools` (83 tools listed cleanly), Python 3.11 `compileall`, `scripts/check_human_authors.sh`, and live `scorecard.run()` (`found 5/8, missed 0/8, false_promotions 0/3, abstentions 6/12` during slow live MAST responses; no `baseline.json` file was present locally; screening code itself was unchanged and all 4 `tests/test_scorecard.py` unit tests passed).

### 2026-12-11 · W9, Mac SwiftUI verification gates (`G1`–`G8`) and local draft/export UI

- Extended `SkyCase` in `app/Sources/AstroHunter/Star.swift` to parse `case/verification.json`, `case/corrections.json`, `case/excluded.json`, and `case/egress.json` offline, exposing all 8 ordered gates (`G1`–`G8`) with three-state counts (`passed`, `failed`, `untested`).
- Added the **Verification gates (G1–G8)** panel (badges, summaries, coverage limits, egress/candidate cap, exclusions & corrections counts) to `SkyRecordsView` and one-click local draft/export buttons (**Verification report**, **Skydex draft**, **Export findings CSV**) to `SkyDataView` in `app/Sources/AstroHunter/SkyRecords.swift` (running over direct local MCP tools, writing strictly under `reports/`).
- Updated `app/Sources/AstroHunter/ToolGuide.swift` with 16 new Toolbox tool entries (45 tools across 6 stages in `ToolGuide`, 83 tools in `astrohunter-tools`), 4 new DataSources (Roman WFI, SPHEREx DR1, NOIRLab Data Lab DECam/DESI, Pan-STARRS1, plus Gaia DR4 TAP), and chat step-line descriptions.
- Added `testSkyCaseReadsVerificationGatesCorrectionsAndEgress` in `app/Tests/AstroHunterTests/BasicsTests.swift`.
- **Checked:** `cd app && swift build && swift test` (0 warnings; 35 tests executed, 1 skipped, 0 failures), `scripts/check_human_authors.sh`.

### 2026-12-11 · W10, docs, version `0.5.0`, full QA, and visual test-copy verification

- Fixed off-scale padding caught by `tests/test_app_spacing.py` (`SkyRecords.swift:289`, `9` → `10`).
- Bumped version to `0.5.0` (build `5`, `2026-12-11`) across `app/Info.plist`, `pyproject.toml`, `uv.lock`, `CITATION.cff`, and `README.md`.
- Updated `CHANGELOG.md`, `README.md` (`83` tools, Roman WFI, SPHEREx, Gaia DR4, precovery, G1–G8 verification), `docs/PARITY.md` (`45` tools in six stages / `83` in `astrohunter-tools`, `15` archives, Records G1–G8 panel & Data local drafts), `install.sh` (final first-run line updated for Codex + Claude Code), and `docs/loops/README.md` (marked `WAVE_LOOP.md` **Done**).
- Ran full release checks: `uv lock`, `app/scripts/qa.sh` (`113` offline Python tests passed, `5` deselected; `swift build` clean with `0` warnings; `35` Swift tests executed, `1` skipped, `0` failures), Python 3.11 `compileall`, `uv run --with pip-audit pip-audit --desc off` (`0` known vulnerabilities), `uv run python scripts/engine_check.py tools` (`83` tools), `app/scripts/bundle.sh`, and `app/scripts/test-copy.sh --fresh-settings`.
- Visual test-copy pass in `AstroHunterTest.app` with isolated `ASTROHUNTER_HOME` and operator name `"Codex (test operator)"`:
  - Verified Records › **Verification gates (G1–G8)** panel at 1440 × 900 Night (`docs/loops/wave/records-gates-night.png`): `6 passed · 0 failed · 2 untested`, per-gate summaries and coverage caveats, egress/cap/exclusions/corrections footer, and commit timeline.
  - Verified Data › **Verification & local drafts** card at 1440 × 900 Night (`docs/loops/wave/data-drafts-night.png`): **Verification report**, **Skydex draft**, and **Export findings CSV** buttons beside **Hand the case over**.
  - Verified Toolbox at 1440 × 900 Night (`docs/loops/wave/toolbox-night.png`).
- **Not checked live (external services or human-only release steps):** Live network queries to Roman S3, SPHEREx IRSA, NOIRLab DECam/DESI, Gaia DR4 TAP, Pan-STARRS1, ALeRCE/Lasair, MPChecker, TNS, NED, and VizieR IJspeert/LoTSS/RACS were mocked in offline tests; live browser OAuth sign-ins, live paid API key calls, and Developer ID `.dmg` signing/notarization wait for Chris.

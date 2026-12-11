# Changelog

What changed in each version of AstroHunter, newest first. Versions follow [Semantic Versioning](https://semver.org/). The version is set in `app/Info.plist` and `pyproject.toml`.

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

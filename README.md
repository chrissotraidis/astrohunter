<p align="center">
  <img src="docs/images/icon.png" alt="AstroHunter's icon: a glowing star with a dark planet crossing it, above amber lines that bend into a dip beneath it" width="128" height="128">
</p>

<h1 align="center">AstroHunter</h1>

<p align="center">
  <strong>Find what changed in the sky, with your own AI, on your Mac.</strong><br>
  Pick a star, let an agent work through public telescope data, and decide what it found. Every step is sealed and reproducible.
</p>

<p align="center">
  <a href="https://github.com/chrissotraidis/astrohunter/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/chrissotraidis/astrohunter?label=release&color=F2A33A"></a>
  <img alt="macOS 14 or later on Apple silicon" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon-0A84FF?logo=apple">
  <img alt="91 shared MCP tools" src="https://img.shields.io/badge/MCP-91%20tools-1B2A4A">
  <img alt="Your own AI model" src="https://img.shields.io/badge/AI-your%20own%20model-30D158">
  <a href="LICENSE"><img alt="Licence: Apache 2.0" src="https://img.shields.io/badge/licence-Apache%202.0-8A93A6"></a>
  <a href="https://discord.gg/xwHfUD2bxW"><img alt="Join the Discord" src="https://img.shields.io/badge/Discord-join-5865F2?logo=discord&logoColor=white"></a>
</p>

<p align="center">
  <a href="#install"><b>Download</b></a> ·
  <a href="#your-first-hour">First hour</a> ·
  <a href="#a-look-at-the-app">Screenshots</a> ·
  <a href="#how-a-search-stays-honest">How it stays honest</a> ·
  <a href="#community-and-help">Discord & help</a> ·
  <a href="#for-developers">Developers</a>
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/images/wise-0855-motion.gif" alt="WISE 0855−0714 crossing ten years of NEOWISE infrared images"><br><sub><b>Something moved.</b> WISE 0855−0714 crossing ten years of NEOWISE images. Three seasons predicted the fourth to within half a pixel.</sub></td>
    <td width="50%"><img src="docs/images/screens/folded.png" alt="TIC 1504460 light curve folded on 30.53 days inside the shaded predicted window"><br><sub><b>Something dimmed, maybe.</b> TIC 1504460 dipped twice, 733 days apart. Two later TESS sectors dip inside the predicted window, left open for a person to decide.</sub></td>
  </tr>
</table>

Space telescopes publish what they record: TESS measures millions of stars every few minutes, NEOWISE photographed the infrared sky for a decade, and Gaia, Roman, SPHEREx, Pan-STARRS1, DECam, ZTF, and DESI add spectra, images, and positions. Survey pipelines catch what they were built for, while single dips, slow movers, and quiet changes still wait for a closer look.

AstroHunter puts an AI agent to work on that data using your own ChatGPT (Codex), Claude (Claude Code), or local OpenAI-compatible model (such as Tyche-1 via Ollama, LM Studio, or MLX). It checks what is already known before starting, seals predictions before opening later observations, measures every result with code, runs archive and pixel checks, and leaves every decision and report to you.

- **Newcomers:** **Toolbox -> Start here** walks through real data in five short steps.
- **Citizen scientists:** Screen stars, inspect dips and TESS pixels, and generate local drafts for ExoFOP, TNS, MPC, or Skydex.
- **Researchers:** Deterministic code measurements, sealed predictions, SHA-256 provenance, and offline-replayable JSON case folders.

## Install

Requires **macOS 14 or later on Apple silicon** (M1 or newer) and a ChatGPT (Codex), OpenAI API, Claude (Claude Code), or local OpenAI-compatible model (Ollama, LM Studio, MLX -- including Tyche-1).

1. Open the [latest release](https://github.com/chrissotraidis/astrohunter/releases/latest) and download `AstroHunter-*.dmg`.
2. Open the disk image and drag **AstroHunter** into **Applications**.
3. Launch **AstroHunter** (Apple-notarized and signed). On first start it prepares the local tools and lets you sign in with ChatGPT, an OpenAI API key, or Claude Code directly inside the app; in **Settings -> Account and models**, you can also configure a local OpenAI-compatible model (such as Tyche-1 via Ollama, LM Studio, or MLX) for main chats and second opinions at $0 API cost, add an optional Anthropic API key, or set a per-project API spend cap. See [local model setup](docs/REFERENCE.md#local-models-tyche-1-ollama-lm-studio-mlx).

<details>
<summary><b>Build from source (Mac) or try the Windows preview</b></summary>

Building from source requires full **Xcode** from the Mac App Store (open it once) and **[uv](https://docs.astral.sh/uv/)**:

~~~sh
git clone https://github.com/chrissotraidis/astrohunter.git
cd astrohunter
./install.sh
~~~

To update a source install later, run `git pull && ./install.sh`. For the portable **Windows x64 preview** (Python/Tk), see [windows/README.md](windows/README.md).

</details>

## Your first hour

Open **Toolbox -> Start here**. It tracks five guided steps on real telescope data:

| Step | What you do | Time |
|---|---|---|
| **1. Train your eye** | Practice spotting dips across five real TESS light-curve windows, then see what was there. | 5 min |
| **2. Follow a real case** | Reveal held-back TESS sectors for TIC 1504460, inspect the pixels behind each dip, run checks, and decide. | 10 min |
| **3. Catch something that moves** | Blink four NEOWISE seasons of WISE 0855−0714 and test a 3-season track against the fourth. | 5 min |
| **4. See how the screen is scored** | Run **Test it blind** on twelve known cases and review what the screen found, missed, and abstained on. | 5 min |
| **5. Search on your own** | Pick a suggested two-dip star, click any star on the sky map, or run **Find something**. | Any |

## A look at the app

<table>
  <tr>
    <td width="50%"><img src="docs/images/screens/sky.png" alt="Sky page showing predicted windows by sector and light-curve measurements"><br><sub><b>Sky page.</b> Predicted windows grouped by sector with light curves, orbit timelines, and measurements.</sub></td>
    <td width="50%"><img src="docs/images/screens/pixels.png" alt="11 by 11 TESS pixel grid with Gaia neighbours overlaid"><br><sub><b>Pixels & neighbours.</b> 11×11 TESS light-loss grid and 21″ sky cutout showing which star dimmed.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/decide.png" alt="Decide view balancing reasons for and against a find"><br><sub><b>Decide.</b> Evidence for and against on one balance, with human-only decisions and local report drafts.</sub></td>
    <td width="50%"><img src="docs/images/screens/new-project.png" alt="Zoomable DSS2 sky map with TESS coverage and project markers"><br><sub><b>Explore & compare.</b> Zoomable DSS2 sky, pre-project star dossiers, dip previews, and ranked target cards.</sub></td>
  </tr>
</table>

- **Check before committing:** Run read-only `whats_known` dossiers (TOIs, detailed ExoFOP follow-up, SPOC/QLP DV reports, SIMBAD, VSX, IJspeert EBs, papers, Gaia neighbours within 42″), dip previews, and nearby-star TESS-grid cutouts before creating a project.
- **Meaningful orbit tests:** `two_dip_orbits` and `sector_test_plan` filter out periods already ruled out by TESS coverage and quality flags, show how many orbits a reveal can test, and track locally tested orbits so you don't duplicate work.
- **Full verification record:** Track all 10 workflow stages and G1-G8 verification gates in **Records**, blink NEOWISE seasons, import/export CSV marks and light curves, and generate local drafts for ExoFOP, TNS, MPC (ADES/SARC), or Skydex.

## How a search stays honest

These rules live in the Python tools, so they hold whichever model is running:

- **Code makes every measurement.** Periods, depths, positions, and checksums come from deterministic code, never the model.
- **Predict, then reveal.** Predictions are sealed with a checksum before held-back observations open, and spoiler sources (DV reports covering held-back sectors, TOI/ExoFOP ephemerides) are held until after reveal.
- **Three-state answers.** Every archive check returns `matched`, `no_match`, or `could_not_check` (paired with known-positive controls), and `too_little_data` stays distinct from a flat light curve.
- **No double-counting.** SPOC and QLP reductions of the same TESS sector count as one observation.
- **Independent second opinion.** A different model reviews the same evidence packet without seeing the first model's answer.
- **Nothing is called a discovery, and a person decides.** AstroHunter never submits anything externally and keeps every file with its SHA-256 so any case replays offline.
- **Confined to the project folder.** Codex permission profiles and Claude Code `--restricted` confine agent reads and writes to the open project folder; AstroHunter never needs Desktop, Documents, Music, Pictures, or iCloud Drive (see [SECURITY.md](SECURITY.md)).

> [!NOTE]
> AstroHunter cannot confirm a planet or brown dwarf -- that requires telescope follow-up. On 13 December 2026, **Test it blind** recovered **7 of 8** known signals (`missed 0/8`), promoted **0 of 3** negative controls, and abstained on **4 of 12** cases (including the 500 ppm noise-floor injection).

See [docs/REFERENCE.md](docs/REFERENCE.md) for local model setup (including Tyche-1), the project folder layout, all 15 open data archives, CSV mark formats, FAQ, and troubleshooting.

## Community and help

- **Discord:** Join [Kahris on Discord](https://discord.gg/xwHfUD2bxW) and pick **Citizen Science** under **Channels & Roles** (`#science-help`, `#science-chat`, `#science-news` -- shared with Dighouse).
- **FAQ & troubleshooting:** [docs/REFERENCE.md](docs/REFERENCE.md#frequently-asked-questions)
- **Issues & ideas:** [GitHub Issues](https://github.com/chrissotraidis/astrohunter/issues/new/choose)

## For developers

AstroHunter is a SwiftUI Mac app (`app/`) over a 91-tool Python MCP server (`src/astrohunter/`, `uv run astrohunter-tools`) and standalone CLI agent (`uv run astrohunter-agent`), driven by official Codex, Claude Code, and local OpenAI-compatible harnesses.

~~~sh
uv sync
uv run pytest -q                 # offline tool tests
swift test --package-path app    # Mac app tests
app/scripts/bundle.sh            # build app/build/AstroHunter.app
app/scripts/test-copy.sh         # isolated test copy beside your real app
app/scripts/qa.sh                # every Mac check in one command
~~~

**Key docs:** [Reference & archives](docs/REFERENCE.md) · [Agent skill](skills/astrohunter/SKILL.md) · [Optional science tools](docs/SCIENCE.md) · [Design](docs/DESIGN.md) · [QA & releases](docs/QA.md) · [Parity with Dighouse](docs/PARITY.md) · [Contributing](CONTRIBUTING.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md) · [Agent rules](AGENTS.md)

## Citation and licence

If AstroHunter helps your work, cite it via [CITATION.cff](CITATION.cff) (or GitHub's "Cite this repository" button) and cite the missions and archives whose data you used. Released under the [Apache License 2.0](LICENSE); includes code adapted from [Dighouse](https://github.com/chrissotraidis/dighouse) (see [NOTICE](NOTICE)).

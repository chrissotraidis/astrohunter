# AstroHunter Reference Guide

Detailed reference moved out of the [README](../README.md): project folder layout, archive sources, mark CSV formats, FAQ, troubleshooting, and developer/MCP details.

## Inside a project

Each project is a folder in `~/AstroHunter` with its own git history. You can read it in Finder or any editor, export it as a zip for a colleague, or continue it with another agent.

~~~text
TIC 1504460/
├── PROJECT.md              the question and the rules the agent keeps
├── METHODOLOGY.md          the order of work for a star and lessons learned
├── case/                   the sealed case record (JSON written by the tools)
│   ├── README.md           what each file holds
│   ├── target.json         name, position (ICRS, J2000), and catalogue IDs
│   ├── observations.json   every file fetched, with URL, size, and SHA-256
│   ├── predictions/        one sealed file per prediction
│   ├── reveals/            what each window showed when held-back data opened
│   ├── windows/            points of each reduction around each window
│   ├── checks.json         catalogue and archive checks (matched / no_match / could_not_check)
│   ├── verification.json   G1-G8 verification gates (passed / failed / untested)
│   ├── corrections.json    dated corrections and superseded conclusions
│   ├── excluded.json       items explicitly excluded from a claim
│   ├── egress.json         logged archive query/byte totals and candidate cap
│   ├── opinions.json       second opinions from other models
│   ├── marks.json          your own marks on light curves and blinks
│   ├── decisions.json      who decided what, when, and why (including withdrawn entries)
│   └── follow-ups.json     local history of reports sent, replies, and observations
├── notes/                  run summaries and a dated log of every step
├── sources/                every paper and page read
├── reports/                search reports, share cards, and local drafts you review before sending
└── data/archive/           raw FITS files as MAST and IRSA serve them (kept out of git)
~~~

Every number on the Sky page comes from `case/`, and every file in `data/archive/` has its SHA-256 recorded in `case/observations.json`, so a case replays byte for byte on another Mac.

## Marks, exports, and follow-up logs

- **Light-curve & pixel exports:** On the Sky page, enlarge a light curve or adjust pixel contrast. **Export light curve CSV** saves loaded samples at the current bin size, ordered by BTJD. **Data -> All projects CSV** exports one row per sidebar project.
- **CSV mark import:** Choose a UTF-8 CSV up to 1 MB (max 1,000 rows). Use `time_btjd,note` for light curves or `season_index,x_px,y_px,note` for blinks (`note` is optional; seasons start at 0; pixels start at bottom-left; held-back seasons stay closed; any invalid row stops the import).
- **Ask about this mark:** Prefills an editable chat draft with the mark coordinates (imported CSV notes stay out of the draft).
- **Report follow-up:** **Data -> Report follow-up** logs past submissions, replies, and observations against a report version and SHA-256, with Undo. Nothing is transmitted.
- **Review decisions:** Opens from Home or Sky for revealed targets with exact TOI or eclipsing-binary matches, with Undo preserving withdrawn history in Records.
- **Additional data:** Select a DESI DR1 redshift match by full target ID to save its combined spectrum ([docs/SCIENCE.md](SCIENCE.md#desi-spectra)), or list/fetch TESS full-frame images and TESScut pixel time series on open sectors ([docs/SCIENCE.md](SCIENCE.md#tess-images)).

## Where finds go

You decide every find (**Artefact**, **Known object**, **Other star**, or **Worth a closer look**) with your reason. AstroHunter drafts local reports in `reports/` and never sends them for you.

| A find like this | Where people report it |
|---|---|
| A dip in a TESS star | [ExoFOP](https://exofop.ipac.caltech.edu/tess/) (TESS follow-up) |
| A new transient | [Transient Name Server](https://www.wis-tns.org/) |
| Something that moves | [Minor Planet Center](https://minorplanetcenter.net/) (ADES / SARC) |
| Community overlap / audit | [Skydex](https://skydex.org/) |

Related citizen-science projects on the same public data: [Planet Hunters TESS](https://www.zooniverse.org/projects/nora-dot-eisner/planet-hunters-tess) and [Backyard Worlds: Planet 9](https://www.zooniverse.org/projects/marckuchner/backyard-worlds-planet-9).

## Open data archives

Run `uv run pytest -m live` for live archive controls and `uv run python scripts/check_surveys.py` for extra survey probes. A failed archive check leaves the item open (`could_not_check`).

| Archive | What AstroHunter uses |
|---|---|
| [MAST](https://archive.stsci.edu/missions-and-data/tess/data-products) | TESS light curves (SPOC and QLP), target pixel files, calibrated full-frame images, TESScut cutouts, DV reports; Kepler/K2 light curves; Pan-STARRS1 cutouts |
| [Roman WFI (STScI S3)](https://archive.stsci.edu/missions-and-data/roman) | Public commissioning L2-L4 data over anonymous HTTPS/S3 with byte-range reads (MPC code `289`) |
| [IRSA](https://irsa.ipac.caltech.edu/) | NEOWISE single exposures in W2 (2014-2024), SPHEREx DR1 spectral footprints and byte-range reads (MPC code `288`), ZTF light curves / HATS |
| [ESA Gaia](https://gea.esac.esa.int/archive/) & [VizieR](https://vizier.cds.unistra.fr/) | Gaia DR3 and DR4 TAP sources (keeping Gaia DR3 `astCat` for MPC drafts), nearby stars on TESS pixels, VSX, Prša 2022 & IJspeert 2024 TESS EBs, LoTSS radio |
| [NOIRLab Data Lab](https://datalab.noirlab.edu/) | DECam NSC DR2 precovery measurements and DESI DR1 redshifts & SPARCL coadded spectra |
| [SIMBAD](https://simbad.cds.unistra.fr/simbad/) & [NASA/IPAC NED](https://ned.ipac.caltech.edu/) | Known stellar and extragalactic objects, paired with positive control queries |
| [NASA Exoplanet Archive](https://exoplanetarchive.ipac.caltech.edu/) & [ExoFOP](https://exofop.ipac.caltech.edu/tess/) | Known planets, TESS Objects of Interest, CTOIs, and follow-up entries |
| [CASDA](https://data.csiro.au/) | RACS-low2 radio cross-matching |
| [CDS HiPS](https://aladin.cds.unistra.fr/hips/) & [Aladin Lite](https://aladin.cds.unistra.fr/AladinLite/) | Zoomable DSS2 colour sky cutouts |
| [IMCCE SkyBoT](https://ssp.imcce.fr/webservices/skybot/), [MPC](https://minorplanetcenter.net/) & [JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) | Known solar-system objects and ground/space-observer ephemerides (`500@-211` Roman, `500@-288` SPHEREx) |
| [ALeRCE](https://alerce.science/) & [Lasair](https://lasair-lsst.lsst.ac.uk/) | Public ZTF / Rubin alert brokers (set `ASTROHUNTER_LASAIR_TOKEN` for Lasair) |
| [arXiv](https://arxiv.org/), [OpenAlex](https://openalex.org/), [TNS](https://www.wis-tns.org/) & [Skydex](https://skydex.org/) | Published papers, prior transient reports, and community overlap checks |

Please cite the archives and missions whose data you use. Each project's `notes/` lists them.

## Local models (Tyche-1, Ollama, LM Studio, MLX)

AstroHunter runs local OpenAI-compatible models on your Mac for both **main chats** (with all 91 shared MCP tools) and **second opinions**, at **$0 API cost**.

1. Start your local OpenAI-compatible server (for example, Ollama serving `tyche-1:latest` at `http://127.0.0.1:11434/v1`, or LM Studio / MLX on loopback).
2. In AstroHunter, open **Settings -> Account and models -> Local model** and click **Set up**.
3. Enter the loopback base URL (such as `http://127.0.0.1:11434/v1`) and model name (such as `tyche-1:latest`), then click **Save**.
4. Click **Use for chats** to run interactive searches with it, **Use for opinions** to use it for independent second opinions, or choose it directly from the chat composer pill (for example `tyche-1 · Local · Low`).

- **Reasoning effort & live thinking:** Local models support `minimal`, `low` (recommended default for models such as Tyche-1), `medium`, and `high` reasoning effort. While a reasoning model works, chat streams a collapsible **Thinking** row that folds automatically when the reply arrives.
- **Safety & local storage:** Only loopback addresses (`127.0.0.1`, `localhost`, `::1`; port `10100` blocked) are accepted. Local chat threads are stored in `~/Library/Application Support/AstroHunter/Local/threads.json`.
- **CLI usage:** Run the same local model from a terminal with `ASTROHUNTER_LOCAL_URL=http://127.0.0.1:11434/v1 uv run astrohunter-agent --model local/tyche-1:latest "Check TIC 1504460"`.

## Frequently asked questions

**Do I need to know astronomy?**
No. **Toolbox -> Start here** walks through real data one step at a time, explains each term where it first appears, and lets you practice spotting dips before searching on your own.

**What does it cost?**
The app and telescope data are free. Interactive searches run on your own ChatGPT (Codex) account, Claude (Claude Code) account, or a local OpenAI-compatible model on your Mac (such as Tyche-1 via Ollama, LM Studio, or MLX, at $0 API cost). Direct second opinions and unattended multi-hour runs use an OpenAI API key, an Anthropic API key, or a local server on your Mac ($0 API cost). You can set a per-project API spend cap (default $5) in **Settings -> Account and models**.

**Which models can I use?**
Any official OpenAI model through Codex, Claude Sonnet/Haiku/Opus through Anthropic's official Claude Code harness, or a loopback local OpenAI-compatible server (Ollama, LM Studio, MLX -- including reasoning models such as Tyche-1) for both main chats and second opinions, plus direct OpenAI / Anthropic APIs for second opinions and CLI runs. No third-party proxies are used, and second opinions should come from a different model than the agent.

**Where are my projects and how much disk space do they use?**
Each project lives in `~/AstroHunter` (changeable in **Settings -> Data and keys**). A TESS star with pixel files uses roughly 100 MB, mostly in `data/archive/`.

**What files can the AI agent access? Does AstroHunter need Desktop, Music, or iCloud Drive?**
No. AstroHunter does not need access to your Desktop, Documents, Music, Pictures, or iCloud Drive. If macOS ever asks for permission to one of those folders, click **Don't Allow** (unless you just picked a CSV or project folder stored there).

- **Codex** runs with `approvalPolicy: "never"`, `features.shell_snapshot=false`, and named permission profiles (`astrohunter` / `astrohunter_readonly`) that deny reads and writes across your home folder outside the active project directory (kernel-enforced by macOS Seatbelt). Older Codex versions without permission profiles fall back to legacy `workspace-write`, which blocks writes outside the project folder but allows reads; updating Codex restores full read confinement.
- **Claude Code** runs in `--restricted` mode with read-only file tools (`Read`, `Glob`, `Grep`) confined to the project folder and no shell or file-writing tools.
- **Local models** (`LocalHarness` / `astrohunter-agent`) expose only AstroHunter's 91 shared MCP tools with no shell or generic filesystem tools.
- **Local tools** (`astrohunter-tools`) access your project folder, download cache, and `keys.json`. See [SECURITY.md](../SECURITY.md) for full details.

**Does it work offline?**
Once a project's files are downloaded, yes: light curves, pixels, blinks, and records all work offline, and AI turns also work offline when using a local model (such as Tyche-1 via Ollama, LM Studio, or MLX). Downloading new observations, catalogue checks, sky images, and cloud AI turns need internet access.

**Can someone else verify my work?**
Yes. Share the project folder or use **Data -> Export project** for a zip containing the archive files. Anyone can open it in AstroHunter and replay the sealed predictions, reveals, checksums, and checks offline.

## Troubleshooting

| What you see | What to do |
|---|---|
| Installer cannot find `uv` or Xcode, or Swift reports missing `SwiftUIMacros` | Install full Xcode from the Mac App Store, open it once, install `uv`, and re-run `./install.sh`. |
| "Engine not running" in the sidebar | Open **Settings -> Account and models -> Restart**. First start downloads the Codex engine over the internet. |
| A check says "could not check" | That archive did not answer. It stays open (never counted as no match) and **Run the checks** retries it. |
| The sky map stays blank | DSS2 images load from CDS over the internet; the TESS coverage map works offline. |
| macOS asks for folder permission again after updating | Expected for self-built unsigned copies; allow once. The notarized release DMG keeps a stable Developer ID signature. |
| Something else | Run `app/scripts/qa.sh` and [open an issue](https://github.com/chrissotraidis/astrohunter/issues/new/choose) or ask in Discord (`#science-help`). |

## Architecture, MCP server, and Windows preview

~~~mermaid
flowchart LR
  App["AstroHunter.app<br/>SwiftUI, app/"] --> Harness["Codex, Claude Code,<br/>or local server"]
  App -- "direct MCP" --> Tools
  Harness -- MCP --> Tools["astrohunter-tools<br/>Python, src/astrohunter/"]
  Tools --> Archives["MAST · IRSA · VizieR · SIMBAD<br/>ExoFOP · SkyBoT · arXiv"]
  Tools --> Folder["Project folder<br/>case/, notes/, data/archive/"]
~~~

- **MCP server (`uv run astrohunter-tools`):** Exposes **91 shared tools** (including `case_status`, pre-project `whats_known` dossiers, spoiler guards, coverage-filtered `two_dip_orbits` and `sector_test_plan`, dip previews, orbit timelines, Gaia/TESS-grid sky cutouts, local null-result index, G1-G8 verification gates, paired controls, Roman WFI, SPHEREx, Gaia DR3/DR4, PS1, DECam/NSC, DESI DR1, LoTSS/RACS, and local draft writers). Ten desktop-only actions (decisions, second opinions, blind review) stay outside the shared list. Search all 91 tools in **Settings -> Tools**.
- **Standalone CLI agent:** `uv run astrohunter-agent --model openai/gpt-6-luna "Check TIC 1504460"` (or `--model local/tyche-1:latest` with `ASTROHUNTER_LOCAL_URL` set) runs the same shared tools over official OpenAI, Anthropic, or local OpenAI-compatible APIs with spend caps. Agent instructions live in [skills/astrohunter/SKILL.md](../skills/astrohunter/SKILL.md).
- **Optional science packages:** Isolated environments for KBMOD, HelioLinC, LEO-Vetter, TRICERATOPS, TLS, Photutils, `adam_core`, and IRSA Parquet inspection are documented in [docs/SCIENCE.md](SCIENCE.md).
- **Windows x64 preview:** Build an unsigned portable Python/Tk ZIP with `uv run python windows/package.py` or run from source. See [windows/README.md](../windows/README.md).
- **Research replay:** Original replay code is in [research/](../research) (`uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess`).

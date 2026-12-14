<p align="center">
  <img src="docs/images/icon.png" alt="AstroHunter's icon: a glowing star with a dark planet crossing it, above amber lines that bend into a dip beneath it" width="144" height="144">
</p>

<h1 align="center">AstroHunter</h1>

<p align="center">
  <strong>Find what changed in the sky, with your own AI, on your Mac.</strong><br>
  Pick a star, let an agent work through public telescope data, and decide what it found. Every step is kept so anyone can check it.
</p>

<p align="center">
  <img alt="Version 0.5.0" src="https://img.shields.io/badge/version-0.5.0-F2A33A">
  <img alt="macOS 14 or later on Apple silicon" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon-0A84FF?logo=apple">
  <img alt="Data: TESS, NEOWISE, Roman, SPHEREx, Gaia, DECam, PS1, ZTF" src="https://img.shields.io/badge/data-TESS%20%C2%B7%20Roman%20%C2%B7%20SPHEREx%20%C2%B7%20NEOWISE%20%C2%B7%20Gaia-1B2A4A">
  <img alt="Your own AI model" src="https://img.shields.io/badge/AI-your%20own%20model-30D158">
  <img alt="Licence: Apache 2.0" src="https://img.shields.io/badge/licence-Apache%202.0-8A93A6">
  <a href="https://discord.gg/xwHfUD2bxW"><img alt="Join the Discord" src="https://img.shields.io/badge/Discord-join-5865F2?logo=discord&logoColor=white"></a>
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> ·
  <a href="#your-first-hour">Your first hour</a> ·
  <a href="#what-you-can-do">What you can do</a> ·
  <a href="#how-a-search-stays-honest">How it stays honest</a> ·
  <a href="#inside-a-project">Inside a project</a> ·
  <a href="#questions">Questions</a> ·
  <a href="#for-developers">For developers</a>
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/images/wise-0855-motion.gif" alt="WISE 0855−0714: a ringed faint point moves across a field of fixed stars as the infrared images step through the years"><br><sub><b>Something moved.</b> WISE 0855−0714, a cold brown dwarf 7.4 light years away, crossing ten years of NEOWISE images. Three seasons predicted where it would be in the fourth, to within half a pixel.</sub></td>
    <td width="50%"><img src="docs/images/screens/folded.png" alt="TIC 1504460's light curve folded on 30.53 days: dips from sectors 62 and 89 line up at phase zero inside the shaded predicted window"><br><sub><b>Something dimmed, maybe.</b> TIC 1504460 dipped twice, 733 days apart. Folded on the 30.53-day orbit that allows, two later TESS sectors dip in the predicted window. The case stays open for a person to decide.</sub></td>
  </tr>
</table>

Space telescopes publish what they record. TESS measures millions of stars every few minutes, WISE photographed the whole sky in infrared for more than a decade, and Gaia tracks nearly two billion stars. Survey pipelines search this data for what they were built to find. A single dip, a faint point creeping across years of images, or a star that changed can still be waiting for someone to look.

AstroHunter puts an AI agent to work on that data, on your own ChatGPT or Claude account. It fetches the observations, writes down a prediction before opening the later data, measures what happened with code, checks every find against the archives and the published papers, and leaves the decision to you.

**Who it is for**

- **Curious newcomers.** The Toolbox's Start here takes you from your first light curve to a search of your own in five short steps, each on real data.
- **Amateur astronomers and citizen scientists.** Pick any star, screen many at once, and get a draft for ExoFOP, the Transient Name Server or the Minor Planet Center when something is worth a closer look.
- **Researchers.** Every measurement is made by code, every prediction is sealed before the data it predicts is opened, and the whole case is a folder of JSON that replays offline.

## Install

The app targets **macOS 14 or later on Apple silicon**. Building from source also requires a Mac that can run the build tools. We tested with Xcode 27.2.

| What | How to get it |
|---|---|
| Xcode | Install the full app from the Mac App Store and open it once. The standalone Command Line Tools can lack the SwiftUI macros needed to build AstroHunter. |
| uv, which runs AstroHunter's tools | `curl -LsSf https://astral.sh/uv/install.sh \| sh` |
| An AI model | A ChatGPT account (any plan with Codex), an OpenAI API key, or Claude Code |

Then get the code and run the installer:

~~~sh
git clone https://github.com/chrissotraidis/astrohunter.git
cd astrohunter
./install.sh
~~~

It checks your Mac, prepares the tools, builds the app, puts it in /Applications and opens it. The first build takes a few minutes. To update later, run `git pull && ./install.sh`. The old copy is moved to /tmp.

On first start AstroHunter sets up the astronomy tools and lets you sign in with ChatGPT (Codex), an OpenAI API key, or Claude (Claude Code) directly inside the app — each on its own official harness, with no third-party proxies. Settings, Account and models, also lets you add an Anthropic API key or a local vision server (Ollama, LM Studio, MLX) for direct second opinions and set a per-project API spend cap (default $5).

## Your first hour

Open **Toolbox, Start here**. It lists these five steps, ticks them off as you go, and starts each one with a single press.

| Step | What you do | Time |
|---|---|---|
| **1. Train your eye** | Practice spotting dips: five windows of a real TESS light curve, some with a dip added. Answer, then see what was there. | 5 minutes |
| **2. Follow a real case** | TIC 1504460 dipped twice, 733 days apart. Its prediction is saved and the later sectors held back. Reveal them, look at the pixels behind each window, run the checks and decide. | 10 minutes |
| **3. Catch something that moves** | WISE 0855−0714 crosses ten years of NEOWISE images. Three seasons predict where it is in the fourth. Blink the seasons and see if it lands. | 5 minutes |
| **4. See how the screen is scored** | Test it blind runs twelve cases whose answers are known. Judge the ones it would send you, then see what it found, missed and was fooled by. | 5 minutes |
| **5. Search on your own** | Name a star or click one on the sky, or press Find something and let the agent pick stars with public data and little on record. | As long as you like |

## What you can do

| | |
|---|---|
| **Pick a star** | By name, TIC or Gaia number, or position, or by clicking it on a sky of telescope images that zooms from the whole sky to one star |
| **Find something** | The agent picks stars with public data and little on record, tests them, and works for as long as you choose |
| **Screen many stars** | Up to 24 two-dip stars at once, each predicted first and measured by code, ranked in a grid of small light curves. No model is used |
| **See every window at a glance** | Each predicted window in one strip, coloured by what it showed, grouped by sector |
| **Look at a light curve** | Zoom, bin, fold on any period, and mark where you see a dip. Predicted windows are shaded |
| **See which star dimmed** | The target pixels around each window, coloured by light lost, with the Gaia stars on them |
| **Blink images** | NEOWISE seasons one after another, with contrast, zoom and a difference view, to catch something that moves |
| **Run the tools** | Box least squares periodogram, TESS data validation reports, ExoFOP, Gaia neighbours, Kepler, K2 and ZTF light curves |
| **Check the record** | The Records tab shows each step of the case, every file with its SHA-256 and every prediction with its seal |
| **Decide with the reasons in view** | For and against on a balance, each reason once with the predictions behind it, and four decisions that each say what they mean |
| **Test it blind** | Twelve cases with known answers, scored, so you know how often the screen finds a real signal and how often it is fooled |
| **Share** | A one-picture share card of a case, and the whole project as a folder or a zip a colleague can replay offline |

<table>
  <tr>
    <td width="50%"><img src="docs/images/screens/sky.png" alt="The Sky page of TIC 1504460: five predictions with a cell per window, and for the open one a strip of its windows by sector with the measured ones listed below"><br><sub><b>A star's Sky page.</b> Every window of a prediction in one strip, coloured by what it showed, and the measurements behind each.</sub></td>
    <td width="50%"><img src="docs/images/screens/records.png" alt="The Records tab: a chain of the case's steps with their counts, then the observations by sector, each file with a shortened SHA-256 to copy"><br><sub><b>The case record.</b> Each step with what it holds, and every file with its SHA-256.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/toolbox.png" alt="Toolbox, Start here: five steps from practising on light curves to a search of your own, each with a picture, a time and a button"><br><sub><b>Start here.</b> Five steps from your first light curve to a search of your own.</sub></td>
    <td width="50%"><img src="docs/images/screens/pixels.png" alt="An 11 by 11 grid of TESS pixels around TIC 1504460 in sector 89, the light loss beside the target cross and Gaia stars as dots"><br><sub><b>Which star dimmed.</b> Sector 89's light loss sits 0.6 pixel from the target.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/new-project.png" alt="New project: the whole sky in DSS2 colour images, with your projects marked"><br><sub><b>New project.</b> The sky in telescope images. Click a star to look it up.</sub></td>
    <td width="50%"><img src="docs/images/screens/test-it-blind.png" alt="Test it blind: case 1 of 3 put to you, a TESS window with its predicted dip shaded, and buttons for worth a closer look or not"><br><sub><b>Test it blind.</b> Judge a case without its answer, then see the score.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/decide.png" alt="Decide: a balance tipped toward 7 reasons for against 3 against, with the reasons listed in two columns and the predictions behind each"><br><sub><b>Decide.</b> The reasons for and against, counted on a balance and listed once each.</sub></td>
    <td width="50%"><img src="docs/images/screens/data.png" alt="The Data tab: 9 files, 107 MB, 5 sectors, all downloaded, a bar of the room each kind of file takes, and the files by sector"><br><sub><b>The data.</b> Every archive file by sector, with how much room each kind takes.</sub></td>
  </tr>
</table>

While the agent works, the mark beside the name and the indicator in the chat show a planet crossing its star, with the dip it makes drawn as it happens:

<p align="center"><img src="docs/images/working.png" alt="The working indicator at five moments of a transit, and the app's mark" width="640"></p>

## Look up a star and add marks

**What is this star?** shows the telescope image, survey coverage and available ExoFOP details. You can look without making a project or sending a chat.

On the Sky page, enlarge the light curve or adjust the contrast of the enlarged pixels. Export light curve CSV saves all loaded samples at the current bin size, ordered by BTJD. To import marks, choose a UTF-8 CSV up to 1 MB with at most 1,000 rows. Use `time_btjd,note` for the light curve or `season_index,x_px,y_px,note` for a blink. The note is optional. Seasons start at zero and pixel coordinates start at the bottom left. A bad row stops the whole import. Held-back seasons stay closed.

**Ask about this mark** adds the position to a draft you can edit before sending. Notes in an imported file stay out of the draft.

## How a search stays honest

Records and the verification report show the same checks. Catalogue clearance needs two different catalogues with positive controls for the same target. Pixel checks need independent images and a difference image. For older projects, rerun the checks to collect image identifiers.

These rules live in the tools, so they hold whichever model is running.

- **Code makes every measurement.** Periods, depths, positions and checksums are computed. A model proposes, explains and points at the evidence.
- **Predict, then look.** A prediction is sealed before the later data is opened, and cannot change afterwards.
- **Too little data is its own answer.** A window without enough observations gets no verdict, and a dip shallower than three times the noise around it is marked as within the noise.
- **Two reductions of one sector are one observation.**
- **A different model gives the second opinion,** from the same evidence, without seeing the first. An opinion examines supplied measurements. G8 requires separate replication. Older automatic G8 results based on agreement alone now appear as untested. Regenerate old verification reports to see this change.
- **Nothing is called a discovery.** A record says what was searched and what matched.
- **A person decides and a person sends.** AstroHunter drafts reports for ExoFOP, the Transient Name Server or the Minor Planet Center, and never sends one itself.
- **Every file is kept with its SHA-256,** so a case replays byte for byte on another Mac.

AstroHunter cannot confirm a planet or a brown dwarf. That takes telescope time and spectra. It can show that a find is worth a closer look, with the evidence to back it. Its accuracy on stars nobody has studied is not measured. The blind tests report what it finds and misses on known cases.

**Test it blind** shows which counts fell below the saved baseline after review or when you choose to see the score. [Run the same comparison from the command line](docs/QA.md#compare-a-fresh-blind-run). It keeps separate runs even when they finish in the same minute. A case takes one signed answer. A partial run or a failed archive check cannot replace the baseline. Only the desktop connection offers scorecard review, baseline changes, practice, second opinions and target decisions.

**Data → Report follow-up** keeps a local history of past submissions, replies and observations. Choose a report version and write a note. The app saves the report name and SHA-256 with your name and the time. If a report changes, choose the earlier version to log a reply to it. Enter a reason to undo your own latest entry on that version. These notes travel with a handover. Nothing is sent.

On Mac, a separate second opinion keeps the app busy and prevents idle system sleep until the last request finishes. **Settings → About → Report a problem** opens a GitHub draft with versions and tool status. Raw error text, model names and performance logs stay out of the link. Check what you add before sending.

Saving and revealing a prediction take turns under the same project lock. A gap in the file numbers cannot cause a later prediction to be overwritten. A reveal must match the original prediction seal and the exact list of observations before the tools open its data.

The blink viewer rebuilds missing image stacks from the archived exposures in a handover. It checks their SHA-256 values when rebuilding. The held-back season stays hidden until reveal. The three training seasons must be distinct, in order and earlier than the one being predicted.

**DESI spectra.** Select a DR1 redshift match by its full target ID to [save the combined spectrum](docs/SCIENCE.md#desi-spectra) with its mask, inverse variance, units and checksum.

**TESS images.** The shared tools can [list calibrated full frames or fetch a pixel time series](docs/SCIENCE.md#tess-images) for the project target. Data shows the files and any checksum warnings. Use an open sector for this work. Opening its full-frame pixels rules out using the same sector for a future blind test in this project.

## Inside a project

Each project is one folder in ~/AstroHunter, with its own git history. You can read it in Finder or any editor, send it to a colleague, or carry it on with another agent. The project's overview in the app lists the same files, and each row opens the place in the app that shows it.

~~~text
TIC 1504460/
├── PROJECT.md           the question, and the rules the agent keeps
├── METHODOLOGY.md       the order of work for a star, and lessons learned here
├── case/                the case record, as JSON written by the tools
│   ├── README.md        what each file below holds
│   ├── target.json      name, position (ICRS, J2000) and catalogue numbers
│   ├── observations.json   every file fetched, with its address, size and SHA-256
│   ├── predictions/     one sealed file per prediction
│   ├── reveals/         what each window showed when the held-back data opened
│   ├── windows/         the points of each reduction around each window
│   ├── checks.json      catalogue and archive checks: matched, no match, could not check
│   ├── verification.json   G1–G8 verification gates (passed, failed, untested) and caveats
│   ├── corrections.json dated corrections and superseded conclusions
│   ├── excluded.json    items explicitly left out of a claim
│   ├── egress.json      logged archive query/byte totals and candidate cap
│   ├── opinions.json    second opinions from other models
│   ├── marks.json       your own marks on light curves and blinks
│   ├── decisions.json   who decided what, when and why (including withdrawn entries)
│   └── follow-ups.json  local history of reports sent, replies and observations
├── notes/               run summaries and a dated log of every step
├── sources/             every paper and page read
├── reports/             the search report, share cards and drafts only you send
└── data/archive/        the FITS files as MAST and IRSA serve them (kept out of git)
~~~

**If you are new,** read PROJECT.md and the newest run summary in notes/. Everything else is shown in the app.

**If you want to check the work,** case/README.md describes each file. Every number on the Sky page comes from a file in case/, and every file in data/archive/ has its SHA-256 in case/observations.json, so it can be fetched again and compared.

Projects made with an earlier version are given this layout the next time the tools open them. Your own lessons and notes are kept.

## When you find something

You decide every find: Artefact, Known object, Other star or Worth a closer look, with your reason. A find worth a closer look gets a draft report for the people who follow it up. You read it and send it yourself.

| A find like this | Goes to |
|---|---|
| A dip in a TESS star | [ExoFOP](https://exofop.ipac.caltech.edu/tess/), where observers follow up TESS candidates |
| A new transient | The [Transient Name Server](https://www.wis-tns.org/), the official list of new supernovae and other sudden brightenings |
| Something that moves | The [Minor Planet Center](https://minorplanetcenter.net/), where positions of asteroids and comets are reported |

People also look at the same data in [Planet Hunters TESS](https://www.zooniverse.org/projects/nora-dot-eisner/planet-hunters-tess) and [Backyard Worlds: Planet 9](https://www.zooniverse.org/projects/marckuchner/backyard-worlds-planet-9) on Zooniverse.

## Questions

Join [Kahris on Discord](https://discord.gg/xwHfUD2bxW) and choose **Citizen Science** when you join or later under **Channels & Roles**. AstroHunter and Dighouse share **science-help** for support, **science-chat** for discussions and **science-news** for releases.

<details>
<summary><b>Do I need to know astronomy?</b></summary>

No. Start here in the Toolbox walks through real data a step at a time, every term is explained where it first appears, and Practice spotting dips trains your eye, telling you after each answer what was there.

</details>

<details>
<summary><b>What does it cost?</b></summary>

The app and the telescope data are free. Interactive searches run on your own ChatGPT (Codex) or Claude (Claude Code) account, and direct second opinions or unattended multi-hour sessions use an OpenAI API key, an Anthropic API key, or a local vision server on your Mac ($0 API cost). Settings, Account and models lets you set a per-project API spend cap (default $5), and the gauge beside the model shows how much of your active plan window is left.

</details>

<details>
<summary><b>Which models can I use?</b></summary>

Any official OpenAI model from your Codex sign-in, Claude Sonnet, Haiku or Opus directly through Anthropic's official Claude Code harness, or an OpenAI API key, Anthropic API key or local vision server for second opinions. Each provider runs on its own official endpoint with no third-party proxies, and the second opinion always comes from a different model than the one that made the prediction.

</details>

<details>
<summary><b>Where are my projects, and how much space do they take?</b></summary>

Each project is a folder in ~/AstroHunter (Settings, Data and keys, changes it), laid out as in [Inside a project](#inside-a-project). A TESS star with its pixel files takes about 100 MB, almost all of it in data/archive/.

</details>

<details>
<summary><b>Does it work offline?</b></summary>

Once a project's files are downloaded, yes: light curves, pixels and records redraw without a connection. Fetching new data, the catalogue checks, the sky images and the AI need the internet.

</details>

<details>
<summary><b>Could I find something new?</b></summary>

Possibly, and most finds will not be. People outside survey teams have found brown dwarfs in WISE images and planet candidates in TESS light curves. If you decide a find is worth a closer look, AstroHunter drafts a report for the right place, and you read and send it yourself.

</details>

<details>
<summary><b>Can someone else check my work?</b></summary>

Yes. Send the project folder, or Data, Export project for a zip with the archive files. The other person opens it in AstroHunter and sees each prediction with its seal, each reveal, check and decision, and can replay the measurements from the same files. Without the app, case/README.md explains every file.

</details>

## Troubleshooting

| What you see | What to do |
|---|---|
| The installer cannot find uv or Xcode, or Swift reports a missing SwiftUIMacros plugin | Follow [Install](#install) and run `./install.sh` again. The installer can use Xcode in Applications without changing your system settings. |
| "Engine not running" in the sidebar | Settings, Account and models, Restart. The first start downloads the Codex engine, which needs the internet |
| A check says "could not check" | The archive did not answer. It stays open, never counts as nothing found, and Run the checks tries again |
| The sky map stays blank | It loads its images from CDS over the internet. The Where TESS looked map works offline |
| macOS asks for permission to read a folder again after an update | Expected when the app is built without a developer certificate. Allow it once |
| Something else | Run `uv run pytest -q` and `cd app && swift test` to check the install, and [open an issue](https://github.com/chrissotraidis/astrohunter/issues/new/choose) with what you saw |

## Open data

SPHEREx searches use image footprints. Radio checks use LoTSS through VizieR and RACS-low2 through CASDA. Run `uv run pytest -m live` for known examples and `uv run python scripts/check_surveys.py` for additional service checks. A failed service check leaves the search open.

| Archive | What AstroHunter uses |
|---|---|
| [MAST](https://archive.stsci.edu/missions-and-data/tess/data-products) | TESS light curves (SPOC and QLP), target pixel files, calibrated full-frame images, TESScut series and data validation reports; Kepler and K2 light curves; Pan-STARRS1 stack cutouts |
| [Roman WFI (STScI S3)](https://archive.stsci.edu/missions-and-data/roman) | Public commissioning L2–L4 data over anonymous HTTPS/S3 with byte-range reads and STScI dataset caveats (MPC code `289`) |
| [IRSA](https://irsa.ipac.caltech.edu/) | NEOWISE single exposures in W2 (2014–2024), SPHEREx DR1 spectral footprints and byte-range reads (MPC code `288`), and ZTF light curves / HATS |
| [ESA Gaia](https://gea.esac.esa.int/archive/) & [VizieR](https://vizier.cds.unistra.fr/) | Gaia DR3 and DR4 TAP sources (keeping Gaia DR3 `astCat` for MPC drafts), nearby stars on TESS pixels, VSX, Prša 2022 and IJspeert 2024 TESS eclipsing binaries, and LoTSS radio |
| [NOIRLab Data Lab](https://datalab.noirlab.edu/) | DECam NSC DR2 single-epoch precovery measurements and DESI DR1 redshift tables & SPARCL coadded spectra |
| [SIMBAD](https://simbad.cds.unistra.fr/simbad/) & [NASA/IPAC NED](https://ned.ipac.caltech.edu/) | Known stellar and extragalactic objects, paired with control queries |
| [NASA Exoplanet Archive](https://exoplanetarchive.ipac.caltech.edu/) & [ExoFOP](https://exofop.ipac.caltech.edu/tess/) | Known planets, TESS Objects of Interest and follow-up records |
| [CASDA](https://data.csiro.au/) | RACS-low2 radio cross-matching |
| [CDS HiPS](https://aladin.cds.unistra.fr/hips/) & [Aladin Lite](https://aladin.cds.unistra.fr/AladinLite/) | The zoomable DSS2 sky |
| [IMCCE SkyBoT](https://ssp.imcce.fr/webservices/skybot/), [MPC](https://minorplanetcenter.net/) & [JPL Horizons](https://ssd.jpl.nasa.gov/horizons/) | Known solar system objects and ground/space-observer ephemerides (`500@-211` Roman, `500@-288` SPHEREx) |
| [ALeRCE](https://alerce.science/) & [Lasair](https://lasair-lsst.lsst.ac.uk/) | Public ZTF/Rubin alert broker searches |
| [arXiv](https://arxiv.org/), [OpenAlex](https://openalex.org/), [TNS](https://www.wis-tns.org/) & [Skydex](https://skydex.org/) | Published papers, prior transient reports and community overlap checks |

Please cite the archives and missions whose data you use. Each project's Notes list them.

## For developers

AstroHunter is a SwiftUI app driving official local harnesses (OpenAI's Codex and Anthropic's Claude Code), with its 90 shared astronomy and verification tools as a Python server that speaks the Model Context Protocol (MCP) directly to both the app and the harnesses.

~~~mermaid
flowchart LR
  App["AstroHunter.app<br/>SwiftUI, app/"] --> Harness["Codex or Claude Code<br/>your model"]
  App -- "direct MCP" --> Tools
  Harness -- MCP --> Tools["astrohunter-tools<br/>Python, src/astrohunter/"]
  Tools --> Archives["MAST · IRSA · VizieR · SIMBAD<br/>ExoFOP · SkyBoT · arXiv"]
  Tools --> Folder["Project folder<br/>case/, notes/, data/archive/"]
~~~

~~~sh
uv sync
uv run pytest -q                 # the tools, offline
swift test --package-path app    # the app
app/scripts/bundle.sh            # build app/build/AstroHunter.app
app/scripts/test-copy.sh         # a copy with its own settings and projects, to run beside the real one
app/scripts/qa.sh                # every check in one command
~~~

### Mac workflows and exports

- **Toolbox → What it can read:** click the sky to estimate TESS coverage. Zoom up to 8×, drag to pan and click the scale to reset. Use Layers to toggle TESS shading, the ecliptic and Milky Way, or project stars. The two-degree grid cannot establish whether a particular star has observations; check the archive for that.
- **Review decisions:** opens from Home or Sky. Select individual targets with exact TIC matches from the eclipsing binary or TOI catalogue, check the evidence, give a reason and press **Agree** to record them as known objects. Only measured, revealed cases qualify. **Undo** withdraws your latest decision and keeps the history in Records. Regenerate any earlier reports after a change. The app's direct connection holds the two decision tools; the standard MCP server omits both.
- **Data → All projects CSV:** saves one row per sidebar project to a file you choose (kept out of individual reports). Updates verify the signing team, app identifier and release version before automatic or manual installation.
- **Project history:** Sources shows the latest finding for a title while the read log preserves earlier entries. Run summaries saved in the same minute receive distinct filenames and index entries.
- **Find a tool:** in Settings → Tools, search the 90 shared tools by name or description ([example search for `tess_`](docs/loops/parity/tool-search.png)). Ten desktop-only actions, including decisions and second opinions, stay outside the shared list.

### Optional science checks and archive access

- [Optional science checks](docs/SCIENCE.md) run in two isolated environments for KBMOD, HelioLinC, LEO-Vetter, TRICERATOPS, transit least squares, Photutils and `adam_core` (results never auto-pass a gate). The same tool inspects one public NEOWISE Parquet or ZTF DR24 HATS partition at a time, and Roman/SPHEREx verify returned HTTP byte ranges before accepting a slice.
- For Lasair set `ASTROHUNTER_LASAIR_TOKEN` before launching the tools. ALeRCE searches ZTF. Python 3.12 or later uses the public NOIRLab SQL service for DESI and DECam (DECam matches require both the linked NSC object position and its measurement in the cone, which can miss unlinked or fast-moving sources).

### Windows x64 preview

Build an unsigned portable ZIP with `uv run python windows/package.py` or run from source. The ZIP bundles Python and Tk. See [windows/README.md](windows/README.md) for setup and limits (project browsing, notes, source history, local verification reports, findings exports, TESS downloads, sealed transit and NEOWISE motion predictions, reveals, blink playback, blind review and baseline comparison, verification records, catalogue review with Undo, light curves, CSV export and local chat). Native Windows launch still needs verification on a Windows machine.

### Command line and MCP

`uv run astrohunter-tools` starts the MCP server so Claude Code, Codex, or any MCP harness can use the 90 shared tools (covering pre-project `whats_known` dossiers, spoiler guards, coverage-filtered `two_dip_orbits` and `sector_test_plan`, dip previews, orbit timelines, nearby-star TESS-grid cutouts, local null-result indexing, G1–G8 verification gates, paired control queries, Roman WFI anonymous S3, SPHEREx DR1, Gaia DR3/DR4, Pan-STARRS1, DECam/NSC precovery, DESI DR1 / SPARCL, LoTSS / RACS-low2, and human-gated Skydex/ADES/SARC/TNS local draft writers), and `uv run astrohunter-agent --model openai/gpt-6-luna "Check TIC 1504460"` runs a standalone provider-agnostic agent loop over the official OpenAI, Anthropic, or local OpenAI-compatible APIs with spend caps. The agent's guide is [skills/astrohunter/SKILL.md](skills/astrohunter/SKILL.md).

**Where things are.** [docs/DESIGN.md](docs/DESIGN.md) covers the look, [docs/QA.md](docs/QA.md) the checks and the release steps, and [docs/loops](docs/loops) the build and visual plans with what was checked in the running app. [docs/PARITY.md](docs/PARITY.md) compares AstroHunter with [Dighouse](https://github.com/chrissotraidis/dighouse), its sister app for open archaeology, whose layout and way of checking finds it shares. The research behind the first star is in [research/](research), and replays with `uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess`. Rules for agents working here are in [AGENTS.md](AGENTS.md).

## Contributing

Bugs, ideas and archives to add are welcome as [issues](https://github.com/chrissotraidis/astrohunter/issues/new/choose). [CONTRIBUTING.md](CONTRIBUTING.md) covers building from source and the checks, [SECURITY.md](SECURITY.md) how to report a security problem privately, and [CHANGELOG.md](CHANGELOG.md) what changed in each version.

## Citing AstroHunter

If AstroHunter helped your work, cite it with the details in [CITATION.cff](CITATION.cff). GitHub's "Cite this repository" button gives them in APA and BibTeX. Please also cite the missions and archives whose data you used.

## Licence

AstroHunter is released under the [Apache License 2.0](LICENSE). It includes code from [Dighouse](https://github.com/chrissotraidis/dighouse), under the same licence. See [NOTICE](NOTICE).

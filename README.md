<p align="center">
  <img src="docs/images/icon.png" alt="AstroHunter's icon: a glowing star with a dark planet crossing it, above amber lines that bend into a dip beneath it" width="144" height="144">
</p>

<h1 align="center">AstroHunter</h1>

<p align="center">
  <strong>Find what changed in the sky, with your own AI, on your Mac.</strong><br>
  Pick a star, let an agent work through public telescope data, and decide what it found. Every step is kept so anyone can check it.
</p>

<p align="center">
  <img alt="Version 0.3.0" src="https://img.shields.io/badge/version-0.3.0-F2A33A">
  <img alt="macOS 14 or later on Apple silicon" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon-0A84FF?logo=apple">
  <img alt="Data: TESS, NEOWISE, Gaia, Kepler, ZTF" src="https://img.shields.io/badge/data-TESS%20%C2%B7%20NEOWISE%20%C2%B7%20Gaia%20%C2%B7%20Kepler%20%C2%B7%20ZTF-1B2A4A">
  <img alt="Your own AI model" src="https://img.shields.io/badge/AI-your%20own%20model-30D158">
  <img alt="Licence: Apache 2.0" src="https://img.shields.io/badge/licence-Apache%202.0-8A93A6">
</p>

<p align="center">
  <a href="#install"><b>Install</b></a> ·
  <a href="#your-first-ten-minutes">First ten minutes</a> ·
  <a href="#what-you-can-do">What you can do</a> ·
  <a href="#how-a-search-stays-honest">How it stays honest</a> ·
  <a href="#questions">Questions</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="#open-data">Open data</a>
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/images/wise-0855-motion.gif" alt="WISE 0855−0714: a ringed faint point moves across a field of fixed stars as the infrared images step through the years"><br><sub><b>Something moved.</b> WISE 0855−0714, a cold brown dwarf 7.4 light years away, crossing ten years of NEOWISE images. Three seasons predicted where it would be in the fourth, to within half a pixel.</sub></td>
    <td width="50%"><img src="docs/images/screens/folded.png" alt="TIC 1504460's light curve folded on 30.53 days: dips from sectors 62 and 89 line up at phase zero inside the shaded predicted window"><br><sub><b>Something dimmed, maybe.</b> TIC 1504460 dipped twice, 733 days apart. Folded on the 30.53-day orbit that allows, two later TESS sectors dip in the predicted window. The case stays open for a person to decide.</sub></td>
  </tr>
</table>

Space telescopes publish what they record. TESS measures millions of stars every few minutes, WISE photographed the whole sky in infrared for more than a decade, and Gaia tracks nearly two billion stars. Survey pipelines search this data for what they were built to find. A single dip, a faint point creeping across years of images, or a star that changed can still be waiting for someone to look.

AstroHunter puts an AI agent to work on that data, on your own ChatGPT or Claude account. It fetches the observations, writes down a prediction before opening the later data, measures what happened with code, checks every find against the archives and the published papers, and leaves the decision to you.

## Install

You need a Mac with **macOS 14 or later on Apple silicon**, and three free things:

1. **Xcode's command line tools:** `xcode-select --install`
2. **uv**, which runs AstroHunter's tools: `curl -LsSf https://astral.sh/uv/install.sh | sh`
3. **A ChatGPT account** (any plan with Codex), **an OpenAI API key**, or **Claude Code** for the AI.

Then get the code and run the installer:

~~~sh
git clone https://github.com/chrissotraidis/astrohunter.git
cd astrohunter
./install.sh
~~~

It checks your Mac, prepares the tools, builds the app, puts it in /Applications and opens it. The first build takes a few minutes. To update later, run `git pull && ./install.sh`; the old copy is moved to /tmp, not deleted.

On first start AstroHunter fetches the Codex engine, then asks you to sign in or choose a model. Settings, Account and models, lets you change both later.

## Your first ten minutes

1. **Start your first project.** Home offers TIC 1504460, a real star that dipped twice in TESS. One press sets up its project with a prediction already saved and the later data held back.
2. **Reveal.** On the star's Sky page, press **Reveal later data**. The held-back sectors open and every predicted window is measured by code: dims, no dip, too little data, or within the noise.
3. **Look.** Zoom and fold the light curve on the orbit, and open the pixels behind a window to see which star lost the light.
4. **Check.** **Run the checks** searches SIMBAD, the variable star index, the TESS eclipsing binaries, TESS Objects of Interest and arXiv. **Ask a second opinion** has a different model look at the same evidence.
5. **Decide.** Artefact, Known object, Other star, or Worth a closer look, with your reason. Your name goes on the record.

Then try **Practice spotting dips** on Home to train your eye, or **Pick a star** to start on your own target.

## What you can do

| | |
|---|---|
| **Pick a star** | By name, TIC or Gaia number, or position, or by clicking it on a sky of telescope images that zooms from the whole sky to one star |
| **Find something** | The agent picks stars with public data and little on record, tests them, and works for as long as you choose |
| **Screen many stars** | Up to 24 two-dip stars at once, each predicted first and measured by code, ranked in a grid of small light curves. No model is used |
| **Look at a light curve** | Zoom, bin, fold on any period, and mark where you see a dip. Predicted windows are shaded |
| **See which star dimmed** | The target pixels around each window, coloured by light lost, with the Gaia stars on them |
| **Blink images** | NEOWISE seasons one after another, with contrast, zoom and a difference view, to catch something that moves |
| **Run the tools** | Box least squares periodogram, TESS data validation reports, ExoFOP, Gaia neighbours, Kepler, K2 and ZTF light curves |
| **Test it blind** | Twelve cases with known answers, scored, so you know how often the screen finds a real signal and how often it is fooled |
| **Share** | A one-picture share card of a case, and the whole project as a folder or a zip a colleague can replay offline |

<table>
  <tr>
    <td width="50%"><img src="docs/images/screens/sky.png" alt="The Sky page of TIC 1504460: five predictions, and for the open one each window's measurement by sector and reduction"><br><sub><b>A star's Sky page.</b> Each prediction, and what every window showed in each reduction.</sub></td>
    <td width="50%"><img src="docs/images/screens/pixels.png" alt="An 11 by 11 grid of TESS pixels around TIC 1504460 in sector 89, the light loss beside the target cross and Gaia stars as dots"><br><sub><b>Which star dimmed.</b> Sector 89's light loss sits 0.6 pixel from the target.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/new-project.png" alt="New project: the whole sky in DSS2 colour images, with your projects marked"><br><sub><b>New project.</b> The sky in telescope images; click a star to look it up.</sub></td>
    <td width="50%"><img src="docs/images/screens/home.png" alt="Home: where you left off, the projects waiting for your decision, and the ways to start a search"><br><sub><b>Home.</b> What waits for you, and the ways to start.</sub></td>
  </tr>
</table>

While the agent works, the mark beside the name and the indicator in the chat show a planet crossing its star, with the dip it makes drawn as it happens:

<p align="center"><img src="docs/images/working.png" alt="The working indicator at five moments of a transit, and the app's mark" width="640"></p>

## How a search stays honest

These rules live in the tools, so they hold whichever model is running.

- **Code makes every measurement.** Periods, depths, positions and checksums are computed. A model proposes, explains and points at the evidence.
- **Predict, then look.** A prediction is sealed before the later data is opened, and cannot change afterwards.
- **Too little data is its own answer.** A window without enough observations cannot be given a verdict, and a dip shallower than three times the noise around it is marked as within the noise.
- **Two reductions of one sector are one observation.**
- **A different model gives the second opinion,** from the same evidence, without seeing the first.
- **Nothing is called a discovery.** A record says what was searched and what matched.
- **A person decides and a person sends.** AstroHunter drafts reports for ExoFOP, the Transient Name Server or the Minor Planet Center, and never sends one itself.
- **Every file is kept with its SHA-256,** so a case replays byte for byte on another Mac.

It cannot confirm a planet or a brown dwarf; that takes telescope time and spectra. It can show that a find is worth a closer look, with the evidence to back it. Its accuracy on stars nobody has studied is not measured; the blind tests report what it finds and misses on known cases.

## Questions

<details>
<summary><b>Do I need to know astronomy?</b></summary>

No. The first project walks through one real star, every term is explained where it first appears, and Practice spotting dips trains your eye on real TESS data with dips added, telling you after each answer what was there.

</details>

<details>
<summary><b>What does it cost?</b></summary>

The app and the telescope data are free. The AI runs on your own ChatGPT, OpenAI API or Claude account, so a search counts toward your plan. The gauge beside the model shows how much of your plan is left.

</details>

<details>
<summary><b>Which models can I use?</b></summary>

Any model your Codex sign-in or OpenAI key reaches, or Claude through Claude Code. The second opinion must come from a different model, and Claude Sonnet is used for it when available.

</details>

<details>
<summary><b>Where are my projects, and how much space do they take?</b></summary>

Each project is a folder in ~/AstroHunter (Settings, Data and keys, changes it): Markdown and JSON records under git, with the downloaded files in data/. A TESS star with its pixel files takes about 100 MB.

</details>

<details>
<summary><b>Does it work offline?</b></summary>

Once a project's files are downloaded, yes: light curves, pixels and records redraw without a connection. Fetching new data, the catalogue checks, the sky images and the AI need the internet.

</details>

<details>
<summary><b>Could I find something new, and what then?</b></summary>

Possibly, and most finds will not be. People outside survey teams have found brown dwarfs in WISE images and planet candidates in TESS light curves. If you decide a find is worth a closer look, AstroHunter drafts a report for the right place, such as ExoFOP for a TESS candidate, and you read and send it yourself.

</details>

<details>
<summary><b>Can someone else check my work?</b></summary>

Yes. Send the project folder, or Data, Export project for a zip. The other person opens it in AstroHunter and sees each prediction with its seal, each reveal, check and decision, and can replay the measurements from the same files.

</details>

## Troubleshooting

| What you see | What to do |
|---|---|
| The installer says uv or Xcode's tools are missing | Install them as shown under Install, then run `./install.sh` again |
| "Engine not running" in the sidebar | Settings, Account and models, Restart. The first start downloads the Codex engine, which needs the internet |
| A check says "could not check" | The archive did not answer. It stays open, never counts as nothing found, and Run the checks tries again |
| The sky map stays blank | It loads its images from CDS over the internet; the Where TESS looked map works offline |
| macOS asks for permission to read a folder again after an update | Expected when the app is built without a developer certificate; allow it once |
| Something else | Run `uv run pytest -q` and `cd app && swift test` to check the install, and open an issue with what you saw |

## Open data

| Archive | What AstroHunter uses |
|---|---|
| [MAST](https://archive.stsci.edu/missions-and-data/tess/data-products) | TESS light curves (SPOC and QLP), target pixel files and data validation reports; Kepler and K2 light curves |
| [IRSA](https://irsa.ipac.caltech.edu/) | NEOWISE single exposures in W2, 2014 to 2024; ZTF light curves |
| [Gaia DR3](https://gea.esac.esa.int/archive/) via [VizieR](https://vizier.cds.unistra.fr/) | The stars around a target, drawn on its pixels |
| [SIMBAD](https://simbad.cds.unistra.fr/simbad/) and VizieR | What is known about a star, the variable star index and the TESS eclipsing binaries |
| [NASA Exoplanet Archive](https://exoplanetarchive.ipac.caltech.edu/) and [ExoFOP](https://exofop.ipac.caltech.edu/tess/) | Known planets, TESS candidates and their follow-up |
| [CDS HiPS](https://aladin.cds.unistra.fr/hips/) and [Aladin Lite](https://aladin.cds.unistra.fr/AladinLite/) | The zoomable DSS2 sky |
| [IMCCE SkyBoT](https://ssp.imcce.fr/webservices/skybot/) | Known asteroids near a position at a date |
| [arXiv](https://arxiv.org/) and [OpenAlex](https://openalex.org/) | The published papers |

Please cite the archives and missions whose data you use; each project's Notes list them.

## For developers

AstroHunter is a SwiftUI app (`app/`) driving the Codex engine, with its astronomy tools as a Python MCP server (`src/astrohunter/`). It shares its layout and way of checking finds with [Dighouse](https://github.com/chrissotraidis/dighouse), its sister app for open archaeology.

~~~sh
uv sync
uv run pytest -q              # the tools, offline
cd app && swift test          # the app
scripts/bundle.sh             # build app/build/AstroHunter.app, from app/
scripts/test-copy.sh          # a copy with its own settings and projects, for checks beside the real one
~~~

The build and visual plans, with what was checked in the running app, are in [docs/loops](docs/loops); the comparison with Dighouse in [docs/PARITY.md](docs/PARITY.md); the research behind the first star in [research/](research), which replays with `uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess`. Rules for agents working here are in [AGENTS.md](AGENTS.md).

## Citing AstroHunter

If AstroHunter helped your work, cite it with the details in [CITATION.cff](CITATION.cff) (GitHub's "Cite this repository" button gives them in APA and BibTeX), and cite the missions and archives whose data you used.

## Contributing

Bugs, ideas and archives to add are welcome as issues. [CONTRIBUTING.md](CONTRIBUTING.md) covers building from source and the checks, [SECURITY.md](SECURITY.md) how to report a security problem privately, and [CHANGELOG.md](CHANGELOG.md) what changed in each version.

## Licence

AstroHunter is released under the [Apache License 2.0](LICENSE). It includes code from [Dighouse](https://github.com/chrissotraidis/dighouse), under the same licence. See [NOTICE](NOTICE).


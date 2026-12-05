<p align="center">
  <img src="docs/images/icon.png" alt="AstroHunter app icon: an amber telescope reticle around a glowing star, a dark planet crossing its face, and an amber line inside the reticle that dips as the star's light drops" width="144" height="144">
</p>

<h1 align="center">AstroHunter</h1>

<p align="center">
  <strong>Agentic open astronomy on your Mac.</strong><br>
  Pick a star or a patch of sky, put your own AI model to work on public telescope data, and find out what changed. Every step is kept so someone else can check it.
</p>

<p align="center">
  <img alt="Status: in development" src="https://img.shields.io/badge/status-in%20development-F2A33A">
  <img alt="macOS 14 or later on Apple silicon" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon-0A84FF?logo=apple">
  <img alt="Data: TESS, WISE, Gaia" src="https://img.shields.io/badge/data-TESS%20%C2%B7%20WISE%20%C2%B7%20Gaia-1B2A4A">
  <img alt="Your own AI model" src="https://img.shields.io/badge/AI-your%20own%20model-30D158">
  <a href="https://github.com/chrissotraidis/dighouse"><img alt="Sister app: Dighouse" src="https://img.shields.io/badge/sister%20app-Dighouse-8B5E3C"></a>
</p>

<p align="center">
  <a href="#what-you-can-look-for"><b>What you can look for</b></a> ·
  <a href="#how-an-investigation-works">How it works</a> ·
  <a href="#rules-the-tools-enforce">Rules</a> ·
  <a href="#what-it-cannot-do">Limits</a> ·
  <a href="#questions-people-ask">Questions</a> ·
  <a href="#open-data">Open data</a> ·
  <a href="#where-the-work-stands">Where the work stands</a>
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/images/wise-0855-motion.gif" alt="WISE 0855−0714: a ringed faint point moves across a field of fixed stars as the infrared images step through the years"><br><sub><b>Something moved.</b> WISE 0855−0714, a cold brown dwarf 7.4 light years away, in 36 public WISE exposures over 9.9 years. It crossed about 80 arcseconds. Three dates predicted where it would be on the fourth to within half a pixel.</sub></td>
    <td width="50%"><img src="docs/images/predicted-windows.png" alt="TIC 1504460 around two predicted transit windows in TESS sectors 88 and 89, each from two reductions: in sector 88 the reductions disagree, in sector 89 both dim inside the window"><br><sub><b>Something dimmed, maybe.</b> TIC 1504460 dipped twice, 733 days apart, so a planet could be on a 30.53-day orbit. That predicts when it should dim again. In TESS sector 89 both reductions dim inside the window. In sector 88 they disagree. The case stays open.</sub></td>
  </tr>
</table>

Space telescopes publish what they record. TESS measures the brightness of millions of stars every few minutes, WISE photographed the whole sky in infrared again and again for more than a decade, and Gaia tracks the positions of nearly two billion stars. Survey teams search this data for what their pipelines were built to find. A single dip, a faint point that crept across ten years of images, or a star that changed can still be waiting there for someone to look.

AstroHunter is a free app for Mac that puts AI agents to work on that data, on your own ChatGPT or Claude account. Choose a star by name, catalogue number or position, or ask the agent where to look. It fetches the observations, measures them, marks what changed, checks each find against the archives and the published papers, and keeps a case another person can open and replay.

A **find** is something the agent marked: a dip in a star's light, a point that moved between dates, a star that changed. Most turn out to be instrument artefacts, known objects or ordinary double stars, and a record that says which is a result too.

> [!NOTE]
> **AstroHunter for Mac runs, and is not released yet.** It is built from this repository (see [Build and run](#build-and-run)) and was checked goal by goal in the running app, beside [Dighouse](https://github.com/chrissotraidis/dighouse), its sister app for open archaeology, whose layout, way of checking finds and setup it keeps. The build plan and its log are in [docs/loops/BUILD_LOOP.md](docs/loops/BUILD_LOOP.md).

## What you can look for

| | What it looks like in the data | Where the data comes from | How a find is checked |
|---|---|---|---|
| **Something that moves** | A faint point in a different place on each date: a nearby brown dwarf, a cool star racing past, an asteroid | NEOWISE infrared exposures, 2014 to 2024, about twice a year | Hide the last date, predict where the point should be, then look. Known asteroids at that place and time are ruled out |
| **Something that dims** | A short dip in a star's light, repeating if a planet or a companion star passes in front | TESS light curves, from 2018 on | Predict when the next dip should come before opening later data. The pixels show which star dimmed |
| **Something that changes** | A star that brightens, fades or shifts in ways its catalogue entry does not explain | TESS, ZTF and Gaia | Every catalogue that knows the star is searched, and the change is measured from the raw observations |

AstroHunter starts with the first two. A star that changes comes later, with its own controls.

## How an investigation works

1. **Choose what to look at.** Type a star's name, a catalogue number such as a TIC or Gaia ID, or a position. Or ask "What should I look at?" and the agent proposes targets with public data and little on record.
2. **Calibrate.** Test it blind runs the screen on twelve cases whose answers are known (known planets, eclipsing binaries, injected dips, artefacts, missing coverage and a known mover) and keeps a baseline of what it found, missed and falsely promoted.
3. **Fetch the observations.** Light curves from MAST and infrared exposures from IRSA, with the later ones held back. Every file is kept with its SHA-256, so the case replays byte for byte on another Mac.
4. **Look.** The agent looks at each light curve and each set of dated images, and marks what changed.
5. **Predict, then reveal.** Before opening later data, it writes down when the next dip should come or where the point should be. Only then does it open the later observations and record what happened.
6. **Check every find.** The pixels behind a light curve show which star dimmed. Quality flags and known spacecraft events rule out artefacts. A second, different model gives its own opinion without seeing the first one's.
7. **Search what is known.** SIMBAD, the NASA Exoplanet Archive, ExoFOP, the variable star index and the Transient Name Server, then the published papers.
8. **You decide.** Every find is a page with its pictures, measurements, checks and sources. You decide what it is, and your name and reason go on the record.

### Rules the tools enforce

These live in the tools, so they hold whichever model is running.

- Code makes every measurement. Periods, positions, depths and checksums are computed. A model proposes, explains and points at the evidence.
- A prediction is saved before the later data is opened, and cannot be changed afterwards.
- Too little data is its own answer. A window without enough observations is marked unreadable and cannot be given a verdict.
- Two reductions of the same exposures count as one observation.
- The second opinion comes from a different model, which sees the same evidence and not the first opinion.
- Switching models or working offline never changes a measurement or a note.
- Nothing is called a discovery. A record says what was searched and that nothing matched.
- A person decides and a person sends. AstroHunter can draft a report to ExoFOP, the Transient Name Server or the Minor Planet Center, and never sends one on its own.

## A look at the app

AstroHunter has Dighouse's layout. The sidebar holds New chat, Home, Toolbox, Find a chat, your projects and Settings, and one page shows at a time. A project puts its workspace beside its chat: the star or field, its observations, each find and the record. **Decide** shows one find at a time with the reasons for and against, and a key records your decision and your reason.

What you look at is the sky: light curves you can zoom, bin and fold on any period, with each predicted window shaded and your own marks saved to the case, dated images to blink between, and a map of the whole sky showing where TESS has looked. The look is midnight navy with starlight cream and one amber for what needs you.

<table>
  <tr>
    <td width="50%"><img src="docs/images/screens/home.png" alt="AstroHunter's Home: the headline Help find what changed in the sky, a blink of WISE 0855−0714 through the NEOWISE years, the message box and Start your first project"><br><sub><b>Home.</b> A first visit, with the WISE 0855−0714 blink and one press to start on TIC 1504460.</sub></td>
    <td width="50%"><img src="docs/images/screens/sky.png" alt="The Sky page of TIC 1504460: its prediction's three windows, sector 89 with both reductions dimming, and the light curve around the window"><br><sub><b>A star's Sky page.</b> Each window its prediction named, what each reduction measured, and the light curve around it.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/new-project.png" alt="New project: TIC 1504460 found, with its TESS sectors and NEOWISE exposures, beside a map of the whole sky shaded where TESS has looked"><br><sub><b>New project.</b> A name, a TIC number or a position, which surveys cover it, and the whole sky.</sub></td>
    <td width="50%"><img src="docs/images/screens/test-it-blind.png" alt="Test it blind: twelve known cases with what the screen did and how it scored"><br><sub><b>Test it blind.</b> Twelve cases with known answers, and the score with its denominators.</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/screens/folded.png" alt="TIC 1504460's light curve folded on 30.53 days: dips from sectors 62 and 89 line up at phase zero inside the shaded predicted window"><br><sub><b>Fold on the orbit.</b> Folded on 30.53 days, sectors 62 and 89 dip together at phase zero.</sub></td>
    <td width="50%"><img src="docs/images/screens/pixels.png" alt="An 11 by 11 grid of TESS pixels around TIC 1504460 in sector 89, the brightest light loss beside the target cross, the lost-most pixel ringed and Gaia stars as dots"><br><sub><b>Which star dimmed.</b> Sector 89's light loss sits 0.6 pixel from the target, with three Gaia stars within one pixel.</sub></td>
  </tr>
</table>

## What it cannot do

- **Confirm a planet, a brown dwarf or a black hole.** That takes telescope time and spectra. AstroHunter can show that a find is worth a closer look.
- **Out-search the survey pipelines.** It works one star or one field at a time, where a person can follow every step.
- **Prove it works on stars nobody has looked at.** Its accuracy on unseen stars has not been measured. The blind tests report how often it finds known objects and how often it promotes a false one, with the counts.

## Questions people ask

### Getting started

<details>
<summary><b>Do I need to know astronomy?</b></summary>

No. Start your first project walks through one real star step by step, and every term on screen is explained where it first appears. Practice spotting dips gives you five real TESS windows, some with a dip added, and tells you after each answer what was there and what the code measured. Your score is kept over time. Test it blind runs the screen itself on twelve cases whose answers are known.

</details>

<details>
<summary><b>What does it cost?</b></summary>

The app is free. The AI runs on your own ChatGPT, OpenAI API or Claude account, so an investigation counts toward your plan. The telescope data is free.

</details>

<details>
<summary><b>Which Macs does it run on?</b></summary>

macOS 14 or later on Apple silicon. Keep some room for the data: TIC 1504460's project holds about 100 MB, most of it two TESS target pixel files.

</details>

<details>
<summary><b>Which models can I use?</b></summary>

Any model your Codex sign-in or OpenAI key reaches, or Claude through Claude Code. The second opinion has to come from a different model than the first, and Claude Sonnet is the default second opinion when it is available.

</details>

### Looking at the data

<details>
<summary><b>What can I do with a light curve?</b></summary>

Zoom and pan through a sector, bin it to 10 minutes, 30 minutes or an hour, and fold it on a period with a slider that starts at the saved orbit. The predicted windows are shaded. Click where you see a dip to keep your own mark and note in the case, beside the code's measurements.

</details>

<details>
<summary><b>How do I tell which star dimmed?</b></summary>

Below the light curve, an 11 × 11 grid of TESS pixels shows how much light each pixel lost during the window. The target is marked, the pixel that lost most is ringed, and the Gaia stars on the grid are drawn as dots. If the loss sits on a neighbour, the neighbour probably dimmed. For TIC 1504460 in sector 89 the loss sits 0.6 pixel from the target, with three fainter Gaia stars within one pixel.

</details>

<details>
<summary><b>Does it work offline?</b></summary>

Once a project's files are downloaded, yes. Every file is kept with its SHA-256, and the light curves, pixels and neighbour lists redraw without a connection. Only fetching new data, checking the catalogues and asking a model need the internet.

</details>

### Finds and what happens next

<details>
<summary><b>Could I find something new?</b></summary>

Possibly, and most finds will not be. People outside survey teams have found brown dwarfs in WISE images and planet candidates in TESS light curves. AstroHunter keeps the evidence so an expert can check your find quickly.

</details>

<details>
<summary><b>What happens if I find something?</b></summary>

You decide it is worth a closer look, and AstroHunter drafts a report for the right place, such as ExoFOP for a TESS planet candidate. You read it and send it yourself.

</details>

<details>
<summary><b>How do I show someone what I found?</b></summary>

Share card on a star's Sky page draws one picture of the case: the window that dimmed most clearly, the pixels behind it, and the reasons for and against. It is saved as a PNG in the project's reports folder.

<p align="center"><img src="docs/images/screens/share-card.png" alt="Share card for TIC 1504460: sector 89 with both reductions dimming inside the predicted window, the pixel grid with the loss 0.6 pixel from the target, and the reasons for and against" width="720"></p>

</details>

<details>
<summary><b>Can someone else check my work?</b></summary>

Yes. A project is a folder of Markdown and JSON records under git. Send the folder, and the other person opens it in AstroHunter, sees each prediction with its seal, each reveal and each decision, and can replay the measurements from the same files.

</details>

### Dighouse and AstroHunter

<details>
<summary><b>How is it related to Dighouse?</b></summary>

[Dighouse](https://github.com/chrissotraidis/dighouse) searches public lidar for earthworks. AstroHunter keeps its layout, design rules, tool server, project folders, second opinions and blind tests, and replaces the ground with the sky. They are separate apps in separate repositories.

</details>

## Open data

| Archive | What AstroHunter uses |
|---|---|
| [MAST](https://archive.stsci.edu/missions-and-data/tess/data-products) | TESS light curves (SPOC and QLP), target pixel files, full-frame cutouts and SPOC's data validation reports, and Kepler and K2 light curves |
| [IRSA](https://irsa.ipac.caltech.edu/cloud_access/) | NEOWISE single exposures in W2, 2014 to 2024, and ZTF light curves in g, r and i |
| [Gaia DR3](https://gea.esac.esa.int/archive/) via [VizieR](https://vizier.cds.unistra.fr/viz-bin/VizieR-3?-source=I/355/gaiadr3) | The stars brighter than G 18 around a target, drawn on its TESS pixels |
| [SIMBAD](https://simbad.cds.unistra.fr/simbad/) and [VizieR](https://vizier.cds.unistra.fr/) | What is known about a star, the variable star index and the TESS eclipsing binaries, with CDS's Harvard mirror when Strasbourg does not answer |
| [NASA Exoplanet Archive](https://exoplanetarchive.ipac.caltech.edu/) and [ExoFOP](https://exofop.ipac.caltech.edu/tess/) | Known planets, TESS candidates and what became of them |
| [IMCCE SkyBoT](https://ssp.imcce.fr/webservices/skybot/) | Known asteroids and comets near a position at a date |
| [Transient Name Server](https://www.wis-tns.org/) and [Minor Planet Center](https://minorplanetcenter.net/) | Where reports go. Read by the agent as web pages |
| [arXiv](https://arxiv.org/) and [OpenAlex](https://openalex.org/) | The published papers |

## Sister app: Dighouse

[Dighouse](https://github.com/chrissotraidis/dighouse) does the same for archaeology: it searches public lidar for earthworks, checks every find against open records and leaves the decision to a person. AstroHunter is its own app in its own repository, built from a pinned copy of Dighouse's code. It keeps Dighouse's layout, design rules, tool server, engines, project folders, second opinions and blind tests, and replaces the ground with the sky. [docs/PARITY.md](docs/PARITY.md) lists every Dighouse feature and what AstroHunter does with it, checked side by side in both apps.

## Where the work stands

Goals G0 to G13 of the build plan are done and logged, each checked in the running app beside Dighouse. The visual plan, [docs/loops/VISUAL_LOOP.md](docs/loops/VISUAL_LOOP.md), is done too, V1 to V8:
- an interactive light curve;
- the pixels behind each window;
- a blink with contrast, zoom and a difference view;
- a sky of telescope images that zooms from the whole sky to one star;
- a screen of many stars at once;
- more tools (BLS, data validation reports, ExoFOP, Gaia, Kepler, K2 and ZTF) with a noise threshold;
- practice and share cards;
- a polish pass checked screen by screen in all three looks. What is not done yet, and what waits on Chris, is at the end of the log and in [docs/PARITY.md](docs/PARITY.md): among them, Find something across several stars run for a full session, the agent's own blind search of a hidden star, and a first run on a separate macOS account.

- **The build plan** is [docs/loops/BUILD_LOOP.md](docs/loops/BUILD_LOOP.md), with goals checked in the running app and a log of what was seen.
- **The comparison with Dighouse** is [docs/PARITY.md](docs/PARITY.md).
- **The research** is in [research/HANDOFF.md](research/HANDOFF.md), with the first build decision in [research/BUILD.md](research/BUILD.md) and the science review, interface research and replay packet in [research/evidence](research/evidence).
- **The name** was chosen on 4 December 2026. The checks behind it are in [research/NAME.md](research/NAME.md).
- **Rules for agents** working here are in [AGENTS.md](AGENTS.md).

### Build and run

On a Mac with macOS 14 or later, Xcode's command line tools, Python 3.11 and [uv](https://docs.astral.sh/uv/):

~~~sh
uv sync
cd app && scripts/bundle.sh && open build/AstroHunter.app
~~~

The first start fetches the Codex engine and prepares the tools, then asks for a model: ChatGPT, an OpenAI key, or Claude through Claude Code. `uv run pytest -q` and `cd app && swift test` run the offline tests.

### Replay the first star

With Python 3.11 and [uv](https://docs.astral.sh/uv/):

~~~sh
uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess
~~~

It downloads five public TESS files, checks each against its SHA-256, and prints 15 measurements to compare with [research/window_check.csv](research/window_check.csv). The figure at the top comes from the same files through [research/figures/predicted_windows.py](research/figures/predicted_windows.py).

## Licence

Not chosen yet. The repository is private. Dighouse is released under Apache 2.0.

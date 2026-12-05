<p align="center">
  <img src="docs/images/icon.png" alt="AstroHunter app icon: a line of starlight dots dips below a field of stars, the way a star dims when a planet passes in front of it" width="128" height="128">
</p>

<h1 align="center">AstroHunter</h1>

<p align="center">
  <strong>Agentic open astronomy on your Mac.</strong><br>
  Pick a star or a patch of sky, put your own AI model to work on public telescope data, and find out what changed. Every step is kept so someone else can check it.
</p>

<p align="center">
  <img alt="Status: planning" src="https://img.shields.io/badge/status-planning-8E8E93">
  <img alt="macOS 14 or later on Apple silicon, planned" src="https://img.shields.io/badge/macOS%2014%2B-Apple%20silicon%20(planned)-0A84FF?logo=apple">
  <a href="https://github.com/chrissotraidis/dighouse"><img alt="Built from Dighouse" src="https://img.shields.io/badge/built%20from-Dighouse-8B5E3C"></a>
  <img alt="Data: public telescope archives" src="https://img.shields.io/badge/data-public%20archives-F2A33A">
  <img alt="Your own AI model" src="https://img.shields.io/badge/AI-your%20own%20model-30D158">
</p>

<p align="center">
  <a href="#how-an-investigation-will-work"><b>How it will work</b></a> ·
  <a href="#rules-the-tools-will-enforce">Rules</a> ·
  <a href="#a-look-at-the-app">The app</a> ·
  <a href="#what-it-cannot-do">Limits</a> ·
  <a href="#open-data">Open data</a> ·
  <a href="#built-from-dighouse">Built from Dighouse</a> ·
  <a href="#where-the-work-stands">Where the work stands</a>
</p>

![A concept for AstroHunter's Home: a headline beside two infrared images of the same field ten years apart with a handle to compare them, Pick a star, the message box with a model picker, and How it works in three steps](docs/images/concepts/home-concept.jpg)

<sub>A concept for Home, drawn with an image model. Its words, model name and pictures are placeholders. The app will use real archive images.</sub>

Space telescopes publish what they record. TESS has measured the brightness of millions of stars every few minutes, WISE photographed the whole sky in infrared again and again for more than a decade, and Gaia has tracked the positions of nearly two billion stars. Survey teams search this data for what their pipelines were built to find. A single dip, a faint point that crept across ten years of images, or a star whose wobble changed can still be sitting there.

AstroHunter will be a free app for Mac that puts AI agents to work on that data, on your own ChatGPT or Claude account. Pick a star by name, catalogue number or position, or ask the agent where to look. It fetches the observations, measures them, marks what changed, checks each find against the archives and the published literature, and saves a case another person can open and replay.

A **find** is something the agent marked: a dip in a star's light, a point that moved between dates, a change in how a star moves. Most turn out to be instrument artefacts, known objects or ordinary binary stars, and a record that says which is a result too.

> [!NOTE]
> **AstroHunter is not built yet.** This repository holds the research, a replay of one real star, the visual direction and the build plan. The app will be adapted from [Dighouse](https://github.com/chrissotraidis/dighouse), Chris Sotraidis's app for open archaeology, and keeps its layout, design rules and setup. The plan is [docs/loops/BUILD_LOOP.md](docs/loops/BUILD_LOOP.md).

## How an investigation will work

<table>
  <tr>
    <td width="50%"><img src="docs/images/wise-0855-motion.gif" alt="WISE 0855−0714: a ringed faint point moves across a field of fixed stars as the infrared images step through the years"><br><sub><b>WISE 0855−0714,</b> a nearby brown dwarf, in 36 public WISE exposures over 9.9 years. It moved about 80 arcseconds. Three dates predicted where it would be on the fourth to within 0.45 pixel.</sub></td>
    <td width="50%"><img src="docs/images/predicted-windows.png" alt="TIC 1504460 around two predicted transit windows in TESS sectors 88 and 89, each from two reductions: in sector 88 the reductions disagree, in sector 89 both dim inside the window"><br><sub><b>TIC 1504460,</b> a published two-dip candidate. Two dips 733 days apart allow an orbit of 30.53 days. In TESS sector 88 the two reductions disagree, in sector 89 both dim inside the predicted window, and sector 99 has too little data in it.</sub></td>
  </tr>
</table>

1. **Choose what to look at.** Type a star's name, a catalogue number such as a TIC or Gaia ID, or a position. Or ask "What should I look at?" and the agent proposes targets with public data and little on record.
2. **Calibrate.** Before a search, the agent runs a blind test on a known object of the same kind: a known planet, a known binary or a known moving object, with the same instrument.
3. **Fetch the observations.** Light curves from MAST, infrared images from IRSA, positions from the Gaia archive. Every file is kept with its checksum, so the case can be replayed byte for byte.
4. **Look.** The agent looks at each light curve and each set of dated images, and marks what changed.
5. **Predict, then reveal.** Before opening later data, it writes down when the next dip should come or where the point should be. Only then does it open the later observations and record what happened.
6. **Check every find.** The pixels behind a light curve show which star dimmed. Quality flags and known spacecraft events rule out artefacts. Known asteroids are checked at that place and time. A second, different model gives its own opinion without seeing the first one's.
7. **Search what is known.** SIMBAD, the NASA Exoplanet Archive, ExoFOP, the variable star index and the Transient Name Server, then the published papers.
8. **You decide.** Every find is a page with its pictures, measurements, checks and sources. You decide what it is, and your name and reason go on the record.

### Rules the tools will enforce

These will live in the tools, so they hold whichever model is running.

- Code makes every measurement. Periods, positions, depths and checksums are computed, and a model proposes, explains and points at the evidence.
- A prediction is saved before the later data is opened, and cannot be changed afterwards.
- Too little data is its own answer. A window without enough observations is marked unreadable and cannot be given a verdict.
- The second opinion comes from a different model, which sees the same evidence and not the first opinion.
- Switching models or working offline never changes a measurement or a note.
- Two reductions of the same exposures count as one observation.
- Nothing is called a discovery. A record says what was searched and that nothing matched.
- A person decides and a person sends. AstroHunter can draft a report to ExoFOP, the Transient Name Server or the Minor Planet Center, and never sends one on its own.

## A look at the app

AstroHunter keeps Dighouse's layout: a sidebar with New chat, Home, Toolbox, Find a chat, Projects and Settings, one page at a time, and a project's workspace beside its chat. **Decide** shows one find at a time with the reasons for and against, and a key records your decision and your reason. The pictures change from the ground to the sky: light curves, dated images to blink between, and the pixels around a star.

<table>
  <tr>
    <td width="33%"><img src="docs/images/concepts/icon-a-transit-dip.png" alt="Icon concept A: a line of cream dots dips below a field of stars"><br><sub><b>Chosen icon.</b> A star's light dipping, drawn in dots, as Dighouse draws a mound.</sub></td>
    <td width="33%"><img src="docs/images/concepts/icon-b-moving-star.png" alt="Icon concept B: an amber dot at three positions across a sparse star field"><br><sub><b>Concept B.</b> A point that moved between dates.</sub></td>
    <td width="33%"><img src="docs/images/concepts/icon-c-ringed-find.png" alt="Icon concept C: an amber dotted ring around one star"><br><sub><b>Concept C.</b> A find ringed in a field of stars.</sub></td>
  </tr>
</table>

The colours move from Dighouse's soil and leaf to midnight navy, starlight cream and one amber accent. Real screenshots will replace these concepts as each screen is built.

## What it cannot do

- **Confirm a planet, a brown dwarf or a black hole.** That takes telescope time and spectra. AstroHunter can show that a find is worth a closer look.
- **Out-search the survey pipelines.** It works one star or one field at a time, where a person can follow every step.
- **Prove it works on stars nobody has looked at.** Its accuracy on unseen stars has not been measured. The blind tests will report how often it finds known objects and how often it promotes a false one, with the counts.

## Open data

| Archive | What AstroHunter will use | Used in the research so far |
|---|---|---|
| [MAST](https://archive.stsci.edu/missions-and-data/tess/data-products) | TESS light curves (SPOC and QLP), target pixel files and full-frame cutouts | Yes, TIC 1504460, and 34 SPOC light curves in an earlier test |
| [IRSA](https://irsa.ipac.caltech.edu/cloud_access/) | WISE and unWISE images, ZTF light curves | Yes, WISE 0855−0714 and WD 1917+386 |
| [Gaia archive](https://gea.esac.esa.int/archive/) | Positions, motions and published orbits | Yes, one astrometric binary and one white dwarf |
| [SIMBAD](https://simbad.cds.unistra.fr/simbad/) and [VizieR](https://vizier.cds.unistra.fr/) | What is known about a star, and published catalogues | Yes |
| [NASA Exoplanet Archive](https://exoplanetarchive.ipac.caltech.edu/) and [ExoFOP](https://exofop.ipac.caltech.edu/tess/) | Known planets, TESS candidates and their dispositions | Yes |
| [Transient Name Server](https://www.wis-tns.org/) and [Minor Planet Center](https://minorplanetcenter.net/) | Reported transients and known asteroids | Planned |
| [arXiv](https://arxiv.org/) and [OpenAlex](https://openalex.org/) | The published literature | Yes, by hand |

## Built from Dighouse

Dighouse searches public lidar for earthworks with AI agents, checks every find against open records and leaves the decision to a person. AstroHunter takes the same method to the sky, in its own repository. The code is copied from a pinned Dighouse commit and adapted, so the two apps can grow apart.

| From Dighouse | In AstroHunter |
|---|---|
| The Python tool server, the Codex and Claude Code engines, the SwiftUI app shell | Kept, renamed and themed for the night sky |
| Projects as folders, the research record, the find ledger, decisions with a person's name and reason | Kept, with sky coordinates, observation IDs, file checksums and saved predictions added |
| Second opinions from a different model | Kept, with the same evidence packet sent to each model |
| Blind tests and the scorecard | Kept, with known planets, binaries, injected dips, artefacts and movers as the controls |
| Lidar, ground models, tiles and slices | Replaced by light curves, dated images, predicted windows and the pixels around a star |
| Coordinates kept private | Dropped. A star's position is its identity, and every astronomy report carries it |

Dighouse's own note on taking its method to the sky is [docs/research/open-astronomy.md](https://github.com/chrissotraidis/dighouse/blob/main/docs/research/open-astronomy.md).

## Where the work stands

- **The build plan** is [docs/loops/BUILD_LOOP.md](docs/loops/BUILD_LOOP.md): goals G0 to G13, each with a check in the running app. It waits for Chris to agree.
- **The research** is in [research/HANDOFF.md](research/HANDOFF.md), with the first build decision in [research/BUILD.md](research/BUILD.md) and the full science review, interface research and replay packet in [research/evidence](research/evidence).
- **The name** was chosen on 5 December 2026. The checks behind it are in [research/NAME.md](research/NAME.md).
- **Rules for agents** working here are in [AGENTS.md](AGENTS.md).

### Replay the first star

With Python 3.11 and [uv](https://docs.astral.sh/uv/), on macOS or Windows:

~~~sh
uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess
~~~

It downloads five public TESS files, checks each against its SHA-256, and prints 15 measurements to compare with [research/window_check.csv](research/window_check.csv). The figure above comes from the same files through [research/figures/predicted_windows.py](research/figures/predicted_windows.py).

## Licence

Not chosen yet. The repository is private. Dighouse is released under Apache 2.0.

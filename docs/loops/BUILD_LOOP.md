# AstroHunter build loop

Last updated: 2026-12-05. **Status: proposed. It starts when Chris agrees to it.**

This is the standing work loop for building the first AstroHunter, for Mac, from Dighouse's code. It follows the shape of Dighouse's own loops: a plan agreed with Chris, goals that are done only when their check passes in the running app, and a log of what was built and seen.

## What AstroHunter is

AstroHunter is Dighouse for the sky. It runs the Codex agent engine, or Claude Code, with the person's own model, and adds what a plain agent harness lacks:

- tools that find, fetch and measure public telescope data, and viewers for it: light curves, dated images to blink between, and the pixels around a star
- a way to choose where to look, from what has public data and little on record
- case records that hold their own evidence, save predictions before later data is opened, and refuse claims the evidence does not support
- workflows that hand work between models and stop for the person at the right points

Two kinds of people open it. One already has a star in mind and wants the work organized and checkable. The other wants to contribute and needs help choosing where to start. The first screen serves both, as Dighouse's does.

## What Chris has decided

- **The name is AstroHunter.** The other app is Dighouse.
- **Build from the latest Dighouse,** public `chrissotraidis/dighouse` on `main`, by copying and adapting its code into this repository. It is not a GitHub fork, and `dighouse-archive` is not used.
- **Mac first.** Windows comes later in its own loop.
- **Keep Dighouse's layout, design, setup and public tools approach,** themed for astronomy.
- **This repository becomes AstroHunter.** The research stays in `research/`.

## To agree before G0

Each has a recommendation. Chris's answer replaces it.

| | Question | Recommendation |
|---|---|---|
| D1 | What does a newcomer see first? | Home opens on a real WISE blink of WISE 0855−0714 with a handle to compare dates. **Start your first project** walks through TIC 1504460: mark two dips, save a prediction, reveal the later sectors, decide. |
| D2 | Which icon? | Concept A, the dipping line of dots ([docs/images/icon.png](../images/icon.png)). |
| D3 | Which decision keys does Decide offer? | **Artefact**, **Known object**, **Other star** (a binary, a variable or a blend), **Worth a closer look**. Each asks for a reason. |
| D4 | Which Dighouse commit is copied? | `main` on the day G0 starts, recorded by hash in the log. Today that is `d299c1b`. |
| D5 | How do changes land? | As in Dighouse: a `codex/<goal>` branch and one squash-merged pull request per goal, on this private repository. |
| D6 | Where do projects live? | `~/AstroHunter`, with bundle ID `com.chrissotraidis.astrohunter`, so both apps run side by side with their own projects, settings and keychain entries. |
| D7 | Public or private, and which licence? | Private, with nothing released until Chris says. Choose a licence before going public. Dighouse uses Apache 2.0. |

## How Dighouse carries over

The copy keeps Dighouse's shape: a Python tool server over MCP in `src/`, the SwiftUI app in `app/`, the agent skill in `skills/`, `scripts/`, `tests/`, `docs/` and CI in `.github/`. `windows/`, Dighouse's loop logs, its archaeology images and its answer keys are left behind.

| Dighouse | AstroHunter |
|---|---|
| `server.py`: tool registration, `safe`, plain errors, replies | Kept. The archaeology tools are swapped for astronomy ones, goal by goal |
| `project.py`, `ledger.py`, `record.py`, `history.py`, `report.py` | Kept and extended: target identity, coordinates with frame and epoch, release-qualified IDs as strings, time system, units, products with SHA-256, predictions with the time they were saved, reveals, decisions, opinions with provider, model and prompt version |
| `review.py` and the Mac opinion flow | Kept. Every model gets the same measurement table, images, masks and question |
| `answers.py`, `BlindTest.swift`, `TimedResearch.swift` | Kept. Answer keys become known planets, eclipsing binaries, injected dips, artefacts, missing coverage and known movers |
| `checks.py`, `sources.py`, `authorities.py` | Kept as the frame for artefact checks, catalogue checks, the literature and registries (ExoFOP, TNS, MPC, VSX) |
| `discover.py`, `quicklook.py` | Become "Suggest a target" and "What is this star?" |
| `terrain.py`, `tiles.py`, `rvt.py`, `section.py`, `mounds.py`, `flights.py`, `national.py`, `triage.py`, `funnel.py` | Replaced by observations (find, fetch, cache with checksums), light curves (measure, search, predicted windows), images (cut out, align, blink), pixels (which star dimmed) and predictions (save, reveal) |
| `MainView`, `HomeView`, `ChatView`, `ChatModel`, `Engine`, `ClaudeCode`, `Controls`, `Core` (Theme), `SettingsView`, `Setup`, `WelcomeView`, `Tutorial`, `ToolboxView`, `CommandPalette`, `Mentions`, `ProjectStore`, `ProjectOverview`, `Workspace`, `Decide`, `Review`, `FindChat` | Kept, renamed and themed |
| `DataView` and the New project world map | A sky map with survey coverage |
| `Relief3D`, `Drawings`, `Where`, `ToolGuide` | Light curve and blink views, a target picker, and the astronomy tool lists |

Read Dighouse's [docs/research/open-astronomy.md](https://github.com/chrissotraidis/dighouse/blob/main/docs/research/open-astronomy.md) for the stage-by-stage mapping, and [research/HANDOFF.md](../../research/HANDOFF.md) for what the data showed.

## Words

One word for one thing, as in Dighouse's DESIGN.md.

| Use | For | Not |
|---|---|---|
| **find** | something the agent marked | candidate, signal, detection (astronomy's own "candidate" stays where it is a catalogue's term) |
| **target** | the star or field a project is about | object of interest |
| **observation** | one dated product from one instrument | data point, file |
| **prediction** | when or where the next event should be, saved before the reveal | forecast |
| **reveal** | opening the held-back observations | unblind |
| **pixels** | the step back from a light curve to the image it came from (Dighouse's slice) | TPF, cutout, in the interface |
| **second opinion** | a different model's view of the same evidence | second look |
| **too little data** | a window without enough observations | null, no result |

## Design

- Dighouse's [DESIGN.md](https://github.com/chrissotraidis/dighouse/blob/main/docs/DESIGN.md) holds: one page at a time, projects first, one main button per screen, nothing truncates, an empty screen names its next step, progress shows in place, one surface style, one spacing scale, 25 words at most for one idea.
- The look is Dighouse's with a night palette: midnight navy and charcoal surfaces, starlight cream text, a pale cyan for data, and one amber accent for what needs you. Colour is never the only signal.
- Pictures of the sky are shown at a stated scale, with the find ringed, the source and date in the caption, and made by AstroHunter's own tools from the archive files.
- Check every screen at 1440 × 900 and 1280 × 800, at all five text sizes, as Dighouse does.

## Ground rules

- Follow [AGENTS.md](../../AGENTS.md): credit to people only, code makes the measurements, predict before you reveal, nothing is called a discovery, a person decides and sends, say only what was checked.
- Copy Dighouse code with its source commit named in the commit message, and keep its tests passing while it is adapted.
- A data source or a starting target is listed in the app only after it was fetched from the live service.
- No telescope request, report to a registry or public announcement without Chris.

## Goals

Each goal is done when its check passes in the running app and is recorded in the log with the date and what was seen.

| Goal | What | Check |
|---|---|---|
| G0 | **Copy and rename.** Copy Dighouse at the pinned commit (D4), leave out `windows/` and the archaeology docs and images, and rename Dighouse to AstroHunter: package, module, bundle ID, projects folder, keychain service, update repository, window and menu names. | `uv run pytest -q`, `swift build` and `swift test` pass. The app opens as AstroHunter beside a running Dighouse, with its own projects folder and settings. `rg -i dighouse` shows only credits and links. |
| G1 | **Night look.** Theme colours, the chosen icon (D2) as the app icon, the wordmark, and DESIGN.md adapted for astronomy. | Screenshots of Home, a chat, Settings and the Toolbox at both window sizes and all five text sizes. Text meets contrast at every size. Nothing truncates. |
| G2 | **The case record.** Project folders and records for astronomy: target, coordinates with frame and epoch, observations with checksums, predictions, reveals, decisions, opinions. | An offline test builds the TIC 1504460 case from its manifest, closes it, reopens it and gets the same record. Changing a prediction after its reveal is refused. |
| G3 | **Data tools.** Find a target by name, ID or position. List TESS light curves (SPOC and QLP) and pixels from MAST, and WISE and unWISE images from IRSA. Fetch into a cache with checksums. | Live tests fetch TIC 1504460 and WISE 0855−0714. A target off the survey's coverage, a failing service and an empty result return three different answers. Offline tests run on recorded responses. |
| G4 | **Measure and predict.** Port `research/window_check.py`. List the orbits two dips allow. Save a prediction, then reveal. | The tools reproduce all 15 rows of [research/window_check.csv](../../research/window_check.csv). A reveal before a saved prediction is refused. |
| G5 | **A project and Decide, for a star.** One row per predicted window with each reduction beneath it, the timeline and the pixels on the same observation, **Reveal later data** as the one main button once a prediction is saved, and the decision keys (D3). | In the running app, TIC 1504460 shows sector 88 as "reductions disagree", 89 as "both dim" and 99 as "too little data", each with a word and an icon. A decision with a reason is saved, survives a restart and shows in the record. |
| G6 | **Blink, for a moving object.** Aligned dated images, hide the last date, mark where the point should be, reveal. | WISE 0855−0714: the prediction lands within the measured 0.45 pixel. The wrong track in the neighbouring field from the research fails its fourth-date check. |
| G7 | **Checks.** Pixels (which star dimmed), quality flags and spacecraft events, known asteroids at that place and time, SIMBAD, the NASA Exoplanet Archive, ExoFOP, VSX, TNS and the literature, each logged as matched, no match or could not check. The tools enforce the rules in the README. | Offline tests for each rule. A failed archive call leaves its check open. A known eclipsing binary from the research is flagged. A find cannot reach "Worth a closer look" without pixels, a second opinion and at least one catalogue search on its record. |
| G8 | **Second opinions and switching models.** The same evidence packet goes to each model, with provider, model, prompt version and the observation IDs it cited. | Two different models give opinions on TIC 1504460. The same model as the first is refused. With the model disconnected, measurements, predictions and notes are unchanged after a restart. The Claude Code path gives an opinion too. |
| G9 | **Home and the ways to start.** The real WISE blink, Find something, the message box, **Start your first project** (D1), Pick a star, Suggest a target, Test it blind and What is this star?. | A first-time path from Home to a decision on TIC 1504460 takes under ten minutes. Every button on Home is pressed in the running app and opens the right place. |
| G10 | **New project on a sky map.** An all-sky map with TESS and WISE coverage, search by name, ID or position, and a field size. | "TIC 1504460", "WISE 0855-0714" and a typed position each make a project. A target outside a survey says which survey does not cover it. |
| G11 | **Toolbox, Settings, first run, the skill and workflows.** Tools by stage, data sources with live status, workflows with handoffs, `skills/astrohunter/SKILL.md`, and **Find and report back**. | A first run on a fresh macOS user account reaches a working chat. Every data source shows its live status. Find and report back ends with a report of at most 400 words, decisions first. |
| G12 | **Blind tests and the scorecard.** Known planets, eclipsing binaries, injected dips at 500, 1,500 and 5,000 ppm, artefacts, missing coverage and a known mover, with the counts shown. | The scorecard runs from the app and records a baseline with denominators: found, missed, false promotions, abstentions and review minutes. |
| G13 | **Hand a case over.** Export a project, open it on a second Mac or a second user account offline, and carry on. Replace the README concepts with real screenshots. | Checksums, measurements, predictions, notes and decisions match on the second machine. README, AGENTS.md and this log match the app. A press-through of every screen at both window sizes finds no dead end. |

## The loop (every turn)

1. Read AGENTS.md, this file and the log below.
2. Pick the lowest goal that is not done and not waiting on Chris.
3. Work on a `codex/<goal>` branch. Build it.
4. Run the goal's check in the running app and look at the result, with screenshots for any screen.
5. Fix what the check shows. Repeat until it passes. Run `uv run pytest -q`, `swift build` and `swift test`.
6. Record the date, what was seen and what was not checked in the log. Update the README if people would notice the change.
7. Open the pull request, squash-merge it and push.
8. Stop when G0 to G13 are checked, or when a decision is needed from Chris. If a goal is blocked by something outside the repository (a second Mac, an archive that is down), log what blocks it and carry on with the next goal.

## The goal for Codex

Paste this to start the loop once Chris agrees:

> Build AstroHunter for Mac in chrissotraidis/astrohunter by following docs/loops/BUILD_LOOP.md. Work through goals G0 to G13 in order, each on its own codex/ branch and squash-merged pull request, and count a goal done only when its check passes in the running app and is logged with the date and what was seen. Copy and adapt the latest public Dighouse (chrissotraidis/dighouse, main, pinned by hash in the log), keeping its layout, design rules, setup and tool server, themed for astronomy. Follow AGENTS.md. Stop for Chris only for a decision the loop file leaves open.

## Log

No goals started.

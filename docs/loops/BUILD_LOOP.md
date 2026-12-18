# AstroHunter build loop

Last updated: 2026-12-04. **Status: agreed on 2026-12-04. Under way.**

This is the standing work loop for building the first AstroHunter, for Mac, from Dighouse's code. It follows Dighouse's own loops: a plan agreed with Chris, goals that are done only when their check passes in the running app, and a log of what was built and seen.

## What AstroHunter is

AstroHunter runs the Codex agent engine, or Claude Code, with the person's own model, and adds what a plain agent harness lacks:

- tools that find, fetch and measure public telescope data, and viewers for it: light curves, dated images to blink between, and the pixels around a star
- a way to choose where to look, from what has public data and little on record
- case records that hold their own evidence, save predictions before later data is opened, and refuse claims the evidence does not support
- workflows that hand work between models and stop for the person at the right points

Two kinds of people open it. One has a star in mind and wants the work organized and checkable. The other wants to contribute and needs help choosing where to start. The first screen serves both, as Dighouse's does.

## Decisions

Chris decided:

- The name is AstroHunter. The sister app is Dighouse.
- Build from the latest public Dighouse (`chrissotraidis/dighouse`, `main`) by copying and adapting its code into this repository. `dighouse-archive` is not used.
- Mac first. Windows comes later in its own loop.
- Keep Dighouse's layout, design, setup and tool server, themed for astronomy, and compare the two apps feature by feature ([PARITY.md](../PARITY.md)).
- Visuals come from astronomy, with no lidar look carried over.

Taken as recommended on 2026-12-04, when Chris said to proceed without changing them. He can change any of them:

| | Decision |
|---|---|
| D1 | Home opens on a real blink of WISE 0855−0714 between WISE dates. **Start your first project** walks through TIC 1504460: mark two dips, save a prediction, reveal the later sectors, decide. |
| D2 | The icon is a planet crossing a star with the dip it makes below ([docs/images/icon.png](../images/icon.png)). |
| D3 | Decide offers **Artefact**, **Known object**, **Other star** (a double star, a variable or a blend) and **Worth a closer look**, each with a reason. |
| D4 | Dighouse is copied at `main` on the day G0 starts, recorded by hash in the log. |
| D5 | Each goal is a `codex/<goal>` branch and one squash-merged pull request on this private repository. |
| D6 | Projects live in `~/AstroHunter`, with bundle ID `com.chrissotraidis.astrohunter`, so both apps run side by side with their own projects, settings and keychain entries. |
| D7 | The repository stays private and nothing is released until Chris says. A licence is chosen before going public. |

## How Dighouse carries over

The copy keeps Dighouse's shape: a Python tool server over MCP in `src/`, the SwiftUI app in `app/`, the agent skill in `skills/`, `scripts/`, `tests/`, `docs/` and CI in `.github/`. `windows/`, Dighouse's loop logs, its archaeology images, its answer keys and its promo are left behind.

| Dighouse | AstroHunter |
|---|---|
| `server.py`: tool registration, `safe`, plain errors, replies | Kept. The archaeology tools are replaced by astronomy tools, goal by goal |
| `project.py`, `ledger.py`, `record.py`, `history.py`, `report.py` | Kept and extended: target, coordinates with frame and epoch, IDs as strings, time system, units, observations with SHA-256, predictions with the time they were saved, reveals, decisions, opinions with provider, model and prompt version |
| `review.py` and the Mac opinion flow | Kept. Every model gets the same measurements, images and question |
| `answers.py`, `BlindTest.swift`, `TimedResearch.swift` | Kept. Answer keys become known planets, double stars, injected dips, artefacts, missing coverage and known movers |
| `checks.py`, `sources.py`, `authorities.py` | Kept as the frame for artefact checks, catalogue checks, the literature and the registries (ExoFOP, TNS, MPC, VSX) |
| `discover.py`, `quicklook.py` | Become Suggest a target and What is this star? |
| `terrain.py`, `tiles.py`, `rvt.py`, `section.py`, `mounds.py`, `flights.py`, `national.py`, `triage.py`, `funnel.py` | Replaced by observations (find, fetch, cache with checksums), light curves (measure, search, predicted windows), images (cut out, align, blink), pixels (which star dimmed) and predictions (save, reveal) |
| The app shell: `MainView`, `HomeView`, `ChatView`, `ChatModel`, `Engine`, `ClaudeCode`, `Controls`, `Core`, `SettingsView`, `Setup`, `WelcomeView`, `Tutorial`, `ToolboxView`, `CommandPalette`, `Mentions`, `ProjectStore`, `ProjectOverview`, `Workspace`, `Decide`, `Review`, `FindChat` | Kept, renamed and themed |
| `DataView` and the New project world map | A sky map with survey coverage |
| `Relief3D`, `Drawings`, `Where`, `ToolGuide` | Light curve and blink views, a target picker, and the astronomy tool lists. `Relief3D` is dropped |

Dighouse's [docs/research/open-astronomy.md](https://github.com/chrissotraidis/dighouse/blob/main/docs/research/open-astronomy.md) maps its method onto astronomy stage by stage, and [research/HANDOFF.md](../../research/HANDOFF.md) says what the data showed.

## Words

One word for one thing, as in Dighouse's DESIGN.md.

| Use | For | Not |
|---|---|---|
| **find** | something the agent marked | candidate, signal, detection (astronomy's own "candidate" stays where it is a catalogue's term) |
| **target** | the star or field a project is about | object of interest |
| **observation** | one dated product from one instrument | data point, file |
| **prediction** | when or where the next event should be, saved before the reveal | forecast |
| **reveal** | opening the held-back observations | unblind |
| **pixels** | the image behind a light curve | TPF or cutout, in the interface |
| **blink** | stepping between dated images of the same field | animate, flip |
| **second opinion** | a different model's view of the same evidence | second look |
| **too little data** | a window without enough observations | null, no result |

## Design

- Dighouse's [DESIGN.md](https://github.com/chrissotraidis/dighouse/blob/main/docs/DESIGN.md) holds: one page at a time, projects first, one main button per screen, nothing truncates, an empty screen names its next step, progress shows in place, one surface style, one spacing scale, 25 words at most for one idea.
- The look is drawn from the night sky: midnight navy and charcoal surfaces, starlight cream text, pale cyan for data, and one amber for what needs you. Colour is never the only signal.
- Every picture of the sky is made by AstroHunter's own tools from archive files, shown at a stated scale with the source and date in the caption.
- Every screen is checked at 1440 × 900 and 1280 × 800, at all five text sizes.

## Parity with Dighouse

Chris wants AstroHunter to be as good as Dighouse wherever they do the same job. [PARITY.md](../PARITY.md) lists every Dighouse feature with what AstroHunter does with it.

- Dighouse is built from the same pinned commit (`work/dighouse` or a fresh checkout) and run beside AstroHunter.
- Each goal names the parity rows it touches. Before the goal is done, those screens are opened in both apps at 1440 × 900 and compared: layout, spacing, words counted, controls, keyboard paths, empty states and speed. A difference is fixed, or written in the row with the reason.
- Speed is held to Dighouse's rule: no new stall over 250 ms, measured with `-measure YES`.
- G13 ends with a full side-by-side pass over every row.

## Ground rules

- Follow [AGENTS.md](../../AGENTS.md): credit to people only, code makes the measurements, predict before you reveal, nothing is called a discovery, a person decides and sends, say only what was checked.
- Copy Dighouse code with its source commit named in the commit message, and keep its tests passing while it is adapted.
- A data source or a starting target is listed in the app only after it was fetched from the live service.
- No telescope request, report to a registry or public announcement without Chris.

## Goals

Each goal is done when its check passes in the running app and is recorded in the log with the date and what was seen.

| Goal | What | Check | Parity rows |
|---|---|---|---|
| G0 | **Copy and rename.** Copy Dighouse at the pinned commit (D4). Leave out `windows/`, the loop logs, docs images and promo. Rename Dighouse to AstroHunter: package, module, bundle ID, projects folder, keychain service, update repository, window and menu names. The archaeology tools, answer keys and starting places stay until the goal that replaces each, so the app keeps working at every step. | `uv run pytest -q`, `swift build` and `swift test` pass. The app opens as AstroHunter beside a running Dighouse, with its own projects folder and settings. `rg -i dighouse` shows only credits and links. | Install and open |
| G1 | **Night look.** Theme colours and looks, the icon (D2), the wordmark, and DESIGN.md adapted. | Home, a chat, Settings and the Toolbox at both window sizes and all five text sizes, beside Dighouse. Text meets contrast at every size. Nothing truncates. | Three looks and five text sizes |
| G2 | **The case record.** Project folders and records for astronomy: target, coordinates with frame and epoch, observations with checksums, predictions, reveals, decisions, opinions. | An offline test builds the TIC 1504460 case from its manifest, closes it, reopens it and gets the same record. Changing a prediction after its reveal is refused. | A project's history in git |
| G3 | **Data tools.** Find a target by name, ID or position. List TESS light curves (SPOC and QLP) and pixels from MAST, and WISE and unWISE images from IRSA. Fetch into a cache with checksums. | Live tests fetch TIC 1504460 and WISE 0855−0714. A target off a survey's coverage, a failing service and an empty result return three different answers. Offline tests run on recorded responses. | New project takes typed coordinates |
| G4 | **Measure and predict.** Port `research/window_check.py`. List the orbits two dips allow. Save a prediction, then reveal. | The tools reproduce all 15 rows of [research/window_check.csv](../../research/window_check.csv). A reveal before a saved prediction is refused. | Slice heights and saved tables |
| G5 | **A star's project and Decide.** One row per predicted window with each reduction beneath it, the light curve and the pixels on the same observation, **Reveal later data** as the one main button once a prediction is saved, and the keys (D3). | In the running app, TIC 1504460 shows sector 88 as "reductions disagree", 89 as "both dim" and 99 as "too little data", each with a word and an icon. A decision with a reason survives a restart and shows in the record. | Decide, A project's tabs, Mark a spot |
| G6 | **Blink.** Aligned dated images, hide the last date, mark where the point should be, reveal. | WISE 0855−0714: the prediction lands within the measured 0.45 pixel. The wrong track in the neighbouring field from the research fails its fourth-date check. | Compare two flights |
| G7 | **Checks.** Pixels, quality flags and spacecraft events, known asteroids, SIMBAD, the NASA Exoplanet Archive, ExoFOP, VSX, TNS and the literature, each logged as matched, no match or could not check. The tools enforce the README's rules. | Offline tests for each rule. A failed archive call leaves its check open. A known eclipsing binary from the research is flagged. A find cannot reach Worth a closer look without pixels, a second opinion and a catalogue search on its record. | Slices, Map checks, The literature search |
| G8 | **Second opinions and switching models.** The same evidence packet goes to each model, with provider, model, prompt version and the observation IDs it cited. | Two different models give opinions on TIC 1504460. The first model is refused as the second. With the model disconnected, measurements, predictions and notes are unchanged after a restart. The Claude Code path gives an opinion too. | Second opinions, Sign in |
| G9 | **Home and the ways to start.** The real WISE blink, Find something, the message box, Start your first project (D1), Stars to start with, Test it blind, What is this star? and Waiting for you. | A first-time path from Home to a decision on TIC 1504460 takes under ten minutes. Every button on Home opens the right place. Home matches Dighouse's Home in layout and word count. | Home, Home's slider, What is this? |
| G10 | **New project on a sky map.** An all-sky map with TESS and WISE coverage and searched fields, search by name, ID or position, and a field size. | "TIC 1504460", "WISE 0855-0714" and a typed position each make a project. A target outside a survey says which survey misses it. | New project map, A search shown live |
| G11 | **Toolbox, Settings, first run, the skill and workflows.** Tools by stage, archives with live status, workflows, `skills/astrohunter/SKILL.md`, Find and report back, timed sessions. | A first run on a fresh macOS user account reaches a working chat. Every archive shows its live status. Find and report back ends with a report of at most 400 words, decisions first. | Welcome guide, Toolbox, Settings, Find and report back, Chat |
| G12 | **Blind tests and the scorecard.** Known planets, double stars, injected dips at 500, 1,500 and 5,000 ppm, artefacts, missing coverage and a known mover. | The scorecard runs from the app and records a baseline with denominators: found, missed, false promotions, abstentions and review minutes. | Calibration and blind tests |
| G13 | **Hand a case over, and the full parity pass.** Export a project, open it on a second Mac or user account offline, carry on. Real screenshots replace the README's placeholders. | Checksums, measurements, predictions, notes and decisions match on the second machine. Every PARITY row is Works, Dropped with a reason, or written up as a gap. README, AGENTS.md and this log match the app. | All |

## The loop (every turn)

1. Read AGENTS.md, this file, PARITY.md and the log below.
2. Pick the lowest goal that is not done and not waiting on Chris.
3. Work on a `codex/<goal>` branch. Build it.
4. Run the goal's check in the running app and look at the result, with screenshots of each screen it touches.
5. Open the same screens in Dighouse and compare. Fix what is worse, or write the reason in PARITY.md.
6. Fix what the checks show. Repeat until they pass. Run `uv run pytest -q`, `swift build` and `swift test`.
7. Record the date, what was seen and what was not checked in the log. Update the README and PARITY.md where they changed.
8. Open the pull request, squash-merge it and push.
9. Stop when G0 to G13 are checked, or when a decision is needed from Chris. If a goal is blocked by something outside the repository (a second Mac, an archive that is down), log what blocks it and go on to the next goal.

## The goal for Codex

> Build AstroHunter for Mac in chrissotraidis/astrohunter by following docs/loops/BUILD_LOOP.md. Work through goals G0 to G13 in order, each on its own codex/ branch and squash-merged pull request, and count a goal done only when its check passes in the running app, its parity rows are compared side by side with Dighouse, and the result is logged with the date and what was seen. Copy and adapt the latest public Dighouse (chrissotraidis/dighouse, main, pinned by hash in the log), keeping its layout, design rules, setup and tool server, with visuals drawn from astronomy. Follow AGENTS.md. Stop for Chris only for a decision this file leaves open.

## Log

### 2026-12-04 · G0, copy and rename

Copied from Dighouse `main` at `d299c1b382179caef63f7e4f17b88c2f36a66040` (the commit is unchanged copy first, then the rename, so the diff shows only the rename).

| Check | Result | What was seen |
|---|---|---|
| Offline tests | Passed | `uv run pytest -q`: 77 passed, 1 skipped, 10 live tests deselected |
| The app builds and its tests pass | Passed | `swift build` and `swift test` (Swift 6.4.2, Xcode 27.2): 32 tests, no failures |
| Opens as AstroHunter beside Dighouse | Passed | `app/build/AstroHunter.app` and a Dighouse.app built from the same commit opened side by side, each on its own first-run guide, with separate folders in Application Support. [AstroHunter](build/g0-welcome-astrohunter.png) · [Dighouse](build/g0-welcome-dighouse.png) |
| `rg -i dighouse` | Passed | Left only in links to Dighouse's docs at the copied commit |

Parity: the welcome guides match in layout and words, because nothing has been adapted yet. AstroHunter still shows Dighouse's icon, Serpent Mound and archaeology words. G1 and later goals replace them.

Left out of the copy: `windows/`, the Windows-only checks (`test_windows_parity.py`, `check_both_apps.sh`, `port_swift_data.py`, `words_parity.py`) and the release workflow, which built the Windows installer. CI runs the people-only check, the offline tests on Ubuntu and macOS, and the Mac app.

Found on the way: this Mac's Documents folder syncs to iCloud, and macOS marked uv's `.pth` files hidden, so `import astrohunter` failed. During G1 iCloud also made "name 2" copies of 227 files, Git's index among them. The checkout moved to `~/Developer/astrohunter`, a fresh clone, and AGENTS.md says to keep it out of iCloud.

Not checked: the update check (there are no AstroHunter releases), and where projects go (no project made yet).

### 2026-12-04 · G1, night look

| Check | Result | What was seen |
|---|---|---|
| Night, Dusk and Graphite | Passed | Earth and Canopy became Night (the default) and Dusk. Choosing Dusk in Settings › How it looks recoloured the window in place, and Night brought it back. [Looks](build/g1-looks-astrohunter.png) · [Dusk](build/g1-dusk-astrohunter.png) |
| The icon and the mark | Passed | The app icon is the planet crossing a star (D2), shown in the welcome guide, the Dock and About once Launch Services was told of the new build. The lidar mound mark became a transit mark: a planet crosses a star and the line below dips as it passes, slowly when idle and quickly while the agent works |
| Contrast | Passed | Measured on raised surfaces, every text colour beats Dighouse's Earth look: text 13.7 against 11.7, dim 7.8 against 6.8, faint 4.3 against 3.7, labels 9.9 against 7.1. Dusk is within 0.3 of Night |
| Home, a chat, Settings and the Toolbox at 1440 × 900 | Passed | Side by side with Dighouse at the same size, the four pages have the same layout, spacing and controls. [Home](build/g1-home-1440-astrohunter.png) and [Dighouse's](build/g1-home-1440-dighouse.png) · [Chat](build/g1-chat-1440-astrohunter.png) and [Dighouse's](build/g1-chat-1440-dighouse.png) · [Toolbox](build/g1-toolbox-1440-astrohunter.png) and [Dighouse's](build/g1-toolbox-1440-dighouse.png) · [Settings](build/g1-settings-1440-astrohunter.png) and [Dighouse's](build/g1-settings-1440-dighouse.png) |
| The same four at 1280 × 800 in the largest text | Passed | Nothing truncated. Settings' "Account and models" wraps to two lines in its side list, as it does in Dighouse. [Home](build/g1-home-1280-largest-astrohunter.png) · [Settings](build/g1-settings-1280-largest-astrohunter.png) · [Chat](build/g1-chat-1280-largest-astrohunter.png) · [Toolbox](build/g1-toolbox-1280-largest-astrohunter.png) |
| Tests | Passed | `uv run pytest -q`: 77 passed. `swift test`: 32 tests, no failures |

Not checked: the Small, Large and Larger text sizes one by one (Standard and Largest were), and the 1280 × 800 pages in Dusk and Graphite.

Found on the way: the copied `.gitignore` lines `data/` and `private/` matched a test fixture's `private/` folder, so a fresh clone lost it and one Swift test failed. They now match only the top of the repository. `bundle.sh` clears Finder information before signing, because codesign refused files from the iCloud folder and the build fell back to an unsigned app.

Still Dighouse's until later goals: the welcome guide's words and Serpent Mound slider (G9, G11), Home's headline and slider (G9), and the archaeology words across the chat and Toolbox (G3 to G11).

### 2026-12-04 · G2, the case record

`src/astrohunter/case.py` keeps a target's case in the project's `case/` folder, versioned with the project: the target with its position, frame, epoch and catalogue numbers as text; each observation with its file's SHA-256, time system, reduction and cadence; predictions sealed with a SHA-256 digest of their contents; reveals that open the held-back observations; and results recorded against a reveal, with the method that measured them. Each step is a commit in the project's own history.

| Check | Result | What was seen |
|---|---|---|
| The TIC 1504460 case builds from its manifest, closes, reopens and reads the same | Passed | `tests/test_case.py`: a new reader of the folder gets an identical case, five observations with their checksums, and the prediction with its digest. The project's history runs Start, Target, Prediction P-001, then Reveal P-001 |
| A prediction changed after its reveal is refused | Passed | Moving a window's centre in the saved file is caught when the case is read and when results are recorded: "P-001 was changed after it was saved" |
| Order and identity | Passed | A second prediction about observations already opened is refused, a reveal happens once, results wait for the reveal, an observation cannot change its file, and a Gaia number given as a number is refused so it is never rounded |
| Tests | Passed | `uv run pytest -q`: 83 passed |

The fixture `tests/fixtures/tic1504460.json` is the research manifest with the target's position from the SPOC header (RA 131.965775°, Dec −23.989528°, ICRS, J2000) and an ID, time system and cadence for each product.

Not checked here: anything in the app. The case appears in the app in G5.

### 2026-12-04 · G3, data tools

`src/astrohunter/archives.py` finds a target by position (decimal or sexagesimal), TIC number (MAST's TESS Input Catalog) or name (CDS Sesame, with proper motion when known). It lists a TIC star's SPOC and QLP light curves from MAST, one per sector and reduction, with the sectors TESScut says cover the position; lists NEOWISE W2 exposures from IRSA, grouped into seasons; gives TESScut cut-out addresses for pixels; and fetches files once into the project's `data/archive`, checking each against its recorded SHA-256 and setting aside a file that differs. Four new tools on the server: `find_target`, `set_target`, `list_observations` and `fetch_observation`.

| Check | Result | What was seen |
|---|---|---|
| Live: TIC 1504460 | Passed | `pytest -m live`: MAST lists 10 light curves in 8 sectors, among them the five the research replay used, at the same addresses. Sector 99's QLP file fetched with its recorded SHA-256 (`b220e659…`) |
| Live: WISE 0855−0714 | Passed | Sesame resolves it as a brown dwarf with a proper motion of −8124 and +673 mas/yr. IRSA lists 333 W2 exposures in 21 seasons |
| Off coverage, a failing service and an empty result | Passed | `tests/test_archives.py`: no TESS sector at a position gives "TESS has not observed this position"; sectors but no light curve gives "no SPOC or QLP light curve was made … Its pixels can still be cut"; a 503 gives "did not answer … Nothing is known yet". Each has its own status |
| Offline tests on recorded answers | Passed | `scripts/record_archive_fixtures.py` recorded MAST, TESScut, Sesame and IRSA answers once. 7 tests run on them with no network |
| End to end through the tools | Passed | In a new project: set_target "TIC 1504460", list_observations "tess" and "wise", fetch_observation TESS-S0099-QLP held back, with its checksum in the case |

Not checked here: anything in the app (G5, G9, G10). An off-coverage position was only tested on a recorded answer, because TESS has now looked at nearly the whole sky.

G3 landed on `main` as one commit without its own branch and pull request, against D5, because the branch was not made before committing. It was not rewritten, since AGENTS.md forbids force-pushing `main`. The people-only check and the offline tests were run on it first. `tests/test_fake_engine.py` now expects 72 tools.

### 2026-12-04 · G4, measure and predict

`src/astrohunter/lightcurves.py` carries the research replay's window check unchanged: good cadences only, the median in the event against the mean of the medians either side, 75% coverage in each part, depth in parts per thousand. It also lists the orbits two dips allow, and finds the predicted centres inside a file from the header's TSTART and TSTOP alone. Three new tools: `two_dip_orbits`, `save_transit_prediction` (windows from held-back files' headers, sealed by the case record) and `reveal_prediction` (opens the files and measures every window by code, at the centre and an hour either side, recorded against the reveal). 75 tools in all.

| Check | Result | What was seen |
|---|---|---|
| The tools reproduce all 15 rows of research/window_check.csv | Passed | `tests/test_lightcurves.py`: save_transit_prediction for 24 cycles gives five windows, one per file; reveal_prediction returns 15 rows equal to the reference to three decimals, sector 99's three as "too little data". Run on the cached files offline, and from MAST with checksums in `pytest -m live` |
| A reveal before a saved prediction is refused | Passed | reveal_prediction on a project with no prediction: "No prediction P-001" |
| Orbits and windows | Passed | TIC 1504460's dips allow 36 orbits of 20 days or more, among them 24 cycles at 30.53010 days. A file that does not reach a predicted dip gets no window |
| Tests | Passed | `uv run pytest -q`: 95 passed |

Not checked here: the screen that shows these rows (G5).

### 2026-12-04 · G5, a star's project and Decide

A project with a case record now opens on a **Sky** tab (`app/Sources/AstroHunter/Star.swift`), read straight from the project's `case/` folder so it works offline: the target with its position and catalogue numbers; the latest prediction with its basis and who saved it; one row per predicted window, with each reduction beneath it; the light curve around the chosen window in Swift Charts, with the predicted window shaded; and Decide, with the four keys (D3, on the keys 1 to 4), a reason and Save decision. Before the reveal, the windows say "Not opened yet" and **Reveal later data** is the page's one main button. The reveal and the decision go through the tools (`reveal_prediction`, `decide_target`), as Dighouse's screens do. `reveal_prediction` now also saves the points around each window and what each window showed; `decide_target` keeps every decision with its reason, name and time.

| Check | Result | What was seen |
|---|---|---|
| The TIC 1504460 project, made by the tools as the agent would | Passed | In `~/AstroHunter/tic-1504460`: set_target, list_observations, five later light curves fetched held back (each with its recorded SHA-256), and prediction P-001 for 24 cycles. The app listed the project by itself and opened it on Sky. [Before the reveal](build/g5-before-reveal.png) |
| Reveal later data, in the running app | Passed | Pressing it opened the five files through the real engine and showed sector 88 as "Reductions disagree" (SPOC +0.72, QLP −0.38 ppt), 89 as "Both reductions dim" (+1.98, +3.00) and 99 as "Too little data", each with a word and an icon, and the light curve of sector 88 with the 3.78-hour window shaded. [After the reveal](build/g5-after-reveal.png) |
| A decision with a reason survives a restart and shows in the record | Passed | Worth a closer look, with a reason, saved under Chris Sotraidis. After quitting and reopening the app, Sky shows it, `case/decisions.json` holds it, and the project history lists "Decision: Worth a closer look, by Chris Sotraidis". [After the restart](build/g5-after-restart.png) |
| Tests | Passed | `uv run pytest -q`: 96 passed, including the three window states and the decision rules. `swift test`: 32 passed. The spacing check caught a padding of 3 on the new page, now 4 |

Parity with Dighouse: Dighouse here has no lidar project to open, so the comparison was with its published screenshots of Decide and a record (`docs/images/decide.png` and `record.png` in Dighouse). AstroHunter's Sky page uses the same panels, rows, badges, buttons and type sizes. It is not yet Dighouse's Decide page: there is one find per target, no close views on keys 1 to 9, no For and Against lists, no Agree in bulk and no Undo. Those wait on G7, where the checks give a find its reasons for and against.

Not checked: the pixels beside the light curve (cut-outs come with the checks in G7), and Sky at 1280 × 800.

Found on the way: the first attempt to make the project ran twice, because a command kept running after its shell returned, and made two identical predictions. That project was moved aside to `/tmp` and made again once. The project's own overview page still describes a lidar search; it is rewritten with Home and New project (G9, G10).

### 2026-12-04 · G6, blink

`src/astrohunter/images.py` carries the research replay's image method: each NEOWISE W2 exposure resampled onto a 145 × 101 grid of 1.375″ pixels (north up, east left), a median per season, and the track finder, split so that tracks are proposed from three training seasons and the held-back season is searched only at the reveal. A new tool, `save_motion_prediction`, stacks the training seasons, fetches the held-back season without opening it, and saves each possible track's predicted position as a sealed prediction; `reveal_prediction` now handles that kind too. On the Sky page a motion prediction shows a blink (`Blink.swift`): one season at a time, the arrows or Play to step through them, the held-back season hidden until the reveal, an amber ring where it was predicted and a green ring where the point was found. 77 tools.

| Check | Result | What was seen |
|---|---|---|
| WISE 0855−0714 in the running app | Passed | A project made by the tools: the target from Sesame, NEOWISE listed at the research's point (the same 36 exposures in seasons 0, 6, 12 and 20), and prediction P-001 from three seasons: one track at 8.1″ a year. In the app, season 4 (April 2024) said "Hidden until the reveal" under the amber ring; Reveal later data showed the brown dwarf inside the ring, "0.45 pixel (0.62″) from the prediction", "Lands where predicted". [Season 1](build/g6-season-1.png) · [Held back](build/g6-held-back-hidden.png) · [After the reveal](build/g6-after-reveal.png) |
| Within the measured 0.45 pixel | Passed | Offline on the research's stacks, and live from the archive on its 36 exposures, each checked against its SHA-256: 0.447 pixel, the held-back peak at (113, 54) |
| The wrong track in the neighbouring field fails its fourth-date check | Passed | `pytest -m live`: one field to the north-west, the same exposures give one possible track, and it misses the held-back season by more than 20 pixels (the research measured 23.7) |
| Tests | Passed | `uv run pytest -q`: 98 passed. `swift test`: 32 passed |

Parity with Dighouse: Compare two flights slid the older flight over the newer with a divider. The blink steps between seasons instead, which is how moving objects are looked for in astronomy, and hides the held-back season until the reveal. The person cannot yet mark their own guess on the picture; the code's prediction is the only one.

Not checked: the blink at 1280 × 800 and the larger text sizes, and Play with Reduce Motion on.

### 2026-12-04 · G7, checks

`src/astrohunter/skychecks.py` checks a target and its revealed finds, each answer matched, no match or could not check, with the date and source: SIMBAD, the variable star index (VSX) and the TESS eclipsing binary catalogue (Prša et al. 2022), asked at CDS and then at its Harvard mirror; TESS Objects of Interest at the NASA Exoplanet Archive; arXiv titles and abstracts; the QUALITY flags and momentum dumps around each predicted window; the SPOC target pixels, for which pixel lost the most light against where the target is; and IMCCE's SkyBoT for known asteroids where a track was found. Two tools: `check_target` and `reasons_for_target`. The case now sorts what the reveals and checks found into For, Against and Still open, and Worth a closer look waits for the pixels (or known asteroids, for a mover), a catalogue search and a second opinion. The Sky page shows the three lists, Run the checks, and why Save decision is greyed out. 79 tools.

| Check | Result | What was seen |
|---|---|---|
| A failed archive call leaves its check open | Passed | CDS's own servers were down during this goal ("Page unavailable — CDS"), and SIMBAD and VizieR answered from the Harvard mirror. With every mirror refusing, each check says could not check (`tests/test_skychecks.py`). In the running app, arXiv did not answer once, and Still open listed it |
| The research's known eclipsing binary is flagged | Passed | TIC 38586438, live: SIMBAD "UCAC3 56-8629 (EB*)", VSX "type EA", and the TESS eclipsing binary catalogue "period 1.1112853 days". All three count Against |
| Worth a closer look needs pixels, a second opinion and a catalogue search | Passed | Offline: refused with each missing item named, until each is on the record. In the running app on TIC 1504460, after Run the checks: For lists sector 89 dimming in both reductions and the light lost 0.4 and 0.6 pixel from the target in sectors 88 and 89; Against lists sector 88's disagreement; choosing Worth a closer look greys out Save decision with "Not yet: no second model has given its opinion". [The page](build/g7-checks-and-rule.png) |
| Live on both projects | Passed | TIC 1504460: nothing in SIMBAD, VSX, the eclipsing binary catalogue or the TOI list; no momentum dump in any window; sector 99's QLP window has no cadences and stays open. WISE 0855−0714: SIMBAD knows it as a brown dwarf; SkyBoT has no known asteroid where the track was found in 2024 |
| Tests | Passed | `uv run pytest -q`: 104 passed. `swift test`: 32 passed |

The pixel check names the pixel that lost the most light and nothing more: it estimates no significance, and in a sector where the dip is in the noise it still names a pixel. The Worth a closer look decision on TIC 1504460 from G5 was made before this rule existed, and stays in the record as it was made.

Not checked: ExoFOP and the Transient Name Server (ExoFOP answered with an empty page, and TNS needs an account), pixels for QLP-only sectors (they need full-frame cut-outs), and the literature beyond arXiv titles and abstracts.

### 2026-12-04 · G8, second opinions and switching models

`src/astrohunter/sky_review.py` asks a different model for its opinion on the target's revealed find, through Dighouse's routes in `review.py` (the OpenCodex router or Claude Code). Every model gets the same packet: pictures drawn from the case (each revealed window's light curve, or the blink's seasons with their rings), every measurement with its observation ID, and what the checks found, and never another model's opinion. Each opinion is kept with the provider, the model, the question's version (`sky-opinion-1`), the observation IDs it relied on and the time; a model that fails is recorded as tried and does not count. The model that made the prediction, or one that already answered, is refused. The Sky page has Ask a second opinion, using the second-opinion models from Settings in order, and the opinion joins For or Against. One new tool, `ask_sky_opinion` (80 tools).

| Check | Result | What was seen |
|---|---|---|
| Two different models give opinions on TIC 1504460 | Passed | Through the OpenCodex router: primary / 6 Luna agreed ("a possible dip near the predicted time in sector 89; sector 88 is inconclusive") and primary / 6.1 Terra agreed, noting that the two reductions are not independent and the source is not securely localised |
| The first model is refused as the second | Passed | Asking primary / 6 Luna again: "has already given its opinion on this find". Offline, the model named on the prediction is refused: "made the prediction" |
| In the running app | Passed | On WISE 0855−0714, Ask a second opinion asked primary / 6 Luna, labelled "same maker as the agent" because only one maker is on offer; it said "a new point source at the predicted position", and For listed it. [The page](build/g8-second-opinion.png) |
| With the model disconnected, measurements, predictions and notes are unchanged | Passed offline | `tests/test_sky_review.py`: with every model failing, nothing is recorded as an opinion, and the reveals, predictions, observations and decisions read back identical from a new reader. Not repeated by quitting the app with the router stopped |
| The Claude Code path gives an opinion too | Blocked | Claude Code is installed on this Mac but not signed in ("run claude in Terminal and sign in with /login"). The attempt was recorded as tried. Chris can sign in and press Ask a second opinion again |
| Tests | Passed | `uv run pytest -q`: 108 passed. `swift test`: 32 passed |

Found on the way: gpt-5.5 is listed by the router but refused for this ChatGPT account. The first two router opinions cited no observation IDs, because the question did not list them; it now lists each measurement with its observation ID.

With a second opinion on the record, nothing now stands between TIC 1504460 and Worth a closer look.

### 2026-12-05 · G9, Home and the ways to start (in part)

Home's first visit is the sky's: the headline "Help find what changed in the sky.", a hero blink of WISE 0855−0714 made from the NEOWISE seasons of 2014, 2017, 2020 and 2024 by AstroHunter's own tools (it steps through the years, and its handle steps by hand), How it works in astronomy words, and **Stars to start with**: TIC 1504460 and WISE 0855−0714. **Start your first project** and each star's card call a new tool, `start_example`, which sets up the project in one press with its target, the later observations held back and the prediction saved, then opens it on Sky. 81 tools.

| Check | Result | What was seen |
|---|---|---|
| A first-time path from Home to a decision on TIC 1504460 in under ten minutes | Passed | In the test copy (its own settings, no projects): Start your first project set up the project and opened Sky in 26 seconds; Reveal later data, Run the checks and Ask a second opinion followed; Worth a closer look with a reason was saved 2 minutes 12 seconds after the first press, with every condition of the G7 rule met. [First visit](build/g9-home-first-visit.png) · [Decided](build/g9-first-project-decided.png) · [Stars to start with](build/g9-stars-to-start-with.png) |
| Every button on Home opens the right place | Not yet | Start your first project and the two star cards do. Pick a star still opens Dighouse's New project map (G10). Find something, Suggest a target and Test it blind still start Dighouse's archaeology workflows (G11, G12). What is this star? is not built. Waiting for you, for someone coming back, is still Dighouse's |
| Home matches Dighouse's Home in layout and word count | In part | The same layout and sections at 1440 × 900. Words not counted |
| Tests | Passed | `uv run pytest -q`: 108 passed. `swift test`: 32 passed |

Found on the way: the first press in the test copy stopped with "TESS-S0088-SPOC is not in what the archives listed", because MAST's listing did not come back as found and `start_example` carried on; it now stops with the archive's own words, and a second press finishes the project. The reductions under a waiting window showed as raw lists; fixed. The star cards have no panel behind them yet.

## Where the session stopped (2026-12-05)

### 2026-12-05 · G9 continued: the agent works on the sky

The agent's skill (`skills/astrohunter/SKILL.md`) and every workflow it is sent are now astronomy: What should I look at?, Find something, Pick a star, Show the surveys, What is this star?, Find and report back, Get the observations, Save a prediction, Run the checks, Get a second opinion, Search what is published, Suggest a decision and Draft a report. Ask the records office has no counterpart and is gone. The slash commands, the chat's opening questions, the stage names a run shows, Carry on and the app cards' suggestions follow. A star's project counts its steps as ready by its own case and leaves the next step to the Sky page.

Two tools give the agent somewhere to start: `suggest_two_dip_targets`, from Hawthorn et al. 2024's 85 TESS duotransit candidates (bundled in `src/astrohunter/catalogues`, with their dips, depths, durations and the later sectors MAST held on 2026-12-04), and `start_target`, which makes a project for a star with its case record. Find something now starts its session in the project of the first listed star that has none here, and the agent moves on from there. 83 tools.

Not yet checked in the running app: a Find something session or a What should I look at? chat run by the real engine (G11 runs one), and Test it blind, which still opens Dighouse's sites until G12.

Tests: `uv run pytest -q` 111 passed; `swift test` 32 passed, after the shared fixtures were given the new workflow words and slash commands.

G0 to G8 are done, and G9 is in part. Next, in order: finish G9 by pointing Find something, Suggest a target and Test it blind at astronomy workflows; G10, New project on a sky map; G11, the Toolbox, Settings, first run, the agent skill and Find and report back; G12, blind tests and the scorecard; G13, handing a case to a second Mac and the full parity pass. Two things need Chris: signing Claude Code in on this Mac (for G8's Claude path), and a working GitHub Actions billing setting if CI should run on this private repository.

### 2026-12-05 · G10, New project on a sky map

New project is now a star's: a field takes a name, a catalogue number or a position (degrees, or 08h47m51.8s −23d59m22s), and a new tool, `target_coverage`, answers for each survey on its own row: the TESS sectors whose images hold it, and NEOWISE's W2 exposures and seasons, each found, off coverage, empty or did not answer. Beside the form, Dighouse's map becomes the whole sky in a Mollweide projection: TESS's coverage through sector 110 shaded by how often it looked (from `tess-point`, the TESS team's pointing tool, run offline by `scripts/make_tess_coverage.py`), the ecliptic, the plane of the Milky Way, a dot for each project's target and a ring on the chosen one, with a legend and a hint, as Dighouse's map has. A click on the sky looks there. The form keeps Dighouse's order and controls: Name, Question, a size (the catalogue search radius, 10″ to 2′, saved in the target and used by `check_target`), Folder with Work out of my GitHub folder, Cancel and Create project. Short names such as "WISE 0855-0714" that Sesame does not know are now found through SIMBAD's identifiers. A star's project header reads "0 of 1 prediction revealed · Not decided" in place of Dighouse's tiles and finds. Pick a star on Home opens this page. 84 tools.

| Check | Result | What was seen |
|---|---|---|
| "TIC 1504460", "WISE 0855-0714" and a typed position each make a project | Passed | In the test copy: TIC 1504460 found with 10 TESS sectors (8, 34, 35, 61, 62, 88, 89, 99, 109, 110), 333 NEOWISE exposures in 21 seasons and its published dips, and made with a 30″ radius, which `case/target.json` holds. WISE 0855−0714 resolved to WISEA J085510.74−071442.5 with TESS in 5 sectors and 329 exposures, and made. "08h47m51.8s -23d59m22s", renamed "Field at 08h47m51.8s", made. TIC 25155310 and a position clicked on the map were also found. [TIC 1504460](build/g10-new-project-tic.png) |
| A target outside a survey says which survey misses it | Passed | A sample of 80 random positions against MAST's TESScut found one TESS has never observed, RA 248.8398° Dec +9.7227°. New project showed "TESS has not observed this position." with an amber cross and NEOWISE found with 324 exposures; the ring sits in the unshaded patch of the map. `tests/test_archives.py` holds the same answer on a recorded reply. [Off coverage](build/g10-off-coverage.png) |
| Side by side with Dighouse's New project at 1440 × 900 | Passed, with differences | The same split, form order, field style, size chips, Folder choice, Cancel and Create project, hint over the map and legend in its corner. Dighouse's map is MapKit and zooms; the sky map is drawn and does not zoom. Dighouse lists each open survey under "Open data here" with what it needs; AstroHunter lists TESS and NEOWISE only |
| A search shown live | In part | In TIC 1504460's new project, with chat and Sky side by side, the agent was asked for a held-back prediction. Prediction P-001 and its windows in sectors 62 and 89 appeared on Sky while the run was still working, and the header turned to "0 of 1 prediction revealed". [Live](build/g10-live-sky.png). A project holds one star, so there is no list of leads to keep in order; that waits for Find something across several stars (G11) |
| Tests | Passed | `uv run pytest -q`: 112 passed. `swift test`: 32 passed |

Found on the way: the first project made from a position was named "133.818908 -7.247048", because Create sent the resolved position; it now sends what was typed. A second find kept the first star's name and question; a name or question the person has not edited now follows the find. MAST's TESScut answers 429 Too Many Requests to quick repeated lookups, and `tess_sectors` reports that as did not answer. The TESS shading samples each 2° cell at its centre, so it can differ from TESScut by a few sectors at a cell's edge; the rows under the find come from TESScut itself. In the live run, the agent's first try at writing its run summary failed and its second worked.

Not done: the fields already searched are shown as project dots only, with no outline of the area each search covered. The project's overview page still describes a lidar search (G11).
### 2026-12-05 · G11, Toolbox, Settings, first run, the skill and Find and report back

The Toolbox is the sky's. Its six stages are Choose a star, Get the observations, Predict before you look, Reveal and measure, Check every find, and Keep the record and you decide, with the 25 tools a star's search uses. How a search works steps through TIC 1504460 and WISE 0855−0714 with something to press or drag at each stage: the sky map with TESS's coverage, the NEOWISE blink, a slider of orbits between the two dips that marks which TESS sectors were watching when each orbit predicts a dip, the reveal of sectors 88, 89 and 99 with both reductions, For and Against from the real case, and the four decisions. What it can read lists eleven archives (MAST, IRSA, CDS, the NASA Exoplanet Archive, IMCCE SkyBoT, arXiv, OpenAlex, ExoFOP, the Gaia Archive, the Transient Name Server and the Minor Planet Center), each with a live check, a mirror where the tools fall back to one, and a picture made from its own data by `scripts/make_tour_images.py`. The six rules and the list of what is not read yet are the README's. Each astronomy tool has a step line in the chat.

The welcome guide, Settings and a project's overview are rewritten for the sky. The guide opens on the WISE 0855 blink and starts with TIC 1504460; Settings' model check sends a NEOWISE picture; a star's overview counts observations, predictions, reveals, checks, opinions and the decision, and says what comes next. Home says where each star stands and puts a revealed, undecided star under Waiting for you.

Find and report back ends with a report built from the case record by a new `sky_report.py`: what needs the person's decision first, then each prediction and what its reveal showed, For, Against and Still open from the checks and opinions, the data used, and the agent's advice, cut to fit 400 words. When the run ends, AstroHunter asks a second model itself, as Dighouse does for finds, then writes the report and opens it. The Sky page lists every prediction on a star, best supported first.

| Check | Result | What was seen |
|---|---|---|
| A first run on a fresh macOS user account reaches a working chat | In part | No second macOS account could be made: `sudo` needs Chris's password. A copy with its own bundle id, no settings and `ASTROHUNTER_HOME` on an empty folder opened on the welcome guide, fetched the engine (Codex 0.173.0) and prepared the 25 tools by itself, and stopped at A model to think with, which needs a sign-in to ChatGPT, an OpenAI key or Claude Code. Signing in was left to Chris. [First run](build/g11-first-run-setup.png) |
| Every archive shows its live status | Passed | "11 of 11 online". CDS in Strasbourg answered 404 to every address at the time; its Harvard mirror answered, which is what the tools fall back to, so CDS shows as online. [Archives](build/g11-toolbox-sources.png) |
| Find and report back ends with a report of at most 400 words, decisions first | Passed | In TIC 1504460's project, run by the real engine: the agent fetched the two later light curves, saved four more orbits (P-002 to P-005) before opening anything, revealed all five and ran the checks. AstroHunter then asked primary / 6 Luna for a second opinion ("Dips near the predicted windows in sectors 62 and 89") and opened the report: 387 words, "What needs your decision" first. Rebuilt after the fixes below, 398 words. [Report](build/g11-report.png) · [Overview](build/g11-overview.png) |
| Side by side with Dighouse's Toolbox, Settings and welcome guide | Passed, with differences | The same tabs, stage rail, cards, source pages and status check. Dighouse's world map zooms and has five layer chips; the sky map does not zoom and has one layer. [Predict](build/g11-toolbox-predict.png) · [Reveal](build/g11-toolbox-reveal.png) |
| Tests | Passed | `uv run pytest -q`: 113 passed. `swift test`: 32 passed |

Found on the way: the report's footer said "Nothing is waiting for your decision" under a report that said the star was waiting; it now reads the case. The For list repeated "Dims in sector 62" once per prediction; window results now name their prediction, and the report lists them once, under the prediction. The stage in the header stayed on stage 1 for a star, because it counted tiles; it now follows the furthest stage the run's tools reached. A test copy that was still running blocked quitting, so a second copy opened beside it; the old one was stopped.

Not checked: a timed Find something session (the plan had 23% of its usage left, and second opinions pause under 20%), slash commands, mentions and ⌘K one by one, and sign-in on a fresh account.
### 2026-12-05 · G12, blind tests and the scorecard

Test it blind on Home now runs the scorecard (`src/astrohunter/scorecard.py`, four new tools, 88 in all). AstroHunter's screen runs on twelve cases whose answers are known: WASP-126 b and WASP-62 b with their ephemerides read from the NASA Exoplanet Archive; two eclipsing binaries from the TESS eclipsing binary catalogue (TIC 387178621 and TIC 300560295); dips of 500, 1,500 and 5,000 ppm injected into TIC 1504460's sector 89 light curve away from its predicted window; a window there with nothing injected; a window on a momentum dump; RA 248.8398° Dec +9.7227°, which TESS has not observed; WISE 0855−0714 across the 36 NEOWISE exposures the research used; and the field north-west of it, where nothing moves. Each case fetches its data from the archives with checksums, fixes its window from the ephemeris or the injection time before any brightness is read, measures it as a reveal does, and runs the checks. The screen then says, from the window and the checks alone, whether the case is put to a person, a known object, an artefact, nothing there or held back. The cases put to a person are shown to them without their answers, in a mixed order, and timed; then the score is shown with its denominators, and a run can be kept as the baseline.

| Check | Result | What was seen |
|---|---|---|
| The scorecard runs from the app and records a baseline with denominators | Passed | In the test copy, Test it blind ran all twelve cases in 1.4 minutes (the files were cached from a first run outside the app, 2.4 minutes). Found 8 of 8, missed 0 of 8, false promotions 1 of 3, abstentions 2 of 12, review minutes 0.3 for the 5 of 5 cases put to a person. Kept as the baseline, run 2026-12-05-0148, in `scorecards/baseline.json` in the projects folder. [Score](build/g12-scorecard.png) · [Baseline](build/g12-scorecard-baseline.png) |
| Side by side with Dighouse's Test it blind | Passed, with differences | Dighouse picks one known site and runs the agent's whole search on it, then scores the finds against the site's key. AstroHunter runs the tools' screen on twelve cases at once, with no model, and puts what it would promote to a person. The agent searching a hidden star on its own, as Dighouse's test does, is not built |
| Tests | Passed | `uv run pytest -q`: 117 passed (the screen, the scoring and the counts in `tests/test_scorecard.py`). `swift test`: 32 passed |

What the baseline says. The screen reads only the sign of the change in a window, so pure noise is promoted half the time: the window with nothing injected measured +0.58 ppt and was put to a person. The 500 ppm injection measured 0.25 ppt, inside the noise, and was promoted for the same reason, so "found" overstates what the screen can see at that depth. The artefact window had its flagged cadences dropped and was held back as too little data. Both known planets were recognised through the TESS Objects of Interest; the TESS eclipsing binary catalogue also lists WASP-126 with the planet's period.

Who reviewed. The five reviews were made by Codex operating the test copy, signed "Codex (test operator)" (the test copy's name was changed so the record would not carry Chris's name), from the charts alone and in 3 to 4 seconds each. Their 0.3 minutes is not a person's review time: Chris's own review, from Test it blind in the real app, is the baseline that counts. The operator called the 500 ppm injection and the quiet window not worth it, and the 1,500 and 5,000 ppm injections and the mover worth a closer look.

Found on the way: the sheet kept its first height, so the review card was cut off; it now has a fixed height. The cases were put to the reviewer in the order of the list, injected dips from shallowest to deepest, which gave the answers away; the order is now mixed by the run's name. The known mover's review shows a sentence where a blink should be.
### 2026-12-05 · G13, handing a case over, and the full parity pass

Export project now carries a star's archive files with its case record, notes, reports and history, and still leaves out private/. A star's Records tab is the case record itself, every observation with its SHA-256 and every prediction with its seal; its Data tab lists the archive files, drafts a report and exports the case; and its research record (RESEARCH.md, in Notes) is rebuilt from the case: what it asks, where it stands, how to carry it on, and the record. Checks run again offline, or while an archive is down, keep their earlier answers. Each window's checks now name the window's time, since windows of different predictions can share a sector.

| Check | Result | What was seen |
|---|---|---|
| Checksums, measurements, predictions, notes and decisions match on the second machine | Passed on a second home, not a second Mac | TIC 1504460's five-prediction case was exported from the test copy (49 MB, 437 files, the 9 archive files among them) and unzipped into an empty home. A second copy of the app, with its own settings, `ASTROHUNTER_HOME` on that home and every network request sent to a closed port, opened it with Open a project folder: the same five predictions, windows, measurements and counts. `scripts/compare_handover.py`: target, observations, predictions (with their seals checked), reveals and decisions the same; all 9 files match their SHA-256; windows, notes, reports, checks, opinions and the research record the same. [Received](build/g13-received-offline.png) |
| Carry on, offline | Passed | On the second home, offline, Worth a closer look was recorded with a reason, signed "Codex (test operator)", as its own commit. Run the checks, offline, kept every archive check's earlier answer. One quality check changed, sector 99's, because windows of three predictions shared its name; the names now carry the window's time. That fix was checked in the tests, not again in the app |
| Every PARITY row is Works, Dropped with a reason, or written up as a gap | Passed | No row says Not built. Rows copied unchanged from Dighouse and not seen in AstroHunter say "Same code" and what was not checked |
| README, AGENTS.md and this log match the app | Passed | The README shows real screens (Home, a star's Sky page, New project, Test it blind), says how to build and run, names the archives the tools read and drops those they do not (ZTF, Gaia as a tool), and lists what is not done. AGENTS.md points at the scorecard baseline and asks a test copy to sign as whoever is acting |
| Tests | Passed | `uv run pytest -q`: 118 passed. `swift test`: 32 passed |

Found on the way: the Save panel's Go to folder field picked a recent folder in another repository, so the first export landed in `~/GitHub/montezumasreturn/build/n64/playtests/temple-polish-20261122-20`; it was moved out at once, and that repository's `git status` is clean. The header and overview stayed on "Not decided" after a decision on the Sky page until something redrew them; they now follow at once. Home's workflow sheet for Find something, Suggest a target and What is this star? still described lidar, as did the timed session's instructions, the agent's note about what the person sees, a title prompt and the command palette's tutorial; all now say the sky. The open-folder panel said "a AstroHunter project".

Not checked: a second Mac or a second macOS account (`sudo` needs Chris's password), full screen, the window reopening where it was closed, notifications, and Publishing to GitHub, which would make a real repository on Chris's account.

### 2026-12-05 · G9 finished: every button on Home, and its words

The two G9 checks left in part were run again on the finished Home, in a copy with an empty home and no projects, beside Dighouse with none.

| Check | Result | What was seen |
|---|---|---|
| Every button on Home opens the right place | Passed | Find something opens the timed session's sheet in astronomy words; See how it works opens the Toolbox on How a search works; Start your first project and the two star cards set up their projects (G9); Pick a star opens New project with the sky map (G10); Suggest a target opens What should I look at? with Start; Test it blind opens the scorecard (G12); Open a project folder… opens a received case (G13); Waiting for you's Decide opens the star's Sky page (G11) |
| Home matches Dighouse's Home in layout and word count | Passed | The same sections in the same order: the pitch with Find something and See how it works, the moving picture, the message box, Start your first project, How it works, the three ways to start, Open a project folder, then the places or stars to start with. Counted from the accessibility text with every lazy row loaded: 327 words in AstroHunter against 377 in Dighouse. The difference is Dighouse's Places to start, with three tabs (Known sites, Open surveys, The map) and four site cards, where AstroHunter has two star cards |

### 2026-12-05 · Test it blind shows the mover's seasons

The known mover's review in Test it blind showed a sentence where a picture belonged. It now shows the four NEOWISE seasons of the field, 2014, 2017, 2020 and 2024, the last marked held back, with a ring where the track from the first three predicts the point. [Mover review](build/g12-mover-review.png)

Seen in the test copy: a second run of all twelve cases gave the same score as the baseline (found 8 of 8, missed 0 of 8, false promotions 1 of 3, abstentions 2 of 12), and the five cases put to a person came in a different order from the first run. The baseline was not replaced. Reviews again by Codex as test operator, 1.3 minutes.

### 2026-12-05 · A Claude second opinion through OpenCodex

OpenCodex on this Mac offers Claude models (anthropic/claude-sonnet-5-5, opus, haiku and fable). Asked through it with the same evidence packet, on a copy of TIC 1504460's five-prediction case, Claude Sonnet 5.5 agreed: "Shallow ~2-3 ppt dips in S62 and S89 at the 732.7-day spacing; shorter periods ruled out", and noted that the pixels put most of sector 89's light loss 12″ from the target, so a neighbour may be the star that dimmed. It cited five observation IDs. This is a second opinion from a different maker than the agent, which the Claude Code path was meant to give; Claude Code itself is still not signed in. The app's second-opinion model is still primary / 6 Luna, chosen in Settings; a Claude model from the router can be chosen there.

### 2026-12-05 · Claude Sonnet is the default second opinion, and the build is closed

Chris chose on 5 December 2026: second opinions use Claude Sonnet when OpenCodex offers it, and the empty-home test stands for the checks that asked for a separate macOS account (G11's first run, G13's second account). The default order is now anthropic/claude-sonnet-5-5, then GPT-6 Luna; a Mac still on Luna moves to Sonnet once, with a note in Settings.

Seen in the test copy: its saved second-opinion model moved from primary/gpt-6-luna to anthropic/claude-sonnet-5-5 on start, and Ask a second opinion on TIC 1504460's five-prediction case recorded "CL1 · Sonnet 5.5" through the OpenCodex router, agreeing: "Repeated ~2-3 ppt, ~4-hour dips at both 732.7-day-spaced windows (S62, S89)". It is not marked as the agent's maker. With these, G0 to G13 are done.

## Where the session stopped (2026-12-05, after G13)

G0 to G13 are done and logged. What is left, from PARITY.md and the logs above:

- **Needs Chris.** Signing Claude Code in, only for searches run from Claude Code; a working GitHub Actions billing setting if CI should run on this private repository; his own review in Test it blind, to replace the test operator's 0.3 review minutes; and a look at the earlier test records that carry his name for steps taken during testing: the decision and prediction on TIC 1504460 in the test copy (`~/astrohunter-ui-test`) and the prediction, reveal and decision in `~/AstroHunter/tic-1504460` were made while building G5 to G9, signed "Chris Sotraidis".
- **Gaps in the app.** Find something across several stars for a full timed session; leads across stars on Home; the agent's own blind search of a hidden star; a picture of the pixels; a sky map that zooms; close views, bulk agreement and Undo in Decide; larger light curves with a stretch; your own times from a CSV; a lead's progress after a report.
- **The screen's baseline.** It reads only the sign of a window's change, so a quiet window and a 500 ppm dip inside the noise were both promoted. A significance threshold, checked against the scorecard, is the next change to the method.

### 2026-12-11 · Verification and parity

[PARITY_LOOP P1](PARITY_LOOP.md) fixes catalogue and pixel checks, Skydex identifier matching and the saved results shown in Records. See that log for the running-app comparison and blind counts.

### 2026-12-11 · Live survey checks

[PARITY_LOOP P2](PARITY_LOOP.md) adds live controls and corrects SPHEREx, NED, IJspeert and radio queries. Archive errors remain visible.

### 2026-12-11 · Mac workflows

[PARITY_LOOP P3](PARITY_LOOP.md) adds quick look, mark imports, editable questions, an opened-sample export and larger plots. The Python server now exposes 84 tools.

### 2026-12-11 · Optional science checks

Added run_science_check as tool 85. The separate environment and four package checks are documented in [Science](../SCIENCE.md) and [P4](PARITY_LOOP.md). 126 offline tests and 35 Swift tests passed with one optional render skipped.

### 2026-12-11 · Desktop source preview

Added a Windows launcher and desktop checks over the shared Python tools. [P5](PARITY_LOOP.md) records Mac testing and the Windows checks still needed.

### 2026-12-11 · Acceptance pass

[Parity loop P6](PARITY_LOOP.md) covers the combined findings table, Mac update checks, the Data Lab SQL service and Lasair authentication. The combined file is kept separate from the project reports. The fresh setup and desktop checks used isolated homes. See the [parity table](../PARITY.md) for remaining checks and gaps.

### 2026-12-11 · Additional compute controls

The existing optional tool now also measures aperture flux, searches for transits with TLS and propagates supplied Cartesian states with adam_core. [P7](PARITY_LOOP.md) records the synthetic controls and [Science](../SCIENCE.md) describes the second environment.

### 2026-12-11 · Direct IRSA reads

Added bounded partition samples for NEOWISE and ZTF DR24. Corrected Roman and SPHEREx range checks. [P8](PARITY_LOOP.md) gives the controls and limitations.

### 2026-12-11 · Review and Undo

[Review decisions](PARITY_LOOP.md) gives the person a checklist of exact target matches and a Done list with Undo. Withdrawn entries remain in Records. Active decisions drive the header, reports and exports. The shared server lists 84 tools and the Mac app's direct process lists 86. Project folder aliases no longer duplicate the sidebar.

### 2026-12-11 · TESS map

[P10](PARITY_LOOP.md) adds zoom and layers. Toolbox no longer infers coverage for unrelated archives from a sky position.

### 2026-12-11 · Single-target review in the source preview

[P11](PARITY_LOOP.md) connects the Tk review screen to the same eligibility, stale evidence and Undo checks as the Mac review. Tested on macOS.

### 2026-12-11 · Keep blind runs and human reviews separate

[P12](PARITY_LOOP.md) prevents a second run in a minute replacing the first. Reviews are saved under a lock. All nine desktop operations are now absent from the model-facing server. The measurement and screening code is unchanged.

### 2026-12-11 · Report follow-up

[P13](PARITY_LOOP.md) records events after a report in case/follow-up.json. The desktop now has 87 tools, including ten kept off the shared connection. Handover comparison includes the follow-up and non-Markdown report files.

### 2026-12-11 · Diagnostics and second opinions

[P14](PARITY_LOOP.md) limits prefilled issue details to versions and status. Active second opinions keep the Mac busy even when no chat is running.

### 2026-12-11 · Protect existing predictions

[P15](PARITY_LOOP.md) keeps sealed IDs unique across gaps and orders new predictions against reveals. A changed list of opened observations or a mismatched prediction seal stops the read.

### 2026-12-11 · Transit predictions in the source preview

[P16](PARITY_LOOP.md) adds separate seal and reveal actions. The shared transit tool validates time order, cycle count and duration before reading a header. Only unopened held-back light curves qualify.

### 2026-12-11 · Blink playback and handover

[P17](PARITY_LOOP.md) restores omitted blink caches, rejects held-back exposures in training and adds playback to the source preview. A sealed WISE 0855 project revealed in its received copy reproduced the original 0.45 pixel offset.

### 2026-12-11 · TESS images

[P18](PARITY_LOOP.md) adds two tools missing from the research brief's inventory of existing capabilities. There are 79 shared tools and ten more on the desktop connection. The Data tab identifies full frames and displays FITS checksum warnings.

### 2026-12-11 · Motion predictions in the source preview

[P19](PARITY_LOOP.md) adds NEOWISE season selection, sealing and separate reveal. A malformed IRSA reply can no longer look like missing coverage.

### 2026-12-11 · Multi-target review in the source preview

[P20](PARITY_LOOP.md) adds explicit selection across projects with a signed reason and confirmation. A changed project is skipped and identified. Undo stays in the individual project.

### 2026-12-11 · Mac tool directory

[P21](PARITY_LOOP.md) reconciles the six stages with the 79 shared tools. Settings search now finds every shared integration. A regression compares the guide with the registered names and keeps desktop-only actions out of the list.

### 2026-12-11 · Blind comparison

[P22](PARITY_LOOP.md) adds a four-count comparison after blind review and a command-line check. The latest run remains below baseline. The screen, windows and baseline are unchanged.

### 2026-12-11 · DESI spectra

[P23](PARITY_LOOP.md) adds selected DESI DR1 spectra to the redshift tool through NOIRLab SPARCL. Spectrum failures remain separate from catalogue matches.

### 2026-12-11 · Desktop blind review and local chat

[P24](PARITY_LOOP.md) adds the twelve-case blind review to the source preview, with separate baseline confirmation. Checked chat with a running local model on macOS.

### 2026-12-11 · Separate opinions from replication

[P25](PARITY_LOOP.md) keeps model judgements separate from independent G8 replication. It rejects malformed replies, repeat model IDs and concurrent duplicates. Legacy automatic G8 counts no longer qualify. Explicitly recorded gate results are preserved.

### 2026-12-11 · Project history and desktop workspace

[P26](PARITY_LOOP.md) preserves simultaneous summaries and fixes the Mac source list showing outdated entries. The desktop preview opens project notes, sources and data, writes summaries and exports local verification reports and findings tables.

### 2026-12-11 · Portable Windows preview

[P27](PARITY_LOOP.md) adds a private x64 ZIP with Python, Tk and locked packages. The offline check exercises project startup and exports. Windows launch remains open.

### 2026-12-12 · Mac release check

The standalone Command Line Tools reported a missing SwiftUIMacros plugin. The installer now checks for Xcode and uses the app in Applications if the standalone tools are selected. The Mac bundle includes LICENSE and NOTICE. The release script checks the signing identity and writes a SHA-256 file after signing and any stapling.

### 2026-12-14 · Useful, interactive, and hardened (0.6.0)

Completed Backlog Items 1–17 (`BACKLOG.md`) and hardening loop H1–H7 (`docs/hardening-goal-loop.md`): streaming chat scroll pause with "Jump to latest", pre-project read-only checks (`whats_known`, `check_simbad`, `check_vsx`, `check_arxiv`, `exofop_target` detail), pre-reveal spoiler guards, Skydex 401 fix + launch-time `ArchiveStatusBanner`, coverage-aware `two_dip_orbits` + `sector_test_plan`, dip previews, orbit timeline, Gaia/TESS-grid sky cutouts, comparison cards with one-click project creation, 10-stage/G1–G8 progress views, plain-words contribution lines, and a local-only tested-orbits index (90 shared MCP tools, updated in `ToolGuide.swift` and `skills/astrohunter/SKILL.md`).

Hardened both Swift harnesses and the Python MCP server (shared keep-alive HTTP pool, single-open FITS grouping, `PREVIEW_CACHE` auto-pruning, 30 ms streaming delta batching, bounded shell probes, 5-stage soak loop). Verified 213 offline Python tests, 19 live archive tests, 69 Swift tests, 7 offscreen 2× Night-theme view snapshots, live Codex (`gpt-6.1-terra` + Seatbelt sandbox) and Claude Code (`2.1.281` `stream-json` MCP) smoke turns, and an isolated 12-case live blind scorecard (`found 7/8`, `missed 0/8`, `false_promotions 0/3`, `abstentions 4/12`, 0 failed checks).

### 2026-12-14 · Discord

Verified the Kahris invite and the Citizen Science option in Channels & Roles. Dighouse and AstroHunter share science-news, science-chat and science-help.

### 2026-12-18 · Local model main chat (Tyche-1 / Ollama), streaming reasoning, CDS mirrors, and harness guardrails

Added native local OpenAI-compatible model support to interactive Mac chat via `LocalHarness.swift` alongside Codex and Claude Code, enabling local reasoning models such as `tyche-1:latest` (Ollama / LM Studio / MLX) as main chat models with selectable reasoning effort, persisted thread history, and zero API spend. Added SSE streaming (`reasoning_delta`, `reasoning_done`, `assistant_delta`) in `agent.py`, live collapsible chain-of-thought (`ThinkingRow`) and active-tense `StepRow` formatting in `ChatView.swift`, single-pill composer consolidation (`ModelControl`), and single-line local model settings in `SettingsView.swift`.

Hardened the shared MCP server and local agent loop after testing `tyche-1:latest` on real cases: added read-only `case_status` (91 shared MCP tools), injected a live project-state brief with exact project path pinning, added closest-tool suggestions for unknown tool names, deduplicated identical read-only tool calls per turn, enforced model-ID signing (`by="<model>"`) on prediction save/reveal calls, and added a forward-time BTJD guardrail in `save_transit_prediction` rejecting predictions beyond all held-back observations. Reordered CDS SIMBAD/VizieR probes and endpoints to Harvard CfA and IDIA ahead of Strasbourg (`sim-tap/availability`, 15 s timeout + 1 retry) to prevent false launch-time CDS timeout banners during Strasbourg outages.

Verified with `app/scripts/qa.sh` (`uv sync --locked`, 217 offline Python tests passed / 2 skipped, `swift build`, 72 Swift tests passed / 2 skipped), Python 3.11 bytecode compilation, `scripts/check_human_authors.sh`, live CDS archive check (`15/15` online), and a live `tyche-1:latest` `"continue"` turn on an isolated clean `TIC 1504460` case (4 tool calls, 0 errors, streamed reasoning and content). Not checked in this pass: full `pytest -m live` suite and manual click-through of every screen in the GUI.

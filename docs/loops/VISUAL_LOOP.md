# VISUAL_LOOP: a sky you can touch

The build loop (BUILD_LOOP.md) made AstroHunter correct. This loop makes it visual and interactive: the data is something a person drags, folds, blinks and marks, and every screen earns a second look. It follows the audit of 5 December 2026: the light curve is static, the pixels are only words, the sky map is a drawing, a search looks at one star at a time, and the most engaging control (the orbit slider) lives only in the Toolbox.

Each goal is done only when its check passes in the running app (the test copy, `app/scripts/test-copy.sh`), with screenshots saved in `docs/loops/visual/` and looked at, a QA pass on that screen (every control pressed, Night, Dusk and Graphite, the largest text size, VoiceOver labels read from the accessibility tree), and the result logged below with the date and what was seen. One `codex/<goal>` branch and squash-merged pull request per goal. Rules from AGENTS.md hold: code makes the measurements, nothing is called new, a test copy signs as "Codex (test operator)".

Keep it cheap to check: read the accessibility tree first, take a screenshot only of the screen being judged, and run the scorecard and live archives only where a goal needs them.

## Design rules for this loop

- The data is the interface. Each star's page leads with a picture of its own data that responds to the hand.
- One gesture, one answer: drag, scroll, press, and the picture changes at once (under 100 ms for drawing, with work off the main thread).
- Every chart says what it shows in words for VoiceOver, and meaning never rests on colour alone.
- Night, Dusk and Graphite, five text sizes, 1280 × 800 and 1440 × 900, as in DESIGN.md.
- Measurements come from the tools. A picture never computes a number the record keeps.

## Goals

| Goal | What | Check |
|---|---|---|
| V1 | **Interactive light curve.** On the Sky page: zoom and pan with the trackpad and a range bar, binning (none, 10 min, 30 min, 1 h), fold on any period with a slider seeded from the saved orbits, the predicted windows shaded, and a person's own mark on a dip saved to the case as their note. | TIC 1504460: folding on 30.53 d lines sectors 62 and 89 up at phase 0; binning 30 min shows the sector 89 dip by eye; a mark survives a restart and shows in the record. Screenshots of each state. |
| V2 | **Pixels you can see.** The target pixel file around each revealed window as an 11 × 11 grid coloured by light lost, the target marked, the brightest-loss pixel ringed, Gaia neighbours within one TESS pixel drawn as dots. | TIC 1504460 sector 89 shows the loss 0.6 pixel from the target, matching the check's words; a neighbour list comes from Gaia. |
| V3 | **Blink like WiseView.** Flip seasons by key and by timer, contrast and zoom, difference image, a person marks where the point is and sees their mark beside the track's. | WISE 0855: flipping with the arrow keys, the person's mark within 2 pixels of the found point is said to agree. |
| V4 | **A real sky.** New project's map zooms and pans over HiPS imagery (DSS2 colour from CDS), overlays project targets and known planets, and a click names the nearest catalogue star. | Zoom from the whole sky to TIC 1504460's field in the app; a click on a star there finds it. |
| V5 | **Many stars at once.** A batch screen: suggest_two_dip_targets or a typed list runs list, fetch and window measure across up to 24 stars, shown as a grid of small light curves, best leads first, each opening its project. | A batch of 8 stars from the bundled list finishes and shows 8 cards ranked, with no model used for the screening. |
| V6 | **More tools.** Box least squares periodogram, the TESS data validation reports, ExoFOP notes, Gaia neighbours, ZTF light curves, and Kepler and K2 light curves in list_observations; and a significance threshold in the screen (windows within the noise say so). | Each tool answers live on a known target; the scorecard is run again and its counts are logged beside the baseline. |
| V7 | **Practice and share.** Practice stars with injected dips that say what they were after you answer, a personal scorecard over time, and a share card (light curve, pixels, checks) saved as a PNG. | Five practice stars answered and scored in the app; a share card for TIC 1504460 written and opened. |
| V8 | **Polish and the visual pass.** Astronomy icons in place of Dighouse's glyphs on Home and the overview, a case timeline on the overview, text contrast raised where under 4.5:1, charts readable aloud, keyboard use of every slider and map; then screenshots of every screen in all three looks. | Every screen captured at 1440 × 900 in Night, Dusk and Graphite and checked; no Dighouse glyph left on an AstroHunter screen; VoiceOver labels present on every chart and control in the accessibility tree. |

## The loop (every turn)

1. Read this file and its log. Pick the lowest goal not done.
2. Work on a `codex/<goal>` branch. Build the app and the test copy.
3. Open the screen in the running test copy. Do the check. Save the screenshots in `docs/loops/visual/` and look at them.
4. QA: press every new control, switch the three looks, try the largest text, read the accessibility tree. Fix what is worse than the rest of the app.
5. Run `uv run pytest -q`, `swift build` and `swift test`, and the people-only check.
6. Log the date, what was seen and what was not checked. Update README and PARITY.md where they changed.
7. Open the pull request, squash-merge it, and go on.

Stop when V1 to V8 are checked, or for a decision this file leaves open.

## Log

### V1 interactive light curve: done, 2026-12-05

- Check passed in the running test copy (TIC 1504460 2, prediction P-005). Folded on 30.5301 days, the sector 62 QLP dip and the sector 89 SPOC and QLP dips sit together at phase zero inside the shaded 3.78-hour window, and sector 88 shows no matching dip. At 30-minute bins, sector 89 shows the dip by eye at BTJD 3726.6, inside the shaded window. A mark at phase +0.0002 (BTJD 2261.1245) with its note was saved, committed in the project, listed under the chart after quitting and reopening, and listed in the Records tab under Marks.
- The engine serves the binned series (`light_curve`, which refuses a held-back file) and saves marks (`mark_light_curve`). The chart thins what it draws to 6,000 dots and computes nothing that goes into the record.
- Screens: `visual/v1-sector89-30min.png`, `visual/v1-folded-30.53d.png`, `visual/v1-mark-saved.png`, `visual/v1-dusk-largest.png`, `visual/v1-graphite-largest.png`.
- QA: binning, fold switch, period slider, Saved orbit, sector menu, zoom, pan, Show all, click to mark, Save mark and Cancel all worked. The sector buttons above the chart now turn it to their sector, and folding opens on the day around phase zero. Night, Dusk and Graphite are all legible. At the largest text the segmented binning control and sector menu stayed small, so they now use the large control size from Larger up. In the accessibility tree the chart reads as "Light curve of sector 89" with its points, windows in view and marks, and the period, zoom and pan sliders are labelled.
- Left for V8: series colours follow the order of the sectors on screen, so a sector's colour can change between the unfolded and folded views.

### V2 pixels you can see: done, 2026-12-05

- Check passed in the running test copy (TIC 1504460 2, P-005). The Pixels section reads "Most light lost 0.6 pixel (12″) from the target" for sector 89, matching the pixels check in For and Against, and 0.4 pixel (8″) for sector 88. Gaia DR3 (VizieR I/355/gaiadr3, G < 18, within 165″) puts 21 stars on the sector 89 grid and three within one TESS pixel of the target: G 17.3 at 16″, G 16.8 at 18″ and G 14.1 at 18″.
- The engine computes the grid (`pixel_grid`, sharing one light-loss routine with the pixels check, refusing a held-back file) and keeps Gaia's answer in the project's data/gaia-neighbours.json, so the picture redraws offline.
- Screens: `visual/v2-pixels-sector89.png`, `visual/v2-dusk-largest.png`, `visual/v2-graphite-largest.png`.
- QA: the window segments switch between sectors 88 and 89, the sector buttons above choose the window, and hovering a pixel reads its loss in e⁻/s. Night, Dusk and Graphite are legible. At the largest text the segment label wrapped to "Win-dow", so the label is hidden on screen and kept for VoiceOver. The target cross was hard to see on the brightest pixel and now has a dark outline. The accessibility tree reads the grid as "Pixels of sector 89 around the window" with the offset and the neighbour counts.
- Also fixed: the window chart below opened on sector 61, which has no data in its window. It now opens on the first window with data.
- Alongside: a new app icon (an amber finder reticle around the star, a planet in transit and the dip inside the reticle) in app/Resources and docs/images, and a README pass with collapsible questions and the two new screens.

### V3 blink: done, 2026-12-05

- Check passed in the running test copy on WISE 0855−0714, set up with Home's start button (prediction P-001: one point at 8.1″ a year through May 2014, 2017 and April 2020), then revealed in the app. The April 2024 season landed 0.45 pixel (0.62″) from the prediction. A mark placed by eye on the point in that season was saved 0.3 pixel from the track, inside the 2-pixel check, committed in the project and listed under the picture and in Records.
- The engine sends the stacked seasons as numbers (`blink_stacks`, the held-back one only after its reveal, kept as data/stacks-P-001-held.npy) and measures each mark against the nearest track (`mark_blink`). The picture's stretch, zoom and difference are drawing only.
- The blink now has a speed slider (0.2 to 1.6 s a season), contrast as black and white percentiles, zoom 1×, 2× and 4× held on the track, and a difference view (each season minus the median of the others), as WiseView has. The arrow keys step the seasons.
- Screens: `visual/v3-blink-season4.png`, `visual/v3-difference-4x.png`, `visual/v3-dusk-largest-2x.png`, `visual/v3-graphite-largest-difference.png`.
- QA: earlier, play, later, both contrast sliders, difference, the three zooms, speed, click to mark, Save mark and Cancel all worked, and play moved from season 1 to season 3 in two seconds. Night, Dusk and Graphite are legible at the largest text. Two faults were found and fixed. The stacks were read once, so after a reveal the held-back season fell back to its saved picture until the app restarted. And at 4× the rings grew with the picture and covered the point. In the accessibility tree the picture reads its season, date, "as a difference" when on, and its marks. The sliders read their values in percent and seconds.

### V4 a real sky: done, 2026-12-05

- Check passed in the running test copy. New project opens on the whole sky in DSS2 colour (CDS HiPS, drawn by Aladin Lite in the app's web view), with your projects as amber squares. Finding TIC 1504460 flew the map to its field at about 0.35°. A click on a bright star 6′ to the south-east named TIC 1504820 (1.8″ from the click, Tmag 9.9), looked it up and recentred the map on it.
- The engine names the clicked star (`nearest_star`, a MAST TESS Input Catalog cone of 20″, else the position itself) and lists the 4,868 stars with confirmed planets (`planet_hosts`, NASA Exoplanet Archive pscomppars, cached a week). The whole-sky map of TESS coverage stays one click away as "Where TESS looked".
- Screens: `visual/v4-whole-sky.png`, `visual/v4-tic1504460-field.png`, `visual/v4-click-names-star.png`, `visual/v4-dusk-largest.png`, `visual/v4-graphite-largest.png`.
- QA: zoom buttons, scroll zoom, the two map choices, Find and a click on a star all worked. On the first look, 4,868 planet hosts covered the whole sky, the project labels collided, and Aladin's coordinate and field boxes sat under the picker. Now hosts appear only below a 60° field, as small dots, the labels are gone at whole-sky scale (the found star keeps its label), and Aladin's boxes are hidden. The legend now has a solid backing over bright star fields. At the largest text the picker was small and now uses the large control size. The accessibility tree reads the map as "Zoomable sky of DSS2 colour images. Click a star to look it up."
- Left for V8: Aladin's own zoom buttons have no accessible names, and the map has no keyboard panning. A name lookup (Sesame) can take several seconds before the map flies.

### V5 many stars at once: done, 2026-12-05

- Check passed in the running test copy. Screen many stars, from a new card on Home, ran the default 8 stars from Hawthorn et al. 2024's list (suggest_two_dip_targets) in about two and a half minutes with no model: each got its project, up to four later sectors held back, one prediction saved and revealed, and every window measured by code. The grid came back ranked: TIC 161169240 (+0.60), 25194908 (+0.36), 339399841 (+0.36), 349091983 (+0.32), 294097549 (+0.27), 304339227 (+0.20), 265465927 (+0.10), 265466589 (−0.40). Three typed TIC numbers also screened and ranked. Open project on the first card opened TIC 161169240 with its prediction revealed.
- The engine runs the screen (`start_batch`, `screen_batch_star`, `latest_batch` in batch.py). The orbit is chosen before any flux is read: of the orbits of 10 days or more, the one with the most windows in the later files, by their headers. The rank is the mean over a star's windows of both dim 2, dims 1, disagree ½, no dip −1, too little data 0, so more windows do not raise it. That rule picks short orbits (10 to 12 days for all eight), so most windows test an orbit that is likely wrong; the screen orders where to look, and each project keeps the full record for a person to judge.
- Fixed in the engine: a reveal kept the points around each window in one file per observation, so with several windows in a sector only the last was drawn. Each window now has its own file, and the batch redraws projects revealed before the fix.
- Screens: `visual/v5-batch-8.png`, `visual/v5-home-dusk-largest.png`, `visual/v5-dusk-largest.png`, `visual/v5-graphite-largest.png`.
- QA: the star count stepper, the typed list, Screen, Done and Open project worked. While a batch ran, finished cards did not replace their waiting cards, because both used the TIC number as their identity in one grid; they now have separate identities. The card charts spilled past the card edges and their axis labels were clipped; they are now clipped, without labels. On Home the fourth start card sat alone on a row; the four now sit two by two. Night, Dusk and Graphite were checked at the largest text. In the accessibility tree each card reads its rank, name and score, and its windows as a summary such as "3 both reductions dim, 2 no dip".
- Seen and left as it is: a batch of eight adds eight projects to the sidebar and to Waiting for you, since each holds a revealed prediction for a person to decide.

### V6 more tools: done, 2026-12-05

- Each new tool answered live on a known target:
  - `bls_periodogram` on WASP-126 (TIC 25155310, three SPOC sectors opened) gives 3.2887 days, depth 6.5 ppt, signal-to-noise 179; the published period is 3.2888 days. On TIC 1504460's opened sectors it gives 9.64 days at signal-to-noise 15.6, a lead to test and nothing more.
  - `tess_dv_reports` lists 196 SPOC reports for TIC 25155310, the widest search (sectors 1 to 96) first.
  - `exofop_target` gives "TOI 114.01 (KP, WASP-126 b); follow-up: 3 imaging, 1 spectra, 0 time series".
  - `gaia_neighbours` lists the Gaia DR3 stars around a position.
  - `list_observations` now takes "kepler", "k2" and "ztf". It finds 15 Kepler quarters for Kepler-10 (looked up by its KIC number from TIC) and K2 campaign 1 for K2-18 (EPIC from SIMBAD's identifiers). It finds ZTF light curves in g, r and i for WD 1856+534; Kepler-10 is too bright for ZTF and correctly gets none.
- The noise threshold: each measured window now carries the spread of the same measurement 3 to 12 window lengths either side. A window that dims by less than 3 times that spread in every reduction is "Within the noise" and counts as neither a dip nor no dip.
- Scorecard run 2026-12-05-0530 beside the baseline:

| | Baseline | With the threshold |
|---|---|---|
| Found | 8/8 | 7/8 |
| Missed | 0/8 | 0/8 |
| False promotions | 1/3 | 0/3 |
| Abstentions | 2/12 | 4/12 |

  The quiet control window, the baseline's one false promotion, is now within the noise and abstains. The dip injected at 500 ppm is also within the noise and abstains instead of being found. The 1,500 and 5,000 ppm injections, both planets, both eclipsing binaries and the mover are found as before. The baseline is left as it is.
- While building: MAST's position search for Kepler timed out at 60 seconds, so Kepler and K2 are looked up by catalogue number (0.2 seconds at MAST). And CDS Strasbourg's VizieR returned 404 for every catalogue during the session, while the Harvard mirror answered.
- Screens: `visual/v6-toolbox-check.png`, `visual/v6-dusk-largest.png`, `visual/v6-graphite-largest.png`.
- QA: the Toolbox counts 29 tools, and Check every find lists 11 with the four new ones. At the largest text the list ran off the bottom of the window, so it now scrolls within a capped height. Night, Dusk and Graphite were checked. "Within the noise" has its own icon and colour on the Sky page and in the batch grid.

### V7 practice and share: done, 2026-12-05

- Check passed in the running test copy. Practice spotting dips, from Home, made five windows of the scorecard's real TESS light curve, some with a dip added. All five were answered in the app and scored: 4 of 5 right. The miss was an 800 ppm dip that the code also measured as no dip (−0.45 ppt against noise of 0.65 ppt). The two 3,000 ppm dips were caught (2.37 ppt against 0.45 ppt of noise), and the two windows with nothing added were called right. The personal scorecard shows the set and the results by depth. Share card on TIC 1504460 2 wrote reports/share-card-P-005.png and opened it: sector 89 with both reductions dimming, the pixel grid with the loss 0.6 pixel from the target, and the reasons for and against.
- The engine keeps the answers hidden until a window is answered (`new_practice`, `answer_practice`, `practice_history` in practice.py), writes its files atomically, and keeps history in the cache, away from any case record. The share card is drawn by the app from the case and pixel_grid, so it adds no new measurement.
- Screens: `visual/v7-practice-answered.png`, `visual/v7-share-card-tic1504460.png`, `visual/v7-dusk-largest.png`, `visual/v7-graphite-largest.png`.
- QA found and fixed four faults:
  - Answering quickly answered the same window more than once, and two writes collided ("Expecting value"). Answers are now taken at once and sent one at a time, and the files are written atomically.
  - The D and N keys stopped after the first answer. They now sit on the outlined window's own buttons.
  - The window charts spilled past their cards; they are clipped now.
  - The share card rendered its title, headings and axis labels in black, because ImageRenderer used the light appearance. It is now drawn in the app's own appearance.
- Night, Dusk and Graphite were checked at the largest text; the empty practice sheet now sits at the top. In the accessibility tree each practice window reads as a chart with its values by hour, and each result reads right or not, with what was added.
- The practice answers from the first tries, made during the race above, were moved out of the history, so it starts with this set.

### V8 polish and the visual pass: done, 2026-12-05

- Every screen was captured at 1440 × 900 in Night, Dusk and Graphite (33 screens in `visual/v8/`) and checked as one sheet per look: Home, New project, the Sky page of TIC 1504460, Records, Notes, Sources, Data, the WISE 0855−0714 blink, a batch star's Sky page, Toolbox and Settings. The batch, practice and share-card screens were checked in all three looks under V5 and V7.
- The capture is scripted: the app opens straight onto a screen with `-openPage` (now including `home`), `-openProject` with `-openTab`, and `-windowSize 1440x900`. Each look is captured from the app's own window. Two Dusk screens first caught the app still starting and were captured again with a longer wait.
- No Dighouse glyph is left on an AstroHunter screen:
  - the trowel, grid, layers, brush, mound and sieve drawings are now SF Symbols (scope, grid, checklist, raised hand, moon and stars, magnifying glass);
  - the working indicator shown in 46 places is now a small transit: a planet crosses a star while a light curve beside it dips, and it holds at mid-transit with Reduce Motion on.
- A case timeline on the overview: every step of a star's case from its project history, newest first, below the next step. Bookkeeping commits are left out. TIC 1504460 2 shows 23 steps, from the first prediction to the mark made in V1. Two first tries showed nothing: the history was read in a task on a view that is never drawn.
- Contrast: the faint text of each look was under 4.5:1 on raised panels (3.42:1 at worst, Graphite on pop-ups). It is now #8892A8 in Night, #968DAC in Dusk and 61% white in Graphite, at least 4.6:1 on every surface.
- Read aloud: every chart now has an accessibility label and value (light curve, window chart, pixels, blink, batch cards, practice windows). The sky map reads its controls, "Zoom in" and "Zoom out", which Aladin left unnamed. The legend's sample marks are hidden from VoiceOver, since its words say what they mean.
- Keyboard: SwiftUI's sliders take the arrow keys. The blink steps with the arrow keys, practice answers with D and N, and the sky map pans with the arrow keys and zooms with + and −.


### Polish pass after V8, 2026-12-05

- One copy running: the real app from ~/Documents/GitHub and the test copy were both stopped, with their engines; the test copy is the one left running.
- A new icon, drawn by code (docs/images/concepts/draw_icon.py): a star with a planet crossing it, above amber lines that bend into a dip beneath it, the deepest nearest the star. The earlier reticle read as a compass or a periscope. The drawn alternative with a single light-curve line is kept as docs/images/concepts/icon-light-curve.png.
- The sidebar mark and the new-chat mark are the icon in miniature, and dip while the agent works. The working indicator that replaced Dighouse's trowel is a planet crossing a star while a flat-bottomed light curve dips (visual/polish/working-indicator.png).
- Dighouse text removed where a star's project could reach it: the tool server's instructions to the agent (lidar, tiles, terrain) now describe the astronomy tools; typing a star's name on Home offered "Choose the area" and a search of "the ground, every tile", and now offers What is this star? and Start a project; What is this? asked for quick_look on a place; Help > First Project Tutorial started Dighouse's Serpent Mound tutorial and now starts TIC 1504460; Decide opened Dighouse's empty finds window for a star and now scrolls the Sky page to its decision; the publish warning spoke of "a picture of the ground".
- Also fixed: Sources was empty for a checked star and now lists each archive its checks searched; Records said "held back until a reveal" for files already opened and now names the reveal that opened them; a stale Settings notice said Sonnet gave second opinions while Luna did; quality flags on a window with no dip counted against the find and now sit under Still open; reasons for two windows in one sector read the same and now give each window's time; "1 dims", "measurement(s)" and the like now read as words; the overview's timeline showed a run summary cut mid-word; the ID chips were drawn twice.
- Left as found: the engine still carries Dighouse's ground tools behind the scenes, and the test projects folder holds duplicates (TIC 1504460 2, WISEA J085510.74-071442.5 2) made during earlier checks.

### Ready for use, 2026-12-05

- The small icon in tiles and in the usage gauge was the SF Symbol "scope", a crosshair, off centre against its frame. It is now AstroHunter's own drawing, sky.transit (a star with a planet crossing it, over the dip it makes), drawn on a grid centred on its tile; the old trowel, brush, sieve, layers, mound and grid drawings are gone from the code (visual/polish/icons-centred.png).
- The working indicator and the mark beside the name share one transit model: the planet moves at a steady speed, and the dip is the exact overlap of the two discs, so the light curve has flat shoulders, a sloped ingress and a flat floor. The indicator draws the light curve as it happens, bright up to the present and faint ahead (visual/polish/working-indicator.png).
- install.sh checks the Mac, prepares the tools, builds, and installs in /Applications, moving any older copy to /tmp. Version 0.3.0. Installed and opened on this Mac.
- The README is rewritten for someone using the app: install, the first ten minutes, what you can do, how a search stays honest, questions, troubleshooting, open data, and a short section for developers.

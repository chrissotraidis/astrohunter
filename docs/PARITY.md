# Parity with Dighouse

AstroHunter is built from Dighouse and should be as good as Dighouse wherever the two do the same job. This list holds every feature of Dighouse for Mac at the copied commit, what AstroHunter does with it, and what was seen when both apps were run side by side.

- **Same** means AstroHunter keeps the feature as it is, renamed and themed.
- **Adapted** means the same job done for the sky. The row says how.
- **Dropped** means it has no counterpart in astronomy. The row says why.
- **Works (date)** means seen working in the running AstroHunter, next to the same screen in the running Dighouse, at 1440 × 900. **Not built** and **Not checked** mean what they say.

A goal that touches a row updates it in the same pull request. Before a goal is called done, every row it touched is checked side by side with screenshots of both apps.

| Dighouse feature | AstroHunter | Plan | AstroHunter status | Last checked |
|---|---|---|---|---|
| Install, open, and the update check | The same, reading this repository's releases | Same | Opens beside Dighouse with its own settings. The update check is not checked: there are no releases | 2026-12-04 |
| Welcome guide: the engine and tools set themselves up | The same, with the astronomy tools | Same | Works: in a copy with fresh settings and an empty home, the engine and the 25 tools set themselves up while the WISE 0855 blink plays. A separate macOS account was not used, and sign-in there was not done | 2026-12-05 |
| Sign in with ChatGPT, an OpenAI API key, or Claude through Claude Code | The same | Same | In part: the three choices show on a first run, and ChatGPT and Claude Code read as signed in on Chris's account. Signing in from a fresh account needs Chris | 2026-12-05 |
| The engine's sandbox and approvals | The same settings, or tighter | Same | Not built | |
| Home: Find something, Start your first project, Places to start, Test it blind, Waiting for you | Find something, Start your first project (TIC 1504460), Stars to start with, Test it blind, Waiting for you | Adapted | In part: Start your first project, Stars to start with, Pick a star and Waiting for you work, and Where you left off says where each star stands. Find something was not run. Test it blind is still Dighouse's (G12) | 2026-12-05 |
| Home's slider that takes the trees off Serpent Mound | A blink between WISE dates of WISE 0855−0714, from the archive files | Adapted | Works: four NEOWISE seasons, automatic and by the handle | 2026-12-05 |
| What is this? | What is this star? A name or position gives its light curve, its images across the years and what is on record | Adapted | Not built | |
| New project: the map of open lidar, surveys and searched areas | A map of the whole sky with TESS sectors, WISE coverage and the fields already searched | Adapted | Works: TESS coverage through sector 110 shaded, each survey's answer for the found target with off coverage named, project targets as dots, Dighouse's form order, size, Folder and legend. The sky map does not zoom, and searched fields are dots without outlines | 2026-12-05 |
| A search shown live on the map, with the strongest leads | Observations light up as they are looked at, finds arrive, and the strongest leads stay at the top | Adapted | Works for one star: the Sky page and header fill in while the agent works, and a star with several predictions lists them best supported first. Leads across several stars wait for a Find something session | 2026-12-05 |
| Find and report back, and timed sessions | The same | Same | Find and report back works: on TIC 1504460 the agent saved and revealed five orbits, AstroHunter asked a second model, and the report opened, 387 words with the decision first. A timed session was not run | 2026-12-05 |
| Calibration and blind tests with a scorecard | Known planets, double stars, injected dips, artefacts, missing coverage and known movers | Adapted | Works: Test it blind runs twelve known cases through the screen, puts the promoted ones to a person without answers, and keeps a baseline (found 8 of 8, missed 0 of 8, false promotions 1 of 3, abstentions 2 of 12). The agent's own blind search of a hidden star is not built, and the mover's review has no blink | 2026-12-05 |
| Slices | Pixels: the image behind a light curve, showing which star dimmed | Adapted | In part: the SPOC target pixels name the pixel that lost most light and its distance from the target, in the tools and in For and Against. No picture of the pixels on screen yet | 2026-12-04 |
| Second opinions | The same, with the same evidence packet sent to each model | Same | Works through the OpenCodex router in the tools and the running app. Claude Code not seen: not signed in on this Mac | 2026-12-04 |
| Map checks and old maps | Artefact checks: quality flags, spacecraft events, scattered light, known asteroids at that place and time | Adapted | Works: quality flags and momentum dumps per window, SkyBoT for movers, SIMBAD, VSX, the TESS eclipsing binary catalogue and TOIs, each matched, no match or open, in the running app | 2026-12-04 |
| Slice heights, stretch and saved tables (STUDY_LOOP S1) | Light curve measurements with units and time system, and a table to save | Adapted | In the tools: each window's depth in ppt, BTJD centres, kept in the case record. Not yet on screen | 2026-12-04 |
| Your own points from a CSV (STUDY_LOOP S2) | Your own times or positions from a CSV, on the light curve or the images | Adapted | Not built | |
| Follow a height (STUDY_LOOP S3) | No counterpart | Dropped: a height above ground has no meaning in the sky | | |
| New project takes typed coordinates (STUDY_LOOP S5) | Takes a typed position in RA and Dec, or a name or ID, and lists the observations there | Adapted | Works: degrees or sexagesimal, a TIC number or a name, with TESS sectors and NEOWISE exposures listed before the project is made | 2026-12-05 |
| Export the ground and points (STUDY_LOOP S6) | Export light curves and images as FITS and CSV, finds as a table | Adapted | Not built | |
| Slices open large with a stretch (DEMO_LOOP D2, D3) | Light curves and pixels open large, with a brightness stretch | Adapted | Not built | |
| Follow a typed height (DEMO_LOOP D4) | No counterpart | Dropped: as for Follow a height | | |
| The window reopens where it was closed (DEMO_LOOP D1) | The same | Same | Not built | |
| Full screen | The same | Same | Not built | |
| The literature search and the Sources tab | The same, with ADS, arXiv and OpenAlex among the sources | Same | In part: arXiv titles and abstracts in check_target. The Sources tab and reading a paper are still Dighouse's | 2026-12-04 |
| Decide: close views, ranks, For and Against, keys, Agree in bulk, Done with Undo | The same, with the light curve, the pixels or the blink as the close views, and keys Artefact, Known object, Other star, Worth a closer look | Adapted | In part: the four keys with a reason on the Sky page, saved with a name and kept after a restart. No close views, For and Against, bulk or Undo yet (G7) | 2026-12-04 |
| Compare two flights | Blink between seasons, with the held-back season hidden until the reveal | Adapted | Works: WISE 0855−0714 lands 0.45 pixel from the prediction in the running app. A person cannot mark their own guess yet | 2026-12-04 |
| Turn it in 3D | No counterpart in the first app | Dropped: a 3D view adds nothing to a light curve or a point source | | |
| Mark a spot, and Ask the agent about it | Mark a dip on a light curve or a point on an image, and ask the agent about it | Adapted | Not built | |
| A project's Map, Records, Notes, Sources and Data tabs | Sky, Records, Notes, Sources and Data | Adapted | Sky works for a target's case. Records, Notes, Sources and Data are still Dighouse's | 2026-12-04 |
| Publishing a project to GitHub | The same | Same | Not built | |
| A lead's progress, and the letter to the records office | A lead's progress, and a draft for ExoFOP, the Transient Name Server or the Minor Planet Center | Adapted | Not built | |
| Export finds as GeoJSON, under `private/` | Export finds as a table with positions, which are not private in astronomy | Adapted | Not built | |
| Chat: `/` commands, `@` mentions, ⌘K, the usage dial, Stop | The same | Same | In part: runs, Stop, the usage dial and the stage in the header work for a star, and each astronomy tool has a step line in words. Slash commands, mentions and ⌘K were not checked one by one | 2026-12-05 |
| The Toolbox | The same, with the astronomy tools by stage and the archives with their live status | Same | Works: 25 tools in six stages; How a search works on TIC 1504460 and WISE 0855 with a picture to drag or press at each stage; eleven archives with pictures from their own data and live status, 11 of 11 online. The sky map does not zoom and has no layer chips | 2026-12-05 |
| Settings: accounts, models, How it runs, keys, Space used with Clear | The same | Same | Works: the same sections in astronomy words; the second-opinion Check sends a NEOWISE picture and primary / 6 Luna answered; Denmark's token is gone and OpenAlex's key stays; Privacy says keys and sign-ins stay here and positions go with the project | 2026-12-05 |
| Three looks and five text sizes | Night, Dusk and Graphite, and the same five text sizes | Same | Works: looks switch in place, nothing truncates at Largest at 1280 × 800, contrast above Dighouse's | 2026-12-04 |
| Notifications when a search is done | The same | Same | Not built | |
| Staying awake while a search runs | The same | Same | Not built | |
| Report a problem, with coordinates taken out | Report a problem, with keys and personal paths taken out | Adapted | Not built | |
| Projects kept out of temporary and synced folders | The same | Same | Not built | |
| A project's history in git | The same, with each target, prediction, reveal and result as its own commit | Same | Works in the tools (tests/test_case.py). Not yet seen in the app | 2026-12-04 |
| Locations kept under `private/` | Keys and sign-ins stay private. Positions are part of every record | Adapted | Not built | |

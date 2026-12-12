# AstroHunter verification and parity loop

Compare Mac workflows with Dighouse d299c1b and its account changes through 2b4acdb. The [research brief](https://app.notion.com/p/432ceacc88a581a9b17ff5345efcc446) lists the astronomy integrations.

For each goal, reproduce the gap, add a failing check, implement the smallest change, rerun the check and record the result. Use a codex branch and one squash PR per goal. Run app/scripts/qa.sh. For a changed screen, compare both apps in isolated settings at 1440 × 900 and 1280 × 800. For screening or prompt changes compare a fresh blind run with the saved baseline. Log external blockers and continue independent checks. No publication, submission, sign-in on someone's behalf or human decisions.

| Goal | Acceptance check |
|---|---|
| P1 Verification | One catalogue cannot count twice. One pixel match cannot pass G6. Match whole Skydex identifiers. Records and reports agree after a restart and changed evidence. |
| P2 Live archives | Small public queries exercise Roman, SPHEREx, Gaia, Rubin, ZTF, DECam, PS1, DESI, LoTSS and prior-art services. Validate responses and separate missing coverage, errors and empty results. |
| P3 Mac workflows | Import dated CSV marks with units, reject malformed files atomically, ask about a selected mark, inspect a star without chat, enlarge plots and adjust contrast. Reopen and check exports. |
| P4 Science integrations | Exercise KBMOD, HelioLinC, LEO-Vetter and TRICERATOPS on known inputs. Isolate optional dependencies. Check missing installs, malformed results and provenance. |
| P5 Windows | Adapt Dighouse's Windows shell around the shared tools. Build, launch and check setup, projects, evidence, chat and exports on Windows. |
| P6 Acceptance | Recheck update verification without installing an unsigned build. Review stale parity rows, run live, offline, Swift and blind checks, document remaining owner-only checks. |

## Log

### 2026-12-11 · P1 verification

Four regressions reproduced before the fix. Two checks of SIMBAD for different objects no longer count as two catalogues. A lone on-target window leaves G6 untested. TESS difference checks identify the input by SHA-256. Roman requires a count of objects with independent image pairs and a difference image. Local Skydex checks whole identifiers and reports an unreadable or empty collection as unavailable.

The report and Records use the same calculated gates. Their inputs stay separate, so a later match can reverse a clearance. In the isolated Mac app at 1440 × 900 the report and Records agreed on 1/8 passed and 7/8 untested. Replacing one clearance with a match changed the visible result at 1280 × 800 to 0/8 passed, 1/8 failed and 7/8 untested. Dighouse d299c1b uses the same project layout and shows an empty state before finds. AstroHunter keeps the evidence visible before a decision.

QA passed with 117 offline Python tests, 34 Swift passes and one optional render skip. A fresh blind run found 7/8, missed 0/8, falsely promoted 0/3 and abstained on 4/12. The saved baseline found 8/8, missed 0/8, falsely promoted 1/3 and abstained on 2/12. The difference matches V6 in VISUAL_LOOP. The 500 ppm injection and quiet control stay within the noise. This change leaves window measurement, screening, prompts and the baseline untouched.

### 2026-12-11 · P2 live archives

A live IRSA table had been read as zero rows. Read both TAP JSON schemas, reject malformed tables and intersect SPHEREx image footprints. NED uses prefphytype. Query the IJspeert binary subset instead of the parent stellar catalogue. LoTSS uses SpeakTot. The previous RACS identifier returned a VizieR error with HTTP 200. Use CASDA RACS-low2 and check its columns. Broker errors and missing ZTF, PS1 or TNS headers cannot count as empty results.

13/13 live tests passed, including a Roman listing and 128-byte range, Gaia DR4, PS1, SPHEREx, NED, a known IJspeert binary and known LoTSS and RACS sources. 120 offline tests passed. Mac build and 34 Swift tests passed with one optional render skip. No screen changed. GitHub Actions could not start P1 due to account billing.

Additional probes in scripts/check_surveys.py are separate from known-positive tests. Gaia DR3 responded. ALeRCE's ZTF endpoint and IRSA ZTF returned empty results for the chosen position. Lasair failed TLS hostname verification. NOIRLab returned database connection errors in XML with HTTP 200 for NSC and DESI. Keep all three unavailable until a live check succeeds. Never bypass TLS.

### 2026-12-11 · P3 Mac workflows

Quick look shares the sky picker. At 1440 × 900 and 1280 × 800, TIC 1504460 showed 11 TESS sectors, 333 NEOWISE exposures, the DSS2 field and the ExoFOP response. A changed target now needs a fresh lookup before project creation. No model call is needed.

In a test copy signed as the test operator, imported one BTJD mark with the file chooser and checked its saved value. Imported a WISE position through the tool and saw it on season 1. Pressing Ask about this mark filled the draft with the time. No message was sent. Exported 5,622 rows and verified time order. Opened the enlarged curve and pixel grid. Contrast slider movement was not measured. Fixed negative folded phases, revealed-season positions, hover scaling and missing Gaia overlays. An offline test confirms a failed Gaia lookup no longer hides local pixels or caches an empty answer.

124 offline tests passed. Mac build and 35 Swift tests passed with one optional render skip. The direct tools server listed 84 tools. These screens reuse Dighouse's form, map and split chat layout. The matching Dighouse project with populated field data was unavailable for a new visual comparison. The earlier baseline and V6 blind counts still differ. No measurement or screening change here.

### 2026-12-11 · P4 optional science checks

Installed all four libraries separately on Apple silicon. KBMOD scored the injected track 22.36 versus 4.47 for the wrong direction. HelioLinC returned one link covering three tracklets and all nine detections. LEO-Vetter recovered 10 transits at depth 0.01006 and flagged the artificial box as a false alarm. TRICERATOPS ran 39 scenarios with 10,000 draws on a test copy of TIC 1504460 sector 89 with assumed depth 0.0019. This exercises the integration only. No finding was classified. See [limits and inputs](../SCIENCE.md).

### 2026-12-11 · P5 Windows preview, native validation open

The shared desktop shell ran on Mac at 1280 × 800. The real project plot showed 11,484 samples in TESS-S0088-QLP. Excluded target pixels from curve choices. Three desktop tests passed with the GUI enabled, including simulated create, download with holdback on, chat, CSV export and switching projects. Added a Windows runner. No connected Windows session was available. The source launcher, a live local model and Windows-specific checks in windows/README.md remain open.

### 2026-12-11 · P6 acceptance

15/15 live tests passed. The original NOIRLab TAP path returned HTTP 200 with an XML database error. On Python 3.12 the public Data Lab SQL route returned the expected DESI identifier with all 17 digits and linked DECam measurements. The NSC query narrows by indexed object position before checking each measurement. It can miss unlinked sources and tracks whose mean position lies outside the cone. Do not treat a negative answer as a moving-object clearance. The additional survey probes answered 9/10, including NEOWISE. The Lasair client endpoint requires a token. Tested the 401 and the mock header path only.

A [fresh Mac home](parity/welcome6.png) reached setup and detected the harnesses and tools. Stopped before sign-in. Checked the menus for slash commands, mentions and Jump To. Entered and left full screen and verified that a 1280 × 800 window reopened at its prior origin. [Data](parity/data-end.png) saved two cases to a separate CSV at 1280 × 800 after opening at 1440 × 900. A zip round trip of the test project retained all seven archive checksums, predictions, reveals, decisions, reports and notes. No new decisions or reveals. The [desktop preview](parity/desktop.png) shows the Tk window on Mac.

The updater now rejects another team, identifier or version before either installation path. Unit checks passed. No update installed. No owner sign-in, model spend, signed release, publishing or submissions. The blind rerun repeated P1 at 7/8 found, 0/8 missed, 0/3 false promotions and 4/12 abstentions. The baseline remains unchanged. Native Windows, authenticated Lasair, a newer signed update and populated Dighouse comparisons remain open. GitHub Actions jobs stopped before execution due to billing.

All 132 offline tests passed with the desktop workflow enabled. All 37 Swift tests passed with the render check enabled. The dependency audit found no known issues in the resolved third-party packages. The local project itself was outside the audit.

### 2026-12-11 · P7 additional compute tools from section 12.2

The original NumPy 1 environment selected adam-core 0.1.0, which failed during import. A separate NumPy 2 environment runs adam-core 0.8.0. Its one-au test orbit crossed the opposite side after half a period and returned within 0.00002 au of the start after one period. Photutils measured 28.27433 counts on a uniform image at radius 3. Transit least squares found 1.99964 days and a fractional depth of 0.01041 on the two-day, 1% test. Reran the four P4 library checks successfully. No automatic screening, predictions or decisions changed.

Running all tests with the Tk window enabled exposed an intermittent Tcl crash. A later test's background thread collected the closed interpreter. Run the widget test in a short-lived process so the interpreter stays on its own main thread. The full rerun passed with 133 Python tests.

### 2026-12-11 · P8 direct archive reads

Read two rows each from NEOWISE year 1, ZTF DR24 objects and DR24 light curves with PyArrow. Their file metadata reported 732,246, 4,203,830 and 835,427 rows respectively. These are file counts, not search results. See [partition controls](../SCIENCE.md). A missing partition or a range mismatch is an unavailable check.

Roman and SPHEREx now reject inverted byte ranges, ignored range headers, mismatched offsets and incomplete data. A Roman archive product points to the local file for handover and retains the remote key separately. Refuse to overwrite a different file at the same destination.

Local QA passed with 135 offline Python tests including the desktop workflow, 37 Swift tests including the render check and 16 live controls. SPHEREx returned the eight expected FITS header bytes. All three direct partition samples and the download accounting check passed. The server listed 85 tools.

### 2026-12-11 · P9 human review

Compared the review with Dighouse d299c1b at 1440 × 900 and 1280 × 800 with three synthetic entries in each app. Dighouse groups finds inside a project. AstroHunter groups targets across projects. The [selection](parity/review-select.png) starts empty. Only measured, revealed cases with a matching TIC in target TOI or TESS binary rows qualify. The person supplies the reason and confirms the selected cases. Other targets stay available for individual inspection. Stale selections fail per target. The standard MCP connection no longer offers decision writes. The app starts its own direct process for those two operations.

The Mac test operator selected two targets and checked that Agree stayed disabled without a reason. [Done](parity/review-done.png) showed both decisions with their reason. One Undo restored the first project to waiting and kept the withdrawn entry visible in Records. The third project had no decision file. Home showed three revealed and one decided. No real cases were changed. Aliases of the same project initially doubled the list. Resolve symlinks when comparing project identities and preserve the existing path for chats. Confirmed the fix in the same test copy. Live TOI returned three entries with the requested TIC 307210830 and no entry for TIC 1504460.

Checks passed with 139 offline tests, 38 Swift tests including the render, and 17 live archive tests. Verified the release bundle signature locally and inspected both process tool lists. Handover comparison checks the entire decision file, including withdrawn decisions.

### 2026-12-11 · P10 sky navigation

Compared Toolbox → What it can read with Dighouse d299c1b in both window sizes. AstroHunter uses a menu for TESS shading, the ecliptic and Galactic plane, and project markers. Clicking a position once implied every archive reached it. Now the label reports only a grid estimate for TESS, and the full service list stays available.

Checked zoom to 2×, 4× and 8×, pan, reset, hiding TESS and picking the marker again after a drag. The [smaller window](parity/sky-zoom.png) shows the same RA 29.16°, Dec +17.09° after zooming out. The service probe showed 14 of 15 online at capture time. That is a service status, independent of the archive query tests. The new coordinate test failed before implementing the viewport. Mac QA passed with 139 offline and 39 Swift tests including rendering.

### 2026-12-11 · P11 desktop review

The [preview on macOS](parity/desktop-review.png) reviews the open target. Compared the layout with Dighouse d299c1b review captures at 1440 × 900 and 1280 × 800. The preview is single-target only. Also inspected at 990 × 640. Tested blank fields, cancellation, explicit agreement, clearing the signer and Undo with a temporary case. No decisions on real projects. Native Windows and its dialogs still need a Windows run.

Mac QA passed with 139 offline tests including the widget workflow, and 39 Swift tests including the render. The last live run passed all 17 tests. No archive code changed in P10 or P11.

### 2026-12-11 · P12 scorecard integrity

A second run in the same minute could erase the first run and all its reviews. Concurrent answers could lose one review. The standard MCP server still offered scorecard reviews and baseline replacement, although the standalone agent filtered them. Reproduced all three. Kept the first run's ID format and added sortable sequence numbers for collisions. Save complete files under a lock. Reject repeat or invalid answers, partial runs and failed checks when setting a baseline. The Mac sheet stays on the run it was reviewing when another run arrives. Direct process inspection found 77 shared tools and 86 in the app, with the same nine desktop operations withheld from both model paths.

The 500 ppm injection measured 0.253 ppt against local noise of 0.448 ppt. The quiet window measured 0.577 ppt against 0.510 ppt. As a sensitivity check, sample TIC 1504460 from the first whole BTJD in the pinned file every three event durations (nine hours), omitting centres within nine hours of any injection, quiet or artefact test centre. Of 61 additional windows with usable depths and noise, 2 cleared three times the local noise. At the injection's ratio of about 0.565, 18 cleared it. These windows share a light curve and have no ground-truth labels. This checks the cost of changing the cutoff, not a false alarm rate. Left the screen and the saved baseline unchanged.

Mac QA passed with 142 offline and 39 Swift tests. Run 2026-12-11-2241 found 7/8, missed 0/8, falsely promoted 0/3 and abstained on 4/12. No check reported an archive failure. No human reviews on this run. The saved baseline remains at 8/8 found, 0/8 missed, 1/3 falsely promoted and 2/12 abstentions. The baseline SHA-256 was identical before and after the run. The current screen still falls short on recovery and abstentions.

### 2026-12-11 · P13 follow-up after a report

Compared Dighouse d299c1b's What happened next and [AstroHunter's report history](parity/follow-up.png) at 1440 × 900 and 1280 × 800 in isolated projects. The Dighouse fixture had a synthetic lead. AstroHunter links events to a file and its SHA-256 instead of changing a target decision. The Mac test operator logged a simulated submission, logged a response, withdrew it with a reason and reopened the sheet. Nothing was submitted. A zip made with the app's exclusion patterns preserved both the report and history byte for byte. The fixture had no archive files. No private state was included.

The Python tests exercise observation logging, stale history, the signer check, a replaced and deleted report, and invalid event types. The Swift test distinguishes versions of the same file. The shared connection still has 77 tools. Direct desktop inspection showed 87.

QA passed with 144 offline, 40 Swift and 17 live archive tests. The local release bundle built and passed strict signature verification.

### 2026-12-11 · P14 Mac problem reports and sleep prevention

The old issue URL included a synthetic bearer value, a personal path and a filename from an engine error. Limit the draft to validated version strings and two yes/no status fields. Tested the URL without opening GitHub. The old activity test also failed when two independent second opinions overlapped. A count now keeps the busy state through the second response. The test uses a temporary local tool server and checks the Mac activity token after starting, after the first error and after the final error. No model calls, permission prompts or issue submissions. No physical sleep test or delivered notification.

Mac QA passed with 144 offline and 42 Swift tests, including the render. The release build passed local signature verification. The latest 17 live checks passed in P13 and no archive code changed.

### 2026-12-11 · P15 sealed prediction integrity

Reproduced a missing P-001 allowing a new save to overwrite P-002, and a reveal arriving between the eligibility check and a new save. Allocate after the highest existing number. Take the same lock for checking and saving, revealing, adding results and saving states. A reveal needs a nonblank name. Check the original digest and exact opened observations on read. Regression tests cover an extra opened observation and a substituted prediction with its own valid digest. The live replay reproduced all 15 reference measurements. Neither the measurement nor the screening rules changed.

Mac QA passed with 148 offline and 42 Swift tests.

### 2026-12-11 · P16 desktop transit predictions

Ran the Tk interface on macOS at 1440 × 900, 1280 × 800 and 990 × 640. The widget test used synthetic FITS data, cancelled both prompts and then exercised both confirmations with test answers. The 10 ppt injection measured 10 ppt. A separate isolated replay used [the form](parity/transit-form.png) with five copied archive files for TIC 1504460. Confirmations were automated under the test operator. The project held five sealed windows before reveal, then 15 measurements. [After reopening](parity/transit-results.png), sector 88 showed disagreement, sector 89 showed both reductions dimming and sector 99 had too little data. Dighouse has no two-dip prediction form.

The shared tool now validates the dip times, cycle count and duration. Opening a later sector after an earlier reveal no longer tries to include the already-opened observations in a new prediction. Pixel files stay out of the light-curve list. No measurement or screening algorithm changed. Native Windows testing is still open. The local Windows 11 VM is registered as invalid and its configured folder is absent. Both available T3 environments report macOS.

QA passed with 157 offline tests including the final widget replay, 42 Swift tests and 17 live controls. Verified the local bundle signature.

### 2026-12-11 · P17 blink handover

A zip omits derived stacks, but the tools assumed the three training stacks were present. Reproduced missing-file errors and the attempt to fetch training data before checking for a protected exposure. Validate all seasons first. Rebuild the missing stacks from the sealed training groups and the archived files after checking their SHA-256 values. Reject damaged training input before committing a reveal. No changes to registration, stacking, track finding, scoring or measurement.

Rebuilt all four seasons in a previously revealed copy of WISE 0855 from 72 exposures. For a second test, the test operator sealed a prediction on seasons 0, 6 and 12, zipped the case with the app's exclusions and revealed season 20 in the unpacked copy only. One track landed 0.45 pixel away. Both copies reproduced the old three training arrays and final held image exactly, including missing pixels. The source of the second handover stayed sealed. No model or external submission.

[Playback in the source preview](parity/desktop-blink.png) used the same north-up stretch as the PNGs. Checked 1440 × 900, 1280 × 800 and 990 × 640 on Mac. Tested wrapping to the last season, playing, pausing and leaving a project during playback. Windows still needs a native run.

QA passed with 159 offline tests, 42 Swift tests including rendering and 17 live controls. The local bundle passed strict signature verification.

### 2026-12-11 · P18 TESS full frames and cutouts

Rechecked section 12.2 of the research brief against the registry. Existing TESScut access only queried sector coverage. Added calibrated frame listings and downloads and square pixel time series. A malformed coverage reply now fails instead of being counted as missing coverage. Sector holdback applies in both directions. Refuse an unlisted filename, wrong detector or target, malformed ZIP, invalid FITS cutout checksum and mismatched S3 download.

TIC 1504460 sector 8, camera 2 CCD 4 returned eight calibrated images on day 33 of 2019. The last frame measured 2,078 by 2,136 pixels, 35,547,840 bytes. Its MD5 matched the S3 object. The embedded CHECKSUM failed in extensions 1 and 2 without DATASUM. Kept the warning in the observation and verified it in [Data](parity/tess-data.png) at 1280 × 800 and 1440 × 900. No scientific conclusion used the frame. A separate five-pixel-square cutout held 968 cadences and returned a five-row grid at BTJD 1528.39739 with Gaia available. The test project recorded seven TESS requests and 36,150,360 response bytes. Tool lists contained 79 shared and 89 desktop tools.

QA passed with 163 offline tests, 42 Swift tests including rendering and 18 live controls. The Mac bundle passed strict signature verification.

### 2026-12-11 · P19 NEOWISE motion editor

Tested the [source preview](parity/desktop-motion.png) on macOS with a temporary WISE 0855 project and cached archive files. Selected a historical centre of 133.7795°, −7.244°, trained on seasons 0, 6 and 12 and sealed a single track. Season 20 stayed closed until a separate test-operator reveal, which reproduced the 0.45 pixel offset. Real widget tests cover cancellation of both steps. Native Windows remains untested.

IRSA search now rejects HTML, query errors, missing columns, malformed frames and incorrect row counts. The fixture recorder updates the declared count to match its 80-row sample. A valid zero-row table still means no coverage.

QA passed with 164 offline tests, 42 Swift tests including rendering and 18 live controls. The local Mac bundle passed strict signature verification.

### 2026-12-11 · P20 Review projects

Used the Mac review rules in the desktop preview. A folder outside the projects home and one inside with the same name appeared separately. The test selected two eligible synthetic cases, cancelled without a write, then changed the second case before confirming. Only the first decision was saved. The result identified the changed case and requested a fresh review. No real case was decided.

At 990 × 640 the projects list crowded the last two sidebar controls out of view. Reduced its requested height and verified the [minimum window](parity/desktop-review-min.png) and 1220 × 780 on macOS. Native Windows remains open.

QA passed with 164 offline tests and 42 Swift tests including rendering. The Mac bundle passed strict signature verification. No archive code changed after the 18 live checks in P19.

### 2026-12-11 · P21 Mac tool directory

The 45 entries omitted 36 shared tools and included two desktop-only actions. Listed all 79 shared tools, keeping the ten desktop actions private to the app. The chat history had called most observation listings TESS. Added separate descriptions for NEOWISE, Kepler, K2 and ZTF and tested the TESS image descriptions. No tool permissions or prompts changed.

In the running 1440 × 900 test copy, [Settings search](parity/tool-search.png) showed two observation tools and two checks for `tess_`. Searching for `desi_spectrum` showed the redshift catalogue entry. Searching for `decide_target` showed no match.

QA passed with 165 offline tests and 43 Swift tests including rendering. The Mac bundle passed strict signature verification. The 18 P19 live controls cover the unchanged archive code.

### 2026-12-11 · P22 Compare blind runs

Rechecked the mismatch against the original cases. Only the 500 ppm signal and quiet control changed, both from promoted to abstained. As a diagnostic outside the app, fit a box and quadratic trend simultaneously within 1.5 durations either side of the prediction. Require 75% coverage in each third. Treating residuals as independent gives depth divided by its nominal standard error of 0.83 for the injected window and 2.37 for the quiet control. Of the separate P12 windows, 0/61 cleared three standard errors before a 500 ppm injection and 3/61 after. These samples overlap in source data and the error model is illustrative. Neither this fit nor a relaxed threshold justified a change.

Ran scripts/check_blind.py on a copy of the baseline. Run 2026-12-11-2323 exited 1 with 7/8 found, 0/8 missed, 0/3 false promotions and 4/12 abstentions against 8/8, 0/8, 1/3 and 2/12. Baseline checksums remained identical. Chose Show the score now on the test copy without answering. The [Mac result](parity/blind-comparison.png) identifies both regressions. No measurement, screen, prompt or skill changed.

QA passed with 168 offline tests, 43 Swift tests including rendering and strict Mac bundle signature verification.

### 2026-12-11 · P23 DESI DR1 spectra

The brief's desi.spectrum entry had a catalogue endpoint only. Extended the existing tool to fetch a selected coadd through SPARCL. Tested the [Mac tool description](parity/desi.png) and called the shared server twice on a temporary project at 251.535903°, 25.290052° within 1.8 arcseconds. The first call listed target 39628379988689587 and the second retrieved it. Four requests transferred 480,916 bytes. Verified the saved SHA-256 and compared every wavelength, flux, mask and inverse variance value against a separate direct download. All four arrays agreed across 7,781 samples from 3,600 to 9,824 angstroms. Offline checks covered an ambiguous selection, changed identifiers, failed replies and malformed arrays.

QA passed with 169 offline tests, 43 Swift tests including rendering and 19 live controls. The local Mac bundle passed strict signature verification. Separate service probes returned nine responses out of ten. Lasair needs a token.

### 2026-12-11 · P24 Desktop blind review and local chat

Compared Dighouse d299c1b's Windows test picker and scorecard with the Mac astronomy workflow. The preview uses the same twelve-case screen as the Mac. An autonomous agent searching a hidden target is still a separate gap. Replayed a disposable copy of run 2026-12-11-2323 on macOS. Verified the [shaded window](parity/desktop-blind.png), [four seasons and ring](parity/desktop-blind-motion.png) and minimum-size comparison. The test operator pressed Not worth it three times solely to exercise navigation. No real decisions or original reviews changed. Synthetic widget checks cover cancellation, hiding answers, skipping, signing, reopening and explicit baseline confirmation.

[Local chat](parity/desktop-local.png) used the existing Ollama server on 127.0.0.1 port 11434 with llama3.2:latest. Sent an empty test project's eight gate summaries and asked for G1. The reply said all were untested. Recorded one call, 182 input tokens, 13 output tokens and zero dollars. The Windows 11 VM still reports invalid. These are Mac-hosted preview checks.

QA passed with 169 offline tests and 43 Swift tests including rendering. The local Mac bundle passed strict signature verification.

### 2026-12-11 · P25 Second opinions and G8

Reproduced a false pass when a model returned the string "false". It was converted to true. The same model ID under a second name also counted twice. Tested seven malformed replies, an alias and simultaneous replies. Validate the response fields and recheck the model ID and display name under the write lock. This detects matching identifiers and labels. It cannot establish the underlying identity of different model endpoints. A legacy value already converted to a Boolean cannot be reconstructed from the stored opinion.

A local Qwen 3.5 4B vision call on a disposable copy of the WISE 0855 motion replay labelled it a stellar outburst. That interpretation is unsupported by this test. The old code marked G8 passed on the basis of one sealed prediction, 72 observation hashes and that agreement. The model saw the measurements and was asked to avoid recomputing them. The research brief requires independent replication. The revised [Mac Records](parity/opinion-replication.png) opened the same snapshot and showed one opinion and eight untested gates. Python also ignores old automatic G8 results. Previously exported reports need regeneration. No prompt, measurement, screening, baseline or original project was changed.

Replayed the saved opinion fields in a separate project. The verification report retained the opinion and marked G8 untested. Checked that changing a prediction still stops evaluation. The final Python suite passed 181 offline tests including the desktop flow. All 44 Swift tests and 19 live controls passed. The local Mac bundle passed strict signature verification. The desktop preview also reached Ready on macOS with a fresh locked environment, no development packages, Python 3.12.14 and Tk 9.0.

### 2026-12-11 · P26 Project history and desktop workspace

Reproduced two simultaneous summaries returning the same filename and the Mac source list showing an earlier failed read after a successful retry. The Mac parser also treated a finding as a URL when no link was present. Serialize summary and index writes, suffix colliding names, keep the ledger and log append under one lock, and prefer structured source data with newest-first log fallback. The Mac tests cover missing links and a finding with a middle dot.

Compared [Mac Sources](parity/mac-sources.png) with Dighouse d299c1b at 1440 × 900 and 1280 × 800. The AstroHunter sample had two sources. The Dighouse test project had none. The updated TESS entry and the full TESScut finding appeared in AstroHunter.

On macOS, opened a ZIP handover of TIC 1504460 without private state or Git history in the desktop preview. Saved and reopened a [summary](parity/desktop-notes.png), checked the source log, inspected [Data](parity/desktop-data.png) with the FITS warning, wrote the verification report and compared the single CSV and JSON target rows. Checked 1440 × 900, 1280 × 800 and 990 × 640. Tested cancellation on synthetic files. No transmission. Native Windows and an embedded source browser remain open.

QA passed with 182 offline tests, 45 Swift tests including rendering and strict Mac bundle signature verification.

### 2026-12-11 · P27 Portable Windows preview

Dighouse packages a Windows installer. AstroHunter now builds a local unsigned x64 ZIP. No installer, updater or upload. The build replaces Python's bundled pip and its mixed-architecture helpers with the locked Windows wheels. The source launcher now returns the application exit code.

Verified the checksum and ZIP contents on Mac, including 266 x64 binaries and 43 wheel distributions. Four tests cover malformed and 32-bit binaries, case-insensitive duplicate names and a missing Tk file. The extracted Python application passed the temporary-project, G8 display, image, FITS and sorted CSV check using Mac Python 3.12.14 and Tk 9.0.

Windows CI now extracts to a path containing spaces and runs the packaged launcher with --check. The local Windows 11 VM still reports invalid. Native Windows launch, dialogs, display scaling, local model and Mac handover remain open.

QA passed with 186 offline tests and 45 Swift tests including rendering.

### 2026-12-12 · Public-release polish (Records, Data, README and CHANGELOG)

- Surfaced inline **Left out / excluded** and **Corrections & superseded conclusions** sections inside the `Verification gates (G1–G8)` card in `SkyRecordsView`, added a clean empty-state panel under `By sector` in `SkyDataView`, classified Roman WFI, DESI, and SPHEREx files in `SkyDataView.kind(_:)` (with unit checks in `BasicsTests.swift`), and updated `Engine.swift` fallback `clientInfo.version` strings to `0.5.0`.
- Updated `CHANGELOG.md` (`0.5.0`) to cover all `PARITY_LOOP` (`P1`–`P27`) Mac, live-archive, science-tool, and Windows preview work; expanded `README.md` (`Open data` table, `Inside a project` `case/` layout, and structured sections under `For developers`).
- Verified visually in `AstroHunterTest.app` at 1440 × 900 Night (`docs/loops/wave/records-gates-night.png`, `docs/loops/wave/data-drafts-night.png`, operator `"Codex (test operator)"`).
- **Checked:** `app/scripts/qa.sh` (`185` offline tests passed, `1` Tk GUI opt-in skipped; `swift build` `0` warnings; `45` Swift tests executed, `1` render opt-in skipped, `0` failures), `uv run pytest -m live -q` (`19/19` live archive tests passed), Python 3.11 `compileall`, `pip-audit` (`0` known vulnerabilities), `bundle.sh` & `test-copy.sh`, and `scripts/check_human_authors.sh`.

# AstroHunter for Windows · x64 preview

## Portable ZIP

This is a private, unsigned test build. Native Windows validation is pending. Build from a Git checkout with uv using `uv run python windows/package.py`. The build downloads Python 3.12, Tk and locked wheels. It writes the ZIP and a SHA-256 file in dist. Nothing is published.

In PowerShell compare `Get-FileHash .\AstroHunter-Windows-x64.zip` with the checksum file. Extract the whole ZIP to a short path outside OneDrive. Inside the extracted AstroHunter-Windows-x64 folder, run `.\AstroHunter.cmd --check` to open a temporary project, draw an image and write a FITS file and CSV offline. Double-click AstroHunter.cmd to start. This copy includes Python and Tk. Git for Windows is optional for local history. Archive requests still need internet access.

## From source

Extract the complete source outside OneDrive. Install uv and Git for Windows. Open AstroHunter.cmd in this folder. The launcher uses uv to set up Python 3.12 and the locked packages on first launch. Allow network access for setup. If Tk is missing, install Python 3.12 with Tcl/Tk and run `uv run --python 3.12 python -m astrohunter.desktop` from the repository root.

## Using the preview

The layout follows Dighouse's project list, workspace and chat. The interface uses Tk over the same Python functions as the Mac app. It has no separate astronomy engine. Use Quick look for public coverage, then Start project or Ctrl+O to open a project. Projects default to the AstroHunter folder in your home. ASTROHUNTER_PROJECTS_HOME selects another location.

Records shows all eight verification gates. List TESS fetches a selected observation. Leave later observations held back. Clear the checkbox only for training observations. Sky plots opened TESS light curves. Export CSV writes all good samples in time order to a new filename.

**Notes** opens project documents, dated notes and local Markdown reports. New run summary adds a summary, updates the index and rebuilds the research record. Confirm the save or cancel to discard the draft.

**Sources** lists current findings and catalogue checks, followed by the chronological read log. Links are plain text. This preview has no embedded web browser.

**Data** lists the recorded products, holdback state, checksum warnings and SHA-256 receipts. It does not read held-back pixels or flux. Verification report writes and opens `reports/verification-report.md`. Findings CSV + JSON writes `reports/findings-table.csv` and `reports/findings-table.json` for the open project. Each export asks before replacing files and stays local. Use Export curve CSV for plotted light curves.

In **Transit predictions**, enter your name, two earlier dip centres in BTJD, the whole number of cycles between them and one dip’s duration in hours. Sealing uses only the header times of unopened held-back TESS light curves. Save all the orbits you want to test before a reveal. Select a prediction, enter your name again and confirm to open the files permanently. The results list shows each sector and the depths by reduction in parts per thousand. Open Sky to plot a revealed curve.

In **Motion predictions**, check the coordinates or enter an earlier position in degrees, then choose List seasons. Select three training seasons from oldest to newest and a later season to hold back. Enter your name and check the exposure count before confirming the download. It can be hundreds of megabytes. If a track is saved, enter your name again and confirm a separate reveal when ready. Changing the position requires a fresh listing.

Use **Blink seasons** on a project with a saved NEOWISE motion prediction. Pick a prediction if there is more than one. Previous, Play, Pause and Next cycle through the available seasons. The later season appears only after its reveal. Reopening a handover rebuilds missing stacks from its local exposures, which takes longer the first time.

**Review projects** reads the projects folder and any open project outside it. Nothing starts selected. Check each target’s evidence, select only the exact matches you agree with, enter your name and the shared reason, then verify the list before confirming. A changed target is skipped and listed with the result. Other selected decisions can still be saved. Open each project separately to withdraw its decision.

Review decision shows one open target, its matching catalogue evidence and earlier decisions. Agreement requires measured, revealed predictions and an exact target match. Enter your own name and reason, then confirm. Only the name on the latest decision can undo it. This is a name check, not account authentication. A withdrawn decision stays in the history. Reopen Review decision if the evidence changes.

**Test it blind** uses the same twelve cases as the Mac. Confirm a new run to fetch public data. If there is a saved run, the latest opens first. Review a shaded window or four seasons without the case label. The ring marks the prediction in the last image. Enter your name for each review, or choose Show the score now to skip the remaining answers. A score you have already seen is no longer blind. The score shows each count with its denominator and compares it with the saved baseline. Choose a previous run from the menu. Keep as baseline asks for confirmation and replaces the comparison counts. Incomplete runs cannot be kept as baselines.

Local chat sends the question and current gate summaries to a loopback model only. Set ASTROHUNTER_LOCAL_URL to its OpenAI-compatible base URL and ASTROHUNTER_LOCAL_MODEL to its model name before starting. Each question stands alone. Chat has no tools and cannot reveal observations, decide cases or submit results.

For the desktop test in PowerShell, set `$env:ASTROHUNTER_UI_TEST="1"` and run `uv run pytest -q tests/test_desktop.py`. It uses temporary projects, simulated archive and chat replies and real widgets. Before a Windows release, verify first launch, native file dialogs, 125% scaling, an actual local model, opening a Mac handover and CSV export on a Windows machine. This preview lacks the Mac harnesses, automatic updates and signed packaging.

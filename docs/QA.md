# QA: keeping both builds working

AstroHunter for Mac and AstroHunter for Windows are one app. This page says what checks itself on every change, what someone runs before a release, and what only a person can check. The rules behind it are in AGENTS.md, "Mac and Windows".

## You changed something. What now?

| You changed | What runs by itself on the pull request | What you do |
|---|---|---|
| The Mac app (`app/`) | Both apps are built and tested on GitHub: the Mac app and its tests on a Mac, the Windows app with its logic tests, its interface tests and a sweep that clicks every button with the mouse on Windows. "Both apps change together" fails unless the Windows app changes too, or the description says `One app only:` and why. | Make the same change in the Windows twin (`windows/`, the table in WINDOWS_LOOP.md says which file), or have an agent do it. You do not need a PC: GitHub runs the Windows app. Mark the PARITY row "Built, not seen" for the system you could not run. |
| The Windows app (`windows/`) | The same, the other way round: the Mac job builds and tests the Swift app. | Make the same change in the Swift twin, or say `One app only:` and why. |
| The archaeology tools (`src/`, `skills/`) | The offline tests on macOS, Linux, Windows and Windows on ARM. Both apps run these tools. | After a change to a prompt, the skill or how finds are made, the smoke test and the blind tests (AGENTS.md). |
| Words a person reads | `words_parity.py` fails when the Mac shows words the Windows app lacks. | Put the words in both apps. |
| Only docs | The links test and the authorship check. | Nothing more. |

Every pull request is squash-merged only when its checks are green.

## Before a release

A release holds both apps, from one commit, under one version. Before it, someone checks each app on its own system. An agent can do both, one on the Mac and one on the PC; each takes about an hour.

1. **On the PC:** `windows\scripts\qa.ps1`. It runs every Windows check in one go, about 25 minutes, with windows opening and the mouse moving: the offline tests, the parity checks, the Windows app's logic tests, its interface tests and the mouse sweep. Then `windows\scripts\package.ps1` and `windows\scripts\check-update.ps1`, about five minutes more: a new version must install over the old one while the old one is open, as a person updating would have it.
2. **On the Mac:** `app/scripts/qa.sh`. It runs the offline tests, the parity checks and the Mac app's build and tests. The Mac has no interface tests yet, so someone then presses through the main screens by hand: Home, a project and its five tabs, Decide, the Toolbox, New project and Settings.
3. **On both:** the rest of [READY_LOOP.md](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/docs/loops/READY_LOOP.md): a first run on an empty home, the words a newcomer reads, every outside link. Write what was found in its Log.
4. **PARITY.md:** every row checked on both systems in the running app, with the date. `uv run python scripts/release.py publish vX --dry-run` lists the rows that are not Works.
5. **Release:** the steps in PARITY.md, "Before a release": `release.py start`, the Mac's disk image from a Mac, `release.py publish`. Publish refuses until both files are on the draft, the notes are written and every row is Works.
6. **After:** download the Windows file from the release page and compare its SHA-256 (READY_LOOP R4).

## What only a person can check

Signing in with ChatGPT in the browser, a real API key, Claude Code, Publish privately (it makes a repository), a second screen, Windows' warning for an unsigned file opened from a browser download, how the app feels through a remote desktop, and whether the words make sense to someone new.

## What is not checked by anything yet

- **The Mac app's screens.** `swift test` tests the Mac's logic, not its screens, so the Mac has no interface tests and no mouse sweep. Until it has, the press-through in step 2 is done by hand.
- **The look.** Nothing compares pictures of the two apps; READY_LOOP's reading and a person's eye do.
- **A real search.** The interface tests use the stand-in engine. A search with a real model is part of the blind tests and of a person's check before a release.

## The checks, and where they are

| Check | Where | Runs |
|---|---|---|
| Offline tests of the tools | `tests/` | Every pull request, on macOS, Linux, Windows and Windows on ARM |
| The Mac app builds, and its tests | `app/Tests` | Every pull request, on a Mac |
| The Windows app's logic | `windows/AstroHunter.Tests` | Every pull request, on Windows |
| The Windows app's interface | `windows/AstroHunter.UITests` | Every pull request, on Windows: the screens through UI Automation, the window with the mouse (`WindowTests`), and every screen kept whole as the window is resized from 560 to 1500 points wide (`ResizeTests`) |
| Every button answers the mouse | `windows/AstroHunter.UITests/SweepTests.cs` | Every pull request, on Windows, as its own job |
| Both apps the same | `tests/test_windows_parity.py`: the version, the words (`words_parity.py`), the lists (`port_swift_data.py`), the colours, the icons, a twin for every file of logic | Every pull request |
| Both apps change together | `scripts/check_both_apps.sh` | Every pull request |
| Only people are credited | `scripts/check_human_authors.sh` | Every pull request |
| A new version installs over an open one | `windows/scripts/check-update.ps1` | Before a release, on the PC |
| A newcomer can download and use it | [READY_LOOP.md](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/docs/loops/READY_LOOP.md) | Before a release, and after changes people notice |

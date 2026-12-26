# QA

What is checked on every change, what someone runs before a release, and what only a person can check.

## You changed something. What now?

| You changed | What runs | What you do |
|---|---|---|
| The app (`app/`) | `swift build` and `swift test` | Press through the screens you touched in the test copy (`app/scripts/test-copy.sh`), and add a screenshot to the pull request. |
| The tools (`src/`, `skills/`) | The offline tests, `uv run pytest -q` | After a change to how windows are measured or screened, a prompt or the skill, run Test it blind and compare it with the baseline (AGENTS.md). |
| Fetching from an archive | `uv run pytest -m live`, which needs the internet | Say in the pull request which archives you reached. |
| Windows preview | Offline package checks and the Windows desktop workflow | Extract the ZIP on Windows and run `AstroHunter.cmd --check`. Then try the [manual checks](../windows/README.md). |
| Only docs | The links test (`tests/test_docs_links.py`) and the authorship check | Nothing more. |

`app/scripts/qa.sh` runs the package check, the offline tests, the app's build and its tests in one command. For extended harness and MCP soak testing (`--quick`, `--standard`, `--long`, `--live`), run `uv run python scripts/harness_soak.py` (see [testing-harness-loop.md](testing-harness-loop.md)).

For a full desktop pass on a Mac with a display, run `ASTROHUNTER_UI_TEST=1 RENDER_OUT=/tmp/astrohunter-render.png app/scripts/qa.sh`. For live controls run `uv run pytest -m live -q` with Python 3.12. Run `uv run python scripts/check_surveys.py` separately. It exits nonzero for unavailable services, including Lasair without a token. See the [Windows checks](../windows/README.md) and [optional science controls](SCIENCE.md).

## Compare a fresh blind run

Run `uv run python scripts/check_blind.py` with `ASTROHUNTER_PROJECTS_HOME` set to the projects folder containing the saved `scorecards/baseline.json`. The command runs all twelve cases, saves a separate scorecard and prints four counts with denominators. It never reviews cases or replaces the baseline.

Exit 0 means found did not fall and missed, false promotions and abstentions did not rise. Exit 1 means at least one count regressed. Exit 2 means the comparison could not be made, for example after an archive failure or with incompatible denominators. A change subject to the blind gate needs exit 0. A lower false promotion count cannot offset fewer signals found.

## Before a release

1. **Checks.** `app/scripts/qa.sh` passes on a clean checkout.
2. **Press through.** In the test copy: Home, a star's project and each of its tabs, Reveal, the light curve, the pixels, Blink, Decide, Screen many stars, Practice, Test it blind, the Toolbox, New project and Settings, in the Night look at 1440 by 900 and at the smallest window.
3. **First run.** Start a copy with an empty home and no settings. Follow the README through sign-in and the first two steps of [Your first hour](../README.md#your-first-hour). The standard test copy imports existing settings.
4. **Version.** Raise the version in `app/Info.plist` (`CFBundleShortVersionString` and `CFBundleVersion`), `pyproject.toml` and `CITATION.cff`, and move the "Unreleased" notes in CHANGELOG.md under it.
5. **Build.** `app/scripts/release.sh` signs the app with a Developer ID, puts uv inside it and makes a disk image. With `ASTROHUNTER_NOTARY_PROFILE` set, it also notarizes and staples the image.
6. **Verify the download.** Check the notarized image on another Mac. With the image and checksum in the same folder, run `shasum -a 256 -c AstroHunter-X.Y.Z.dmg.sha256`. Confirm that Gatekeeper accepts the downloaded app.
7. **Publish.** Make the release yourself with `gh release create vX.Y.Z app/build/AstroHunter-X.Y.Z.dmg app/build/AstroHunter-X.Y.Z.dmg.sha256 --notes-file docs/releases/X.Y.Z.md` so it is credited to a person. The app's update check reads the latest release.

## What only a person can check

Signing in with ChatGPT in the browser, a real API key, Claude Code, a local model server (such as Ollama with Tyche-1), a second screen, Gatekeeper on a downloaded disk image, and whether the words make sense to someone new.

## What is not checked by anything yet

- **The app's screens.** `swift test` tests the app's logic. There are no interface tests, so the press-through above is done by hand.
- **A real search.** The tests use a stand-in engine. A search with a real model is part of Test it blind and of a person's check before a release.

## The checks, and where they are

| Check | Where | Runs |
|---|---|---|
| Offline tests of the tools | `tests/` | Every pull request, on macOS and Linux |
| The app builds, and its tests | `app/Tests` | Every pull request, on a Mac |
| Only people are credited | `scripts/check_human_authors.sh` | Every pull request |
| Every relative link in the Markdown resolves | `tests/test_docs_links.py` | With the offline tests |

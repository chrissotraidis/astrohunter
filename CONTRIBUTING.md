# Contributing to AstroHunter

Thank you for helping. AstroHunter is a Mac app in SwiftUI (`app/`) over a Python tool server (`src/astrohunter/`) that the app, and any agent harness speaking the Model Context Protocol, can use. It is adapted from [Dighouse](https://github.com/chrissotraidis/dighouse), its sister app for open archaeology.

Bugs, ideas and new archives are welcome as issues. For a larger change, open an issue first so the approach can be agreed before you write it.

## Ground rules

- **Keep the project's rules intact:** code makes every measurement, a prediction is saved before later data is opened, too little data is its own answer, nothing is called a discovery, and a person decides. See "How a search stays honest" in the [README](README.md).
- **Only people are credited.** You may use AI tools. You are the author of what you submit and must be able to explain every line. Do not list an AI as an author or co-author, and do not add "Generated with" lines. A check enforces this, and the policy is in [AGENTS.md](AGENTS.md).
- **Be kind.** The [code of conduct](CODE_OF_CONDUCT.md) applies everywhere the project meets.

## Set up

For the Mac app, follow the [Xcode and uv setup](README.md#install). Open the full Xcode app once before building.

~~~sh
git clone https://github.com/chrissotraidis/astrohunter.git
cd astrohunter
uv sync                       # the tools and their Python
./install.sh                  # build the app and put it in /Applications
~~~

For the tools alone, `uv sync` is enough. `uv run astrohunter-tools` starts the MCP server for another harness, with the agent's guide in [skills/astrohunter/SKILL.md](skills/astrohunter/SKILL.md).

## Checks

~~~sh
uv run pytest -q                       # offline, needed for every change
uv run pytest -m live                  # when you touch fetching from an archive
cd app && swift build && swift test    # when you touch the app
app/scripts/bundle.sh                  # a build in app/build/AstroHunter.app
app/scripts/test-copy.sh               # a copy with its own settings and projects, to run beside your real one
app/scripts/qa.sh                      # every check in one command
~~~

A change to how windows are measured or screened, a model prompt or the skill also needs a run of Test it blind that is no worse than the saved baseline. Give the counts with their denominators in the pull request.

## Pull requests

- One change per pull request, with a description of what changes for a person using AstroHunter and how you checked it.
- Add a screenshot for anything a person sees, taken from the test copy so it shows no account details.
- Add a line under "Unreleased" in [CHANGELOG.md](CHANGELOG.md) for a change people will notice.
- Pull requests are squash-merged when the checks pass.

## Licence

AstroHunter is released under the [Apache License 2.0](LICENSE). By contributing, you agree that your contribution is released under the same licence.

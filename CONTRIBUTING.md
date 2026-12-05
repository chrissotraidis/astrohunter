# Contributing to AstroHunter

Thank you for helping. AstroHunter is an app for Mac (SwiftUI, in `app/`) over a set of astronomy tools (Python, in `src/astrohunter`) that the app and any agent harness speaking the Model Context Protocol can use. It is built from [Dighouse](https://github.com/chrissotraidis/dighouse), and while the build is under way some code and words are still Dighouse's. The plan is [docs/loops/BUILD_LOOP.md](docs/loops/BUILD_LOOP.md).

## Ground rules

- **Keep the project's rules intact:** code makes the measurements, a prediction is saved before later data is opened, too little data is its own answer, nothing is called a discovery, and a person decides. See "Rules the tools enforce" in the [README](README.md).
- **Only people are credited.** You may use AI tools. You are the author of what you submit, and you must be able to explain every line. Do not list an AI as an author or co-author, and do not add "Generated with" lines. A check enforces this. The full policy is in [AGENTS.md](AGENTS.md).

## Set up

~~~sh
git clone https://github.com/chrissotraidis/astrohunter.git
cd astrohunter
./scripts/setup.sh        # checks Xcode, uv, Codex and your sign-in, then builds the app
~~~

[docs/SETUP.md](docs/SETUP.md) covers the first launch. For the tools alone, `uv sync` is enough.

## Checks

~~~sh
uv run pytest -q                       # offline, needed for every change
uv run pytest -m live                  # when you touch fetching
cd app && swift build && swift test    # when you touch the app
app/scripts/bundle.sh                  # a build in app/build/AstroHunter.app
app/scripts/qa.sh                      # every check in one command
~~~

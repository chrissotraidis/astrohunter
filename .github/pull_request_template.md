## What and why

<!-- The problem, and what changes for a person using AstroHunter. One or two sentences is often enough. -->

## How it was checked

<!-- Tests run, and what you saw in the running app. Say what was not checked. -->

## Before you open this

- [ ] No coordinates of a site or a find anywhere in the change, the description or screenshots.
- [ ] `uv run pytest -q` passes; `cd app && swift build && swift test` passes if the Mac app changed, and `dotnet test windows/AstroHunter.Tests` if the Windows app changed.
- [ ] A change to one app is made in the other too, or a line here starts "One app only:" and says why.
- [ ] If a prompt, the skill, the feature guide or how finds are made changed: smoke test and blind tests rerun, and no worse.
- [ ] README, HANDOFF and the loop log updated if a person will notice the change.
- [ ] Only people are credited: no AI or bot listed as an author or co-author, no "Generated with" line and no link to an AI's session. Saying in words that you used AI is fine.

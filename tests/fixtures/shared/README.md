# Shared fixtures

Data that Dighouse for Mac and Dighouse for Windows must read the same way. The Swift tests (`app/Tests`) and the C# tests
(`windows/Dighouse.Tests`) both read these files, so a change on one side fails the other side's tests until it matches.
The plan is in [WINDOWS_LOOP.md](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/docs/loops/WINDOWS_LOOP.md).

- **No private locations.** A fixture uses a public starting place of the app (Poverty Point, Cahokia) or made-up numbers,
  never anything from a project's `private/` folder.
- **An input and what to make of it.** `name.json` is the input. `name.expected.json`, where there is one, is what each
  app must make of it.

| Folder | What it holds |
|---|---|
| `engine/` | Saved chats: the messages the Codex engine sends during a turn. `scripts/fake_engine.py` replays them, so tests spend no model usage. |
| `cases.json` | Small questions with one right answer: a chat's title without its places, which engine is newer, a tool call in a sentence. |
| `project/` | A small project written by the tools (`make_project.py`), with finds of every kind. `project.tools.json` is what the tools say of it, and `project.expected.json` what each app must make of it. Its `.gitignore` is kept as `gitignore`, so the private state is part of the fixture. Every place in it is made up. |

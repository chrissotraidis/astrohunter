# Shared fixtures

Data the app's tests and the tools' tests read, so a saved answer is checked the same way every time.

- **An input and what to make of it.** `name.json` is the input. `name.expected.json`, where there is one, is what the app must make of it.

| File or folder | What it holds |
|---|---|
| `engine/` | Saved chats: the messages the Codex engine sends during a turn. `scripts/fake_engine.py` replays them, so tests spend no model usage. |
| `cases.json` | Small questions with one right answer: a chat's title, which engine is newer, a tool call in a sentence, a command in plain words. |

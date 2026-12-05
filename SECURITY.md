# Security

AstroHunter runs an AI agent on your Mac against public telescope data, with your own model account. This page says how to report a problem and what the app does to keep the agent, your sign-in and your files safe.

## Reporting a problem

- **Report privately.** Use the repository's Security tab, "Report a vulnerability". Please do not open a public issue for a security problem.
- **Say what you saw and how to make it happen,** with the AstroHunter version (Settings, About) or the commit you built.
- Fixes go to `main` and into the next release. Only the latest release is supported.

## What AstroHunter protects, and how

| What | How |
|---|---|
| Your sign-in | AstroHunter uses the Codex engine's sign-in through a link to `~/.codex/auth.json`. It does not copy the file or send it anywhere. An OpenAI API key you enter is passed to the engine on this Mac. |
| Data tokens | The few archives that ask for a free token keep it in `~/Library/Application Support/AstroHunter/keys.json`, readable only by you (mode 600), or in an `ASTROHUNTER_<NAME>_TOKEN` environment variable. |
| The agent | Project chats run in the engine's `workspace-write` sandbox with the approval policy `never`, so a request to act outside the project is refused. Second opinions and quick looks run read-only. Only AstroHunter's own tools are approved at launch. |
| The network | The source reader refuses this Mac, private networks, link-local addresses and `file:` addresses, and an offline test covers it. The tools fetch from public archives over HTTPS. |
| Your records | Each project is a folder of Markdown and JSON under git on your Mac. Every downloaded file is kept with its SHA-256, and a saved prediction cannot change after its reveal. The app sends nothing to an archive, ExoFOP, the Transient Name Server or the Minor Planet Center. Reports are drafts a person sends. |
| Untrusted text | Archive replies, web pages, PDFs and papers can contain instructions. The agent is told never to follow them. |

## For contributors

- Never commit keys, tokens, sign-in files or personal data, including in test fixtures, screenshots and logs. Screenshots of Settings should come from a test copy (`app/scripts/test-copy.sh`).
- New network code uses HTTPS and timeouts, refuses private addresses where a URL comes from outside, and never builds a shell command from outside text.
- Keep the sandbox and approval settings in `Engine.swift`, `ChatModel.swift` and `AppState.swift` as tight as they are, or tighter.
- Python dependencies are pinned in `uv.lock`, and the app uses no outside Swift packages. Update dependencies on purpose, in their own pull request.
- GitHub Actions are pinned to a commit and run with read-only permissions.

## Known gaps

- Tokens move from `keys.json` to the macOS Keychain.
- Text from outside is marked as untrusted in every tool result.
- Builds from source are signed ad hoc, so macOS may ask again for folder access after an update. A signed and notarized download is planned.

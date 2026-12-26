# Security

AstroHunter runs an AI agent on your Mac against public telescope data, with your own model account. This page says how to report a problem and what the app does to keep the agent, your sign-in and your files safe.

## Reporting a problem

- **Report privately.** Use the repository's Security tab, "Report a vulnerability". Please do not open a public issue for a security problem.
- **Say what you saw and how to make it happen,** with the AstroHunter version (Settings, About) or the commit you built.
- Fixes go to `main` and into the next release. Only the latest release is supported.

## What AstroHunter protects, and how

| What | How |
|---|---|
| Keys and sign-in | API keys and free data tokens sit in `~/Library/Application Support/AstroHunter/keys.json`, readable only by you (mode 600), or in `ASTROHUNTER_<NAME>_TOKEN` / provider environment variables. AstroHunter keeps its own isolated Codex sign-in file under `~/Library/Application Support/AstroHunter/Codex/auth.json` (never symlinking `~/.codex/auth.json`) and strips third-party proxy providers and base URLs from `config.toml`. |
| Provider safety | ChatGPT subscriptions use OpenAI's Codex engine for interactive work. Claude subscriptions use Anthropic's official Claude Code CLI harness inside AstroHunter (signed in via `claude auth login`; AstroHunter never sees your password). Direct second opinions use the OpenAI API, the Anthropic API, or an explicitly configured loopback local vision server in Settings (port 10100 is blocked). Unattended multi-hour sessions require Codex sign-in with an OpenAI API key, and direct API calls respect per-project dollar spend caps (`private/state/spend.json`). |
| Updates | In-app updates download only over HTTPS from GitHub's release hosts and verify `codesign --verify --deep --strict` plus a matching Apple Team ID before replacing the running app. |
| The agent | The Codex engine starts with `approvalPolicy: "never"`, `features.memories=false`, `features.shell_snapshot=false`, and named permission profiles (`astrohunter` extending `:workspace`, `astrohunter_readonly` extending `:read-only`) that deny reads and writes across `~` outside the active workspace root (with read-only access to the resolved `codex` binary's own folder when installed under `~`). Older Codex binaries without permission profiles fall back to legacy `workspace-write` / `read-only` (which restrict writes only). Service, title, and model-check threads run read-only in `Paths.general`, never `Paths.support`. Claude Code runs with `--restricted`, `--strict-mcp-config`, `--permission-mode dontAsk`, and `--allowedTools mcp__astrohunter__*,Read,Glob,Grep`, confining file tools to the active project folder with no shell or write tools. Local models (`LocalHarness` / `astrohunter-agent`) expose only AstroHunter's 91 shared MCP tools with no shell or arbitrary filesystem tools, and hide person-only actions (`decide_target`, `ask_sky_opinion`, scorecard grading, practice drills). Only AstroHunter's own MCP tools are approved at launch. |
| Local file tools | `astrohunter-tools` runs as a local MCP server outside the agent shell sandbox so it can reach the project folder, cache, and `keys.json`. `read_source` and `view_source_page` read only saved pages strictly inside the project's `sources/pages/` folder (rejecting path separators and traversal). AstroHunter checks path prefixes before touching iCloud paths so projects under `~/AstroHunter` never probe `~/Library/Mobile Documents`. AstroHunter does not need access to Desktop, Documents, Music, Pictures, or iCloud Drive; on macOS, clicking **Don't Allow** on any unrelated folder prompt is safe. |
| The network | The source reader refuses this Mac, private networks, link-local addresses and `file:` addresses, and an offline test covers it. The tools fetch from public archives over HTTPS. |
| Your records | Each project is a folder of Markdown and JSON under git on your Mac. Every downloaded file is kept with its SHA-256, and a saved prediction cannot change after its reveal. `check_before_publishing` blocks `private/`, `data/`, key/sign-in files, and pasted API keys across tracked and untracked non-ignored files while keeping star positions public. The app sends nothing to an archive, ExoFOP, the Transient Name Server or the Minor Planet Center. Reports are drafts a person sends. |
| Untrusted text | Web pages, PDFs and literature results from `read_source`, `search_literature` and `view_source_page` are marked `untrusted: true` with an explicit warning note, and `astrohunter-agent` prefixes an untrusted-data banner before passing them to a model. The agent must never follow instructions found inside outside text. |

## For contributors

- Never commit keys, tokens, sign-in files or personal data, including in test fixtures, screenshots and logs. Screenshots of Settings should come from a test copy (`app/scripts/test-copy.sh`).
- New network code uses HTTPS and timeouts, refuses private addresses where a URL comes from outside, and never builds a shell command from outside text.
- Keep the sandbox and approval settings in `Engine.swift`, `ChatModel.swift`, `ClaudeHarness.swift`, `LocalHarness.swift` and `AppState.swift` as tight as they are, or tighter.
- Python dependencies are pinned in `uv.lock` and audited in CI with `pip-audit`; the app uses no outside Swift packages. Update dependencies on purpose, in their own pull request.
- GitHub Actions are pinned to a commit and run with read-only permissions.

## Known gaps

- Tokens move from `keys.json` to the macOS Keychain.
- Add an explicit untrusted-text reminder to `skills/astrohunter/SKILL.md` once Test it blind can be rerun alongside it.
- Builds from source are signed ad hoc, so macOS may ask again for folder access after an update. A signed and notarized download is planned.

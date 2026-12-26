# Sandbox loop

Started 2026-12-26 after auditing AstroHunter against Dighouse's sandbox read-confinement fix (PR #45 / GHSA-g34g-q6h3-p43v). Because AstroHunter was forked from Dighouse, it shared the exact same five read-confinement gaps plus the `pypdf` `CVE-2026-150312` dependency vulnerability.

## Root causes found in AstroHunter

1. **Codex `workspace-write` restricted writes, not reads.** Under legacy `workspace-write`, Seatbelt blocked writes outside the project folder and `/tmp` while leaving filesystem reads open across `~`. Any shell command or helper subagent that poked `~` ran under `AstroHunter.app`'s process tree and could read files across `~` or trigger macOS TCC prompts.
2. **Unconditional iCloud Drive probe.** Both `Paths.inCloud` (`Core.swift`) and `synced_by` (`src/astrohunter/project.py`) called `fileExists` / `.exists()` on `~/Library/Mobile Documents/com~apple~CloudDocs/Documents` even for local projects under `~/AstroHunter/`.
3. **Codex `shell_snapshot` ran login shell rc files** under AstroHunter's process tree on launch.
4. **Claude Code file tools were not path-confined.** `ClaudeHarness` excluded `Bash`, `Write`, and `Edit`, but `Read`, `Glob`, and `Grep` could still read outside the project folder without `--restricted`.
5. **Service, check, and title threads ran with `cwd = Paths.support` (or unset)**, sitting beside `keys.json` and `Codex/auth.json`.
6. **Additional hygiene found during audit:** `pypdf 7.0.1` had `CVE-2026-150312` (fixed in `>=7.2.0`), `read_source` saved-page lookup checked only `/` (not `\\` or `..` traversal on Windows), and `LocalHarness` did not strip `OPENAI_BASE_URL`/`ANTHROPIC_BASE_URL` from the spawned process environment.

## Changes made (Mac, Python, and CI)

- **Codex permission profiles (`Engine.swift`, `ChatModel.swift`, `AppState.swift`, `Core.swift`, `scripts/engine_check.py`, `scripts/fake_engine.py`):**
  - Pass `-c features.shell_snapshot=false`, `default_permissions="astrohunter"`, and two named profiles (`astrohunter` extending `:workspace` and `astrohunter_readonly` extending `:read-only`) with `"~" = "deny"` and `":workspace_roots" = "write"` / `"read"`, plus read-only access to the resolved `codex` binary's parent folder when installed under `~` so Seatbelt's `execvp` succeeds.
  - Probe `permissionProfile/list` after `initialize` and pass `permissions` on every `thread/start`. If an older Codex binary rejects permission profiles on launch or lacks `permissionProfile/list`, retry once without them and fall back cleanly to legacy `sandbox: "workspace-write"` / `"read-only"`.
  - Strip `sandbox_mode`, `approval_policy`, `default_permissions`, and `[permissions.*]` from `~/.codex/config.toml` in `Paths.sanitizedCodexConfig` and `scripts/engine_check.py`.
  - Move `serviceThread`, `checkModel`, and `nextTitle` `cwd` to `Paths.general` under the read-only profile.
- **No unconditional iCloud probe (`Core.swift`, `project.py`, `ProjectStore.swift`):**
  - Check path prefixes first in `Paths.inCloud` and `synced_by` so `~/AstroHunter/...` returns `false` / `""` with zero syscalls touching `~/Library/Mobile Documents`, `~/Desktop`, or `~/Documents`.
  - Guard `ProjectStore.adoptNew` so AstroHunter never enumerates `~` if `projectsHome` is ever pointed at the home folder.
- **Claude Code and local harness confinement (`ClaudeHarness.swift`, `LocalHarness.swift`, `server.py`):**
  - Pass `--restricted` alongside `--strict-mcp-config`, `--allowedTools mcp__astrohunter__*,Read,Glob,Grep`, and `--permission-mode dontAsk`.
  - Strip `OPENAI_BASE_URL` and `ANTHROPIC_BASE_URL` in `LocalHarness`.
  - Reject path separators (`/` and `\\`) and `..` traversal in `read_source` saved `page-*` lookups and enforce `is_relative_to(sources/pages)`.
- **Dependencies and CI (`pyproject.toml`, `uv.lock`, `.github/workflows/checks.yml`):**
  - Bump `pypdf>=7.2.0` (`uv.lock` updated to `pypdf 7.4.2`, resolving `CVE-2026-150312`).
  - Ignore `CVE-2026-137940` in CI `pip-audit` with an explanatory comment (Pillow `13.0.0` is the latest release on PyPI with no upstream fix yet, and AstroHunter does not import or use `PIL.ImageMath`).
- **Docs and Settings (`README.md`, `SECURITY.md`, `docs/REFERENCE.md`, `docs/PARITY.md`, `SettingsView.swift`, `CHANGELOG.md`):**
  - Document agent filesystem confinement, older-Codex fallback, local file tool boundaries, and that clicking **Don't Allow** on unrelated macOS folder prompts is safe.

## Verification log

### 2026-12-26 (branch `codex/sandbox-read-confinement`)

- Verified locally on macOS (`codex-cli 0.177.1`, `claude 2.1.281`):
  - `codex app-server` started with resolved binary + `-c features.shell_snapshot=false` + `-c default_permissions="astrohunter"` + `[permissions.astrohunter]` / `[permissions.astrohunter_readonly]`, returned both profiles in `permissionProfile/list`, and started workspace and read-only threads with `activePermissionProfile`.
  - `codex sandbox` (macOS Seatbelt) allowed reads and writes inside the project workspace and denied `~`, `~/Desktop`, `~/Music`, `~/Library/Mobile Documents`, and `~/Library/Application Support/AstroHunter/keys.json` with `Operation not permitted` and zero TCC prompts.
  - `claude --restricted` accepted AstroHunter's exact `--print --input-format stream-json --output-format stream-json --include-partial-messages --verbose --mcp-config ... --strict-mcp-config --allowedTools mcp__astrohunter__*,Read,Glob,Grep --permission-mode dontAsk` flags cleanly (exit 0, empty stderr).
- Automated checks passed:
  - `app/scripts/qa.sh`: `uv sync --locked`, `uv run pytest -q` (219 passed, 2 skipped, 19 live deselected), `swift build`, `swift test` (74 executed, 2 opt-in skipped, 0 failures).
  - `uv run --python 3.11 --no-project python -m compileall -q src scripts`: passed.
  - `uv run --with pip-audit pip-audit --desc off --ignore-vuln CVE-2026-137940`: no known vulnerabilities found (`pypdf 7.4.2` resolves `CVE-2026-150312`).
  - `scripts/check_human_authors.sh`: passed.

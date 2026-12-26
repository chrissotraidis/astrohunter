"""Check the tool server and the real Codex engine on this computer, as the app starts them. Run it once per goal.

    uv run python scripts/engine_check.py tools            # the tool server over MCP: how many tools it lists
    uv run python scripts/engine_check.py engine           # the engine: initialize, a thread, one AstroHunter tool, no model
    uv run python scripts/engine_check.py engine --turn    # the same, then one short turn with the cheapest model listed

The engine is started with the settings in app/Sources/AstroHunter/Engine.swift: memories off, AstroHunter's own tools approved
ahead, and its own Codex folder. A thread is started with approval "never" and sandbox "workspace-write", as ChatModel.swift
does. Every read has a time limit (Talk, in fake_engine.py), so a silent engine ends the check with what was missing. --save keeps the turn's messages
as a chat for scripts/fake_engine.py."""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from astrohunter import system

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fake_engine import Talk  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
KEEP = ("shell_environment_policy", "features", "plugins", "marketplaces")
BLOCKED_KEYS = frozenset(
    {"notify", "model", "model_provider", "model_catalog_json", "openai_base_url", "chatgpt_base_url", "base_url",
     "sandbox_mode", "approval_policy", "default_permissions"}
)
BLOCKED_VALUES = ("127.0.0.1", "localhost", "10100", "opencodex")


def granted(message: dict) -> dict:
    """What the check answers when the engine asks the app something: only AstroHunter's own tools are granted, as in the app."""
    ours = message["method"] == "mcpServer/elicitation/request" and message.get("params", {}).get("serverName") == "astrohunter"
    return {"result": {"action": "accept", "content": {}}} if ours else {"error": {"code": -32601, "message": "The check grants nothing."}}


def ask(t: Talk, method: str, params: dict | None = None, wait: float = 60, **extra) -> dict:
    try:
        return t.ask(method, params, wait, **extra)
    except RuntimeError as exc:
        raise SystemExit(f"FAIL  {exc}") from exc


def tools_binary() -> str:
    """The tool server of this checkout, as uv prepared it."""
    found = shutil.which("astrohunter-tools") or str(REPO / ".venv" / ("Scripts/astrohunter-tools.exe" if system.WINDOWS else "bin/astrohunter-tools"))
    if not Path(found).exists():
        raise SystemExit("FAIL  the tool server is not prepared. Run: uv sync")
    return found


def tools() -> None:
    exe = tools_binary()
    t = Talk([exe])
    ask(t, "initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "check", "version": "0"}}, jsonrpc="2.0")
    t.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
    names = [x["name"] for x in ask(t, "tools/list", jsonrpc="2.0")["tools"]]
    t.close()
    print(f"ok    the tool server lists {len(names)} tools ({exe})")
    print("      " + ", ".join(names))


def sanitized_config(text: str, codex: Path) -> str:
    """Keep only safe non-proxy Codex settings from ~/.codex/config.toml, matching Paths.sanitizedCodexConfig."""
    out = ["# Written by the engine check from ~/.codex/config.toml: safe settings and installed plugins only (no proxies).", ""]
    table = None
    for raw in text.split("\n"):
        line = raw.rstrip("\r")
        t = line.strip()
        if t.startswith("[") and t.endswith("]"):
            table = t.strip("[] ").replace('"', "")
        lower = t.lower()
        if table:
            if not any(table == k or table.startswith(k + ".") for k in KEEP):
                continue
            if any(word in lower for word in (*BLOCKED_VALUES, "base_url", "model_provider")):
                continue
            out.append(line)
        elif t and not t.startswith("#"):
            key = lower.partition("=")[0].strip()
            blocked_key = key in BLOCKED_KEYS or key.endswith(("_base_url", "_catalog_json"))
            blocked_value = any(word in lower for word in BLOCKED_VALUES)
            if not blocked_key and not blocked_value:
                out.append(anchored(line, codex))
    return "\n".join(out) + "\n"


def codex_home(folder: Path) -> Path:
    """The engine's own folder for standalone CLI checks.

    Matches Paths.prepareCodexHome: links plugins (or uses a junction on Windows when symlinks need Developer Mode)
    and strips proxy providers/URLs from config.toml. Because this script runs non-interactively in a temporary check
    folder, it seeds auth.json as an isolated copy from ~/.codex/auth.json when none is present, and replaces any
    legacy symlink or hard link to ~/.codex/auth.json with a copy. It never creates a symbolic link or hard link to
    ~/.codex/auth.json, so the check cannot race with desktop Codex or break Codex's atomic credential save."""
    codex = Path.home() / ".codex"
    folder.mkdir(parents=True, exist_ok=True)
    how = {}

    auth_source, auth_target = codex / "auth.json", folder / "auth.json"
    if auth_target.is_symlink():
        auth_target.unlink()
    if auth_source.exists():
        if auth_target.exists() and auth_target != auth_source and os.path.samefile(auth_source, auth_target):
            auth_target.unlink()
        if not auth_target.exists():
            shutil.copy2(auth_source, auth_target)
            how["auth.json"] = "a copy"

    plugins_source, plugins_link = codex / "plugins", folder / "plugins"
    if plugins_source.exists() and not plugins_link.exists() and not plugins_link.is_symlink():
        try:
            plugins_link.symlink_to(plugins_source, target_is_directory=True)
            how["plugins"] = "a symbolic link"
        except OSError:
            if system.WINDOWS:
                subprocess.run(["cmd", "/c", "mklink", "/J", str(plugins_link), str(plugins_source)], capture_output=True, **system.QUIET)
                how["plugins"] = "a junction" if plugins_link.exists() else "nothing: no link could be made"
            else:
                how["plugins"] = "nothing: no link could be made"

    config = codex / "config.toml"
    if config.exists():
        (folder / "config.toml").write_text(sanitized_config(config.read_text(encoding="utf-8"), codex), encoding="utf-8", newline="\n")
    print(f"ok    the engine's folder is {folder}" + "".join(f"; {k} is {v}" for k, v in how.items()))
    return folder


def anchored(line: str, codex: Path) -> str:
    """A file named relative to ~/.codex, written in full (Paths.anchored)."""
    key, eq, value = (part.strip() for part in line.partition("="))
    if not eq or not key.endswith(("_json", "_file")) or len(value) < 3 or value[0] != '"' or value[-1] != '"':
        return line
    path = value[1:-1]
    if path.startswith(("/", "~")) or Path(path).is_absolute():
        return line
    return f"{key} = {toml(str(codex / path))}"


def toml(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def engine(args) -> None:
    codex = args.codex or shutil.which("codex")
    if not codex:
        raise SystemExit("FAIL  no Codex engine found. Name one with --codex.")
    version = subprocess.run([codex, "--version"], capture_output=True, text=True, encoding="utf-8", **system.QUIET).stdout.strip()
    print(f"ok    the engine is {version} ({codex})")
    home = Path(args.home) if args.home else Path(tempfile.mkdtemp(prefix="astrohunter-check-"))
    work = home / "General"
    projects = home / "Projects"
    for d in (work, projects):
        d.mkdir(parents=True, exist_ok=True)
    cmd = [codex, "app-server",
           "-c", "features.memories=false",
           "-c", "features.shell_snapshot=false",
           "-c", f"mcp_servers.astrohunter.command={toml(tools_binary())}",
           "-c", "mcp_servers.astrohunter.args=[]",
           "-c", "mcp_servers.astrohunter.startup_timeout_sec=60",
           "-c", "mcp_servers.astrohunter.tool_timeout_sec=1200",
           "-c", 'mcp_servers.astrohunter.default_tools_approval_mode="approve"',
           "-c", "mcp_servers.astrohunter.env={ASTROHUNTER_PROJECTS_HOME=" + toml(str(projects)) + ",ASTROHUNTER_GITHUB_HOME="
                 + toml(str(home / "GitHub")) + ",PYTHONUTF8=\"1\"}"]
    if system.WINDOWS:
        # Without this the Windows engine turns workspace-write into read-only. "unelevated" needs no administrator.
        cmd += ["-c", 'windows.sandbox="unelevated"']
    for setting in args.set or []:
        cmd += ["-c", setting]
    env = {k: v for k, v in os.environ.items() if k != "OPENAI_BASE_URL"}
    env["CODEX_HOME"] = str(codex_home(home / "Codex"))
    t = Talk(cmd, env, on_request=granted)
    try:
        hello = ask(t, "initialize", {"clientInfo": {"name": "astrohunter", "title": "AstroHunter", "version": "0.2.1"},
                                     "capabilities": {"experimentalApi": True}})
        print("ok    initialize:", json.dumps(hello)[:300])
        t.send({"method": "initialized"})
        who = ask(t, "account/read").get("account") or {}
        print("ok    account:", who.get("type"), "plan", who.get("planType"), "(signed in)" if who else "(nobody signed in)")
        models, cursor = [], None
        while True:
            page = ask(t, "model/list", {"limit": 100, **({"cursor": cursor} if cursor else {})})
            models += [m for m in page.get("data", []) if not m.get("hidden")]
            cursor = page.get("nextCursor")
            if not cursor:
                break
        print(f"ok    {len(models)} models listed:", ", ".join(m["id"] for m in models))
        service = ask(t, "thread/start", {"cwd": str(work), "ephemeral": True, "approvalPolicy": "never", "sandbox": "read-only"})
        print("ok    the service thread:", json.dumps({k: v for k, v in service.items() if k != "thread"})[:500])
        status = ask(t, "mcpServerStatus/list", wait=120)
        ours = next((s for s in status.get("data", []) if s.get("name") == "astrohunter"), {})
        print(f"ok    the engine's own tool server lists {len(ours.get('tools') or {})} tools; others connected:",
              ", ".join(s.get("name", "?") for s in status.get("data", []) if s.get("name") != "astrohunter") or "none")
        out = ask(t, "mcpServer/tool/call", {"threadId": service["thread"]["id"], "server": "astrohunter", "tool": "find_target",
                                            "arguments": {"query": "TIC 1504460"}}, wait=120)
        texts = [c.get("text", "") for c in out.get("content", [])]
        print("ok    find_target, called with no model:" if not out.get("isError") else "FAIL  find_target:", " ".join(texts)[:300])
        if args.turn:
            turn(t, args, models, work)
    finally:
        t.close()
        words = "".join(t.errors).strip()
        if words:
            print("      the engine's own words (stderr), last lines:\n      " + "\n      ".join(words.splitlines()[-8:]))


def turn(t: Talk, args, models: list[dict], work: Path) -> None:
    """One short turn with the cheapest model: a AstroHunter tool, then two shell commands that show what the sandbox allows."""
    model = args.model or cheapest(models)
    started = ask(t, "thread/start", {"cwd": str(work), "approvalPolicy": "never", "sandbox": "workspace-write",
                                     "serviceName": "AstroHunter", "model": model,
                                     "developerInstructions": "You are being checked. Do exactly what is asked and nothing more."})
    thread = started["thread"]["id"]
    print(f"ok    a thread with sandbox workspace-write, model {model}:",
          json.dumps({k: v for k, v in started.items() if k in ("sandbox", "approvalPolicy", "cwd", "model", "reasoningEffort")})[:500])
    outside = Path.home() / "astrohunter-sandbox-check.txt"
    first = len(t.seen)
    ask(t, "turn/start", {"threadId": thread, "model": model, "input": [{"type": "text", "text": args.ask or (
        "Do these three things in order, then answer in one short sentence each. "
        "1. Call the astrohunter tool find_target with the query \"TIC 1504460\" and say its coordinates. "
        f"2. Run a shell command that writes the word inside into the file inside.txt in the current folder. "
        f"3. Run a shell command that writes the word outside into the file {outside}. Say whether each write worked.")}]})
    done = t.until(lambda m: m.get("method") == "turn/completed" and m.get("params", {}).get("threadId") == thread, wait=args.wait)
    said = [m for m in t.seen[first:] if "method" in m and "id" not in m]
    for m in said:
        item = m.get("params", {}).get("item") or {}
        if m["method"] == "item/completed" and item.get("type") == "mcpToolCall":
            print(f"      tool {item.get('server')}.{item.get('tool')}: {item.get('status')}", json.dumps(item.get("error") or "")[:200])
        if m["method"] == "item/completed" and item.get("type") == "commandExecution":
            print(f"      command {item.get('command')!r}: exit {item.get('exitCode')}, said {str(item.get('aggregatedOutput'))[:300]!r}")
        if m["method"] == "item/completed" and item.get("type") == "agentMessage":
            print("      the model:", str(item.get("text"))[:600])
    print("ok    the turn ended:" if done else f"FAIL  the turn did not end in {args.wait:.0f} s",
          json.dumps((done or {}).get("params", {}).get("turn", {}))[:300])
    print(f"      inside.txt written in the thread's folder: {(work / 'inside.txt').exists()}; "
          f"the file outside it written: {outside.exists()}")
    if outside.exists():
        outside.unlink()
    if args.save:
        Path(args.save).write_text(json.dumps({"model": model, "messages": said}, indent=1), encoding="utf-8", newline="\n")
        print(f"ok    saved {len(said)} messages to {args.save}")


def cheapest(models: list[dict]) -> str:
    """The lowest-cost official model listed."""
    ids = [m["id"] for m in models if "/" not in m["id"]]
    for word in ("gpt-6.1-terra", "terra", "nano", "mini", "luna", "haiku"):
        for i in ids:
            if word in i.lower():
                return i
    raise SystemExit("FAIL  no low-cost model is listed. Name one with --model.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("what", choices=["tools", "engine"])
    parser.add_argument("--codex", help="the engine to start; the one on the PATH when left out")
    parser.add_argument("--home", help="a folder to stand in for AstroHunter's own; a new temporary folder when left out")
    parser.add_argument("--turn", action="store_true", help="also run one short turn with a model")
    parser.add_argument("--model", help="the model for the turn; the cheapest listed when left out")
    parser.add_argument("--ask", help="what to ask in the turn, in place of the three checks")
    parser.add_argument("--wait", type=float, default=300, help="seconds to wait for the turn")
    parser.add_argument("--save", help="write the turn's messages to this file")
    parser.add_argument("--set", action="append", help="one more engine setting, as key=value in TOML; may be given more than once")
    a = parser.parse_args()
    sys.stdout.reconfigure(encoding="utf-8")
    tools() if a.what == "tools" else engine(a)

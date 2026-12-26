"""A stand-in for the Codex engine, so the apps and their tests can run a chat without a model or an account.

It speaks the protocol of codex app-server over standard input and output, one JSON message per line, and takes the same
arguments, so an app starts it in place of the engine:

    python scripts/fake_engine.py app-server -c mcp_servers.astrohunter.command="..." ...

A turn replays a saved chat from tests/fixtures/shared/engine (or the folder in ASTROHUNTER_FAKE_CHATS): the one whose
"when" words are in the message, else find-target. Tool calls the app makes itself (mcpServer/tool/call) go to the real
tool server named in the arguments, so everything but the model is real. Chats are kept in CODEX_HOME/fake-threads.json.
ASTROHUNTER_FAKE_ACCOUNT=none starts signed out. It needs nothing but Python."""

from __future__ import annotations

import json
import os
import queue
import subprocess
import sys
import threading
import time
import uuid
from pathlib import Path

CHATS = Path(os.environ.get("ASTROHUNTER_FAKE_CHATS") or Path(__file__).resolve().parent.parent / "tests" / "fixtures" / "shared" / "engine")
QUIET = {"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {}   # no console window on Windows
MODELS = [
    {"id": "gpt-6.1-terra", "displayName": "GPT-6.1 Terra", "isDefault": True, "hidden": False,
     "inputModalities": ["text", "image"], "defaultReasoningEffort": "medium",
     "supportedReasoningEfforts": [{"reasoningEffort": "low", "description": "Fast answers"},
                                   {"reasoningEffort": "medium", "description": "Balanced"},
                                   {"reasoningEffort": "high", "description": "Careful work"}]},
    {"id": "gpt-6-luna", "displayName": "GPT-6 Luna", "isDefault": False, "hidden": False,
     "inputModalities": ["text", "image"], "defaultReasoningEffort": "low",
     "supportedReasoningEfforts": [{"reasoningEffort": "low", "description": "Fast answers"}]},
]
RATE_LIMITS = {"limitId": "codex", "primary": {"usedPercent": 36, "windowDurationMins": 10080, "resetsAt": 1796519881},
               "secondary": None, "credits": {"hasCredits": True, "unlimited": False, "balance": None}}


class Talk:
    """A program spoken to in JSON lines, with a time limit on every answer."""

    def __init__(self, cmd: list[str], env: dict | None = None, on_request=None):
        self.p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env,
                                  text=True, encoding="utf-8", **QUIET)
        self.lines: queue.Queue = queue.Queue()
        self.seen: list[dict] = []
        self.errors: list[str] = []
        self.on_request = on_request   # what to answer when the program asks something: (message) -> a result or an error
        self.next_id = 0
        threading.Thread(target=self._read, daemon=True).start()
        threading.Thread(target=lambda: self.errors.extend(self.p.stderr), daemon=True).start()

    def _read(self) -> None:
        for line in self.p.stdout:
            try:
                self.lines.put(json.loads(line))
            except ValueError:
                continue
        self.lines.put(None)

    def send(self, message: dict) -> None:
        self.p.stdin.write(json.dumps(message) + "\n")
        self.p.stdin.flush()

    def until(self, wanted, wait: float = 60) -> dict | None:
        """The first message wanted() accepts, or None when the time is up or the program has stopped."""
        deadline = time.time() + wait
        while time.time() < deadline:
            try:
                got = self.lines.get(timeout=max(0.05, deadline - time.time()))
            except queue.Empty:
                return None
            if got is None:
                return None
            self.seen.append(got)
            if "id" in got and "method" in got and self.on_request:
                self.send({"id": got["id"], **self.on_request(got)})
            if wanted(got):
                return got
        return None

    def ask(self, method: str, params: dict | None = None, wait: float = 60, **extra) -> dict:
        """The result of one request. Raises RuntimeError with the program's own words when it fails or stays silent."""
        self.next_id += 1
        n = self.next_id
        self.send({**extra, "id": n, "method": method, "params": params or {}})
        got = self.until(lambda m: m.get("id") == n and "method" not in m, wait)
        if got is None:
            raise RuntimeError(f"{method}: no answer in {wait:.0f} s. Last words: {''.join(self.errors)[-600:]}")
        if "error" in got:
            raise RuntimeError(f"{method}: {json.dumps(got['error'])[:600]}")
        return got.get("result") or {}

    def close(self) -> None:
        if self.p.poll() is None:
            try:
                if self.p.stdin:
                    self.p.stdin.close()
            except OSError:
                pass
            self.p.terminate()
            try:
                self.p.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.p.kill()
                self.p.wait(timeout=3)
        for stream in (self.p.stdin, self.p.stdout, self.p.stderr):
            if stream:
                try:
                    stream.close()
                except OSError:
                    pass


def settings(argv: list[str]) -> dict:
    """The -c key=value arguments, with values read as the little TOML the apps write: strings, numbers, lists and one table."""
    out = {}
    for flag, pair in zip(argv, argv[1:]):
        if flag == "-c" and "=" in pair:
            key, value = pair.split("=", 1)
            out[key] = toml(value)
    return out


def toml(value: str):
    value = value.strip()
    if value.startswith('"'):
        return json.loads(value)   # the apps escape \ and " as JSON does
    if value.startswith("["):
        return [toml(v) for v in split(value[1:-1])]
    if value.startswith("{"):
        return {k.strip(): toml(v) for k, v in (pair.split("=", 1) for pair in split(value[1:-1]))}
    return {"true": True, "false": False}.get(value, value)


def split(text: str) -> list[str]:
    """Split on commas that are outside quotes."""
    parts, word, quoted, escaped = [], "", False, False
    for c in text:
        if c == "," and not quoted:
            parts.append(word)
            word = ""
            continue
        word += c
        quoted = quoted != (c == '"' and not escaped)
        escaped = c == "\\" and not escaped
    return [p for p in parts + [word] if p.strip()]


class Engine:
    def __init__(self, argv: list[str]):
        self.settings = settings(argv)
        self.home = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
        self.store = self.home / "fake-threads.json"
        if self.store.exists():
            try:
                loaded = json.loads(self.store.read_text(encoding="utf-8"))
                self.threads = loaded if isinstance(loaded, dict) else {}
            except (OSError, ValueError):
                self.threads = {}
        else:
            self.threads = {}
        self.account_type = os.environ.get("ASTROHUNTER_FAKE_ACCOUNT", "chatgpt")
        self.signed_in = self.account_type != "none"
        self.tools: Talk | None = None
        self.stopped: set[str] = set()
        self.writing = threading.Lock()
        self.saving = threading.Lock()

    # -- talking to the app

    def say(self, message: dict) -> None:
        with self.writing:
            sys.stdout.write(json.dumps(message) + "\n")
            sys.stdout.flush()

    def run(self) -> None:
        for line in sys.stdin:
            try:
                message = json.loads(line)
            except ValueError:
                continue
            if "id" in message and "method" in message:
                # Each request has its own thread, so a slow tool does not hold up the rest, as in the engine.
                threading.Thread(target=self.answer, args=(message,), daemon=True).start()

    def answer(self, message: dict) -> None:
        handler = getattr(self, message["method"].replace("/", "_"), None)
        try:
            if handler is None:
                raise LookupError(f"The stand-in engine does not know {message['method']}.")
            self.say({"id": message["id"], "result": handler(message.get("params") or {}) or {}})
        except Exception as exc:
            self.say({"id": message["id"], "error": {"code": -32601 if isinstance(exc, LookupError) else -32000, "message": str(exc)}})

    def save(self) -> None:
        # The title and the visible reply can finish together. Publish each snapshot before the next writer starts.
        with self.saving:
            self.home.mkdir(parents=True, exist_ok=True)
            tmp = self.store.with_suffix(".tmp")
            tmp.write_text(json.dumps({k: v for k, v in self.threads.items() if not v.get("ephemeral")}, indent=1), encoding="utf-8")
            os.replace(tmp, self.store)

    # -- the account and what is offered

    def initialize(self, p):
        return {"userAgent": "fake-engine/1 (stand-in for codex app-server)", "codexHome": str(self.home),
                "platformFamily": "windows" if os.name == "nt" else "unix", "platformOs": sys.platform}

    def account_read(self, p):
        account = {"type": "apiKey"} if self.account_type == "apiKey" else {"type": "chatgpt", "email": "person@example.org", "planType": "plus"}
        return {"account": account if self.signed_in else None,
                "requiresOpenaiAuth": True}

    def account_login_start(self, p):
        self.signed_in = True
        self.account_type = p.get("type", "chatgpt")
        return {} if p.get("type") == "apiKey" else {"loginId": "fake", "authUrl": "https://example.org/astrohunter-fake-sign-in"}

    def account_logout(self, p):
        self.signed_in = False
        return {}

    def account_rateLimits_read(self, p):
        return {"rateLimits": RATE_LIMITS}

    def model_list(self, p):
        return {"data": MODELS, "nextCursor": None}

    def plugin_installed(self, p):
        return {"marketplaces": []}

    def permissionProfile_list(self, p):
        data = [
            {"id": ":read-only", "description": None, "allowed": True},
            {"id": ":workspace", "description": None, "allowed": True},
            {"id": ":danger-full-access", "description": None, "allowed": True},
        ]
        if self.settings.get("default_permissions"):
            for pid in ("astrohunter", "astrohunter_readonly"):
                if f"permissions.{pid}.extends" in self.settings:
                    data.append({"id": pid, "description": None, "allowed": True})
        return {"data": data, "nextCursor": None}

    # -- AstroHunter's tools, which are real

    def tool_server(self) -> Talk:
        if self.tools is None:
            command = self.settings.get("mcp_servers.astrohunter.command")
            if not command:
                raise RuntimeError("No tool server was named (mcp_servers.astrohunter.command).")
            env = {**os.environ, **{k: str(v) for k, v in (self.settings.get("mcp_servers.astrohunter.env") or {}).items()}}
            self.tools = Talk([command, *(self.settings.get("mcp_servers.astrohunter.args") or [])], env)
            self.tools.ask("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                          "clientInfo": {"name": "fake-engine", "version": "1"}}, jsonrpc="2.0")
            self.tools.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        return self.tools

    def mcpServerStatus_list(self, p):
        with self.writing_tools:
            listed = self.tool_server().ask("tools/list", jsonrpc="2.0")["tools"]
        return {"data": [{"name": "astrohunter", "tools": {t["name"]: t for t in listed}, "authStatus": "unsupported"}], "nextCursor": None}

    writing_tools = threading.Lock()   # one request to the tool server at a time: Talk reads answers in order

    def mcpServer_tool_call(self, p):
        if p.get("server") != "astrohunter":
            raise RuntimeError(f"The stand-in engine has no tool server named {p.get('server')}.")
        with self.writing_tools:
            return self.tool_server().ask("tools/call", {"name": p["tool"], "arguments": p.get("arguments") or {}}, wait=1200, jsonrpc="2.0")

    # -- chats

    def thread(self, p) -> dict:
        found = self.threads.get(p.get("threadId", ""))
        if not found:
            raise RuntimeError(f"No chat {p.get('threadId')}.")
        return found

    def shown(self, t: dict, turns: bool = False) -> dict:
        return {**{k: v for k, v in t.items() if k != "turns"}, "status": {"type": "idle"}, "turns": t["turns"] if turns else []}

    def thread_start(self, p):
        now = int(time.time())
        perm = p.get("permissions")
        asked = p.get("sandbox") or ("workspace-write" if perm == "astrohunter" else "read-only")
        t = {"id": str(uuid.uuid4()), "cwd": p.get("cwd") or os.getcwd(), "preview": "", "name": None, "ephemeral": bool(p.get("ephemeral")),
             "archived": False, "model": p.get("model") or MODELS[0]["id"], "createdAt": now, "updatedAt": now, "source": "vscode",
             "modelProvider": "openai", "turns": [], "goal": None}
        self.threads[t["id"]] = t
        self.save()
        self.say({"method": "thread/started", "params": {"thread": self.shown(t)}})
        sandbox = {"type": "workspaceWrite", "writableRoots": [], "networkAccess": False} if asked == "workspace-write" else {"type": "readOnly", "networkAccess": False}
        out = {"thread": self.shown(t), "model": t["model"], "modelProvider": "openai", "cwd": t["cwd"],
               "approvalPolicy": p.get("approvalPolicy", "on-request"), "sandbox": sandbox, "reasoningEffort": "medium"}
        if perm:
            out["activePermissionProfile"] = {"id": perm, "extends": ":workspace" if perm == "astrohunter" else ":read-only"}
        return out

    def thread_resume(self, p):
        t = self.thread(p)
        return {"thread": self.shown(t, turns=True), "model": t["model"], "cwd": t["cwd"]}

    def thread_read(self, p):
        return {"thread": self.shown(self.thread(p), turns=bool(p.get("includeTurns")))}

    def thread_turns_list(self, p):
        return {"data": self.thread(p)["turns"], "nextCursor": None}

    def thread_list(self, p):
        found = [t for t in self.threads.values() if not t.get("ephemeral") and bool(t.get("archived")) == bool(p.get("archived"))
                 and (not p.get("cwd") or os.path.normcase(os.path.normpath(t["cwd"])) == os.path.normcase(os.path.normpath(p["cwd"])))
                 and t["turns"]]   # as in the engine, a chat is listed once it holds a message
        found.sort(key=lambda t: -t["updatedAt"])
        return {"data": [self.shown(t) for t in found[: int(p.get("limit") or 50)]], "nextCursor": None}

    def thread_name_set(self, p):
        self.thread(p)["name"] = p.get("name")
        self.save()

    def thread_archive(self, p):
        self.thread(p)["archived"] = True
        self.save()

    def thread_unarchive(self, p):
        self.thread(p)["archived"] = False
        self.save()

    def thread_fork(self, p):
        old = self.thread(p)
        t = {**json.loads(json.dumps(old)), "id": str(uuid.uuid4()), "cwd": p.get("cwd") or old["cwd"], "archived": False,
             "updatedAt": int(time.time()), "forkedFromId": old["id"]}
        self.threads[t["id"]] = t
        self.save()
        return {"thread": self.shown(t, turns=True), "model": t["model"], "cwd": t["cwd"]}

    def thread_rollback(self, p):
        t = self.thread(p)
        t["turns"] = t["turns"][: max(0, len(t["turns"]) - int(p.get("numTurns") or 1))]
        self.save()
        return {"thread": self.shown(t, turns=True)}

    def thread_compact_start(self, p):
        self.thread(p)

    def thread_goal_get(self, p):
        return {"goal": self.thread(p).get("goal")}

    def thread_goal_set(self, p):
        t = self.thread(p)
        goal = {**(t.get("goal") or {"objective": ""}), **{k: p[k] for k in ("objective", "status") if k in p}}
        t["goal"] = goal
        self.save()
        self.say({"method": "thread/goal/updated", "params": {"threadId": t["id"], "goal": goal}})
        return {"goal": goal}

    # -- a turn: the saved chat, replayed

    def chat_for(self, text: str) -> dict:
        chats = [json.loads(f.read_text(encoding="utf-8")) for f in sorted(CHATS.glob("*.json")) if not f.name.endswith(".expected.json")]
        chats = [c for c in chats if "messages" in c]
        for chat in chats:
            if any(word.lower() in text.lower() for word in chat.get("when", [])):
                return chat
        return next((c for c in chats if c.get("name") == "find-target"), chats[0])

    def turn_start(self, p):
        t = self.thread(p)
        text = "\n".join(part.get("text", "") for part in p.get("input", []) if part.get("type") == "text")
        turn = {"id": str(uuid.uuid4()), "items": [], "status": "inProgress", "error": None, "startedAt": int(time.time())}
        threading.Thread(target=self.replay, args=(t, turn, text, self.chat_for(text)), daemon=True).start()
        return {"turn": turn}

    def turn_steer(self, p):
        self.thread(p)
        return {"turnId": p.get("expectedTurnId")}

    def turn_interrupt(self, p):
        self.stopped.add(p.get("turnId", ""))

    def replay(self, t: dict, turn: dict, text: str, chat: dict) -> None:
        pause = float(os.environ.get("ASTROHUNTER_FAKE_PAUSE", "0.01"))
        fill = lambda value: json.loads(json.dumps(value).replace("{thread}", t["id"]).replace("{turn}", turn["id"])
                                        .replace("{text}", json.dumps(text)[1:-1]).replace("{cwd}", json.dumps(t["cwd"])[1:-1]))
        items = {}
        for message in chat["messages"]:
            message = fill(message)
            last = message["method"] == "turn/completed"
            if turn["id"] in self.stopped and not last:
                continue
            item = message.get("params", {}).get("item")
            if message["method"] == "item/completed" and item:
                items[item["id"]] = item
            if last:
                done = message["params"]["turn"]
                done["items"] = list(items.values())
                if turn["id"] in self.stopped:
                    done["status"] = "interrupted"
                t["turns"].append(done)
                t["preview"] = t["preview"] or text[:200]
                t["updatedAt"] = int(time.time())
                self.save()
            self.say(message)
            time.sleep(pause)


if __name__ == "__main__":
    if sys.argv[1:] == ["--version"]:
        sys.exit(print("codex-cli 0.0.0-stand-in"))
    if len(sys.argv) < 2 or sys.argv[1] != "app-server":
        sys.exit("usage: fake_engine.py app-server [-c key=value ...]")
    for stream in (sys.stdin, sys.stdout):
        stream.reconfigure(encoding="utf-8", newline="\n")
    Engine(sys.argv[2:]).run()

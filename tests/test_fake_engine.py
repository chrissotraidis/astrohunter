"""The stand-in engine (scripts/fake_engine.py): it answers as codex app-server does, replays a saved chat in which the
agent calls a tool, and passes the app's own tool calls to the real tool server. No model and no network."""

import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from fake_engine import Talk, settings  # noqa: E402


@pytest.fixture
def engine(tmp_path):
    """The stand-in engine, started as the apps start the real one, with this checkout's tool server."""
    quoted = '"' + sys.executable.replace("\\", "\\\\") + '"'
    t = Talk([sys.executable, str(ROOT / "scripts" / "fake_engine.py"), "app-server",
              "-c", "features.memories=false",
              "-c", f"mcp_servers.astrohunter.command={quoted}",
              "-c", 'mcp_servers.astrohunter.args=["-m","astrohunter.server"]',
              "-c", 'mcp_servers.astrohunter.env={ASTROHUNTER_PROJECTS_HOME="' + str(tmp_path / "projects").replace("\\", "\\\\") + '",PYTHONUTF8="1"}'],
             {**os.environ, "CODEX_HOME": str(tmp_path / "codex"), "ASTROHUNTER_FAKE_PAUSE": "0"})
    t.ask("initialize", {"clientInfo": {"name": "astrohunter", "title": "AstroHunter", "version": "test"}, "capabilities": {"experimentalApi": True}})
    t.send({"method": "initialized"})
    yield t
    t.close()


def test_a_saved_chat_is_replayed_with_its_tool_call(engine, tmp_path):
    """A turn sends the saved messages in order: the agent's words in pieces, the tool call with its result, the end."""
    assert engine.ask("account/read")["account"]["type"] == "chatgpt"
    assert any(m["id"] == "primary/gpt-6.1-terra" for m in engine.ask("model/list", {"limit": 100})["data"])
    started = engine.ask("thread/start", {"cwd": str(tmp_path), "approvalPolicy": "never", "sandbox": "workspace-write"})
    thread = started["thread"]["id"]
    assert started["sandbox"]["type"] == "workspaceWrite" and started["approvalPolicy"] == "never"
    assert engine.ask("thread/list", {"cwd": str(tmp_path)})["data"] == []   # a chat is listed once it holds a message

    first = len(engine.seen)
    turn = engine.ask("turn/start", {"threadId": thread, "input": [{"type": "text", "text": "Where is “Poverty Point”?"}]})["turn"]["id"]
    done = engine.until(lambda m: m.get("method") == "turn/completed", wait=20)
    assert done and done["params"]["turn"]["id"] == turn and done["params"]["turn"]["status"] == "completed"
    said = [m for m in engine.seen[first:] if "method" in m]
    assert all(m["params"].get("threadId", thread) == thread for m in said)
    items = [m["params"]["item"] for m in said if m["method"] == "item/completed"]
    assert [i["type"] for i in items] == ["userMessage", "agentMessage", "mcpToolCall", "reasoning", "agentMessage"]
    assert items[0]["content"][0]["text"] == "Where is “Poverty Point”?"   # the message comes back as it was sent
    call = items[2]
    assert (call["server"], call["tool"], call["status"]) == ("astrohunter", "find_place", "completed")
    assert "Louisiana" in call["result"]["content"][0]["text"]
    for message in (items[1], items[4]):   # the pieces of each answer add up to the whole
        pieces = [m["params"]["delta"] for m in said if m["method"] == "item/agentMessage/delta" and m["params"]["itemId"] == message["id"]]
        assert "".join(pieces) == message["text"]

    listed = engine.ask("thread/list", {"cwd": str(tmp_path)})["data"]
    assert [t["id"] for t in listed] == [thread] and listed[0]["preview"].startswith("Where is")
    turns = engine.ask("thread/read", {"threadId": thread, "includeTurns": True})["thread"]["turns"]
    assert len(turns) == 1 and len(turns[0]["items"]) == 5


def test_the_apps_own_tool_calls_reach_the_real_tools(engine):
    """Listing the tools and calling one go to the tool server itself, started as the engine starts it."""
    servers = engine.ask("mcpServerStatus/list", wait=120)["data"]
    assert [s["name"] for s in servers] == ["astrohunter"]
    assert len(servers[0]["tools"]) == 105 and "find_target" in servers[0]["tools"]   # 68 from Dighouse, 4 for the archives (G3), 3 for predictions (G4), 1 to decide (G5), 1 for the blink (G6), 2 for checks (G7), 1 for second opinions (G8), 1 for the examples and 2 for choosing targets (G9) 1 for coverage (G10) and 4 for the scorecard (G12) 2 for the light curve (V1) 1 for the pixels (V2) 2 for the blink (V3) 2 for the sky map (V4) 3 for the batch (V5) 4 more tools (V6) and 3 for practice (V7)
    thread = engine.ask("thread/start", {"ephemeral": True, "approvalPolicy": "never"})["thread"]["id"]
    out = engine.ask("mcpServer/tool/call", {"threadId": thread, "server": "astrohunter", "tool": "feature_guide", "arguments": {}}, wait=120)
    assert not out.get("isError") and "Charcoal hearth" in out["content"][0]["text"]
    with pytest.raises(RuntimeError, match="does not know"):
        engine.ask("not/a/method")


def test_the_engines_settings_are_read_as_the_apps_write_them():
    """Paths with spaces and backslashes, a list, and the table of folders for the tool server."""
    got = settings(["-c", r'mcp_servers.astrohunter.command="C:\\Users\\A Person\\tools-env\\Scripts\\astrohunter-tools.exe"',
                    "-c", "mcp_servers.astrohunter.args=[]", "-c", "features.memories=false",
                    "-c", r'mcp_servers.astrohunter.env={ASTROHUNTER_PROJECTS_HOME="C:\\Users\\A Person\\AstroHunter",ASTROHUNTER_CLAUDE="C:\\a,b\\claude.cmd"}'])
    assert got["mcp_servers.astrohunter.command"] == r"C:\Users\A Person\tools-env\Scripts\astrohunter-tools.exe"
    assert got["mcp_servers.astrohunter.args"] == [] and got["features.memories"] is False
    assert got["mcp_servers.astrohunter.env"] == {"ASTROHUNTER_PROJECTS_HOME": r"C:\Users\A Person\AstroHunter", "ASTROHUNTER_CLAUDE": r"C:\a,b\claude.cmd"}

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
    assert any(m["id"] == "gpt-6.1-terra" for m in engine.ask("model/list", {"limit": 100})["data"])
    started = engine.ask("thread/start", {"cwd": str(tmp_path), "approvalPolicy": "never", "sandbox": "workspace-write"})
    thread = started["thread"]["id"]
    assert started["sandbox"]["type"] == "workspaceWrite" and started["approvalPolicy"] == "never"
    assert engine.ask("thread/list", {"cwd": str(tmp_path)})["data"] == []   # a chat is listed once it holds a message

    first = len(engine.seen)
    turn = engine.ask("turn/start", {"threadId": thread, "input": [{"type": "text", "text": "Where is “TIC 1504460”?"}]})["turn"]["id"]
    # With ASTROHUNTER_FAKE_PAUSE=0 the replay thread can emit turn/completed before turn/start's response arrives.
    done = next((m for m in engine.seen[first:] if m.get("method") == "turn/completed"), None) or engine.until(lambda m: m.get("method") == "turn/completed", wait=20)
    assert done and done["params"]["turn"]["id"] == turn and done["params"]["turn"]["status"] == "completed"
    said = [m for m in engine.seen[first:] if "method" in m]
    assert all(m["params"].get("threadId", thread) == thread for m in said)
    items = [m["params"]["item"] for m in said if m["method"] == "item/completed"]
    assert [i["type"] for i in items] == ["userMessage", "agentMessage", "mcpToolCall", "reasoning", "agentMessage"]
    assert items[0]["content"][0]["text"] == "Where is “TIC 1504460”?"   # the message comes back as it was sent
    call = items[2]
    assert (call["server"], call["tool"], call["status"]) == ("astrohunter", "find_target", "completed")
    assert "131.96578" in call["result"]["content"][0]["text"]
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
    assert len(servers[0]["tools"]) == 91 and "find_target" in servers[0]["tools"]   # the astronomy tools, and no others
    thread = engine.ask("thread/start", {"ephemeral": True, "approvalPolicy": "never"})["thread"]["id"]
    out = engine.ask("mcpServer/tool/call", {"threadId": thread, "server": "astrohunter", "tool": "two_dip_orbits", "arguments": {"first_dip_btjd": 2261.124, "second_dip_btjd": 2993.842}}, wait=120)
    assert not out.get("isError") and "732.718" in out["content"][0]["text"]
    with pytest.raises(RuntimeError, match="does not know"):
        engine.ask("not/a/method")


def test_the_engines_settings_are_read_as_the_apps_write_them():
    """Paths with spaces and backslashes, a list, and the table of folders for the tool server."""
    got = settings(["-c", r'mcp_servers.astrohunter.command="C:\\Users\\A Person\\tools-env\\Scripts\\astrohunter-tools.exe"',
                    "-c", "mcp_servers.astrohunter.args=[]", "-c", "features.memories=false",
                    "-c", r'mcp_servers.astrohunter.env={ASTROHUNTER_PROJECTS_HOME="C:\\Users\\A Person\\AstroHunter",ASTROHUNTER_KEYS="C:\\a,b\\keys.json"}'])
    assert got["mcp_servers.astrohunter.command"] == r"C:\Users\A Person\tools-env\Scripts\astrohunter-tools.exe"
    assert got["mcp_servers.astrohunter.args"] == [] and got["features.memories"] is False
    assert got["mcp_servers.astrohunter.env"] == {"ASTROHUNTER_PROJECTS_HOME": r"C:\Users\A Person\AstroHunter", "ASTROHUNTER_KEYS": r"C:\a,b\keys.json"}


def test_mac_toolbox_lists_each_shared_tool_once():
    import asyncio
    import re
    from astrohunter import server

    guide = (ROOT / "app/Sources/AstroHunter/ToolGuide.swift").read_text()
    listed = re.findall(r'Tool\(name: "([^"]+)"', guide)
    assert sorted(listed) == sorted(t.name for t in asyncio.run(server.mcp.list_tools()))

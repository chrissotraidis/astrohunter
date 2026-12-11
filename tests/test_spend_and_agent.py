"""Offline tests for the provider-agnostic Python agent loop and API cost check (SAFE_LOOP S10)."""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

import httpx
import pytest

from astrohunter import agent, spend
from astrohunter.project import Project


def test_agent_hides_person_only_tools():
    names = {t["name"] for t in agent.tool_specs()}
    assert "find_target" in names
    assert "reasons_for_target" in names
    for hidden in agent.AGENT_HIDDEN_TOOLS:
        assert hidden not in names
    blocks, is_err = agent.execute_tool("decide_target", {})
    assert is_err is True and "reserved" in blocks[0]["text"]


def test_agent_anthropic_tool_loop_with_image_and_spend(tmp_path, monkeypatch):
    spend.reset_session()
    p = Project.create(tmp_path / "proj-ant", "TIC 1504460", "Check reasons.")
    keys = tmp_path / "keys.json"
    keys.write_text(json.dumps({"anthropic_api_key": "sk-ant-test"}), encoding="utf-8")
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(keys))
    monkeypatch.delenv("ASTROHUNTER_SPEND_CAP_USD", raising=False)

    def fake_exec(name: str, arguments: dict):
        assert name == "reasons_for_target"
        return [{"type": "text", "text": "{}"}, {"type": "image", "media_type": "image/png", "data": "AAAA"}], False

    monkeypatch.setattr(agent, "execute_tool", fake_exec)

    seen_requests = []

    def handle(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content)
        seen_requests.append(body)
        if len(seen_requests) == 1:
            return httpx.Response(200, json={
                "content": [{"type": "tool_use", "id": "tu_1", "name": "reasons_for_target", "input": {"project": str(p.root)}}],
                "usage": {"input_tokens": 1000, "output_tokens": 200},
            })
        return httpx.Response(200, json={
            "content": [{"type": "text", "text": "Checked the target reasons."}],
            "usage": {"input_tokens": 1200, "output_tokens": 100},
        })

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    events = []
    res = agent.run("Check reasons.", model="anthropic/claude-sonnet-5-5", project=p.root, cap_usd=1.0, on_event=events.append)
    assert res["status"] == "completed"
    assert res["turns"] == 2
    assert res["tool_calls"] == 1
    assert res["text"] == "Checked the target reasons."
    assert res["spend"]["calls"] == 2
    assert seen_requests[0]["system"][0]["cache_control"] == {"type": "ephemeral"}
    assert seen_requests[0]["tools"][-1]["cache_control"] == {"type": "ephemeral"}
    tool_msg = seen_requests[1]["messages"][-1]["content"][0]
    assert tool_msg["type"] == "tool_result" and tool_msg["tool_use_id"] == "tu_1"
    assert [b["type"] for b in tool_msg["content"]] == ["text", "image"]
    assert p.path("RESEARCH.md").exists()


def test_agent_openai_tool_loop_and_spend_cap_stop(tmp_path, monkeypatch):
    spend.reset_session()
    p = Project.create(tmp_path / "proj-oai", "TIC 1504460", "Check reasons.")
    keys = tmp_path / "keys.json"
    keys.write_text(json.dumps({"openai_api_key": "sk-openai-test"}), encoding="utf-8")
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(keys))
    monkeypatch.delenv("ASTROHUNTER_SPEND_CAP_USD", raising=False)

    monkeypatch.setattr(
        agent,
        "execute_tool",
        lambda name, args: ([{"type": "text", "text": "ok"}, {"type": "image", "media_type": "image/png", "data": "BBBB"}], False),
    )

    seen = []

    def handle(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        if len(seen) == 1:
            return httpx.Response(200, json={
                "output": [{"type": "function_call", "call_id": "call_1", "name": "reasons_for_target", "arguments": json.dumps({"project": str(p.root)})}],
                "usage": {"input_tokens": 1000, "output_tokens": 100},
            })
        return httpx.Response(200, json={
            "output_text": "Done on OpenAI.",
            "output": [{"type": "message", "content": [{"type": "output_text", "text": "Done on OpenAI."}]}],
            "usage": {"input_tokens": 1500, "output_tokens": 80},
        })

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    res = agent.run("Check target.", model="openai/gpt-6-luna", project=p.root, cap_usd=1.0)
    assert res["status"] == "completed" and res["text"] == "Done on OpenAI."
    types = [item.get("type") or item.get("role") for item in seen[1]["input"]]
    assert "function_call_output" in types
    assert seen[1]["input"][-1]["content"][1]["type"] == "input_image"

    # Set a tiny cap below already-recorded spend and verify immediate clean stop before any HTTP call.
    res2 = agent.run("Continue.", model="openai/gpt-6-luna", project=p.root, cap_usd=0.0001)
    assert res2["status"] == "spend_cap"
    assert len(seen) == 2


def test_agent_local_loop_costs_zero(monkeypatch):
    spend.reset_session()
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:11434/v1")

    def handle(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={
            "choices": [{"message": {"role": "assistant", "content": "Local answer."}}],
            "usage": {"prompt_tokens": 500, "completion_tokens": 50},
        })

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    res = agent.run("Say hi.", model="local/qwen2.5-vl", cap_usd=0.0001)
    assert res["status"] == "completed" and res["text"] == "Local answer."
    assert res["spend"]["usd"] == 0.0


def test_measure_api_cost_dry_run_and_opus_refusal():
    script = Path(__file__).parent.parent / "scripts" / "measure_api_cost.py"
    run = subprocess.run([sys.executable, str(script), "--dry-run", "--model", "openai/gpt-6-luna"], capture_output=True, text=True)
    assert run.returncode == 0, run.stderr
    assert "Dry run ready: synthetic TIC 1504460 case" in run.stdout

    refused = subprocess.run([sys.executable, str(script), "--dry-run", "--model", "anthropic/claude-opus-5-5"], capture_output=True, text=True)
    assert refused.returncode != 0
    assert "Refusing Opus" in (refused.stderr + refused.stdout)

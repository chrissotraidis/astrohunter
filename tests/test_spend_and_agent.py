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


def test_agent_local_history_effort_tools_and_images(tmp_path, monkeypatch):
    spend.reset_session()
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:11434/v1")
    img = tmp_path / "cutout.png"
    img.write_bytes(b"\x89PNG\r\n\x1a\nfake")

    monkeypatch.setattr(
        agent,
        "execute_tool",
        lambda name, args: ([{"type": "text", "text": json.dumps({"ok": True, "query": args.get("query")})}], False),
    )

    seen = []

    def handle(request: httpx.Request) -> httpx.Response:
        seen.append(json.loads(request.content))
        if len(seen) == 1:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "Checking prior art.",
                        "tool_calls": [{
                            "id": "call_abc",
                            "type": "function",
                            "function": {"name": "whats_known", "arguments": json.dumps({"query": "TIC 1504460"})},
                        }],
                    }
                }],
                "usage": {"prompt_tokens": 800, "completion_tokens": 40},
            })
        return httpx.Response(200, json={
            "choices": [{"message": {"role": "assistant", "content": "All checked."}}],
            "usage": {"prompt_tokens": 950, "completion_tokens": 25},
        })

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    events = []
    res = agent.run(
        "Check TIC 1504460.",
        model="local/tyche-1:latest",
        history=[{"role": "user", "content": "Earlier Q"}, {"role": "assistant", "content": "Earlier A"}],
        image_paths=[str(img)],
        system_prompt="Custom system prompt.",
        effort="low",
        on_event=events.append,
    )
    assert res["status"] == "completed" and res["text"] == "All checked."
    assert seen[0]["model"] == "tyche-1:latest"
    assert seen[0]["reasoning_effort"] == "low"
    assert seen[0]["messages"][0]["role"] == "system"
    assert seen[0]["messages"][0]["content"].startswith("Custom system prompt.")
    assert seen[0]["messages"][1:3] == [
        {"role": "user", "content": "Earlier Q"},
        {"role": "assistant", "content": "Earlier A"},
    ]
    assert isinstance(seen[0]["messages"][3]["content"], list)
    assert seen[0]["messages"][3]["content"][0]["type"] == "image_url"
    tc = next(e for e in events if e["type"] == "tool_call")
    tr = next(e for e in events if e["type"] == "tool_result")
    assert tc["call_id"] == "call_abc" and tr["call_id"] == "call_abc"
    assert '"ok": true' in tr["text"]


def test_agent_local_sse_streams_reasoning_and_content(monkeypatch):
    spend.reset_session()
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:11434/v1")

    sse_body = "\n\n".join([
        'data: {"choices":[{"index":0,"delta":{"role":"assistant","reasoning":"Step 1: "}}]}',
        'data: {"choices":[{"index":0,"delta":{"reasoning":"check flux."}}]}',
        'data: {"choices":[{"index":0,"delta":{"content":"All "}}]}',
        'data: {"choices":[{"index":0,"delta":{"content":"clear."},"finish_reason":"stop"}]}',
        'data: {"choices":[],"usage":{"prompt_tokens":120,"completion_tokens":20}}',
        'data: [DONE]',
    ]) + "\n\n"

    def handle(_request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, headers={"content-type": "text/event-stream"}, content=sse_body.encode("utf-8"))

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    events = []
    res = agent.run("Status?", model="local/tyche-1:latest", on_event=events.append)
    assert res["status"] == "completed" and res["text"] == "All clear."
    r_deltas = [e["delta"] for e in events if e["type"] == "reasoning_delta"]
    a_deltas = [e["delta"] for e in events if e["type"] == "assistant_delta"]
    r_done = [e["text"] for e in events if e["type"] == "reasoning_done"]
    assert "".join(r_deltas) == "Step 1: check flux."
    assert r_done == ["Step 1: check flux."]
    assert "".join(a_deltas) == "All clear."
    assert any(e["type"] == "assistant_text" and e.get("streamed") is True for e in events)


def test_agent_local_guardrails_project_brief_unknown_tool_dedup_and_signing(tmp_path, monkeypatch):
    from astrohunter import case
    spend.reset_session()
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:11434/v1")

    p = Project.create(tmp_path / "proj-tyche", "TIC 1504460", "Check orbit.")
    case.set_target(p, name="TIC 1504460", ra_deg=131.96, dec_deg=-23.99, ids={"TIC": "1504460"}, source="test")
    case.add_observation(
        p,
        dict(id="TESS-S0088-QLP", instrument="TESS", product="s88", url="test", time_system="BTJD",
             held_back=True, sector="88", sha256="1" * 64, flux_field="FLUX", reduction="QLP"),
    )
    case.save_prediction(
        p, "transit_windows",
        {"dips_btjd": [1528.39739, 2261.1199], "cycles": 24, "period_days": 30.53, "duration_hours": 3.78},
        [{"observation_ids": ["TESS-S0088-QLP"], "center": 3696.03, "half_width_days": 0.08, "time_system": "BTJD"}],
        by="AstroHunter's worked example",
    )

    executed = []

    def fake_exec(name: str, args: dict):
        executed.append((name, dict(args)))
        return [{"type": "text", "text": json.dumps({"ok": True, "tool": name})}], False

    monkeypatch.setattr(agent, "execute_tool", fake_exec)

    calls_seen = []

    def handle(request: httpx.Request) -> httpx.Response:
        body = json.loads(request.content)
        calls_seen.append(body)
        if len(calls_seen) == 1:
            return httpx.Response(200, json={
                "choices": [{
                    "message": {
                        "role": "assistant",
                        "content": "",
                        "tool_calls": [
                            {"id": "c1", "type": "function", "function": {"name": "read_campaign_state", "arguments": "{}"}},
                            {"id": "c2", "type": "function", "function": {"name": "case_status", "arguments": json.dumps({"project": str(p.root)})}},
                            {"id": "c3", "type": "function", "function": {"name": "case_status", "arguments": json.dumps({"project": str(p.root)})}},
                            {"id": "c4", "type": "function", "function": {"name": "reveal_prediction", "arguments": json.dumps({"project": str(p.root), "prediction_id": "P-001", "by": "Jane Doe"})}},
                        ],
                    }
                }],
                "usage": {"prompt_tokens": 500, "completion_tokens": 50},
            })
        return httpx.Response(200, json={
            "choices": [{"message": {"role": "assistant", "content": "Revealed P-001."}}],
            "usage": {"prompt_tokens": 600, "completion_tokens": 20},
        })

    monkeypatch.setattr(agent, "_agent_client", httpx.Client(transport=httpx.MockTransport(handle)))
    events = []
    res = agent.run("continue", model="local/tyche-1:latest", project=p.root, on_event=events.append)
    assert res["status"] == "completed"
    # System prompt includes the live project snapshot with P-001 already visible.
    sys_text = calls_seen[0]["messages"][0]["content"]
    assert "P-001" in sys_text and "1528.39739" in sys_text and "revealed=False" in sys_text
    # Unknown tool got helpful suggestions instead of bare error.
    c1_res = next(e for e in events if e["type"] == "tool_result" and e["call_id"] == "c1")
    assert c1_res["is_error"] is True and "case_status" in c1_res["text"]
    # Duplicate read-only case_status was deduplicated (executed only once).
    assert [n for n, _ in executed].count("case_status") == 1
    # reveal_prediction forced `by` to the model ID instead of a person's name.
    rev_call = next(args for n, args in executed if n == "reveal_prediction")
    assert rev_call["by"] == "local/tyche-1:latest"


def test_measure_api_cost_dry_run_and_opus_refusal():
    script = Path(__file__).parent.parent / "scripts" / "measure_api_cost.py"
    run = subprocess.run([sys.executable, str(script), "--dry-run", "--model", "openai/gpt-6-luna"], capture_output=True, text=True)
    assert run.returncode == 0, run.stderr
    assert "Dry run ready: synthetic TIC 1504460 case" in run.stdout

    refused = subprocess.run([sys.executable, str(script), "--dry-run", "--model", "anthropic/claude-opus-5-5"], capture_output=True, text=True)
    assert refused.returncode != 0
    assert "Refusing Opus" in (refused.stderr + refused.stdout)

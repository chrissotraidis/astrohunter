"""Direct official API checks for second opinions (SAFE_LOOP S1, S2, S3):
OpenAI Responses API, Anthropic Messages API, optional local OpenAI-compatible server, refusal of
deprecated proxies and `claude -p` wrappers, and guardrails ensuring neither remains in the codebase."""

from __future__ import annotations

import json
from pathlib import Path

import httpx
import pytest

from astrohunter import review, sky_review


def _mock_client(handler):
    return httpx.Client(transport=httpx.MockTransport(handler))


def test_anthropic_direct_api_answer_is_read(tmp_path, monkeypatch):
    seen = {}

    def handle(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["api_key"] = request.headers.get("x-api-key")
        seen["version"] = request.headers.get("anthropic-version")
        seen["body"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={"content": [{"type": "text", "text": '{"what_it_shows": "a 2 ppt dip", "agrees": true, "note": "Dip in S89.", "cited": []}'}]},
        )

    keys_file = tmp_path / "keys.json"
    keys_file.write_text(json.dumps({"anthropic_api_key": "sk-ant-test-123"}))
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(keys_file))
    monkeypatch.setattr(review, "_client", _mock_client(handle))

    text = sky_review.ask_raw("anthropic/claude-sonnet-5-5", ["data:image/png;base64,AAAA"], "Does it dip?")
    parsed = json.loads(text)
    assert parsed["agrees"] is True and parsed["note"] == "Dip in S89."
    assert seen["url"] == review.ANTHROPIC_API
    assert seen["api_key"] == "sk-ant-test-123"
    assert seen["version"] == review.ANTHROPIC_VERSION
    assert seen["body"]["model"] == "claude-sonnet-5-5"
    content = seen["body"]["messages"][0]["content"]
    assert [c["type"] for c in content] == ["text", "image"]
    assert content[1]["source"]["media_type"] == "image/png"


def test_openai_direct_api_answer_is_read(tmp_path, monkeypatch):
    seen = {}

    def handle(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["auth"] = request.headers.get("authorization")
        seen["body"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={"output_text": '{"what_it_shows": "flat noise", "agrees": false, "note": "No dip.", "cited": []}'},
        )

    keys_file = tmp_path / "keys.json"
    keys_file.write_text(json.dumps({"openai_api_key": "sk-openai-test-456"}))
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(keys_file))
    monkeypatch.setattr(review, "_client", _mock_client(handle))

    text = sky_review.ask_raw("openai/gpt-6-luna", ["data:image/png;base64,BBBB"], "Does it dip?")
    parsed = json.loads(text)
    assert parsed["agrees"] is False and parsed["note"] == "No dip."
    assert seen["url"] == review.OPENAI_API
    assert seen["auth"] == "Bearer sk-openai-test-456"
    assert seen["body"]["model"] == "gpt-6-luna"
    content = seen["body"]["input"][0]["content"]
    assert [c["type"] for c in content] == ["input_text", "input_image"]


def test_local_vision_server_answer_is_read(monkeypatch):
    seen = {}

    def handle(request: httpx.Request) -> httpx.Response:
        seen["url"] = str(request.url)
        seen["body"] = json.loads(request.content)
        return httpx.Response(
            200,
            json={"choices": [{"message": {"content": '{"what_it_shows": "moving point", "agrees": true, "note": "Lands inside ring.", "cited": []}'}}]},
        )

    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:11434/v1")
    monkeypatch.setattr(review, "_client", _mock_client(handle))

    text = sky_review.ask_raw("local/qwen2.5-vl", ["data:image/png;base64,CCCC"], "Does it move?")
    parsed = json.loads(text)
    assert parsed["agrees"] is True and parsed["note"] == "Lands inside ring."
    assert seen["url"] == "http://127.0.0.1:11434/v1/chat/completions"
    assert seen["body"]["model"] == "qwen2.5-vl"


def test_local_url_blocks_port_10100_and_non_loopback(monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "http://127.0.0.1:10100/v1")
    with pytest.raises(RuntimeError, match="10100"):
        review.local_base_url()

    monkeypatch.setenv("ASTROHUNTER_LOCAL_URL", "https://example.com/v1")
    with pytest.raises(RuntimeError, match="loopback"):
        review.local_base_url()


def test_deprecated_proxy_and_cli_routes_are_refused():
    for bad in ("claude-code/claude-sonnet", "primary/gpt-6-luna", "opencode-go/kimi-k3"):
        with pytest.raises(RuntimeError, match="official OpenAI or Anthropic APIs"):
            review.ask_raw(bad, ["data:image/png;base64,AAAA"], "Does it dip?")


def test_direct_available_reflects_configured_keys(tmp_path, monkeypatch):
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(tmp_path / "missing.json"))
    for var in ("OPENAI_API_KEY", "ANTHROPIC_API_KEY", "ASTROHUNTER_OPENAI_API_KEY_TOKEN",
                "ASTROHUNTER_ANTHROPIC_API_KEY_TOKEN", "ASTROHUNTER_LOCAL_URL", "ASTROHUNTER_LOCAL_MODEL"):
        monkeypatch.delenv(var, raising=False)
    assert review.direct_available() is False

    (tmp_path / "missing.json").write_text(json.dumps({"anthropic_api_key": "sk-ant-test"}))
    assert review.direct_available() is True


def test_no_opencodex_router_or_claude_p_remains_in_source():
    root = Path(__file__).parent.parent
    files = list((root / "src" / "astrohunter").glob("*.py")) + list((root / "app" / "Sources" / "AstroHunter").glob("*.swift"))
    for f in files:
        text = f.read_text(encoding="utf-8")
        assert "127.0.0.1:10100" not in text, f"{f.name} still references OpenCodex port 10100"
        assert "lidge-jun/opencodex" not in text, f"{f.name} still links to OpenCodex"
        assert '"-p", "--safe-mode"' not in text, f"{f.name} still spawns claude -p"
        assert "ask_claude_code" not in text, f"{f.name} still defines ask_claude_code"

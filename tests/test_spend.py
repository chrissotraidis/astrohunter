"""Offline tests for API token accounting and per-project dollar spend caps (SAFE_LOOP S5)."""

from __future__ import annotations

import json

import httpx
import pytest

from astrohunter import case, review, server, sky_review, spend
from astrohunter.project import Project


def _revealed_project(tmp_path):
    p = Project.create(tmp_path / "tic-1", "TIC 1", "Does it dip?")
    case.set_target(p, "TIC 1", 10.0, 10.0, {"TIC": "1"})
    case.add_observation(
        p,
        {
            "id": "TESS-S0001-SPOC",
            "instrument": "TESS",
            "product": "x",
            "url": "x",
            "sha256": "a" * 64,
            "time_system": "BTJD",
            "held_back": True,
            "sector": "1",
            "reduction": "SPOC",
        },
    )
    saved = case.save_prediction(
        p,
        "transit_windows",
        {"duration_hours": 3.0},
        [{"observation_ids": ["TESS-S0001-SPOC"], "center": 5.0, "time_system": "BTJD"}],
        by="Model A",
    )
    case.reveal(p, saved["id"], by="Test Operator")
    case.record_results(
        p,
        saved["id"],
        [{"observation_id": "TESS-S0001-SPOC", "sector": "1", "reduction": "SPOC", "center": 5.0, "offset_hours": 0, "coverage": "adequate", "depth_ppt": 2.0}],
        method="test",
    )
    case.save_window_states(p, saved["id"])
    case._write(
        p.path("case", "windows", saved["id"], "TESS-S0001-SPOC.json"),
        {"sector": "1", "reduction": "SPOC", "center": 5.0, "points": [[-1.0, 0.1], [0.0, -2.0], [1.0, 0.0]]},
    )
    return p


def test_pricing_cache_tokens_and_local_zero():
    # Anthropic Sonnet 5.5: $3/M in, $15/M out; cache read 0.1x, cache write 1.25x.
    usd = spend.cost_usd(
        "anthropic/claude-sonnet-5-5",
        input_tokens=1_000_000,
        output_tokens=100_000,
        cache_read_tokens=1_000_000,
        cache_write_tokens=1_000_000,
    )
    assert usd == pytest.approx(3.0 + 1.5 + 0.3 + 3.75, rel=1e-6)
    assert spend.cost_usd("local/qwen2.5-vl", 500_000, 100_000) == 0.0


def test_extract_usage_handles_openai_anthropic_and_local():
    assert spend.extract_usage({"usage": {"input_tokens": 1000, "output_tokens": 200, "input_tokens_details": {"cached_tokens": 400}}}) == (600, 200, 400, 0)
    assert spend.extract_usage({"usage": {"input_tokens": 500, "output_tokens": 150, "cache_read_input_tokens": 300, "cache_creation_input_tokens": 100}}) == (500, 150, 300, 100)
    assert spend.extract_usage({"usage": {"prompt_tokens": 800, "completion_tokens": 50}}) == (800, 50, 0, 0)


def test_project_spend_ledger_and_cap_enforcement(tmp_path, monkeypatch):
    spend.reset_session()
    p = _revealed_project(tmp_path)
    monkeypatch.setenv("ASTROHUNTER_SPEND_CAP_USD", "0.01")

    # Local model never trips the spend cap even after paid spend exceeds it.
    spend.record("anthropic/claude-sonnet-5-5", 10_000, 500, project=p)
    info = spend.summary(p)
    assert info["calls"] == 1
    assert info["usd"] > 0.01
    assert info["remaining_usd"] == 0.0
    assert (p.path("private", "state", "spend.json")).exists()

    with pytest.raises(spend.SpendCapReached, match="Spend cap of \\$0.01 reached"):
        spend.check_cap(p, model="anthropic/claude-sonnet-5-5")

    spend.check_cap(p, model="local/qwen2.5-vl")  # must not raise

    # reasons_for_target surfaces non-zero spend.
    reasons = server.reasons_for_target(str(p.root))
    assert reasons["spend"]["calls"] == 1


def test_second_opinion_records_usage_and_stops_at_cap(tmp_path, monkeypatch):
    spend.reset_session()
    p = _revealed_project(tmp_path)
    keys_file = tmp_path / "keys.json"
    keys_file.write_text(json.dumps({"anthropic_api_key": "sk-ant-test", "spend_cap_usd": "0.01"}))
    monkeypatch.setenv("ASTROHUNTER_KEYS", str(keys_file))
    monkeypatch.delenv("ASTROHUNTER_SPEND_CAP_USD", raising=False)

    calls = []

    def handle(request: httpx.Request) -> httpx.Response:
        calls.append(request.url)
        return httpx.Response(
            200,
            json={
                "content": [{"type": "text", "text": '{"what_it_shows": "dip", "agrees": true, "note": "Clear.", "cited": ["TESS-S0001-SPOC"]}'}],
                "usage": {"input_tokens": 5_000, "output_tokens": 200},
            },
        )

    monkeypatch.setattr(review, "_client", httpx.Client(transport=httpx.MockTransport(handle)))
    first = sky_review.second_opinion(str(p.root), [("anthropic/claude-sonnet-5-5", "Claude Sonnet 5.5")])
    assert first["opinion"] is not None
    assert first["spend"]["calls"] == 1 and first["spend"]["usd"] > 0.01
    assert len(calls) == 1

    # Second paid call must be blocked before hitting the network.
    second = sky_review.second_opinion(str(p.root), [("anthropic/claude-haiku-5-5", "Claude Haiku 5.5")])
    assert second["opinion"] is None
    assert "Spend cap" in second["tried"][0]["reason"]
    assert len(calls) == 1

"""Tests for detailed ExoFOP follow-up entries (Backlog Item 4)."""

from __future__ import annotations

import httpx

from astrohunter import moretools, server


class _FakeResp:
    def __init__(self, payload: dict):
        self._payload = payload

    def raise_for_status(self):
        return None

    def json(self):
        return self._payload


class _FakeClient:
    def __init__(self, payload: dict | None = None, exc: Exception | None = None):
        self._payload = payload
        self._exc = exc

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def get(self, url, params=None):
        if self._exc:
            raise self._exc
        return _FakeResp(self._payload)


def test_exofop_returns_detailed_follow_up_entries(monkeypatch):
    payload = {
        "tois": [],
        "ctois": [{
            "ctoi": "TIC 25194908.01",
            "cdisp": "PC",
            "cuser": "hawthorn",
            "cgroup": "",
            "cdate": "2023-11-24",
            "cnotes": "new CTOI, https://arxiv.org/abs/2310.17268",
        }],
        "imaging": [{
            "itel": "Gemini (8 m)",
            "iinst": "Zorro",
            "itype": "Speckle",
            "ifilt": "832: 832 (40) nm",
            "icont": 'delta 6.23 mag @ 0.5"',
            "idate": "2025-12-04",
            "imuser": "deveny",
            "igroup": "tfopwg",
            "inotes": "PI: Howell",
        }],
        "spectroscopy": [{
            "stel": "Euler1.2m (1.2 m)",
            "sinst": "CORALIE",
            "sdate": "2025-11-10",
            "specuser": "nielsen",
            "sgroup": "tfopwg",
            "snotes": "3 RVs obtained",
        }],
        "time_series": [{
            "tstel": "PEST-CDK14 (0.356 m)",
            "tscam": "QHY268M",
            "tstype": "Continuous",
            "tsfilt": "rp",
            "tstcov": "Egress",
            "tsdate": "2026-03-02",
            "tsdur": "316.0",
            "tsuser": "tan",
            "tsgroup": "tfopwg",
            "tsnotes": "337.46d period check",
        }],
        "stellar_companions": [],
        "files": [],
    }
    monkeypatch.setattr(moretools, "_client", lambda: _FakeClient(payload=payload))
    raw = moretools.exofop("25194908")
    assert "337.46d" in next(e for e in raw["entries"] if e["kind"] == "time_series")["notes"]

    # Through the MCP tool without a revealed project, spoiler ephemeris notes are held while metadata stays visible.
    out = server.exofop_target("TIC 25194908")
    assert out["status"] == "found"
    assert out["three_state"] == "matched"
    assert out["untrusted"] is True
    assert out["checked"]
    assert out["follow_up"]["imaging"] == 1
    assert out["follow_up"]["spectroscopy"] == 1
    assert out["follow_up"]["time_series"] == 1
    assert len(out["ctois"]) == 1 and out["ctois"][0]["observer"] == "hawthorn"
    assert len(out["entries"]) == 3
    img = next(e for e in out["entries"] if e["kind"] == "imaging")
    assert img["observer"] == "deveny"
    assert img["date"] == "2025-12-04"
    assert "Zorro" in img["instrument"]
    assert img["observation_type"] == "Speckle"
    assert "Howell" in img["notes"]
    ts = next(e for e in out["entries"] if e["kind"] == "time_series")
    assert ts["observer"] == "tan"
    assert ts["date"] == "2026-03-02"
    assert "PEST-CDK14" in ts["instrument"] and "QHY268M" in ts["instrument"]
    assert ts["observation_type"] == "Continuous"
    assert ts["spoiler_guard"] == "held"
    assert "337.46d" not in ts["notes"]


def test_exofop_empty_and_failed_are_distinct(monkeypatch):
    monkeypatch.setattr(moretools, "_client", lambda: _FakeClient(payload={}))
    empty = moretools.exofop("349091983")
    assert empty["status"] == "empty"
    assert empty["three_state"] == "no_match"
    assert empty["entries"] == []

    monkeypatch.setattr(moretools, "_client", lambda: _FakeClient(exc=httpx.ConnectError("down")))
    failed = moretools.exofop("349091983")
    assert failed["status"] == "failed"
    assert failed["three_state"] == "could_not_check"
    assert failed["entries"] == []

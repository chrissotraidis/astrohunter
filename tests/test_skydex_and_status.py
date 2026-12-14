"""Tests for Skydex public index fix (no HTTP 401) and archive reachability check (Backlog Item 6)."""

from __future__ import annotations

import httpx

from astrohunter import prior_art, server, status


def test_skydex_uses_public_index_without_github_token(monkeypatch):
    monkeypatch.delenv("GITHUB_TOKEN", raising=False)
    monkeypatch.delenv("ASTROHUNTER_SKYDEX_REPO", raising=False)
    prior_art._SKYDEX_INDEX_CACHE.update({"ts": 0.0, "entries": [], "source": ""})

    requested_urls = []

    class _FakeResp:
        def __init__(self, url: str):
            self.url = url
            self.status_code = 200
            self.text = ""

        def json(self):
            return [
                {"name": "tic-219329329-transit-candidate.md", "path": "findings/tic-219329329-transit-candidate.md", "download_url": "https://raw.githubusercontent.com/x"},
                {"name": "2015-dr370-precovery.md", "path": "findings/2015-dr370-precovery.md", "download_url": "https://raw.githubusercontent.com/y"},
            ]

    class _FakeClient:
        def __init__(self, *a, **kw):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

        def get(self, url, params=None):
            requested_urls.append(url)
            return _FakeResp(url)

    monkeypatch.setattr(httpx, "Client", _FakeClient)

    hit = prior_art.skydex_search("TIC 219329329")
    assert hit["status"] == "matched"
    assert hit["control_passed"] is True
    assert hit["hits"][0]["slug"] == "tic-219329329-transit-candidate"
    assert all("api.github.com/search/code" not in u for u in requested_urls), "Must never hit auth-only code search without token"

    miss = prior_art.skydex_search("TIC 349091983")
    assert miss["status"] == "no_match"
    assert miss["control_passed"] is True


def test_skydex_falls_back_to_sitemap_when_github_rate_limited(monkeypatch):
    monkeypatch.delenv("GITHUB_TOKEN", raising=False)
    monkeypatch.delenv("ASTROHUNTER_SKYDEX_REPO", raising=False)
    prior_art._SKYDEX_INDEX_CACHE.update({"ts": 0.0, "entries": [], "source": ""})

    class _FakeResp:
        def __init__(self, code: int, text: str = ""):
            self.status_code = code
            self.text = text

        def json(self):
            return {"message": "rate limit"}

    class _FakeClient:
        def __init__(self, *a, **kw):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

        def get(self, url, params=None):
            if "api.github.com" in url:
                return _FakeResp(403)
            return _FakeResp(
                200,
                "<urlset><url><loc>https://skydex.org/tic-25194908-audit</loc></url></urlset>",
            )

    monkeypatch.setattr(httpx, "Client", _FakeClient)
    out = prior_art.skydex_search("TIC 25194908")
    assert out["status"] == "matched"
    assert out["source"] == "Skydex sitemap (skydex.org)"
    assert out["hits"][0]["slug"] == "tic-25194908-audit"


def test_archive_status_reports_unreachable_archives_and_reasons(monkeypatch):
    class _Resp:
        def __init__(self, code: int):
            self.status_code = code

    class _Client:
        def __init__(self, *a, **kw):
            pass

        def __enter__(self):
            return self

        def __exit__(self, *a):
            return False

        def get(self, url):
            if "ok.example" in url:
                return _Resp(200)
            if "auth.example" in url:
                return _Resp(401)
            if "down.example" in url:
                raise httpx.ConnectTimeout("timed out")
            return _Resp(503)

    monkeypatch.setattr(httpx, "Client", _Client)
    probes = [
        {"name": "MAST", "urls": ["https://ok.example/mast"]},
        {"name": "PrivateArchive", "urls": ["https://auth.example/api"]},
        {"name": "SlowArchive", "urls": ["https://down.example/api"]},
        {"name": "Mirrored", "urls": ["https://err.example/primary", "https://ok.example/mirror"]},
    ]
    out = status.check_archive_status(probes=probes, timeout=5.0)
    assert out["total"] == 4
    assert out["online_count"] == 2
    assert out["unreachable_count"] == 2
    assert out["all_online"] is False
    reasons = {u["name"]: u["reason"] for u in out["unreachable"]}
    assert "401" in reasons["PrivateArchive"]
    assert "Timed out" in reasons["SlowArchive"]
    mirrored = next(a for a in out["archives"] if a["name"] == "Mirrored")
    assert mirrored["status"] == "online" and mirrored["mirror_used"] is True

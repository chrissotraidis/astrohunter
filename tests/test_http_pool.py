"""Tests for the shared thread-safe HTTP connection pool (H1)."""

from __future__ import annotations

from astrohunter import archives, http_pool, prior_art, skychecks


def test_pooled_client_reuses_single_underlying_client_across_modules():
    http_pool.close_pool()
    with archives._client() as c1:
        u1 = c1.underlying
    with skychecks._client() as c2:
        u2 = c2.underlying
    with prior_art._client(timeout=12.0) as c3:
        u3 = c3.underlying

    assert u1 is u2 is u3
    assert not u1.is_closed, "Exiting a pooled context manager must not close the shared client"

    # Per-proxy timeout and headers merge cleanly without mutating the shared client
    merged = c3._merge({"headers": {"X-Test": "1"}})
    assert merged["timeout"] == 12.0
    assert merged["headers"]["User-Agent"] == "AstroHunter/0.5"
    assert merged["headers"]["X-Test"] == "1"

    http_pool.close_pool()
    assert u1.is_closed
    # Subsequent call lazily recreates a fresh shared client
    with archives._client() as c4:
        assert c4.underlying is not u1
        assert not c4.underlying.is_closed

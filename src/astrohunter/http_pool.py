"""Shared thread-safe HTTP connection pool for AstroHunter's archive clients.

Reuses DNS, TCP, and TLS connections across back-to-back MAST, IRSA, SIMBAD, VizieR, ExoFOP,
Gaia, arXiv, OpenAlex, and Skydex queries while remaining drop-in compatible with `with _client() as client:`.
"""

from __future__ import annotations

import atexit
import threading
from typing import Any

import httpx

_LOCK = threading.Lock()
_REAL_HTTPX_CLIENT = httpx.Client
_SHARED: httpx.Client | None = None
_DEFAULT_LIMITS = httpx.Limits(max_connections=32, max_keepalive_connections=16, keepalive_expiry=60.0)


def _get_shared() -> httpx.Client:
    global _SHARED
    with _LOCK:
        if _SHARED is None or _SHARED.is_closed:
            _SHARED = httpx.Client(
                timeout=httpx.Timeout(30.0, connect=10.0),
                follow_redirects=True,
                limits=_DEFAULT_LIMITS,
                headers={"User-Agent": "AstroHunter/0.5"},
            )
        return _SHARED


def close_pool() -> None:
    """Close the shared HTTP pool (registered at process exit and available for tests)."""
    global _SHARED
    with _LOCK:
        if _SHARED is not None and not _SHARED.is_closed:
            try:
                _SHARED.close()
            except Exception:
                pass
        _SHARED = None


atexit.register(close_pool)


class PooledClientProxy:
    """Context-manager proxy around the shared `httpx.Client` that applies per-module timeout/headers
    without closing the underlying connection pool on `__exit__`."""

    def __init__(self, *, timeout: float = 30.0, headers: dict[str, str] | None = None):
        self._timeout = timeout
        self._headers = dict(headers) if headers else {}

    @property
    def underlying(self) -> httpx.Client:
        return _get_shared()

    def __enter__(self) -> PooledClientProxy:
        return self

    def __exit__(self, *args: Any) -> bool:
        return False

    def _merge(self, kwargs: dict[str, Any]) -> dict[str, Any]:
        out = dict(kwargs)
        if "timeout" not in out:
            out["timeout"] = self._timeout
        if self._headers:
            req_headers = dict(self._headers)
            if extra := out.get("headers"):
                req_headers.update(extra)
            out["headers"] = req_headers
        return out

    def get(self, url: str, **kwargs: Any) -> httpx.Response:
        return self.underlying.get(url, **self._merge(kwargs))

    def post(self, url: str, **kwargs: Any) -> httpx.Response:
        return self.underlying.post(url, **self._merge(kwargs))

    def head(self, url: str, **kwargs: Any) -> httpx.Response:
        return self.underlying.head(url, **self._merge(kwargs))

    def request(self, method: str, url: str, **kwargs: Any) -> httpx.Response:
        return self.underlying.request(method, url, **self._merge(kwargs))

    def stream(self, method: str, url: str, **kwargs: Any):
        return self.underlying.stream(method, url, **self._merge(kwargs))


def pooled_client(timeout: float = 30.0, headers: dict[str, str] | None = None):
    """Return a non-closing pooled client proxy with the requested default timeout and headers.
    If a test monkeypatches `httpx.Client`, instantiate that patched client directly."""
    if httpx.Client is not _REAL_HTTPX_CLIENT:
        return httpx.Client(timeout=timeout, follow_redirects=True, headers=headers or {"User-Agent": "AstroHunter/0.5"})
    return PooledClientProxy(timeout=timeout, headers=headers)

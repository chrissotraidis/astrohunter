"""Asking a model straight for second opinions on a star (sky_review).

Consumer subscriptions are never wrapped in `claude -p` subprocesses (SAFE_LOOP S2)."""

from __future__ import annotations

import os

import httpx

ROUTER = os.environ.get("ASTROHUNTER_ROUTER", "http://127.0.0.1:10100/v1/responses")
_client = httpx.Client(timeout=180)

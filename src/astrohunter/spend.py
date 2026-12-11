"""API token accounting and dollar spend caps (SAFE_LOOP S5).

Every direct official API call (second opinions and the provider-agnostic agent loop) records its real token usage
under `private/state/spend.json` (when inside a project) and checks the user's dollar cap before making the next paid
request. Local models (`local/...`) cost $0 and never trip the spend cap."""

from __future__ import annotations

import os
import threading
from pathlib import Path

from . import system
from .project import Project

# Published USD prices per 1M tokens (input, output). Local models cost $0.
# Used for live spend estimates and cap enforcement; check each provider's billing page for exact invoices.
PRICES_PER_M: dict[str, tuple[float, float]] = {
    "gpt-5.4-nano": (0.20, 1.25),
    "gpt-5.4-mini": (0.75, 4.50),
    "gpt-5-mini": (0.25, 2.00),
    "gpt-6-luna": (0.25, 2.00),
    "gpt-6.1-terra": (0.75, 4.50),
    "claude-haiku-5-5": (1.00, 5.00),
    "claude-sonnet-5-5": (3.00, 15.00),
    "claude-opus-5-5": (15.00, 75.00),
}
DEFAULT_PRICE_PER_M = (3.00, 15.00)

_SESSION_LOCK = threading.Lock()
_SESSION: dict = {"usd": 0.0, "input_tokens": 0, "output_tokens": 0, "calls": 0, "by_model": {}}


class SpendCapReached(RuntimeError):
    """Raised before making a paid API call when the configured dollar spend cap has been reached."""


def reset_session() -> None:
    """Clear the in-process session spend totals (used by tests and standalone runs)."""
    with _SESSION_LOCK:
        _SESSION.clear()
        _SESSION.update({"usd": 0.0, "input_tokens": 0, "output_tokens": 0, "calls": 0, "by_model": {}})


def configured_cap() -> float | None:
    """The configured dollar spend cap from ASTROHUNTER_SPEND_CAP_USD or keys.json (`spend_cap_usd`), or None when uncapped."""
    raw = os.environ.get("ASTROHUNTER_SPEND_CAP_USD", "").strip() or system.access_key("spend_cap_usd")
    if not raw:
        return None
    try:
        value = float(raw)
    except ValueError:
        return None
    return value if value > 0 else None


def price_for(model: str) -> tuple[float, float]:
    """(input_usd_per_1m, output_usd_per_1m) for a model ID."""
    if model.startswith("local/"):
        return (0.0, 0.0)
    bare = model.split("/", 1)[-1].lower()
    if bare in PRICES_PER_M:
        return PRICES_PER_M[bare]
    for prefix, rates in PRICES_PER_M.items():
        if bare.startswith(prefix):
            return rates
    return DEFAULT_PRICE_PER_M


def cost_usd(
    model: str,
    input_tokens: int,
    output_tokens: int,
    cache_read_tokens: int = 0,
    cache_write_tokens: int = 0,
) -> float:
    """Estimated USD cost for one API call, accounting for prompt-cache reads (0.1x) and writes (1.25x)."""
    in_rate, out_rate = price_for(model)
    uncached = max(0, input_tokens)
    cached_read = max(0, cache_read_tokens)
    cached_write = max(0, cache_write_tokens)
    out = max(0, output_tokens)
    return (
        uncached * in_rate
        + cached_read * (in_rate * 0.1)
        + cached_write * (in_rate * 1.25)
        + out * out_rate
    ) / 1_000_000.0


def extract_usage(payload: dict) -> tuple[int, int, int, int]:
    """Parse (uncached_input, output, cache_read, cache_write) token counts from OpenAI, Anthropic or local JSON."""
    usage = payload.get("usage") or {}
    if "prompt_tokens" in usage:
        return int(usage.get("prompt_tokens") or 0), int(usage.get("completion_tokens") or 0), 0, 0
    raw_in = int(usage.get("input_tokens") or 0)
    out = int(usage.get("output_tokens") or 0)
    # Anthropic reports cache_read_input_tokens and cache_creation_input_tokens alongside uncached input_tokens.
    if "cache_read_input_tokens" in usage or "cache_creation_input_tokens" in usage:
        return raw_in, out, int(usage.get("cache_read_input_tokens") or 0), int(usage.get("cache_creation_input_tokens") or 0)
    # OpenAI Responses API includes cached_tokens inside input_tokens.
    details = usage.get("input_tokens_details") or {}
    cached = min(raw_in, int(details.get("cached_tokens") or 0))
    return max(0, raw_in - cached), out, cached, 0


def _empty() -> dict:
    return {"usd": 0.0, "input_tokens": 0, "output_tokens": 0, "calls": 0, "by_model": {}}


def _add(bucket: dict, model: str, input_tokens: int, output_tokens: int, usd: float) -> None:
    bucket["usd"] = round(float(bucket.get("usd", 0.0)) + usd, 6)
    bucket["input_tokens"] = int(bucket.get("input_tokens", 0)) + max(0, input_tokens)
    bucket["output_tokens"] = int(bucket.get("output_tokens", 0)) + max(0, output_tokens)
    bucket["calls"] = int(bucket.get("calls", 0)) + 1
    by_model = bucket.setdefault("by_model", {})
    m = by_model.setdefault(model, {"usd": 0.0, "input_tokens": 0, "output_tokens": 0, "calls": 0})
    m["usd"] = round(float(m.get("usd", 0.0)) + usd, 6)
    m["input_tokens"] = int(m.get("input_tokens", 0)) + max(0, input_tokens)
    m["output_tokens"] = int(m.get("output_tokens", 0)) + max(0, output_tokens)
    m["calls"] = int(m.get("calls", 0)) + 1


def summary(project: Project | Path | str | None = None, cap_usd: float | None = None) -> dict:
    """Current recorded spend for a project (or the in-process session when no project is given)."""
    cap = configured_cap() if cap_usd is None else (cap_usd if cap_usd > 0 else None)
    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        data = p.load("spend", _empty()) or _empty()
    else:
        with _SESSION_LOCK:
            data = {**_SESSION, "by_model": {k: dict(v) for k, v in _SESSION.get("by_model", {}).items()}}
    usd = round(float(data.get("usd", 0.0)), 4)
    return {
        "usd": usd,
        "input_tokens": int(data.get("input_tokens", 0)),
        "output_tokens": int(data.get("output_tokens", 0)),
        "calls": int(data.get("calls", 0)),
        "by_model": data.get("by_model", {}),
        "cap_usd": cap,
        "remaining_usd": round(max(0.0, cap - usd), 4) if cap is not None else None,
    }


def check_cap(project: Project | Path | str | None = None, model: str = "", cap_usd: float | None = None) -> None:
    """Raise SpendCapReached before a paid call if recorded spend has already reached the configured dollar cap."""
    if model.startswith("local/"):
        return
    info = summary(project, cap_usd=cap_usd)
    cap = info["cap_usd"]
    if cap is not None and info["usd"] >= cap:
        raise SpendCapReached(
            f"Spend cap of ${cap:.2f} reached (${info['usd']:.2f} spent across {info['calls']} calls). "
            "Raise the cap in Settings, Account and models to continue."
        )


def record(
    model: str,
    input_tokens: int,
    output_tokens: int,
    project: Project | Path | str | None = None,
    cap_usd: float | None = None,
    cache_read_tokens: int = 0,
    cache_write_tokens: int = 0,
) -> dict:
    """Record one API call's token usage and USD cost in both the session ledger and (when given) the project."""
    usd = cost_usd(model, input_tokens, output_tokens, cache_read_tokens=cache_read_tokens, cache_write_tokens=cache_write_tokens)
    total_in = max(0, input_tokens) + max(0, cache_read_tokens) + max(0, cache_write_tokens)
    with _SESSION_LOCK:
        _add(_SESSION, model, total_in, output_tokens, usd)
    if project is not None:
        p = project if isinstance(project, Project) else Project(project)
        if p.path("PROJECT.md").exists():
            with p.change("spend", _empty()) as data:
                _add(data, model, total_in, output_tokens, usd)
    return summary(project, cap_usd=cap_usd)

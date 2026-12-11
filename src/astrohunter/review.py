"""Second opinions and direct vision requests asked straight of official provider APIs (OpenAI, Anthropic) or an
explicitly configured local OpenAI-compatible server (SAFE_LOOP S3).

Consumer subscriptions are never proxied through third-party routers or `claude -p` subprocesses."""

from __future__ import annotations

import os
import time
from urllib.parse import urlparse

import httpx

from . import spend, system

OPENAI_API = "https://api.openai.com/v1/responses"
ANTHROPIC_API = "https://api.anthropic.com/v1/messages"
ANTHROPIC_VERSION = "2023-06-01"
RETRY_STATUSES = frozenset({429, 500, 502, 503, 504, 529})
_LOOPBACK_HOSTS = frozenset({"127.0.0.1", "localhost", "::1"})

_client = httpx.Client(timeout=180)


def _api_key(name: str, env_var: str) -> str:
    """Read an API key from AstroHunter's keys.json (via system.access_key) or the standard environment variable."""
    return system.access_key(name) or os.environ.get(env_var, "").strip()


def local_base_url() -> str:
    """Base URL of a user-configured local OpenAI-compatible vision server (such as Ollama, LM Studio or MLX), or empty.
    Accepts loopback addresses only and blocks port 10100 (OpenCodex)."""
    raw = (os.environ.get("ASTROHUNTER_LOCAL_URL", "").strip() or system.access_key("local_base_url")).rstrip("/")
    if not raw:
        return ""
    parsed = urlparse(raw)
    if parsed.scheme not in ("http", "https") or (parsed.hostname or "").lower() not in _LOOPBACK_HOSTS:
        raise RuntimeError("ASTROHUNTER_LOCAL_URL must be a local loopback address (127.0.0.1, localhost, or ::1).")
    if parsed.port == 10100:
        raise RuntimeError("Port 10100 (OpenCodex) is blocked to protect your accounts. Point ASTROHUNTER_LOCAL_URL at Ollama, LM Studio or MLX instead.")
    return raw


def local_model_name() -> str:
    """Configured local vision model name from ASTROHUNTER_LOCAL_MODEL or keys.json (`local_model`), or empty."""
    return os.environ.get("ASTROHUNTER_LOCAL_MODEL", "").strip() or system.access_key("local_model")


def direct_available() -> bool:
    """Whether an official API key or a local vision server is configured for direct vision requests."""
    return bool(
        _api_key("openai_api_key", "OPENAI_API_KEY")
        or _api_key("anthropic_api_key", "ANTHROPIC_API_KEY")
        or (local_base_url() and local_model_name())
    )


def provider_name(model: str) -> str:
    if model.startswith("anthropic/"):
        return "Anthropic API"
    if model.startswith("local/"):
        return "Local vision server"
    return "OpenAI API"


def post_with_retry(
    client: httpx.Client,
    url: str,
    *,
    headers: dict[str, str],
    payload: dict,
    max_attempts: int = 4,
    sleep_fn=time.sleep,
) -> httpx.Response:
    """POST JSON with bounded retries on HTTP 429 / 5xx and transient transport errors, honoring Retry-After."""
    last_exc: Exception | None = None
    for attempt in range(max_attempts):
        try:
            r = client.post(url, headers=headers, json=payload)
        except httpx.TransportError as exc:
            last_exc = exc
            if attempt + 1 >= max_attempts:
                raise RuntimeError(f"Network error calling {urlparse(url).hostname}: {exc}") from exc
            sleep_fn(min(8.0, float(2 ** attempt)))
            continue
        if r.status_code not in RETRY_STATUSES or attempt + 1 >= max_attempts:
            return r
        retry_after = r.headers.get("retry-after", "").strip()
        try:
            delay = min(15.0, max(0.5, float(retry_after)))
        except ValueError:
            delay = min(8.0, float(2 ** attempt))
        sleep_fn(delay)
    raise RuntimeError(str(last_exc or "Request failed after retries"))


def _error_text(response: httpx.Response) -> str:
    try:
        d = response.json()
        err = d.get("error")
        if isinstance(err, dict):
            return str(err.get("message") or err)[:300]
        if err:
            return str(err)[:300]
    except ValueError:
        pass
    return f"HTTP {response.status_code}"


def _ask_openai(model: str, images: list[str], question: str, project=None, system_prompt: str = "") -> str:
    spend.check_cap(project, model="openai/" + model)
    key = _api_key("openai_api_key", "OPENAI_API_KEY")
    if not key:
        raise RuntimeError("No OpenAI API key is set. Add one in Settings, Account and models.")
    content = [{"type": "input_text", "text": question}] + [{"type": "input_image", "image_url": u} for u in images]
    payload: dict = {"model": model, "input": [{"role": "user", "content": content}], "stream": False}
    if system_prompt:
        payload["instructions"] = system_prompt
    r = post_with_retry(_client, OPENAI_API, headers={"Authorization": f"Bearer {key}"}, payload=payload)
    if r.status_code >= 400:
        raise RuntimeError(_error_text(r))
    d = r.json()
    in_tok, out_tok, c_read, c_write = spend.extract_usage(d)
    spend.record("openai/" + model, in_tok, out_tok, project=project, cache_read_tokens=c_read, cache_write_tokens=c_write)
    text = d.get("output_text") or "".join(
        c.get("text", "") for o in d.get("output", []) for c in (o.get("content") or []) if isinstance(c, dict)
    )
    if not text:
        raise RuntimeError(_error_text(r))
    return text


def _ask_anthropic(model: str, images: list[str], question: str, project=None, system_prompt: str = "") -> str:
    spend.check_cap(project, model="anthropic/" + model)
    key = _api_key("anthropic_api_key", "ANTHROPIC_API_KEY")
    if not key:
        raise RuntimeError("No Anthropic API key is set. Add one in Settings, Account and models.")
    content = [{"type": "text", "text": question}] + [
        {"type": "image", "source": {"type": "base64", "media_type": u[5:u.index(";")], "data": u.split(",", 1)[1]}}
        for u in images
    ]
    payload: dict = {"model": model, "max_tokens": 1024, "messages": [{"role": "user", "content": content}]}
    if system_prompt:
        payload["system"] = [{"type": "text", "text": system_prompt, "cache_control": {"type": "ephemeral"}}]
    r = post_with_retry(
        _client,
        ANTHROPIC_API,
        headers={"x-api-key": key, "anthropic-version": ANTHROPIC_VERSION},
        payload=payload,
    )
    if r.status_code >= 400:
        raise RuntimeError(_error_text(r))
    d = r.json()
    in_tok, out_tok, c_read, c_write = spend.extract_usage(d)
    spend.record("anthropic/" + model, in_tok, out_tok, project=project, cache_read_tokens=c_read, cache_write_tokens=c_write)
    text = "".join(c.get("text", "") for c in d.get("content", []) if isinstance(c, dict) and c.get("type") == "text")
    if not text:
        raise RuntimeError(_error_text(r))
    return text


def _ask_local(model: str, images: list[str], question: str, project=None, system_prompt: str = "") -> str:
    base = local_base_url()
    if not base:
        raise RuntimeError("No local vision server is set (Settings, Account and models, or ASTROHUNTER_LOCAL_URL).")
    content = [{"type": "text", "text": question}] + [{"type": "image_url", "image_url": {"url": u}} for u in images]
    headers = {}
    if key := os.environ.get("ASTROHUNTER_LOCAL_API_KEY", "").strip():
        headers["Authorization"] = f"Bearer {key}"
    messages = ([{"role": "system", "content": system_prompt}] if system_prompt else []) + [{"role": "user", "content": content}]
    r = post_with_retry(
        _client,
        f"{base}/chat/completions",
        headers=headers,
        payload={"model": model, "messages": messages, "stream": False},
    )
    if r.status_code >= 400:
        raise RuntimeError(_error_text(r))
    d = r.json()
    in_tok, out_tok, c_read, c_write = spend.extract_usage(d)
    spend.record("local/" + model, in_tok, out_tok, project=project, cache_read_tokens=c_read, cache_write_tokens=c_write)
    choices = d.get("choices") or []
    msg = (choices[0].get("message") or {}) if choices else {}
    text = msg.get("content") or ""
    if not text:
        raise RuntimeError(_error_text(r))
    return str(text)


def ask_raw(model: str, images: list[str], question: str, project=None, system_prompt: str = "") -> str:
    """Send images and a question to an official provider API (openai/..., anthropic/...) or local/... server."""
    if model.startswith("anthropic/"):
        return _ask_anthropic(model.removeprefix("anthropic/"), images, question, project=project, system_prompt=system_prompt)
    if model.startswith("openai/"):
        return _ask_openai(model.removeprefix("openai/"), images, question, project=project, system_prompt=system_prompt)
    if model.startswith("local/"):
        return _ask_local(model.removeprefix("local/"), images, question, project=project, system_prompt=system_prompt)
    if "/" not in model:
        return _ask_openai(model, images, question, project=project, system_prompt=system_prompt)
    raise RuntimeError(
        f"Unsupported model route '{model}'. AstroHunter calls official OpenAI or Anthropic APIs (or a local server), "
        "not third-party routers or consumer subscription wrappers."
    )

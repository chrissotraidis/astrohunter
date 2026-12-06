"""Asking a model straight: through the OpenCodex router on this computer, or through Claude Code on the person's own
Claude plan. The second opinions on a star use it (sky_review)."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

import httpx

from . import system

ROUTER = os.environ.get("ASTROHUNTER_ROUTER", "http://127.0.0.1:10100/v1/responses")
_client = httpx.Client(timeout=180)


CLAUDE_CODE = "claude-code/"   # second opinions asked through Claude Code on the person's own Claude plan (EASE_LOOP E5)


def claude_binary() -> str:
    """Where Claude Code is: the path the app found, then the usual places."""
    for found in (os.environ.get("ASTROHUNTER_CLAUDE"), shutil.which("claude"), *system.claude_places()):
        if found and Path(found).is_file():
            return found
    raise RuntimeError(f"Claude Code is not on this {system.COMPUTER}")


def ask_claude_code(model: str, images: list[str], question: str) -> str:
    """The reply of a Claude model run through Claude Code, with no tools, no tool servers, no settings, hooks or memory
    of the person's own and no saved session: it sees the pictures and the question and nothing else."""
    content = [{"type": "text", "text": question}] + [
        {"type": "image", "source": {"type": "base64", "media_type": u[5:u.index(";")], "data": u.split(",", 1)[1]}} for u in images]
    alias = model.removeprefix(CLAUDE_CODE).removeprefix("claude-")
    run = subprocess.run([claude_binary(), "-p", "--safe-mode", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
                          "--model", alias, "--input-format", "stream-json", "--output-format", "stream-json", "--verbose"],
                         input=json.dumps({"type": "user", "message": {"role": "user", "content": content}}) + "\n",
                         capture_output=True, text=True, timeout=240, cwd=tempfile.gettempdir(), encoding="utf-8", **system.QUIET)
    result = None
    for line in run.stdout.splitlines():
        try:
            d = json.loads(line)
        except ValueError:
            continue
        if d.get("type") == "result":
            result = d
    if not result or result.get("is_error"):
        why = str((result or {}).get("result") or run.stderr.strip() or run.stdout.strip() or f"Claude Code stopped ({run.returncode})")
        if "authenticat" in why.lower() or "log in" in why.lower() or "/login" in why:
            why = f"Claude Code is not signed in: run claude in {system.TERMINAL} and sign in with /login"
        raise RuntimeError(why[:300])
    return str(result.get("result") or "")



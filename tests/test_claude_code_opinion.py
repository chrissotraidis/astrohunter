"""Second opinions through Claude Code (EASE_LOOP E5), with a stand-in for the claude program: what it is sent, how its
answer is read, and the words when it is not signed in."""

import json
import stat
import sys

import pytest

from astrohunter import review, system


def fake_claude(tmp_path, result: dict) -> str:
    """A claude that saves its arguments and what it was sent, and answers with one result line."""
    if system.WINDOWS:
        # npm installs Claude Code as claude.cmd, a launcher that Windows runs through its command shell. A stand-in of
        # the same kind shows that AstroHunter starts one as it starts a program, empty argument and all.
        (tmp_path / "result.json").write_text(json.dumps(result), encoding="utf-8")
        (tmp_path / "claude.py").write_text(
            "import pathlib, sys\n"
            "here = pathlib.Path(__file__).parent\n"
            "(here / 'args').write_text(' '.join(sys.argv[1:]), encoding='utf-8')\n"
            "(here / 'stdin').write_bytes(sys.stdin.buffer.read())\n"
            "print((here / 'result.json').read_text(encoding='utf-8'))\n", encoding="utf-8")
        exe = tmp_path / "claude.cmd"
        exe.write_text(f'@"{sys.executable}" "%~dp0claude.py" %*\r\n', encoding="utf-8", newline="")
        return str(exe)
    exe = tmp_path / "claude"
    exe.write_text("#!/bin/sh\n"
                   f"echo \"$@\" > {tmp_path}/args\n"
                   f"cat > {tmp_path}/stdin\n"
                   f"echo '{json.dumps(result)}'\n", encoding="utf-8", newline="\n")
    exe.chmod(exe.stat().st_mode | stat.S_IEXEC)
    return str(exe)


def test_claude_code_answer_is_read(tmp_path, monkeypatch):
    reply = {"type": "result", "is_error": False,
             "result": '{"agrees": true, "summary": "Dips near the predicted windows in sectors 62 and 89."}'}
    monkeypatch.setenv("ASTROHUNTER_CLAUDE", fake_claude(tmp_path, reply))
    text = review.ask_claude_code("claude-code/claude-sonnet", ["data:image/png;base64,AAAA"], "Does it dip?")
    assert json.loads(text)["agrees"] is True
    args = (tmp_path / "args").read_text(encoding="utf-8")
    # No tools, no tool servers, none of the person's settings, no saved session, and the model by its alias.
    for flag in ("--safe-mode", "--strict-mcp-config", "--no-session-persistence", "--model sonnet"):
        assert flag in args
    sent = json.loads((tmp_path / "stdin").read_text(encoding="utf-8"))
    kinds = [c["type"] for c in sent["message"]["content"]]
    assert kinds == ["text", "image"] and sent["message"]["content"][1]["source"]["media_type"] == "image/png"


def test_claude_code_not_signed_in_says_what_to_do(tmp_path, monkeypatch):
    reply = {"type": "result", "is_error": True, "result": "Failed to authenticate: OAuth session expired"}
    monkeypatch.setenv("ASTROHUNTER_CLAUDE", fake_claude(tmp_path, reply))
    with pytest.raises(RuntimeError, match="not signed in"):
        review.ask_claude_code("claude-code/claude-haiku", ["data:image/png;base64,AAAA"], "Does it dip?")

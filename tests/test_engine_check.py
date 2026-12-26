"""Tests for scripts/engine_check.py Codex home setup and config sanitization."""

from __future__ import annotations

import os
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "scripts"))
import engine_check  # noqa: E402


def test_codex_home_copies_auth_never_links(tmp_path, monkeypatch):
    """auth.json is always copied into the check folder, never symlinked or hard-linked."""
    fake_home = tmp_path / "home"
    codex = fake_home / ".codex"
    codex.mkdir(parents=True)
    src_auth = codex / "auth.json"
    src_auth.write_text('{"token":"desktop"}\n', encoding="utf-8")
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: fake_home))

    check_codex = tmp_path / "check" / "Codex"
    engine_check.codex_home(check_codex)

    dst_auth = check_codex / "auth.json"
    assert dst_auth.exists()
    assert not dst_auth.is_symlink()
    assert not os.path.samefile(src_auth, dst_auth)
    assert os.stat(src_auth).st_nlink == 1
    assert dst_auth.read_text(encoding="utf-8") == '{"token":"desktop"}\n'


def test_codex_home_replaces_legacy_hard_link_and_preserves_isolated_auth(tmp_path, monkeypatch):
    """A pre-existing hard link to ~/.codex/auth.json is replaced by a copy; an isolated copy stays untouched."""
    fake_home = tmp_path / "home"
    codex = fake_home / ".codex"
    codex.mkdir(parents=True)
    src_auth = codex / "auth.json"
    src_auth.write_text('{"token":"desktop"}\n', encoding="utf-8")
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: fake_home))

    check_codex = tmp_path / "check" / "Codex"
    check_codex.mkdir(parents=True)
    dst_auth = check_codex / "auth.json"
    try:
        os.link(src_auth, dst_auth)
    except OSError:
        pytest.skip("hard links are not supported on this filesystem")
    assert os.path.samefile(src_auth, dst_auth)

    engine_check.codex_home(check_codex)
    assert dst_auth.exists()
    assert not dst_auth.is_symlink()
    assert not os.path.samefile(src_auth, dst_auth)
    assert os.stat(src_auth).st_nlink == 1
    assert src_auth.read_text(encoding="utf-8") == '{"token":"desktop"}\n'

    # An existing independent auth.json in the check folder is preserved.
    dst_auth.write_text('{"token":"isolated"}\n', encoding="utf-8")
    engine_check.codex_home(check_codex)
    assert dst_auth.read_text(encoding="utf-8") == '{"token":"isolated"}\n'


def test_codex_home_replaces_legacy_symlink_without_touching_desktop_auth(tmp_path, monkeypatch):
    """A pre-existing symlink to ~/.codex/auth.json is unlinked and replaced with a copy."""
    fake_home = tmp_path / "home"
    codex = fake_home / ".codex"
    codex.mkdir(parents=True)
    src_auth = codex / "auth.json"
    src_auth.write_text('{"token":"desktop"}\n', encoding="utf-8")
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: fake_home))

    check_codex = tmp_path / "check" / "Codex"
    check_codex.mkdir(parents=True)
    dst_auth = check_codex / "auth.json"
    try:
        dst_auth.symlink_to(src_auth)
    except OSError:
        pytest.skip("symbolic links require elevated rights on this platform")

    engine_check.codex_home(check_codex)
    assert dst_auth.exists()
    assert not dst_auth.is_symlink()
    assert not os.path.samefile(src_auth, dst_auth)
    assert src_auth.read_text(encoding="utf-8") == '{"token":"desktop"}\n'


def test_codex_home_sanitizes_config_and_strips_proxies(tmp_path, monkeypatch):
    """config.toml keeps safe settings and installed plugins while dropping proxy providers and URLs."""
    fake_home = tmp_path / "home"
    codex = fake_home / ".codex"
    codex.mkdir(parents=True)
    (codex / "config.toml").write_text(
        "\n".join(
            [
                'model = "gpt-5"',
                'model_provider = "opencodex"',
                'openai_base_url = "http://127.0.0.1:10100/v1"',
                'model_catalog_json = "opencodex-catalog.json"',
                'model_reasoning_effort = "medium"',
                'sandbox_mode = "danger-full-access"',
                'approval_policy = "on-request"',
                'default_permissions = "custom"',
                "",
                "[permissions.custom]",
                'extends = ":danger-full-access"',
                "",
                "[model_providers.opencodex]",
                'base_url = "http://localhost:10100/v1"',
                "",
                "[profiles.work]",
                'model = "gpt-5"',
                "",
                "[features]",
                "memories = false",
                "",
                "[plugins.astrohunter]",
                "enabled = true",
                "",
                "[shell_environment_policy]",
                'set = { OPENAI_BASE_URL = "http://127.0.0.1:10100/v1" }',
                'inherit = "core"',
                "",
            ]
        ),
        encoding="utf-8",
    )
    monkeypatch.setattr(Path, "home", classmethod(lambda cls: fake_home))

    check_codex = tmp_path / "check" / "Codex"
    engine_check.codex_home(check_codex)

    written = (check_codex / "config.toml").read_text(encoding="utf-8")
    assert 'model_reasoning_effort = "medium"' in written
    assert "[features]" in written and "memories = false" in written
    assert "[plugins.astrohunter]" in written and "enabled = true" in written
    assert 'inherit = "core"' in written
    for forbidden in (
        "opencodex",
        "127.0.0.1",
        "localhost",
        "10100",
        "[model_providers",
        "[profiles",
        "base_url",
        "catalog_json",
        "sandbox_mode",
        "approval_policy",
        "default_permissions",
        "[permissions",
    ):
        assert forbidden not in written.lower()

"""Shared settings for the tests: system folders, and a cache of the test run's own."""

import os
from pathlib import Path

import pytest

from astrohunter import system

TEMP_DIRS = system.temp_dirs


@pytest.fixture(autouse=True)
def folders_of_the_tests_are_not_temp(monkeypatch):
    """AstroHunter keeps projects out of the system's temp folders, and on Windows pytest's own folders are inside one.
    So there the tests count only the Windows folder's Temp as temporary; one test puts the real rule back."""
    if system.WINDOWS:
        monkeypatch.setattr(system, "temp_dirs", lambda: [(Path(os.environ["SystemRoot"]) / "Temp").resolve()])


@pytest.fixture(autouse=True)
def downloads_stay_out_of_the_persons_cache(monkeypatch, tmp_path_factory):
    """Downloads go to a cache of the test run's own, never the person's (on 2 December 2026
    the tests left a catalog in a Windows user's own folder). A test that needs an empty cache sets its own."""
    if not os.environ.get("ASTROHUNTER_CACHE"):
        monkeypatch.setenv("ASTROHUNTER_CACHE", str(tmp_path_factory.getbasetemp() / "cache"))

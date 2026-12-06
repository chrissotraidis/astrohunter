"""What differs between a Mac, Windows and Linux, kept in one place: AstroHunter's own folder, the folders a system
empties, a lock on a file, putting a finished file in place, starting a program, and a font for labels on pictures."""

from __future__ import annotations

import os
import subprocess
import tempfile
import time
from pathlib import Path

WINDOWS = os.name == "nt"
COMPUTER = "PC" if WINDOWS else "Mac"               # as in "the downloads stay on this Mac"
TERMINAL = "PowerShell" if WINDOWS else "Terminal"   # where a person types a command
# A program started from the tool server on Windows would open a console window of its own without this.
QUIET = {"creationflags": subprocess.CREATE_NO_WINDOW} if WINDOWS else {}


def support_dir() -> Path:
    """AstroHunter's own folder, where the app keeps its engine, its tools, the keys file and downloaded map sheets."""
    if WINDOWS:
        return Path(os.environ.get("LOCALAPPDATA") or Path.home() / "AppData" / "Local") / "AstroHunter"
    return Path.home() / "Library" / "Application Support" / "AstroHunter"


def cache_dir() -> Path:
    """Where downloaded archive files are kept: ASTROHUNTER_CACHE, else the usual cache folder."""
    d = Path(os.environ.get("ASTROHUNTER_CACHE") or (support_dir() / "cache" if WINDOWS else Path.home() / ".cache" / "astrohunter"))
    d.mkdir(parents=True, exist_ok=True)
    return d


def access_key(name: str) -> str:
    """A free key a service asks for, such as OpenAlex's: from ASTROHUNTER_<NAME>_TOKEN, or the keys file the app's
    Settings write."""
    import json
    if os.environ.get(f"ASTROHUNTER_{name.upper()}_TOKEN"):
        return os.environ[f"ASTROHUNTER_{name.upper()}_TOKEN"].strip()
    f = Path(os.environ.get("ASTROHUNTER_KEYS", support_dir() / "keys.json"))
    try:
        return str(json.loads(f.read_text(encoding="utf-8")).get(name) or "").strip()
    except (OSError, ValueError):
        return ""


def temp_dirs() -> list[Path]:
    """Folders the system empties on its own, so nothing that should last goes in them."""
    if WINDOWS:
        return [Path(tempfile.gettempdir()).resolve(), (Path(os.environ.get("SystemRoot") or "C:/Windows") / "Temp").resolve()]
    return [Path("/tmp").resolve()]


def claude_places() -> list[str]:
    """Where Claude Code is usually installed, for when it is not on the PATH."""
    if WINDOWS:
        return [str(Path.home() / ".local" / "bin" / "claude.exe"),
                str(Path(os.environ.get("APPDATA") or Path.home() / "AppData" / "Roaming") / "npm" / "claude.cmd")]
    return [str(Path.home() / ".local" / "bin" / "claude"), "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]


if WINDOWS:
    import msvcrt

    def lock(fh) -> None:
        """Wait for the lock on an open file, then hold it. Windows locks bytes of a file; the first stands for all."""
        while True:
            try:
                fh.seek(0)
                msvcrt.locking(fh.fileno(), msvcrt.LK_NBLCK, 1)
                return
            except OSError:
                time.sleep(0.01)

    def unlock(fh) -> None:
        fh.seek(0)
        msvcrt.locking(fh.fileno(), msvcrt.LK_UNLCK, 1)
else:
    import fcntl

    def lock(fh) -> None:
        """Wait for the lock on an open file, then hold it."""
        fcntl.flock(fh, fcntl.LOCK_EX)

    def unlock(fh) -> None:
        fcntl.flock(fh, fcntl.LOCK_UN)


def _patient(action):
    """Windows refuses to replace a file while a reader has it open, and to open one in the moment it is replaced.
    Both pass in milliseconds, so there the action is tried again for up to two seconds. Elsewhere it runs once."""
    for tries in range(200):
        try:
            return action()
        except PermissionError:
            if not WINDOWS or tries == 199:
                raise
            time.sleep(0.01)


def swap(tmp: Path, dest: Path) -> None:
    """Put a finished file in the place of another in one step, so a reader never sees half a file."""
    _patient(lambda: os.replace(tmp, dest))


def read_text(f: Path) -> str:
    """The text of a file that may be swapped for a finished copy while it is read."""
    return _patient(lambda: f.read_text(encoding="utf-8"))


HELVETICA = "/System/Library/Fonts/Helvetica.ttc"
FONTS = ("/System/Library/Fonts/SFNS.ttf", HELVETICA, "C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf")


def font(size: int, first: str = ""):
    """A clear font for labels on a picture: the one asked for first, then the system's own, then Pillow's default."""
    from PIL import ImageFont
    for path in filter(None, (first, *FONTS)):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default(size=size)

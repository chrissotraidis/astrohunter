"""List the words a person sees in the Mac app that the Windows app does not have yet.

    uv run python scripts/words_parity.py              # how many are missing, file by file
    uv run python scripts/words_parity.py HomeView     # the missing words of one Swift file
    uv run python scripts/words_parity.py --check      # fail when anything is missing that is not allowed

The two apps say the same things. Every piece of text in the Swift views (two words or more, in quotes) is looked for
in the C# of the Windows app. Words that differ on purpose are in WORDS (the Mac's word and the Windows word), and
Mac-only sentences are in ALLOWED with the reason. Use the list as the to-do list for a screen."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SWIFT = ROOT / "app" / "Sources" / "Dighouse"
WINDOWS = ROOT / "windows"

# The Mac's word, and the word Windows uses for the same thing. Applied to the Mac's text before it is looked for.
WORDS = [
    (r"\bthis Mac\b", "this PC"), (r"\bthe Mac\b", "the PC"), (r"\byour Mac\b", "your PC"), (r"\bMac\b", "PC"),
    ("Show in Finder", "Show in File Explorer"), (r"\bin the Finder\b", "in File Explorer"), (r"\bin Finder\b", "in File Explorer"),
    ("In Terminal", "In PowerShell"), (r"\bin Terminal\b", "in PowerShell"), (r"⌘\+ and ⌘−", "Ctrl and + or −"), ("⌘", "Ctrl+"),
    ("iCloud", "OneDrive"), ("the Trash", "the Recycle Bin"), ("VoiceOver", "Narrator"),
    ("Move to Trash", "Move to the Recycle Bin"), (r"\bReturn\b", "Enter"),
]
MENU = "The Mac's menu bar. Windows has no menu bar: these are buttons on the page, Ctrl keys and Ctrl+K."
PERF = "A line of perf.log, the Mac's timing log for checks by agents. Windows has the stall watcher (Perf.cs) without the scripted tour."
PICKER = "The message line of the Mac's file dialog. Windows' file picker has none; the words beside its button say the same."
MAPS = "The Mac's maps are Apple's. Windows uses OpenStreetMap and says so in its own words (PARITY.md, allowed differences)."
# Text that belongs to the Mac alone: the start of the text, and why Windows has no twin for it.
ALLOWED: dict[str, str] = {
    "New Chat": MENU,
    "New Project…": MENU,
    "Open Project Folder…": MENU,
    "Welcome Guide": MENU,
    "First Project Tutorial": MENU,
    "Commands and Shortcuts": MENU,
    "How a Search Works": MENU,
    "Dighouse on GitHub": MENU,
    "Export Project…": MENU,
    "Open a project first": MENU,
    "Hide Sidebar": MENU,
    "Show Sidebar": MENU,
    "Jump To…": MENU,
    "Find a Chat…": MENU,
    "Bigger Text": MENU,
    "Smaller Text": MENU,
    "Text Size": MENU,
    "Research Record": MENU,
    "Search Report": MENU,
    "No report yet": MENU,
    "Stop the Run": MENU,
    "Nothing is running": MENU,
    "NSWindow Frame main": "The key macOS keeps the window's place under. Windows keeps it in settings.",
    "launch: engine and chats ready": PERF,
    "second opinions: asked for": PERF,
    "second opinions: done in": PERF,
    "Home read ": PERF,
    "reading the open project (": PERF,
    "engine message ": PERF,
    "Last lines of perf.log": PERF,
    "Second opinions now use ": "A one-time move for Mac users who had the old default second-opinion model. Windows has had no such users.",
    "Choose a Dighouse project folder": "The message line of the Mac's folder dialog. Windows' folder dialog has none.",
    "The records, notes, sources and reports, without downloaded data": "The message line of the Mac's save dialog. Windows' save dialog has none; Data says what the zip holds.",
    "The project was not exported": "The Mac's alert. On Windows the reason shows on Data, where the export was asked for.",
    "Dighouse is working": "The reason macOS asks for when an app keeps the Mac awake. Windows asks for none.",
    "Could not write the question.": "The Mac's JSON writer can refuse a message. Windows' writes any message.",
    "/Library/Mobile Documents": "iCloud's folders on a Mac. Windows looks for OneDrive's.",
    "echo DH_PATH=": "The Mac reads the PATH from a login shell. Windows reads it from the system.",
    "EEE, dd MMM yyyy": "A date format, not words.",
    "Leave the tutorial. Home and the Help menu": "Windows has no Help menu; its tip says Home brings the tutorial back.",
    "Needs uv, a small program that runs the tools. A downloaded Dighouse carries it": "Windows fetches uv itself, and says so.",
    "Asks Apple Maps for the town nearest": MAPS,
    "Opens Apple Maps at the middle of this": MAPS,
    "its map is Apple's": MAPS,
    "Clear the search": "Windows' text boxes have their own clear button.",
    "Images, video, audio, or any file the agent should read.": PICKER,
    "A ground model (GeoTIFF) or a point cloud (LAS or LAZ).": PICKER,
    "A CSV with columns name, lat and lon": PICKER,
    "Library/Application Support": "The Mac's folder for app data. Windows uses %LOCALAPPDATA%.",
    "Apple Maps": MAPS,
}
# Swift files that belong to the Mac alone.
MAC_ONLY_FILES = {"Perf": PERF}

# Text that is not for a person: icon names, keys, paths, formats, tool names.
NOT_WORDS = re.compile(r"^[a-z0-9_.\-/:%@#]+$|^\W*$")


def literals(code: str) -> list[str]:
    r"""The string literals on one line of Swift, whole. A value put into one, \( ... ), can hold strings of its own,
    such as String(format: "%.1f", x): those belong to the value and do not end the text around it."""
    found, i = [], 0
    while i < len(code):
        if code[i] != '"':
            i += 1
            continue
        text, i = _literal(code, i + 1)
        if text is not None:
            found.append(text)
    return found


def _literal(code: str, i: int) -> tuple[str | None, int]:
    """The literal that starts at i (just after its opening quote), and where reading goes on. None if it never ends."""
    start = i
    while i < len(code):
        if code.startswith("\\(", i):
            i, depth = i + 2, 1
            while i < len(code) and depth:
                if code[i] == '"':
                    _, i = _literal(code, i + 1)
                    continue
                depth += (code[i] == "(") - (code[i] == ")")
                i += 1
            continue
        if code[i] == "\\":
            i += 2
            continue
        if code[i] == '"':
            return code[start:i], i + 1
        i += 1
    return None, i


def texts(source: str) -> list[str]:
    """The quoted text of a Swift file that a person could read: two words or more, starting like a sentence or a label."""
    found = []
    for line in source.split("\n"):
        code = line.split("//")[0] if not line.strip().startswith("///") else ""
        for text in literals(code):
            if " " not in text.strip() or NOT_WORDS.match(text) or len(text) < 6:
                continue
            found.append(text)
    return found


def pieces(text: str) -> list[str]:
    r"""The fixed parts of a text, between the values put into it: "Tile \(tile): \(verdict)" has "Tile " and ": "."""
    parts, depth, piece, i = [], 0, "", 0
    while i < len(text):
        if text.startswith("\\(", i):
            depth += 1
            if depth == 1:
                parts.append(piece)
                piece = ""
            i += 2
            continue
        if depth:
            depth += (text[i] == "(") - (text[i] == ")")
        else:
            piece += text[i]
        i += 1
    parts.append(piece)
    return [p.replace('\\"', '"').replace("\\n", "\n") for p in parts if len(p.strip()) >= 8]


def as_windows(text: str) -> str:
    for old, new in WORDS:
        text = re.sub(old, new, text)
    return text


def without_comments(source: str) -> str:
    """C# with its comments taken out, so a word in a comment does not count as a word the Windows app shows. A // inside
    a string is kept: it is the comment's start only where the quotes before it on the line are even."""
    kept = []
    for line in source.split("\n"):
        if line.lstrip().startswith("//"):
            continue
        at, quotes = 0, 0
        while (at := line.find("//", at)) != -1:
            quotes = len(re.findall(r'(?<!\\)"', line[:at]))
            if quotes % 2 == 0:
                line = line[:at]
                break
            at += 2
        kept.append(line)
    return "\n".join(kept)


def missing() -> dict[str, list[str]]:
    corpus = "\n".join(without_comments(f.read_text(encoding="utf-8")) for f in WINDOWS.rglob("*.cs") if "obj" not in f.parts and "bin" not in f.parts)
    corpus = corpus.replace('\\"', '"').replace("\\n", "\n")
    out: dict[str, list[str]] = {}
    for f in sorted(SWIFT.glob("*.swift")):
        if f.stem in MAC_ONLY_FILES:
            continue
        gone = []
        for text in dict.fromkeys(texts(f.read_text(encoding="utf-8"))):
            if any(text.startswith(start) for start in ALLOWED):
                continue
            if any(as_windows(part) not in corpus and part not in corpus for part in pieces(text)):
                gone.append(text)
        if gone:
            out[f.stem] = gone
    return out


def main() -> int:
    gone = missing()
    wanted = [a for a in sys.argv[1:] if not a.startswith("--")]
    if wanted:
        for name in wanted:
            for text in gone.get(name, []):
                print(text)
        return 0
    total = sum(len(v) for v in gone.values())
    for name, words in gone.items():
        print(f"{len(words):5}  {name}")
    print(f"{total:5}  in all")
    return 1 if "--check" in sys.argv and total else 0


if __name__ == "__main__":
    sys.exit(main())

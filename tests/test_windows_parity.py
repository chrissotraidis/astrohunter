"""Dighouse for Mac and Dighouse for Windows stay the same app (docs/loops/WINDOWS_LOOP.md). These checks read the
source of both and fail when they have drifted apart."""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def test_the_windows_copy_of_the_macs_lists_is_up_to_date():
    """The tools in plain words, the workflows and their prompts, and the open data sources live in ToolGuide.swift.
    The C# copy is written from it, so a change there that was not carried over fails here."""
    check = subprocess.run([sys.executable, str(ROOT / "scripts" / "port_swift_data.py"), "--check"], capture_output=True, text=True, encoding="utf-8")
    assert check.returncode == 0, check.stdout + check.stderr


def test_the_windows_app_says_what_the_mac_says():
    """Every text a person reads in the Mac app is in the Windows app too, in the Windows words, unless words_parity.py
    allows it with a reason. A new Mac text that Windows lacks fails here."""
    check = subprocess.run([sys.executable, str(ROOT / "scripts" / "words_parity.py"), "--check"], capture_output=True, text=True, encoding="utf-8")
    assert check.returncode == 0, check.stdout + check.stderr


def test_both_apps_have_the_same_version():
    """They are released together, from one commit, under one version (scripts/release.py). The Mac's is in
    app/Info.plist and the Windows app's in its .csproj, so a change to one that was not made to the other fails here."""
    check = subprocess.run([sys.executable, str(ROOT / "scripts" / "release.py"), "check"], capture_output=True, text=True, encoding="utf-8")
    assert check.returncode == 0, check.stdout + check.stderr


def test_every_swift_file_of_logic_has_its_windows_twin():
    """Files in Dighouse.Core keep the names of their Swift twins, so a change on one side is easy to find on the other.
    Core.swift is split in four, and three files have no Swift twin: they do what Foundation does for the Mac."""
    swift = {f.stem for f in (ROOT / "app" / "Sources" / "Dighouse").glob("*.swift")}
    core = {f.name.split(".")[0] for f in (ROOT / "windows" / "Dighouse.Core").glob("*.cs")}
    from_core_swift = {"Paths", "Shell", "Finds", "Keys"}
    windows_only = {"Json", "Settings", "Observable"}
    assert core - swift - from_core_swift - windows_only == set()


def _hex(red: float, green: float, blue: float) -> tuple[int, int, int]:
    return tuple(int(round(v * 255 + 1e-9)) for v in (red, green, blue))


def _swift_colour(text: str) -> tuple[int, int, int]:
    """A colour as Core.swift writes one: rgb(0x261E17), Color(white: 0.129), Color(red:green:blue:) or .white."""
    text = text.strip()
    if m := re.match(r"rgb\(0x([0-9A-Fa-f]{6})\)", text):
        n = int(m.group(1), 16)
        return (n >> 16) & 255, (n >> 8) & 255, n & 255
    if m := re.match(r"Color\(white: ([0-9.]+)\)", text):
        return _hex(float(m.group(1)), float(m.group(1)), float(m.group(1)))
    if m := re.match(r"Color\(red: ([0-9.]+), green: ([0-9.]+), blue: ([0-9.]+)\)", text):
        return _hex(float(m.group(1)), float(m.group(2)), float(m.group(3)))
    if text == ".white":
        return 255, 255, 255
    raise AssertionError(f"A colour written in a way this test does not read: {text}")


def test_the_colours_are_the_same_on_both():
    """Theme.xaml holds, under the same names, every colour of Palette and Theme in Core.swift. A channel may differ by
    one, since the Mac writes some greys as a share of white."""
    swift = (ROOT / "app" / "Sources" / "Dighouse" / "Core.swift").read_text(encoding="utf-8")
    xaml = (ROOT / "windows" / "Dighouse.App" / "Themes" / "Theme.xaml").read_text(encoding="utf-8")

    def windows(block: str) -> dict[str, tuple[int, int, int]]:
        return {name: (int(v[0:2], 16), int(v[2:4], 16), int(v[4:6], 16)) for name, v in re.findall(r'<Color x:Key="(\w+)">#([0-9A-Fa-f]{6})</Color>', block)}

    def same(a: tuple[int, int, int], b: tuple[int, int, int]) -> bool:
        return all(abs(x - y) <= 1 for x, y in zip(a, b))

    looks = re.findall(r"static let (earth|canopy|graphite) = Palette\((.*?)\)\n", swift, re.S)
    assert [name for name, _ in looks] == ["earth", "canopy", "graphite"]
    for name, body in looks:
        body = re.sub(r"//[^\n]*", "", body)
        mac = {key: _swift_colour(value) for key, value in re.findall(r"(\w+): (rgb\(0x[0-9A-Fa-f]{6}\)|Color\(white: [0-9.]+\)|\.white)", body)}
        block = re.search(rf'<ResourceDictionary x:Key="{name.capitalize()}">(.*?)</ResourceDictionary>', xaml, re.S).group(1)
        win = windows(block)
        assert set(mac) == set(win) and len(mac) == 14, (name, sorted(set(mac) ^ set(win)))
        assert not [key for key in mac if not same(mac[key], win[key])], (name, [(key, mac[key], win[key]) for key in mac if not same(mac[key], win[key])])
    fixed = {name: _swift_colour(value) for name, value in re.findall(r"static let (\w+) = (Color\(red: [0-9.]+, green: [0-9.]+, blue: [0-9.]+\))", swift)}
    after = windows(xaml.split("</ResourceDictionary>")[-2])
    assert set(fixed) == set(after) == {"water", "violet", "rose", "clay", "sky"}
    assert not [key for key in fixed if not same(fixed[key], after[key])]


def test_every_icon_the_mac_uses_has_its_windows_twin():
    """The Mac names its icons as SF Symbols. Each name used in the Swift code has a Fluent icon in the Windows app's
    list (windows/scripts/make_icons.py writes it), or is one of Dighouse's own drawings."""
    pattern = re.compile(r'(?:systemName|systemImage|icon|glyph|Glyph\(name|IconTile\(name|EmptyDrawing\(name)\s*:\s*"([a-z][a-z0-9.]*)"|nav\("([a-z0-9.]+)"')
    used = set()
    for f in (ROOT / "app" / "Sources" / "Dighouse").glob("*.swift"):
        for m in pattern.finditer(f.read_text(encoding="utf-8")):
            used.add(m.group(1) or m.group(2))
    known = set(re.findall(r'\["([a-z0-9.]+)"\] = \(0x', (ROOT / "windows" / "Dighouse.App" / "Controls" / "Icons.Data.cs").read_text(encoding="utf-8")))
    missing = sorted(name for name in used if not name.startswith("dig.") and name not in known)
    assert not missing, f"Add these to ICONS in windows/scripts/make_icons.py and run it: {missing}"

def test_every_shortcut_the_windows_app_lists_is_wired():
    """Commands.cs holds the shortcuts /help lists on Windows, and App.xaml.cs wires them. A letter or number that is
    listed but not wired fails here: Ctrl+R, Ctrl+Shift+R and Ctrl+Shift+E once were."""
    listed_code = (ROOT / "windows" / "Dighouse.Core" / "Commands.cs").read_text(encoding="utf-8")
    block = listed_code.split("Shortcuts =", 1)[1].split("];", 1)[0]
    listed = {(mods.rstrip("+"), key) for mods, key in re.findall(r"Ctrl\+((?:Shift\+|Alt\+)?)([A-Z0-9])\b", block)}
    wired = set()
    for line in (ROOT / "windows" / "Dighouse.App" / "App.xaml.cs").read_text(encoding="utf-8").splitlines():
        if m := re.search(r"Add\(VirtualKey\.(\w+),", line):
            key = m.group(1).removeprefix("Number")
            mods = "Shift" if "VirtualKeyModifiers.Shift" in line else "Alt" if "VirtualKeyModifiers.Menu" in line else ""
            wired.add((mods, key))
    assert listed, "no shortcuts read from Commands.cs"
    assert not listed - wired, f"Listed in /help but not wired in App.xaml.cs: {sorted(listed - wired)}"


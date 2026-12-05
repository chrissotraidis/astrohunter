"""Write the C# copy of the lists the Swift app keeps in code, so the two apps hold the same words.

    uv run python scripts/port_swift_data.py           # rewrite the C# files
    uv run python scripts/port_swift_data.py --check   # fail when a C# file is not what the Swift gives

The Mac app's lists (the tools in plain words, the workflows and their prompts, the open data sources, the places to
start, the commands) are Swift literals. A Swift literal is nearly a C# one, so each list is copied with a few changes: "new" before a type, labels
with a capital letter, nil as null. Change the list in the Swift file, run this, and commit both. The words that differ
between the systems are in WORDS. tests/test_windows_parity.py runs the check."""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Words in the Mac app's lists that read differently on Windows.
WORDS = [(r"\bMac\b", "PC"), (r"\bReturn\b", "Enter")]

PORTS = [
    {
        "swift": "app/Sources/Dighouse/ToolGuide.swift",
        "cs": "windows/Dighouse.Core/ToolGuide.Data.cs",
        "class": "ToolGuide",
        "types": ["Pack", "Tool", "Handoff", "Workflow", "DataSource", "Addon"],
        "enums": {".general": "Scope.General", ".project": "Scope.Project"},
        # Each list, as it is declared in Swift and as it is declared in C#. A dictionary closes with a brace.
        "lists": [
            ("static let packs: [Pack] = [", "public static readonly Pack[] Packs = ["),
            ("static let addons: [String: Addon] = [", "public static readonly Dictionary<string, Addon> Addons = new() {"),
            ("static let stages: [(title: String, icon: String, tools: Set<String>)] = [",
             "public static readonly (string Title, string Icon, HashSet<string> Tools)[] Stages = ["),
            ("static let carryOn = Workflow(", "public static readonly Workflow CarryOn = new Workflow("),
            ("static let widen = ", "public const string Widen = "),
            ("static let workflows: [Workflow] = [", "public static readonly Workflow[] Workflows = ["),
            ("static let sources: [DataSource] = [", "public static readonly DataSource[] Sources = ["),
            ("static let moreSources: [DataSource] = [", "public static readonly DataSource[] MoreSources = ["),
            ("static let notYet: [(String, String)] = [", "public static readonly (string, string)[] NotYet = ["),
            ("static let rules = [", "public static readonly string[] Rules = ["),
        ],
    },
    {
        "swift": "app/Sources/Dighouse/HomeView.swift",
        "cs": "windows/Dighouse.Core/HomeView.Data.cs",
        "class": "StartingPoints",
        "types": ["StartingPoint"],
        "enums": {".learn": "StartingPoint.Kinds.Learn", ".search": "StartingPoint.Kinds.Search", ".own": "StartingPoint.Kinds.Own"},
        "lists": [
            ("static let own = StartingPoint(", "public static readonly StartingPoint Own = new StartingPoint("),
            ("static let all: [StartingPoint] = [", "public static readonly StartingPoint[] All = ["),
            ("static let teaser: [String: String] = [", "public static readonly Dictionary<string, string> Teaser = new() {"),
        ],
    },
    {
        "swift": "app/Sources/Dighouse/Commands.swift",
        "cs": "windows/Dighouse.Core/Commands.Data.cs",
        "class": "SlashCommands",
        "types": ["SlashCommand"],
        "enums": {".search": "SlashCommand.Groups.Search", ".chat": "SlashCommand.Groups.Chat"},
        "lists": [
            ("static let all: [SlashCommand] = [", "public static readonly SlashCommand[] All = ["),
        ],
    },
    {
        "swift": "app/Sources/Dighouse/BlindTest.swift",
        "cs": "windows/Dighouse.Core/BlindTest.Data.cs",
        "class": "TestSites",
        "types": ["Site"],
        "enums": {},
        "lists": [
            ("static let all: [Site] = [", "public static readonly Site[] All = ["),
        ],
    },
    {
        "swift": "app/Sources/Dighouse/Tutorial.swift",
        "cs": "windows/Dighouse.Core/Tutorial.Data.cs",
        "class": "Tutorial",
        "types": ["StartingPoint"],
        "enums": {".learn": "StartingPoint.Kinds.Learn"},
        "lists": [
            ("static let point = StartingPoint(", "public static readonly StartingPoint Point = new StartingPoint("),
        ],
    },
    {
        # Where each kind of open data reaches, for the maps. National comes before registers here, because a register
        # names a country's outline and C# fills its lists in the order they are written.
        "swift": "app/Sources/Dighouse/ToolboxView.swift",
        "cs": "windows/Dighouse.Core/ToolboxView.Reach.cs",
        "class": "Reach",
        "types": [],
        "enums": {},
        "rewrite": [(r'national\.first \{ \$0\.name == ("[^"]+") \}\?\.ring \?\? \[\]', r"Ring(\1)")],
        "lists": [
            ("static let sonar: [[Double]] = [", "public static readonly double[][] Sonar = ["),
            ("static let unitedStates: [Double] = [", "public static readonly double[] UnitedStates = ["),
            ("static let ancient: [Double] = [", "public static readonly double[] Ancient = ["),
            ("static let national: [(name: String, ring: [Double])] = [", "public static readonly (string Name, double[] Ring)[] National = ["),
            ("static let registers: [(name: String, full: Bool, ring: [Double])] = [",
             "public static readonly (string Name, bool Full, double[] Ring)[] Registers = ["),
        ],
    },
    {
        # The nine ways of drawing a find's close view, on its card in Decide (FindCard.views on the Mac).
        "swift": "app/Sources/Dighouse/Decide.swift",
        "cs": "windows/Dighouse.Core/Decide.Data.cs",
        "class": "CloseViews",
        "types": [],
        "enums": {},
        "lists": [
            ("static let views: [(style: String, title: String, shows: String)] = [", "public static readonly (string Style, string Title, string Shows)[] All = ["),
        ],
    },
    {
        # The pictures in the Toolbox's walk through one real search at Cahokia, and the map's layers.
        "swift": "app/Sources/Dighouse/ToolboxView.swift",
        "cs": "windows/Dighouse.Core/ToolboxView.Data.cs",
        "class": "ToolboxArt",
        "types": ["Spot"],
        "enums": {},
        "lists": [
            ("private let rows: [[Spot]] = [", "public static readonly Spot[][] Tiles = ["),
            ("var papers: [(String, String, Bool)] = [", "public static readonly (string Title, string By, bool Free)[] Papers = ["),
            ("            PapersArt(papers: [", "public static readonly (string Title, string By, bool Free)[] Records = ["),
            ("private let lines: [(String, String)] = [", "public static readonly (string Title, string Text)[] RecordLines = ["),
            ("private let layers: [(id: String, name: String)] = [", "public static readonly (string Id, string Name)[] Layers = ["),
        ],
    },
]


def pieces(text: str) -> list[tuple[bool, str]]:
    """Swift source as pieces that are a string literal (True) or code (False), so code is changed and words are not."""
    out, i, start = [], 0, 0
    while i < len(text):
        if text.startswith("//", i):   # a comment runs to the end of its line and may hold a quote
            i = text.find("\n", i) if "\n" in text[i:] else len(text)
            continue
        if text[i] == '"':
            if i > start:
                out.append((False, text[start:i]))
            j = i + 1
            while text[j] != '"':
                j += 2 if text[j] == "\\" else 1
            out.append((True, text[i:j + 1]))
            i = start = j + 1
            continue
        i += 1
    if start < len(text):
        out.append((False, text[start:]))
    return out


def declaration(text: str, opening: str) -> str:
    """One declaration, from its opening words to the bracket that closes it (or the end of the line for plain text)."""
    at = text.index("    " + opening)
    if not opening.rstrip().endswith(("[", "(")):
        return text[at:text.index("\n", at)]
    depth, i = 1, at + len("    " + opening)   # the opening words end with the bracket that is to be closed
    for is_string, piece in pieces(text[i:]):
        if not is_string:
            for k, c in enumerate(piece):
                depth += (c in "[(") - (c in "])")
                if depth == 0:
                    return text[at:i + k + 1]
        i += len(piece)
    raise ValueError(f"no end to {opening}")


def to_cs(swift: str, port: dict, opening: str, cs_opening: str) -> str:
    body = swift[len("    " + opening):]
    for old, new in port.get("rewrite", []):
        body = re.sub(old, new, body)
    types = "|".join(port["types"]) or "(?!)"
    out = []
    for is_string, piece in pieces(body):
        if is_string:
            for old, new in WORDS:
                piece = re.sub(old, new, piece)
            piece = re.sub(r"\\u\{([0-9A-Fa-f]{4})\}", r"\\u\1", piece)
        else:
            piece = re.sub(rf"\b({types})\(", r"new \1(", piece)
            piece = re.sub(r"\b([a-z]\w*):", lambda m: m.group(1)[0].upper() + m.group(1)[1:] + ":", piece)
            piece = re.sub(r"\bnil\b", "null", piece)
            for old, new in port["enums"].items():
                piece = piece.replace(old, new)
        out.append(piece)
    cs = cs_opening + "".join(out)
    if cs_opening.endswith("{"):   # a dictionary: "key": value becomes ["key"] = value, and it closes with a brace
        cs = re.sub(r'(?m)^(\s*)("[^"\n]+"): ', r"\1[\2] = ", cs)
        cs = cs[: cs.rindex("]")] + "}"
    return "    " + cs + ";"


def comments_before(text: str, opening: str) -> str:
    """The /// lines above a declaration."""
    lines = text[: text.index("    " + opening)].split("\n")[:-1]
    kept = []
    while lines and lines[-1].strip().startswith("///"):
        kept.insert(0, lines.pop())
    return "".join(line + "\n" for line in kept)


def port(spec: dict) -> str:
    text = (ROOT / spec["swift"]).read_text(encoding="utf-8")
    parts = [f"// Written by scripts/port_swift_data.py from {spec['swift']}. Do not edit it here:\n"
             "// change the list in the Swift file, run the script, and commit both.\n\n"
             "namespace Dighouse;\n\n"
             f"public static partial class {spec['class']}\n{{\n"]
    blocks = []
    for opening, cs_opening in spec["lists"]:
        blocks.append(comments_before(text, opening) + to_cs(declaration(text, opening), spec, opening, cs_opening) + "\n")
    return "".join(parts) + "\n".join(blocks) + "}\n"


def main() -> int:
    stale = []
    for spec in PORTS:
        made, target = port(spec), ROOT / spec["cs"]
        if "--check" in sys.argv:
            if not target.exists() or target.read_text(encoding="utf-8") != made:
                stale.append(spec["cs"])
        else:
            target.write_text(made, encoding="utf-8", newline="\n")
            print("wrote", spec["cs"])
    for name in stale:
        print(f"{name} is not what its Swift twin gives. Run: uv run python scripts/port_swift_data.py")
    return 1 if stale else 0


if __name__ == "__main__":
    sys.exit(main())

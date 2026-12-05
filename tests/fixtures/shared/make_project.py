"""Make tests/fixtures/shared/project: a small project written by the tools themselves, for both apps to read.

    uv run python tests/fixtures/shared/make_project.py

Run it again when the tools change how a project is written, then bring project.expected.json up to date (the part the
tools know is written here; the rest is what the apps make of it) and commit. Every place is made up: the box is the
one the offline tests use, and nothing comes from a real project. The folder has no git history of its own, and its
.gitignore is kept as "gitignore", so the private state is part of the fixture."""

from __future__ import annotations

import json
import shutil
import tempfile
import time
from pathlib import Path

from astrohunter import ledger
from astrohunter.project import Project

HERE = Path(__file__).resolve().parent
BOX = [0.0, 51.0, 0.01, 51.01]


def main() -> None:
    root = Path(tempfile.mkdtemp(prefix="astrohunter-fixture-")) / "shared-fixture"
    p = Project.create(root, "Shared fixture", "Which banks in the north field are built?", BOX)
    p.save("terrains", {"t1": {"dataset": "usgs:TEST_2020", "area_km2": 0.5, "ground_points_per_m2": 6.2, "res": 0.5,
                               "box": [500000.0, 5650000.0, 500700.0, 5650700.0], "epsg": 32631, "source": "USGS 3DEP",
                               "collected": "2020", "file": "data/terrain/t1.tif", "area": "North field", "lonlat": BOX},
                        "t2": {"dataset": "own:my-survey.tif", "area_km2": 0.25, "ground_points_per_m2": 0, "res": 1,
                               "box": [500700.0, 5650000.0, 501200.0, 5650500.0], "epsg": 32631, "file": "data/terrain/t2.tif"}})
    p.save("tiles", {"t1-r000c000": {"terrain": "t1", "window": [0, 0, 500, 500], "status": "screened", "verdict": "built",
                                     "note": "A straight bank with a ditch beside it", "model": "model-a"},
                     "t1-r000c001": {"terrain": "t1", "window": [0, 500, 500, 500], "status": "unscreened"},
                     "t1-r001c000": {"terrain": "t1", "window": [500, 0, 500, 500], "status": "unreadable"},
                     "t2-r000c000": {"terrain": "t2", "window": [0, 0, 500, 500], "status": "screened", "verdict": "nothing",
                                     "note": "Ploughed flat", "model": "model-a (sorted in bulk)"}})
    p.save("points", [{"name": "Core 1", "lat": 51.004, "lon": 0.004, "tile": "t1-r000c000", "x": 0.4, "y": 0.6, "elevation_m": 61.5},
                      {"name": "Core 2 × deep", "lat": 51.2, "lon": 0.2}])

    def find(name, by, at, shape=None, second=None, checked=True):
        cid = ledger.create(p, name, "t1-r000c000", (0.005, 51.005), "Seen in two views", by, at=at)["id"]
        if checked:
            ledger.set_check(p, cid, "section", {"feature_height_m": 1.4, "in_ground": True, "image": True, "ground_returns_within_5m_of_peak": 40,
                                                "ground_returns_per_m": 3.1, "has_vegetation_returns": True})
            ledger.set_check(p, cid, "modern", {"likely_modern": False, "summary": "Nothing modern mapped within 150 m."})
        if shape:
            ledger.set_check(p, cid, "shape", shape)
        if second is not None:
            ledger.set_check(p, cid, "second_look", {"agrees": second, "model": "model-b", "note": "A second opinion."})
        return cid

    round_rise = {"rise_m": 1.2, "hints": ["a coherent, round rise"], "rank": 0.9}
    # A lead: three checks agree, and the agent found no match in what it read.
    lead = find("Low bank × ditch", "model-a", (0.25, 0.25), round_rise, True)
    ledger.add_source(p, lead, "Barrows of the Downs", "read", "Lists one barrow, on the next hill.", "https://api.crossref.org/works/10.2307/503404")
    ledger.add_source(p, lead, "County survey 1974", "could_not_open", "The scan would not load.")
    ledger.suggest(p, lead, "no_match_in_sources_read", "Two sources read; neither names it.", "model-a")
    # Routine: the agent calls it natural and the second model agrees it is not built.
    routine = find("Stream bank", "model-a", (0.5, 0.25), None, False)
    ledger.suggest(p, routine, "natural", "It follows the stream.", "model-a")
    # A disagreement: the agent calls it natural, the second model calls it built.
    disputed = find("Curved rise", "model-a", (0.75, 0.25), {"rise_m": 0.3, "sink_m": 0.9, "hints": ["a hollow, 0.9 m deep"], "rank": 0.4}, True)
    ledger.suggest(p, disputed, "natural", "It looks like a tree throw.", "model-a")
    # Measured rises: one kept on the map, one the second model calls built and that ranks high, one a person raised.
    kept = find("Measured rise 1", "measured: a rise of 0.5 m", (0.25, 0.5), {"rise_m": 0.5, "hints": [], "rank": 0.2}, None, checked=False)
    promoted = find("Measured rise 2", "measured: a rise of 1.1 m", (0.5, 0.5), {"rise_m": 1.1, "hints": ["a coherent, round rise"], "rank": 0.8}, True, checked=False)
    raised = find("Measured rise 3", "measured: a rise of 0.4 m", (0.75, 0.5), {"rise_m": 0.4, "hints": [], "rank": 0.1}, None, checked=False)
    ledger.raise_rise(p, raised, "Chris")
    # Decided by a person.
    decided = find("Field boundary", "model-a", (0.25, 0.75), None, False)
    ledger.set_status(p, decided, "modern", "Chris", "It is on the 1950 map as a hedge.")
    # A source on its record names it, so it is probably published already.
    named = find("Ring ditch", "seen in bulk by model-c", (0.5, 0.75), None, True)
    ledger.add_source(p, named, "Ring ditches of the valley", "read", f"Plate 4 shows {named} as site 12.", "https://example.org/ring-ditches")
    # Nothing known yet, and not checked.
    open_find = find("Faint platform", "model-a", (0.75, 0.75), checked=False)
    ledger.log_read(p, "project", "USGS 3DEP metadata", "read", "Flown in 2020 with leaves off.", "https://example.org/usgs-test-2020")
    ledger.log_read(p, "project", "A search with no results", "not_relevant", "Nothing about this field · or the next.", "")
    p.note("Made by tests/fixtures/shared/make_project.py")

    target = HERE / "project"
    if target.exists():   # the old copy is moved aside, never deleted
        target.rename(HERE / f"project.aside-{int(time.time())}")
    shutil.copytree(root, target, ignore=shutil.ignore_patterns(".git", "*.lock", ".*.lock"))
    (target / ".gitignore").rename(target / "gitignore")
    records = ledger.everything(p)
    known = {
        "about": "What the tools themselves say of tests/fixtures/shared/project (make_project.py writes this file).",
        "finds": [m["id"] for m in records],
        "statuses": {m["id"]: m["status"] for m in records},
        "kept_on_the_map": sorted(ledger.layer(records)),
        "height_words": {m["id"]: ledger.height_words(m["checks"]) for m in records},
        "roles": {"lead": lead, "routine": routine, "disputed": disputed, "kept": kept, "promoted": promoted, "raised": raised,
                  "decided": decided, "named": named, "open": open_find},
    }
    (HERE / "project.tools.json").write_text(json.dumps(known, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print("wrote", target, "and project.tools.json")
    print(json.dumps(known, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    main()

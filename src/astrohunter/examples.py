"""Stars to start with: two real targets whose projects are set up in one press, with the prediction saved and the
later data held back, so a newcomer can reveal, check and decide.

- TIC 1504460, a published two-dip candidate (Hawthorn et al. 2024): five later TESS light curves held back, and the
  prediction for one of the orbits its dips allow (24 cycles, 30.53 days).
- WISE 0855-0714, a nearby brown dwarf (Luhman 2014): three NEOWISE seasons stacked and a fourth held back, with the
  track found in the first three. A known object, so it is a positive control.
"""

from __future__ import annotations

from . import case, server
from .project import Project, projects_home

EXAMPLES = {
    "tic-1504460": {
        "name": "TIC 1504460", "query": "TIC 1504460",
        "question": "Do the later TESS sectors show the dips a 30.53-day orbit predicts?",
        "held_back": ["TESS-S0088-SPOC", "TESS-S0089-SPOC", "TESS-S0088-QLP", "TESS-S0089-QLP", "TESS-S0099-QLP"],
        "dips_btjd": (1528.39739, 2261.1199), "cycles": 24, "duration_hours": 3.78,
        "note": "From Hawthorn et al. 2024, a published two-dip candidate. 24 cycles is one of the orbits its dips allow.",
    },
    "wise-0855": {
        "name": "WISE 0855-0714", "query": "WISE J085510.83-071442.5",
        "question": "Does the faint point move across the NEOWISE seasons as a nearby brown dwarf would?",
        "list_at": (133.788, -7.244), "training": [0, 6, 12], "held_back_season": 20, "center": (133.7795, -7.244),
        "note": "WISE 0855-0714, a known brown dwarf: a positive control for the blink.",
    },
}
SAVED_BY = "AstroHunter's worked example"


def _listed(answer: dict) -> None:
    """Stop with the archive's own words when it did not list the observations."""
    if answer["status"] != "found":
        raise ValueError(f"{answer['detail']} Press the example again to try once more.")


def start(example: str) -> dict:
    """Set up a worked example in the projects folder, or return the one already there."""
    if example not in EXAMPLES:
        raise ValueError(f"example is one of {', '.join(EXAMPLES)}.")
    spec = EXAMPLES[example]
    root = projects_home() / example
    if (root / "case" / "predictions").exists() and any((root / "case" / "predictions").glob("P-*.json")):
        return {"project": str(root), "made": False}
    p = Project.create(root, spec["name"], spec["question"], [], star=True)
    server.set_target(str(root), spec["query"])
    if example == "tic-1504460":
        _listed(server.list_observations(str(root), "tess"))
        for oid in spec["held_back"]:
            server.fetch_observation(str(root), oid, held_back=True)
        first, last = spec["dips_btjd"]
        server.save_transit_prediction(str(root), first, last, spec["cycles"], spec["duration_hours"], by=SAVED_BY, note=spec["note"])
    else:
        ra, dec = spec["list_at"]
        _listed(server.list_observations(str(root), "wise", ra=ra, dec=dec))
        server.save_motion_prediction(str(root), spec["training"], spec["held_back_season"], *spec["center"], by=SAVED_BY, note=spec["note"])
    return {"project": str(root), "made": True, "target": (case.target(p) or {}).get("name")}

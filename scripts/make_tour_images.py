"""Make the Toolbox's pictures and walkthrough data from a real case, so every picture is drawn from public data:

- app/Resources/tour/data-tess.jpg: TIC 1504460's light curve around the sector 89 window, both reductions.
- app/Resources/tour/data-cds.jpg: the sky around TIC 1504460 in DSS2 colour, from CDS's hips2fits service.
- app/Resources/tour/tic1504460-case.json: the windows drawn, what each showed and the reasons for and against,
  for How a search works.

    uv run python scripts/make_tour_images.py ~/AstroHunter/tic-1504460
"""

import json
import sys
from pathlib import Path

import httpx
from PIL import Image, ImageDraw

TOUR = Path(__file__).resolve().parents[1] / "app" / "Resources" / "tour"
NIGHT, PANEL, CREAM, CYAN, AMBER, LINE = (17, 24, 41), (22, 30, 50), (243, 233, 210), (143, 211, 255), (242, 163, 58), (52, 62, 86)
RA, DEC = 131.96578, -23.98953


def light_curve(drawn: list[dict], out: Path) -> None:
    """A window's points against hours from the predicted centre, the window shaded, drawn at twice the size shown."""
    w, h, pad = 1320, 760, 40
    img = Image.new("RGB", (w, h), NIGHT)
    g = ImageDraw.Draw(img)
    points = [(x, y, d["reduction"]) for d in drawn for x, y in d["points"] if abs(x) <= 15]
    top = max(abs(y) for _, y, _ in points) * 1.05
    sx = lambda x: pad + (x + 15) / 30 * (w - 2 * pad)
    sy = lambda y: h / 2 - y / top * (h / 2 - pad)
    half = drawn[0]["duration_hours"] / 2
    g.rectangle([sx(-half), pad, sx(half), h - pad], fill=(58, 47, 36))
    for hours in range(-15, 16, 5):
        g.line([sx(hours), pad, sx(hours), h - pad], fill=LINE, width=1)
    g.line([pad, h / 2, w - pad, h / 2], fill=(90, 100, 124), width=2)
    for x, y, reduction in points:
        r = 4
        g.ellipse([sx(x) - r, sy(y) - r, sx(x) + r, sy(y) + r], fill=CYAN if reduction == "SPOC" else CREAM)
    img.save(out, quality=88)


def sky(out: Path) -> None:
    r = httpx.get("https://alasky.cds.unistra.fr/hips-image-services/hips2fits",
                  params={"hips": "CDS/P/DSS2/color", "width": 880, "height": 506, "fov": 0.2, "ra": RA, "dec": DEC,
                          "projection": "TAN", "format": "jpg"}, timeout=120)
    r.raise_for_status()
    out.write_bytes(r.content)


def main(case_root: Path) -> None:
    windows = sorted((case_root / "case" / "windows" / "P-001").glob("*.json"))
    drawn = [json.loads(f.read_text()) for f in windows]
    light_curve([d for d in drawn if d["sector"] == "89"], TOUR / "data-tess.jpg")
    sky(TOUR / "data-cds.jpg")
    reveal = json.loads((case_root / "case" / "reveals" / "P-001.json").read_text())
    prediction = json.loads((case_root / "case" / "predictions" / "P-001.json").read_text())
    (TOUR / "tic1504460-case.json").write_text(json.dumps(
        {"basis": prediction["basis"], "windows": reveal["windows"],
         "reasons": json.loads((case_root / "case" / "reasons.json").read_text()),
         "drawn": [{k: d[k] for k in ("sector", "reduction", "center", "duration_hours", "points")} for d in drawn]}, separators=(",", ":")))
    print("wrote", ", ".join(p.name for p in sorted(TOUR.glob("data-tess.jpg")) + [TOUR / "data-cds.jpg", TOUR / "tic1504460-case.json"]))


if __name__ == "__main__":
    main(Path(sys.argv[1]).expanduser())

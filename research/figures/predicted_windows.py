"""Draw the README figure: TIC 1504460 around each predicted window in sectors 88 and 89.

Run from the repository root after the replay in research/BUILD.md has filled the cache:
uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 --with matplotlib python research/figures/predicted_windows.py --cache .cache/tess
"""
import argparse
import json
from pathlib import Path

import matplotlib
import numpy as np
from astropy.io import fits

matplotlib.use("Agg")
import matplotlib.pyplot as plt

NIGHT = "#0b1020"
PANEL = "#121a30"
CREAM = "#f3e9d2"
DIM = "#8a93a8"
AMBER = "#f2a33a"
CYAN = "#8fd3ff"


def load(path, field):
    with fits.open(path) as hdus:
        data = hdus[1].data
        time, flux = data["TIME"].astype(float), data[field].astype(float)
        good = (data["QUALITY"] == 0) & np.isfinite(time) & np.isfinite(flux)
    return time[good], flux[good]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", type=Path, required=True)
    parser.add_argument("--out", type=Path, default=Path("docs/images/predicted-windows.png"))
    args = parser.parse_args()

    case = json.loads(Path("research/tic1504460.json").read_text())
    first, last = case["original_centers_btjd"]
    period = (last - first) / case["elapsed_cycles"]
    half_width_hours = case["duration_hours"] / 2
    span_days = 0.6

    products = [p for p in case["products"] if p["sector"] in ("88", "89")]
    products.sort(key=lambda p: (p["sector"], p["pipeline"] != "SPOC"))

    figure, axes = plt.subplots(2, 2, figsize=(10, 5.2), facecolor=NIGHT)
    for axis, product in zip(axes.flat, products):
        time, flux = load(args.cache / product["file"], product["field"])
        cycle = round((time.mean() - last) / period)
        center = last + cycle * period
        near = np.abs(time - center) < span_days
        hours = (time[near] - center) * 24
        relative = 1000 * (flux[near] / np.median(flux[near]) - 1)

        axis.set_facecolor(PANEL)
        axis.axvspan(-half_width_hours, half_width_hours, color=AMBER, alpha=0.16, lw=0)
        axis.scatter(hours, relative, s=4, color=CYAN if product["pipeline"] == "SPOC" else CREAM, lw=0)
        axis.axvline(0, color=AMBER, lw=0.8, alpha=0.8)
        axis.set_title(f"Sector {product['sector']}, {product['pipeline']}", color=CREAM, fontsize=10, loc="left")
        axis.set_xlim(-span_days * 24, span_days * 24)
        axis.tick_params(colors=DIM, labelsize=8)
        for spine in axis.spines.values():
            spine.set_color("#26304a")
    for axis in axes[1]:
        axis.set_xlabel("Hours from the predicted centre", color=DIM, fontsize=9)
    for axis in axes[:, 0]:
        axis.set_ylabel("Brightness change (ppt)", color=DIM, fontsize=9)
    figure.tight_layout()
    args.out.parent.mkdir(parents=True, exist_ok=True)
    figure.savefig(args.out, dpi=160, facecolor=NIGHT)


if __name__ == "__main__":
    main()


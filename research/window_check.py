"""Replay a published candidate with fixed timing offsets. See BUILD.md for usage."""
import argparse
import csv
import hashlib
import io
import json
import sys
from pathlib import Path
from urllib.request import urlopen

import numpy as np
from astropy.io import fits


def flux_deficit(time, flux, center, width, cadence):
    medians = []
    for start, end in [(-1.5, -0.65), (-0.5, 0.5), (0.65, 1.5)]:
        values = flux[(time >= center + start * width) & (time < center + end * width)]
        if len(values) < 0.75 * (end - start) * width / cadence:
            return None
        medians.append(np.median(values))
    before, during, after = medians
    return 1000 * (1 - during / ((before + after) / 2))


def replay(cache):
    case = json.loads(Path(__file__).with_name("tic1504460.json").read_text())
    first, last = case["original_centers_btjd"]
    period = (last - first) / case["elapsed_cycles"]
    width = case["duration_hours"] / 24
    writer = csv.writer(sys.stdout, lineterminator="\n")
    writer.writerow(["sector", "pipeline", "center_btjd", "offset_hours", "coverage", "depth_ppt"])
    for product in case["products"]:
        path = cache / product["file"]
        if path.exists():
            payload = path.read_bytes()
        else:
            with urlopen(product["url"], timeout=90) as response:
                payload = response.read()
        if hashlib.sha256(payload).hexdigest() != product["sha256"]:
            raise ValueError(f"Archive checksum mismatch for {path.name}")
        if not path.exists():
            path.write_bytes(payload)
        with fits.open(io.BytesIO(payload)) as hdus:
            header, data = hdus[0].header, hdus[1].data
            if int(header["TICID"]) != 1504460 or int(header["SECTOR"]) != int(product["sector"]):
                raise ValueError(f"Unexpected target or sector in {path.name}")
            time, flux = data["TIME"].astype(float), data[product["field"]].astype(float)
            good = (data["QUALITY"] == 0) & np.isfinite(time) & np.isfinite(flux)
            time, flux = time[good], flux[good]
        cadence = np.median(np.diff(time))
        for cycle in range(int(np.ceil((time.min()-last)/period)), int(np.floor((time.max()-last)/period))+1):
            center = last + cycle * period
            for hours in (-1, 0, 1):
                depth = flux_deficit(time, flux, center + hours / 24, width, cadence)
                writer.writerow([product["sector"], product["pipeline"], f"{center:.5f}", hours,
                                 "insufficient" if depth is None else "adequate",
                                 "" if depth is None else f"{depth:.3f}"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, required=True)
    path = parser.parse_args().cache
    path.mkdir(parents=True, exist_ok=True)
    replay(path)

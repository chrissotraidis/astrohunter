"""Light curves: read a TESS file, list the orbits two dips allow, find when a predicted dip falls inside a file, and
measure the light lost in a window.

The measurement is the research replay's (research/window_check.py), unchanged: data with QUALITY equal to zero, the
median flux inside the event compared with the mean of the medians just before and after it, and at least 75% of the
expected cadences in each part. The answer is in parts per thousand; a negative value means the window was brighter.
"""

from __future__ import annotations

import math
from pathlib import Path

import numpy as np
from astropy.io import fits

COVERAGE = 0.75                      # share of the expected cadences each part of a window must have
PARTS = [(-1.5, -0.65), (-0.5, 0.5), (0.65, 1.5)]   # before, during and after, in event durations from the centre
OFFSETS_HOURS = (-1, 0, 1)           # the centre and an hour either side, as a check on timing


def time_span(path: str | Path) -> tuple[float, float]:
    """When a TESS file starts and stops, in BTJD, from its header alone. No brightness is read."""
    header = fits.getheader(path, 1)
    return float(header["TSTART"]), float(header["TSTOP"])


def read(path: str | Path, flux_field: str) -> tuple[np.ndarray, np.ndarray, dict]:
    """Time (BTJD) and flux of the good cadences of a TESS light curve, with the header values that identify it."""
    with fits.open(path) as hdus:
        header, data = hdus[0].header, hdus[1].data
        time = np.asarray(data["TIME"], dtype=float)
        flux = np.asarray(data[flux_field], dtype=float)
        good = (np.asarray(data["QUALITY"]) == 0) & np.isfinite(time) & np.isfinite(flux)
        about = {"tic": str(header.get("TICID", "")).strip(), "sector": int(header.get("SECTOR", 0)),
                 "time_system": hdus[1].header.get("TIMESYS", ""), "bjd_reference": hdus[1].header.get("BJDREFI")}
    return time[good], flux[good], about


def deficit(time: np.ndarray, flux: np.ndarray, center: float, duration_days: float, cadence_days: float) -> float | None:
    """Light lost in a window, in parts per thousand, or None when a part of the window has too little data."""
    medians = []
    for start, end in PARTS:
        inside = flux[(time >= center + start * duration_days) & (time < center + end * duration_days)]
        if len(inside) < COVERAGE * (end - start) * duration_days / cadence_days:
            return None
        medians.append(np.median(inside))
    before, during, after = medians
    return 1000 * (1 - during / ((before + after) / 2))


def orbits(first_dip: float, second_dip: float, min_period_days: float = 1.0, max_period_days: float = 0.0) -> list[dict]:
    """Every orbit that puts a whole number of cycles between two dips, longest first. A two-dip star allows many."""
    gap = second_dip - first_dip
    if gap <= 0:
        raise ValueError("The second dip must come after the first.")
    longest = max_period_days or gap
    fewest = max(1, math.ceil(gap / longest - 1e-9))
    most = math.floor(gap / min_period_days + 1e-9)
    return [{"cycles": n, "period_days": gap / n} for n in range(fewest, most + 1)]


def windows_in(first_dip: float, second_dip: float, cycles: int, start: float, stop: float) -> list[float]:
    """The centres, in BTJD, of the dips one orbit predicts between start and stop."""
    period = (second_dip - first_dip) / cycles
    lo = math.ceil((start - second_dip) / period)
    hi = math.floor((stop - second_dip) / period)
    return [second_dip + n * period for n in range(lo, hi + 1)]


def measure(path: str | Path, flux_field: str, centers: list[float], duration_hours: float) -> list[dict]:
    """Measure each predicted window in one light curve, at its centre and an hour either side, with the noise around
    it: the spread of the same measurement at windows' lengths away on either side, where no dip is predicted."""
    time, flux, about = read(path, flux_field)
    cadence = float(np.median(np.diff(time)))
    duration = duration_hours / 24
    rows = []
    for center in centers:
        noise = _noise(time, flux, center, duration, cadence)
        for hours in OFFSETS_HOURS:
            depth = deficit(time, flux, center + hours / 24, duration, cadence)
            rows.append({"center": round(center, 5), "offset_hours": hours,
                         "coverage": "too little data" if depth is None else "adequate",
                         "depth_ppt": None if depth is None else round(float(depth), 3),
                         "noise_ppt": None if noise is None else round(float(noise), 3)})
    return rows


def _noise(time: np.ndarray, flux: np.ndarray, center: float, duration: float, cadence: float) -> float | None:
    """The robust spread (1.4826 × the median absolute deviation) of the deficit measured at 3 to 12 window lengths
    either side of a centre, or None with fewer than 6 such measurements."""
    shifts = [k * sign * duration for k in range(3, 13) for sign in (-1, 1)]
    depths = [d for d in (deficit(time, flux, center + s, duration, cadence) for s in shifts) if d is not None]
    if len(depths) < 6:
        return None
    depths = np.asarray(depths)
    return float(1.4826 * np.median(np.abs(depths - np.median(depths))))


def _points_from_arrays(time: np.ndarray, flux: np.ndarray, center: float, span_days: float = 0.6, most: int = 600) -> list[list[float]]:
    near = np.abs(time - center) < span_days
    if not near.any():
        return []
    hours = (time[near] - center) * 24
    med = float(np.median(flux[near]))
    if med == 0:
        return []
    change = 1000 * (flux[near] / med - 1)
    step = max(1, math.ceil(len(hours) / most))
    return [[round(float(h), 4), round(float(c), 3)] for h, c in zip(hours[::step], change[::step])]


def points(path: str | Path, flux_field: str, center: float, span_days: float = 0.6, most: int = 600) -> list[list[float]]:
    """The good cadences within span_days of a centre, as [hours from the centre, brightness change in ppt], for drawing.
    The change is against the median of the cadences shown. Long runs are thinned evenly to at most `most` points."""
    time, flux, _ = read(path, flux_field)
    return _points_from_arrays(time, flux, center, span_days=span_days, most=most)


def points_many(path: str | Path, flux_field: str, centers: list[float], span_days: float = 0.6, most: int = 600) -> list[list[list[float]]]:
    """Read a FITS light curve once and extract drawing points around multiple window centres."""
    if not centers:
        return []
    time, flux, _ = read(path, flux_field)
    return [_points_from_arrays(time, flux, c, span_days=span_days, most=most) for c in centers]

def series(path: str | Path, flux_field: str, bin_minutes: float = 0) -> dict:
    """A whole light curve for drawing: BTJD times and brightness change in ppt against the median, binned to bin_minutes
    when given (the mean of each bin). Only good cadences."""
    time, flux, about = read(path, flux_field)
    change = 1000 * (flux / np.median(flux) - 1)
    if bin_minutes > 0 and len(time):
        width = bin_minutes / 1440
        index = np.floor((time - time[0]) / width).astype(int)
        counts = np.bincount(index)
        keep = counts > 0
        time = (np.bincount(index, weights=time)[keep] / counts[keep])
        change = (np.bincount(index, weights=change)[keep] / counts[keep])
    return {"sector": about["sector"], "time": [round(float(t), 5) for t in time], "ppt": [round(float(c), 3) for c in change]}

"""Dated images of one field: register NEOWISE exposures onto a common sky grid, stack each season, and look for a
point that moves in a straight line.

This is the research replay's method (wise_motion.py, wise_track.py and wise_neighbours.py in
research/evidence/astronomy-replay-packet.zip), split so the season held back is opened only at the reveal: tracks
are proposed from the training seasons alone, each with the position it predicts for the held-back season, and the
held-back stack is searched afterwards. The grid is 145 by 101 pixels of 1.375 arcseconds, north up and east left.
"""

from __future__ import annotations

import warnings
from pathlib import Path

import numpy as np
from astropy.io import fits
from astropy.wcs import WCS, FITSFixedWarning
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates, maximum_filter
from scipy.spatial import cKDTree

SCALE = 1.375                    # arcseconds per pixel on the common grid
SHAPE = (101, 145)               # rows, columns
MATCH_PIXELS = 2.3               # a held-back peak this close to the prediction counts as the same point
SPEED_ARCSEC_YR = (2, 14)        # the motions the finder considers


def grid(ra: float, dec: float) -> tuple[WCS, np.ndarray]:
    """The common grid centred on a position, and the sky position of every pixel."""
    w = WCS(naxis=2)
    w.wcs.crpix = [73, 51]
    w.wcs.cdelt = [-SCALE / 3600, SCALE / 3600]
    w.wcs.crval = [ra, dec]
    w.wcs.ctype = ["RA---TAN", "DEC--TAN"]
    yy, xx = np.indices(SHAPE)
    return w, w.all_pix2world(xx, yy, 0)


def register(path: str | Path, sky) -> np.ndarray:
    """One exposure resampled onto the grid, with its median taken off."""
    with fits.open(path) as h, warnings.catch_warnings():
        # NEOWISE headers use the older RADECSYS keyword, which astropy reads correctly and warns about.
        warnings.simplefilter("ignore", FITSFixedWarning)
        image = np.asarray(h[0].data, dtype=float)
        x, y = WCS(h[0].header).all_world2pix(*sky, 0)
    on_grid = map_coordinates(image, [y, x], order=1, mode="constant", cval=np.nan)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", RuntimeWarning)
        return on_grid - np.nanmedian(on_grid)


def stack(paths: list[str | Path], sky) -> np.ndarray:
    """The median of a season's registered exposures."""
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", RuntimeWarning)
        return np.nanmedian([register(p, sky) for p in paths], axis=0)


def peaks(image: np.ndarray, reference: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Points brighter than the reference: local maxima at least 4 robust deviations above a band-passed difference."""
    diff = image - reference
    good = np.isfinite(diff)
    dd = np.where(good, diff, 0)
    z = gaussian_filter(dd, 1.4) - gaussian_filter(dd, 4.8)
    pad = 7
    y, x = np.indices(z.shape)
    valid = good & (x >= pad) & (y >= pad) & (x < z.shape[1] - pad) & (y < z.shape[0] - pad)
    med = np.median(z[valid])
    mad = 1.4826 * np.median(abs(z[valid] - med))
    z = (z - med) / mad
    yy, xx = np.nonzero(valid & (z == maximum_filter(z, size=7)) & (z >= 4))
    return np.column_stack([xx, yy]), z[yy, xx]


def propose_tracks(training: np.ndarray, training_mjd: list[float], held_back_mjd: float) -> dict:
    """Straight tracks through peaks in three training stacks, each with the position it predicts for the held-back
    season. The held-back season plays no part."""
    reference = np.nanmedian(training, axis=0)
    stars, score = zip(*(peaks(im, reference) for im in training))
    years = (np.asarray(list(training_mjd) + [held_back_mjd]) - training_mjd[0]) / 365.25
    middle = cKDTree(stars[1])
    proposals = []
    for i, p0 in enumerate(stars[0]):
        for j, p2 in enumerate(stars[2]):
            motion = (p2 - p0) / years[2]
            if not SPEED_ARCSEC_YR[0] <= np.linalg.norm(motion) * SCALE <= SPEED_ARCSEC_YR[1]:
                continue
            delta, k = middle.query(p0 + motion * years[1])
            if delta > MATCH_PIXELS:
                continue
            points = np.array([p0, stars[1][k], p2])
            v, b = np.polyfit(years[:3], points, 1)
            proposals.append({"xy_training": points.tolist(), "speed_arcsec_yr": float(np.linalg.norm(v) * SCALE),
                              "contrast": float(min(score[0][i], score[1][k], score[2][j])),
                              "predicted_xy": (b + v * years[3]).tolist()})
    proposals.sort(key=lambda r: -r["contrast"])
    return {"peaks_by_season": [len(s) for s in stars], "proposals": proposals}


def check_held_back(proposals: list[dict], training: np.ndarray, held_back: np.ndarray) -> list[dict]:
    """Where the nearest held-back peak lies from each predicted position, against the training seasons' reference."""
    found, _ = peaks(held_back, np.nanmedian(training, axis=0))
    out = []
    for prop in proposals:
        if not len(found):
            out.append({**prop, "found_xy": None, "offset_pixels": None, "lands": False})
            continue
        delta, k = cKDTree(found).query(prop["predicted_xy"])
        out.append({**prop, "found_xy": found[k].tolist(), "offset_pixels": float(delta), "lands": bool(delta <= MATCH_PIXELS)})
    return out


def stretched(image: np.ndarray) -> Image.Image:
    """A stack as a picture: north up, east left, stretched between the 1st and 99.5th percentiles."""
    finite = image[np.isfinite(image)]
    lo, hi = (np.percentile(finite, [1, 99.5]) if finite.size else (0, 1))
    scaled = np.clip((np.nan_to_num(image, nan=lo) - lo) / max(hi - lo, 1e-9), 0, 1)
    # Row 0 of the grid is the south edge; pictures start at the top.
    return Image.fromarray((np.flipud(scaled) * 255).astype(np.uint8))


def save_png(image: np.ndarray, path: str | Path) -> None:
    stretched(image).save(path)

"""Dated images: the research replay's track finder, split so the held-back season is opened only at the reveal.
The stacks are the research replay's (wise_stacks.npz), so this runs offline."""

import json
from pathlib import Path

import numpy as np

from astrohunter import images

HERE = Path(__file__).parent / "fixtures" / "wise"


def test_three_seasons_predict_where_wise_0855_is_in_the_fourth():
    stacks = np.load(HERE / "wise0855_stacks.npz")["images"]
    mjd = json.loads((HERE / "wise0855_motion.json").read_text())["epochs_mjd"]
    proposed = images.propose_tracks(stacks[:3], mjd[:3], mjd[3])
    assert len(proposed["proposals"]) == 1
    track = proposed["proposals"][0]
    assert abs(track["speed_arcsec_yr"] - 8.12) < 0.01
    checked = images.check_held_back(proposed["proposals"], stacks[:3], stacks[3])[0]
    assert checked["lands"] and abs(checked["offset_pixels"] - 0.447) < 0.001
    assert checked["found_xy"] == [113, 54]


def test_the_grid_is_north_up_east_left():
    w, sky = images.grid(133.7795, -7.244)
    ra, dec = sky
    assert ra[50, 0] > ra[50, -1]      # east (larger RA) on the left
    assert dec[-1, 72] > dec[0, 72]    # north at the top row of the picture, the grid's last row
    assert ra.shape == images.SHAPE

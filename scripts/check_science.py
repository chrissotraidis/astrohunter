"""Exercise the installed optional packages with deterministic synthetic data."""

import tempfile
from pathlib import Path

import numpy as np

from astrohunter import science
from astrohunter.project import Project


def check(p, name, inputs):
    reply = science.run(p, name, inputs)
    if reply["status"] != "ok":
        raise RuntimeError(f"{name}: {reply['error']}")
    print(name, reply["version"], reply["result"], flush=True)
    return reply["result"]


def main():
    with tempfile.TemporaryDirectory() as d:
        p = Project.create(Path(d) / "science", "Synthetic", "Check optional science tools")
        image = np.ones((15, 15))
        aperture = check(p, "photutils", dict(image=image.tolist(), error=image.tolist(), x=7, y=7, radius=3))
        assert np.isclose(aperture["flux"], np.pi * 9) and np.isclose(aperture["flux_error"], np.sqrt(np.pi * 9))
        orbit = check(p, "adam_core", dict(state=[1., 0., 0., 0., .01720209895, 0.], epoch_mjd_tdb=60000.,
                      mjd_tdb=[60000., 60182.628, 60365.256]))
        assert np.allclose(np.array(orbit["states"])[:, :3], [[1, 0, 0], [-1, 0, 0], [1, 0, 0]], atol=.00002)
        a = np.zeros((5, 15, 15))
        for i in range(5):
            a[i, 6, i + 4] = 10
        result = check(p, "kbmod", dict(mjd=list(range(60500, 60505)), images=a.tolist(),
                       variance=np.ones_like(a).tolist(), psfs=[[[1]]] * 5, tracks=[[4, 6, 1, 0], [4, 6, 0, 1]]))
        right, wrong = result["tracks"]
        assert right["observations"] == 5 and right["likelihood"] > wrong["likelihood"]
        dates = 60500 + np.repeat([0, 2, 4], 3) + np.tile([0, .02, .04], 3)
        links = check(p, "heliolinc", dict(mjd=dates.tolist(), ra_deg=(150 + .1 * (dates - 60500)).tolist(),
                      dec_deg=[30]*9, mag=[20]*9, exposure_seconds=30, band="r", mag_error=.1,
                      sigma_arcsec=.1, distance_au=[2.5]))
        assert links["tracklets"] == 3 and links["links"] == 1
        assert sorted(i for _, i in links["members"]) == list(range(9))
        t = np.arange(0, 20, .01)
        flux = np.random.default_rng(4).normal(1, .001, len(t))
        flux[abs((t % 2) - 1) < .05] -= .01
        transit = check(p, "tls", dict(time_btjd=t.tolist(), flux=flux.tolist(), flux_err=[.001]*len(t),
                        period_min=1.8, period_max=2.2))
        assert abs(transit["period_days"] - 2) < .002 and .008 < transit["fractional_depth"] < .012
        star = dict(rad=1., mass=1., Teff=5770, e_rad=.05, e_mass=.05, e_Teff=100., rho=1.41, u1=.35, u2=.2)
        leo = check(p, "leo", dict(tic=1, time_btjd=t.tolist(), flux=flux.tolist(), raw=flux.tolist(),
                    flux_err=[.001]*len(t), period_days=2., epoch_btjd=1., duration_days=.1, star=star))
        assert leo["transits"] == 10 and .008 < leo["depth"] < .012


if __name__ == "__main__":
    main()

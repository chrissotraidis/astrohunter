"""Run one optional scientific library in its own Python environment."""

import json
import sys
from importlib.metadata import version
from pathlib import Path

import numpy as np


def array(values, ndim=1):
    a = np.asarray(values, dtype=float)
    if a.ndim != ndim or not a.size or not np.isfinite(a).all():
        raise ValueError("Expected a finite nonempty numeric array.")
    return a


def times(values):
    t = array(values)
    if len(t) < 3 or not np.all(np.diff(t) > 0):
        raise ValueError("Provide at least three times in increasing order.")
    return t


def kbmod(data):
    from kbmod.search import PsiPhiArray, Trajectory, evaluate_trajectory_cpu, fill_psi_phi_array_from_image_arrays

    t = times(data["mjd"])
    images, variance, kernels = (array(data[key], 3) for key in ("images", "variance", "psfs"))
    n, height, width = images.shape
    if n != len(t) or variance.shape != images.shape or np.any(variance <= 0):
        raise ValueError("Provide a positive variance per pixel and one image per date.")
    if kernels.shape[0] != n or kernels.shape[1] != kernels.shape[2] or kernels.shape[1] % 2 != 1:
        raise ValueError("Supply one odd square PSF per image.")
    if kernels.shape[1] > min(height, width) or np.any(kernels < 0) or not np.allclose(kernels.sum((1, 2)), 1):
        raise ValueError("Each PSF must fit the image and sum to one.")
    values = array(data["tracks"], 2)
    if values.shape[1] != 4 or len(values) > 1000:
        raise ValueError("Use up to 1,000 [x, y, vx, vy] tracks.")
    field = PsiPhiArray()
    fill_psi_phi_array_from_image_arrays(field, 4, images, variance, kernels, t - t[0], False)
    results = []
    for x, y, vx, vy in values:
        if not (x.is_integer() and y.is_integer() and 0 <= x < width and 0 <= y < height):
            raise ValueError("Start each track at a pixel in the first image.")
        if max(abs(vx), abs(vy)) * (t[-1] - t[0]) > 2 * max(height, width):
            raise ValueError("Track spans more than twice the image width or height.")
        tr = Trajectory(x=int(x), y=int(y), vx=vx, vy=vy)
        evaluate_trajectory_cpu(field, tr)
        results.append({"track": [x, y, vx, vy], "likelihood": tr.lh, "flux": tr.flux, "observations": tr.obs_count})
    return {"tracks": results}


def heliolinc(data):
    import heliolinx as h
    from astropy.coordinates import get_body_barycentric_posvel
    from astropy.time import Time
    import astropy.units as u

    t = times(data["mjd"])
    ra, dec, mag = (array(data[k]) for k in ("ra_deg", "dec_deg", "mag"))
    n = len(t)
    if not (len(ra) == len(dec) == len(mag) == n) or n > 2000 or np.ptp(t) > 60:
        raise ValueError("Use one detection per image, up to 2,000 images over 60 days.")
    if np.any((ra < 0) | (ra >= 360) | (abs(dec) > 90)) or t[0] < 40000 or t[-1] > 90000:
        raise ValueError("Check the coordinates and MJD dates.")
    distances = array(data["distance_au"])
    if len(distances) > 100 or np.any((distances < 1.01) | (distances > 100)):
        raise ValueError("Use up to 100 distances from 1.01 to 100 au.")
    if not isinstance(data["band"], str) or len(data["band"]) != 1 or not data["band"].isascii() or not data["band"].isalnum():
        raise ValueError("Use a single band letter or digit.")
    if not all(data[k] > 0 for k in ("mag_error", "sigma_arcsec", "exposure_seconds")):
        raise ValueError("The exposure and measurement uncertainties must be positive.")
    det, im = h.create_hldet(n), h.create_hlimage(n)
    for a in (det, im):
        for key in a.dtype.names:
            a[key] = 0
        a["MJD"], a["RA"], a["Dec"], a["obscode"] = t, ra, dec, "500"
    det["image"] = det["index"] = im["startind"] = np.arange(n)
    im["endind"] = np.arange(n) + 1
    im["exptime"] = data["exposure_seconds"]
    det["idstring"] = [str(i) for i in range(n)]
    det["mag"], det["band"] = mag, data["band"]
    det["sigmag"] = data["mag_error"]
    det["sig_across"] = det["sig_along"] = data["sigma_arcsec"]
    days = np.arange(np.floor(t[0]) - 10, np.ceil(t[-1]) + 11)
    earth = h.create_EarthState(len(days))
    earth["MJD"] = days
    for a in (earth, im):
        dates = Time(a["MJD"], format="mjd", scale="utc")
        pos, vel = get_body_barycentric_posvel("earth", dates)
        sun, speed = get_body_barycentric_posvel("sun", dates)
        for i, key in enumerate("xyz"):
            a[key if a is earth else key.upper()] = (pos - sun).xyz[i].to_value(u.km)
            a["v"+key if a is earth else "V"+key.upper()] = (vel - speed).xyz[i].to_value(u.km/u.s)
    cfg = h.MakeTrackletsConfig()
    cfg.imagerad, cfg.minarc = 5., 1.
    detections, tracks, mapping = h.makeTracklets(cfg, det, im)
    if len(tracks) < 3:
        raise ValueError("Fewer than three tracklets. Cannot test a multi-night link.")
    hyp = h.create_hlradhyp(len(distances))
    hyp["HelioRad"], hyp["R_dot"], hyp["R_dubdot"] = distances, 0., 0.
    config = h.HeliolincConfig()
    config.MJDref = float(np.median(t))
    clusters, pairs = h.heliolinc(config, im, detections, tracks, mapping, hyp, earth)
    return {"tracklets": len(tracks), "links": len(clusters), "geocentric": True,
            "members": [[int(pair["i1"]), int(detections["index"][pair["i2"]])] for pair in pairs]}


def leo(data):
    from leo_vetter.main import TCELightCurve
    from leo_vetter.thresholds import check_thresholds

    t = times(data["time_btjd"])
    raw, flux, err = (array(data[k]) for k in ("raw", "flux", "flux_err"))
    period, duration = data["period_days"], data["duration_days"]
    if not (len(t) == len(raw) == len(flux) == len(err)) or np.any(err <= 0) or not 0 < duration < period:
        raise ValueError("Check cadence counts, positive errors, period and duration.")
    curve = TCELightCurve(data["tic"], t, raw, flux, err, period, data["epoch_btjd"], duration)
    if curve.N_transit < 2:
        raise ValueError("At least two observed transits are required.")
    curve.compute_flux_metrics(data["star"], verbose=False)
    m = curve.metrics
    return {"transits": int(curve.N_transit), "MES": float(m["MES"]), "depth": float(m["dep"]),
            "false_alarm": bool(check_thresholds(m, "FA")), "false_positive": bool(check_thresholds(m, "FP"))}


def triceratops(data):
    from triceratops.triceratops import target

    t, f = times(data["time_days"]), array(data["flux"])
    n = int(data.get("draws", 1000000))
    if not (len(t) == len(f) and t[0] < 0 < t[-1] and 10000 <= n <= 1000000 and
            isinstance(data["dilution_corrected"], bool) and data["exposure_days"] > 0 and
            data["period_days"] > 0 and 0 < data["depth"] < 1 and data["flux_err"] > 0):
        raise ValueError("Check the folded transit, fractional depth, uncertainty, period and sample count.")
    star = target(ID=int(data["tic"]), sectors=np.array([data["sector"]]))
    if len(star.pix_coords) != 1:
        raise ValueError("TESS image unavailable for this sector.")
    star.calc_depths(data["depth"], all_ap_pixels=[array(data["aperture"], 2)])
    star.calc_probs(t, f, data["flux_err"], data["period_days"], N=n, verbose=0,
                    exptime=data["exposure_days"], dilution_corrected=data["dilution_corrected"])
    if star.FPP_degenerate or not (0 <= star.FPP <= 1 and 0 <= star.NFPP <= 1):
        raise ValueError("TRICERATOPS could not resolve the scenario probabilities.")
    return {"FPP": float(star.FPP), "NFPP": float(star.NFPP), "draws": n, "scenarios": len(star.probs)}


def photutils(data):
    image, error = array(data["image"], 2), array(data["error"], 2)
    x, y, radius = data["x"], data["y"], data["radius"]
    h, w = image.shape
    if error.shape != image.shape or np.any(error <= 0):
        raise ValueError("Supply a positive uncertainty for each pixel.")
    if not 0 < radius <= min(x + .5, y + .5, w - .5 - x, h - .5 - y):
        raise ValueError("Keep the entire circular aperture within the image.")
    from photutils.aperture import CircularAperture

    aperture = CircularAperture((x, y), r=radius)
    flux, sigma = aperture.do_photometry(image, error=error, method="exact")
    return {"flux": float(flux[0]), "flux_error": float(sigma[0]), "area_pixels": float(aperture.area)}


def tls(data):
    t, f, error = times(data["time_btjd"]), array(data["flux"]), array(data["flux_err"])
    low, high = data["period_min"], data["period_max"]
    if not (100 <= len(t) == len(f) == len(error) <= 50000 and np.all(error > 0) and np.all(f > 0)):
        raise ValueError("Supply 100 to 50,000 positive fluxes and errors.")
    if not .1 <= low < high <= (t[-1] - t[0]) / 2:
        raise ValueError("Check the period range. Two full cycles must fit in the time span.")
    from transitleastsquares import transitleastsquares

    result = transitleastsquares(t, f, error, verbose=False).power(
        period_min=low, period_max=high, show_progress_bar=False, use_threads=1)
    if not low <= result.period <= high or result.transit_count < 2:
        raise ValueError("No supported period in the requested interval.")
    return {"period_days": float(result.period), "epoch_btjd": float(result.T0), "duration_days": float(result.duration),
            "fractional_depth": 1 - float(result.depth), "SDE": float(result.SDE), "transits": int(result.transit_count)}


def adam_core(data):
    state = array(data["state"])
    epoch, dates = data["epoch_mjd_tdb"], array(data["mjd_tdb"])
    if len(state) != 6 or np.linalg.norm(state[:3]) == 0:
        raise ValueError("Use six heliocentric Cartesian components with nonzero distance.")
    if len(dates) > 1000 or np.any(abs(dates - epoch) > 3652.5):
        raise ValueError("Use at most 1,000 epochs within ten years of the supplied state.")
    from adam_core.coordinates import CartesianCoordinates, Origin
    from adam_core.dynamics.propagation import propagate_2body
    from adam_core.orbits import Orbits
    from adam_core.time import Timestamp

    coords = CartesianCoordinates.from_kwargs(
        **{key: [value] for key, value in zip(("x", "y", "z", "vx", "vy", "vz"), state)},
        time=Timestamp.from_mjd([epoch], scale="tdb"), origin=Origin.from_kwargs(code=["SUN"]), frame="ecliptic")
    orbit = Orbits.from_kwargs(orbit_id=["trial"], coordinates=coords)
    states = propagate_2body(orbit, Timestamp.from_mjd(dates, scale="tdb")).coordinates.values
    return {"mjd_tdb": dates.tolist(), "states": states.tolist(), "frame": "heliocentric ecliptic", "model": "two-body"}


def irsa_partition(data):
    """Inspect one named file. Never infer cone coverage from a sample."""
    import io

    order, pixel, part = data["order"], data["pixel"], data.get("part", 0)
    if not all(type(v) is int for v in (order, pixel, part)) or not (
            0 <= order <= 15 and 0 <= pixel < 12 * 4**order and 0 <= part < 1000):
        raise ValueError("Check the HEALPix order, nested pixel and file part.")
    survey = data["survey"]
    if survey == "neowise":
        year = data["year"]
        if order != 5 or type(year) is not int or not 1 <= year <= 11:
            raise ValueError("Use NEOWISE order 5 and mission year 1 to 11.")
        url = ("https://nasa-irsa-wise.s3.amazonaws.com/wise/neowiser/catalogs/p1bs_psd/healpix_k5/"
               f"year{year}/neowiser-healpix_k5-year{year}.parquet/healpix_k0={pixel // 1024}/healpix_k5={pixel}")
        columns = ["source_id", "ra", "dec", "mjd", "w1mpro", "w2mpro"]
    elif survey in ("ztf_objects", "ztf_lc"):
        kind = survey.removeprefix("ztf_")
        url = (f"https://ipac-irsa-ztf.s3.amazonaws.com/ztf/enhanced/dr24/{kind}/hats/ztf_dr24_{kind}-hats/"
               f"dataset/Norder={order}/Dir={pixel // 10000 * 10000}/Npix={pixel}")
        columns = ["oid", "ra", "dec", "meanmag"] if kind == "objects" else ["objectid", "objra", "objdec", "nepochs"]
    else:
        raise ValueError("Choose neowise, ztf_objects or ztf_lc.")
    url += f"/part{part}.snappy.parquet"
    count = data.get("sample", 0)
    if type(count) is not int or not 0 <= count <= 25:
        raise ValueError("Sample zero to 25 rows from the first row group.")

    import pyarrow.parquet as pq
    import requests

    class Ranges(io.RawIOBase):
        pos = transferred = queries = 0

        def __init__(self):
            super().__init__()
            with requests.head(url, timeout=30, allow_redirects=False) as r:
                self.queries += 1
                if r.status_code != 200:
                    raise ValueError(f"IRSA partition unavailable (HTTP {r.status_code}).")
                self.size, self.etag = int(r.headers["Content-Length"]), r.headers["ETag"]

        def tell(self):
            return self.pos

        def seekable(self):
            return True

        def readable(self):
            return True

        def seek(self, offset, whence=0):
            self.pos = (0, self.pos, self.size)[whence] + offset
            if not 0 <= self.pos <= self.size:
                raise ValueError("Invalid Parquet offset.")
            return self.pos

        def read(self, n=-1):
            n = min(self.size - self.pos, n if n >= 0 else self.size)
            if not n:
                return b""
            if self.transferred + n > 64 * 1024**2 or self.queries >= 32:
                raise ValueError("Partition read exceeds 64 MiB or 32 requests. Try metadata only.")
            span = f"{self.pos}-{self.pos+n-1}"
            with requests.get(url, headers={"Range": f"bytes={span}", "If-Match": self.etag},
                              stream=True, timeout=45, allow_redirects=False) as r:
                self.queries += 1
                if r.status_code != 206 or r.headers.get("Content-Range") != f"bytes {span}/{self.size}":
                    raise ValueError("Archive returned a different byte range.")
                buf = r.raw.read(n)
                if len(buf) != n:
                    raise ValueError("Incomplete Parquet read.")
                self.pos += n
                self.transferred += n
                return buf

    with Ranges() as source:
        table = pq.ParquetFile(source)
        if not set(columns) <= set(table.schema_arrow.names):
            raise ValueError("Unexpected archive columns.")
        sample = []
        if count:
            group = table.read_row_group(0, columns=columns, use_threads=False)
            sample = group.slice(0, count).to_pylist()
            for row in sample:
                row[columns[0]] = str(row[columns[0]])
                for key, value in row.items():
                    if isinstance(value, float) and not np.isfinite(value):
                        row[key] = None
        return {"url": url, "etag": source.etag, "rows": table.metadata.num_rows,
                "row_groups": table.num_row_groups, "columns": table.schema_arrow.names,
                "bytes": source.transferred, "queries": source.queries, "sample": sample,
                "coverage_limit": "One file only. First rows are a sample, never a cone search."}


LIBRARIES = {"irsa_partition": ("pyarrow", irsa_partition),
             "adam_core": ("adam-core", adam_core), "photutils": ("photutils", photutils),
             "tls": ("transitleastsquares", tls), "leo": ("leo-vetter", leo), "triceratops": ("triceratops", triceratops),
             "kbmod": ("kbmod", kbmod), "heliolinc": ("heliolinx", heliolinc)}

if __name__ == "__main__":
    package, run = LIBRARIES[sys.argv[1]]
    try:
        np.random.seed(42)
        result = {"version": version(package), "result": run(json.load(sys.stdin))}
        text = json.dumps(result, allow_nan=False)
    except Exception as exc:
        text = json.dumps({"error": f"{type(exc).__name__}: {str(exc)[:240]}"})
    Path("result.json").write_text(text)

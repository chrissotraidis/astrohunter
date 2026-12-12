"""Read-only probes for services without fixed positive controls. No project writes."""

from concurrent.futures import ThreadPoolExecutor
from functools import partial

from astrohunter import precovery, prior_art, spectra_radio, surveys


def main():
    target = (131.96578, -23.98953)
    probes = {
        "Gaia DR3": partial(surveys.gaia_dr4_tap, table="gaiadr3.gaia_source"),
        "ALeRCE ZTF": surveys.rubin_broker_search,
        "Lasair LSST": partial(surveys.rubin_broker_search, broker="lasair"),
        "ZTF": surveys.ztf_hats_query,
        "DECam": partial(precovery.decam_precovery, limit=3),
        "DESI": spectra_radio.desi_spectrum,
        "NEOWISE TAP": partial(spectra_radio.neowise_parquet_query, limit=3),
        "TNS": prior_art.tns_search,
        "MPChecker": partial(prior_art.mpc_known, mjd=61018.5),
        "IJspeert control": prior_art.tess_eb_ijspeert,
    }
    failed = False
    with ThreadPoolExecutor(max_workers=4) as pool:
        futures = {name: pool.submit(query, *target) for name, query in probes.items()}
        for name, future in futures.items():
            result = future.result()
            status = result["status"]
            print(name, status, result.get("error") or result.get("words") or "", flush=True)
            failed |= status not in {"matched", "no_match"}
    return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())

# Optional science checks

On an Apple silicon Mac with uv, Git, Homebrew libomp and the command line build tools, run `scripts/install-science.sh`. This builds a separate Python 3.11 environment in AstroHunter's Application Support folder. To use another location, pass a new folder to the installer and set ASTROHUNTER_SCIENCE_PYTHON to its absolute bin/python path before starting the tools. The installer leaves its build folder printed on the first line. The main tools require none of these packages.

Run `scripts/install-analysis.sh` for a second environment with Python 3.12 and NumPy 2. These libraries cannot share the first environment. Set ASTROHUNTER_ANALYSIS_PYTHON if using a custom location. Run `uv run python scripts/check_science.py` after both installs for six synthetic examples with complete input objects. Call `run_science_check(project, method, inputs)` from the tools server. Use increasing times, finite numbers and matching array lengths. Each call is limited to 32 MB of JSON and five minutes. Keep the input alongside the reply to reproduce the check. Each completed run returns input and worker hashes, package version and seed. Missing packages and failed computations give no scientific answer. No result changes a gate, a prediction or a decision.

* Transit least squares (`tls`) searches time_btjd, normalized flux and flux_err arrays between period_min and period_max in days. Supply 100 to 50,000 positive samples covering two full cycles of the longest period. Returns the best period, epoch, fractional depth, duration, transit count and signal detection efficiency. The search uses the library's default stellar parameters.
* Photutils (`photutils`) measures a circular aperture at zero-based x, y and radius in pixels. Supply a background-subtracted image and a matching error image of one-sigma uncertainties in the same units. Flux and its uncertainty use exact pixel overlaps. The full aperture must fit.
* adam_core (`adam_core`) propagates a trial heliocentric ecliptic state [x, y, z, vx, vy, vz] in au and au/day from epoch_mjd_tdb to up to 1,000 mjd_tdb dates within ten years. This two-body model omits perturbations and observer motion. It does not fit an orbit to astrometry.
* [KBMOD](https://github.com/dirac-institute/kbmod) (`kbmod`) scores proposed linear tracks on the CPU. Supply mjd, images and variance cubes in time, row, column order, normalized square psfs per image and tracks as initial x, y pixel and x, y velocity in pixels per day. This tests supplied tracks only.
* [HelioLinC](https://github.com/heliolinx/heliolinx) (`heliolinc`) links geocentric detections at trial distances with zero radial speed and acceleration. Use UTC mjd, ra_deg, dec_deg and mag arrays, one detection per image, plus exposure_seconds, a one-character band, mag_error, sigma_arcsec and a distance_au array. Members pair a cluster with the original zero-based detection index. Use only for geocentric trials. Ground observatory positions and orbit fits are outside this check.
* [LEO-Vetter](https://pypi.org/project/leo-vetter/) (`leo`) runs flux metrics and threshold flags. Use tic, time_btjd, raw and detrended flux normalized to one, flux_err per sample, period_days, epoch_btjd, duration_days and the stellar parameters in the example. This excludes pixel vetting.
* [TRICERATOPS](https://triceratops.readthedocs.io/en/latest/user/api.html) (`triceratops`) uses an opened SPOC pixel_observation ID. The tool checks its checksum, target and sector and reads the aperture. Supply folded time_days around zero, normalized flux, scalar flux_err, fractional depth, period_days, exposure_days, boolean dilution_corrected and optionally draws from 10,000 to 1,000,000. The library looks up the target and field online. Catalogue changes can affect the probabilities. Low draw counts are for smoke tests only.

Treat results as supporting evidence. A threshold flag or a scenario probability alone cannot establish the nature of a source.

## Inspect a public IRSA partition

After `scripts/install-analysis.sh`, run `uv run python scripts/check_partitions.py` to read two sample rows per survey file. This uses the network. The method `irsa_partition` reads Parquet metadata and, optionally, selected columns of the first row group. It returns the file URL, ETag, schema, row counts, request count, bytes read and sample. Successful reads log the volume in the case. Each call is limited to 32 requests and 64 MiB of range data.

| survey | Example inputs | Sample fields |
|---|---|---|
| neowise | year 1, order 5, pixel 0 | Source ID, position, MJD, W1 and W2 |
| ztf_objects | order 3, pixel 257 | DR24 object ID, position, mean magnitude |
| ztf_lc | order 3, pixel 385 | DR24 object ID, position and epoch count |

Use nested HEALPix indices. NEOWISE accepts mission years 1–11. Set part for a specific file within the partition (default 0). Set sample to 0 for metadata only or 1–25 for the first rows. A single file may cover only part of a pixel. These rows cannot establish absence or coverage. Use the coordinate tools for a cone search. The ZTF light-curve sample omits the nested time series.

## TESS images

Use an existing target project. These tools expose pixels, so they refuse sectors with unrevealed held-back data. Opening the pixels prevents new holdbacks in the same sector. Neither tool promotes a finding or updates verification gates. The files travel in the project archive.

* `tess_ffi(project, sector=8, year=2019, day=33)` lists the [calibrated frames](https://archive.stsci.edu/tess/bulk_downloads.html) for the target camera and CCD on day 33 of 2019. Day means UTC day of year, starting at 1. Pass one listed `filename` to open a frame. The listing expects one complete page of up to 1,000 keys. A truncated page fails explicitly. A full image is a single exposure.
* `tess_cut(project, sector=8, size_px=5)` requests a [TESScut](https://masttest.stsci.edu/tesscut/docs/getting_started.html) time series with a square width of 3 to 15 pixels. Pass its observation ID to `pixel_grid` for a particular BTJD and duration. A small cutout may omit neighbouring sources.

Each listing or image response and the uncompressed cutout are limited to 64 MiB. A missing sector, a covered day with no calibrated files and a failed request stay distinct. The saved observation records the URL, byte count and SHA-256. For a single-part S3 frame the size and MD5 must match the listing. A matching download alone cannot establish scientific validity. Inspect the warning if an embedded FITS checksum fails. Do not treat the affected data as verified.

## DESI spectra

`desi_spectrum(ra, dec, radius_arcsec=5.0)` lists up to ten redshift rows from NOIRLab Data Lab. To download a [DESI DR1 coadded spectrum](https://datalab.noirlab.edu/data/desi), repeat the query with the project folder and the selected `targetid` as text. Keep all digits. If more than one spectrum is available, choose a returned `sparcl_id` and repeat. This tool requests combined observations from SPARCL. Individual exposures are outside its scope.

Check `coadd.status` independently of the catalogue match. A successful response gives the relative path and SHA-256 of a JSON file under data/archive. It records wavelength in angstroms, flux, inverse variance, mask, units and source identifiers. Retain the mask and weights during analysis. A zero mask and positive weight alone do not establish scientific validity. The download accepts JSON responses up to 2 MB each. A failed retrieval leaves the catalogue row intact. A different target, missing units or inconsistent arrays cannot become a saved product.

See the [DR1 release](https://data.desi.lbl.gov/doc/releases/dr1/) and include the [required citation and acknowledgments](https://data.desi.lbl.gov/doc/acknowledgments/) when using DESI data. Retrieval does not submit a report.

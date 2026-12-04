# First build decision · 4 December 2026

Build one complete review of a star before building a survey browser. Our proposed first workflow is archival TESS follow-up. TESS measures starlight repeatedly. When two short dips might be transits, several orbital periods can fit. A reviewer marks both dips, records when each period predicts another, and then opens a later observation to see what happened. Here “follow-up” means checking more data already on disk or in the public archive. Telescope observations and professional confirmation are separate later steps. Hawthorn and collaborators provide a published sample of 85 such two-dip candidates. [Paper and tables](https://arxiv.org/abs/2310.17268) · [Mission data products](https://archive.stsci.edu/missions-and-data/tess/data-products)

## What existing tools change

| Existing tool | Capability described by its maintainers | What to compare in the pilot |
|---|---|---|
| Lightkurve Interactive | Search an archive, edit the aperture, clean a curve, fold a period and export executable Python for the visual session. [NASA software entry](https://emac.gsfc.nasa.gov/?cid=2610-014) | Give both tools the same star. Time how long it takes to give a second reviewer the inputs and reproduce the plotted dip. |
| Fast Lightcurve Inspector | Links multiple TESS sectors, pixel light curves, and in-transit, out-of-transit and difference images. [Project](https://www.fast-lightcurve-inspector.app/) | See how many steps it takes to tell which neighboring star dimmed. Pixel inspection alone is already available. |
| Oddsky | Agent-callable archive tools, case records, reproducible investigations and predictions. [Source and examples](https://github.com/AlanShortz/oddsky) | Try the same hypothesis with a second provider. Can a new reviewer find the contradictory exposure and explain the decision? |
| LATTE | Interactive diagnostics on selected TESS targets for instrumental and astrophysical false positives. [Authors’ implementation](https://github.com/noraeisner/LATTE) | Use its diagnostic outputs as a comparison for a known eclipsing binary. Record input or cadence incompatibilities. |

The descriptions above were checked against the linked sources. A timed comparison across all four is still open. Two Reddit leads point to a specific onboarding problem. One person using Planet Hunters wanted control over their own search. Another wanted a mixed set of labeled examples and had trouble locating false positives. Treat these as interview leads from two individuals. [Independent target selection](https://www.reddit.com/r/exoplanets/comments/13xcqlz/) · [Finding labeled examples](https://www.reddit.com/r/Astronomy/comments/1bm0a14/)

## What happened on a real star

TIC 1504460 is a previously published candidate. We tested one hypothesis of 24 cycles between its historical dips, a period of 30.53010 days. The new check compared estimates with the predicted center shifted by one hour in each direction. All five public FITS files were identified by SHA-256. The table reports apparent loss of light in parts per thousand. A negative value means the center was brighter than the local baseline.

| Sector and reduction | One hour earlier | Predicted center | One hour later |
|---|---:|---:|---:|
| 88, SPOC | 0.567 | 0.718 | 0.543 |
| 88, QLP | −0.048 | −0.381 | −0.207 |
| 89, SPOC | 1.873 | 1.981 | 1.397 |
| 89, QLP | 3.034 | 3.000 | 1.654 |
| 99, QLP | Insufficient | Insufficient | Insufficient |

Sector 88 has opposite signs even after shifting the center. Sector 89 shows a deficit in both reductions. Sector 99 cannot answer the question. The reductions within a sector come from the same spacecraft observing the same event. The three offsets overlap and serve as a sensitivity check. Neither constitutes an independent observation. A one-hour shift is an illustrative stress test, not a fitted timing uncertainty. Other possible periods, pixel localization and the physical cause remain open.

**UI consequence.** One row per predicted event, with the available reductions directly underneath. Click a row to put the timeline, coverage mask and pixel view on the same observation. Preserve excluded samples, conflicting reductions, and the reason for a deferred decision. This case has enough evidence to justify that design without implying a newly discovered planet.

### Replay it

From the repository root, with Python 3.11 and the uv package manager installed, run the following command on macOS or Windows. It retrieves the five listed products into a reusable local cache and writes the results to standard output. Compare the resulting rows with the [reference CSV](window_check.csv). The [manifest](tic1504460.json) links each product and its digest.

```sh
uv run --python 3.11 --with numpy==2.4.6 --with astropy==8.0.3 python research/window_check.py --cache .cache/tess
```

The calculation uses finite data with QUALITY equal to zero, the published 3.78-hour duration, the median flux in the event compared with the mean of two flanking medians, and a minimum of 75% expected cadence coverage in each interval. The times are barycentric Julian dates in TDB minus 2,457,000. The fixed-offset calculation is descriptive and does not estimate a false-alarm probability. [Source code](window_check.py) · [Published event times](https://arxiv.org/html/2310.17268#A1.T2)

## What to adapt from Dig House

Review against [the inspected public revision](https://github.com/chrissotraidis/dighouse/tree/d299c1b382179caef63f7e4f17b88c2f36a66040). These are proposed reuse boundaries.

| Existing code | Keep | Astronomy change |
|---|---|---|
| [Project folder](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/src/dighouse/project.py), [candidate ledger](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/src/dighouse/ledger.py), [research record](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/src/dighouse/record.py) | Durable case folders, retained human notes, resumable decisions | Replace terrain-specific judgments. Store sky coordinates with frame and epoch, product hashes, missing observations, rejected alternatives and catalog search dates. Dig House redacts coordinates for its own domain. Astronomy needs them for replay. |
| [Second opinions](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/src/dighouse/review.py) and [Windows equivalent](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/windows/Dighouse.Core/AppState.Opinions.cs) | User chooses a model. Attribute its opinion and retain failures. | Pass the same image, curve, masks and measurements to each selected provider. Log model, prompt version and evidence IDs. Rerunning or losing a model must leave measured flux and notes intact. |
| [Mac review UI](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/app/Sources/Dighouse/Review.swift) and [parity notes](https://github.com/chrissotraidis/dighouse/blob/d299c1b382179caef63f7e4f17b88c2f36a66040/docs/PARITY.md) | Reviewer picks, examines and decides on a candidate | Start with sky pixels, light curve and evidence record. Save layout, display layers and chosen provider separately from measured values. Drive both desktops from the same case fixture. |

## A build sequence that can be tested

1. **Open and export the case.** Load the manifest, show data provenance, align the two reductions on a shared time axis, then let the user mark a dip, record a decision, close, reopen and export. Distinguish unavailable data from a covered window with no dip. Pull pixels on demand. If an image is a TESScut full-frame cutout, preserve its cadence and explicitly estimate the background. [MAST archive documentation](https://outerspace.stsci.edu/spaces/TESS/pages/14563420/2.0%2B-%2BData%2BProduct%2BOverview)
2. **Make it a discovery harness.** Accept a new TIC identifier or sky position. Let the user pick a sector, detection recipe, model and review layout. Enumerate plausible integer-cycle periods, record the timing assumptions and commit the predicted windows before revealing later flux. Check the NASA Exoplanet Archive, candidate and binary catalogs with identifiers and dates. A failed archive call leaves the check open. Record the human decision and every discarded period. [Archive classifications](https://exoplanetarchive.ipac.caltech.edu/docs/API_TOI_columns.html)
3. **Benchmark the user’s job.** Give reviewers a blinded mix of known planets, eclipsing binaries, noise/artifacts and incomplete coverage. Capture review time, wrong-source attribution, false promotions, abstentions, and whether another person can replay the exact decision. Compare the same inputs with the closest existing tool and report denominators. A proposed pilot gate is faster complete reviews with at least the baseline’s correct-rejection rate. Until measured, the value of the redesign is a hypothesis.
4. **Show that the harness generalizes.** Add infrared moving-object review using archived WISE frames. Blink registered images from several dates, mark a motion path, and predict where it should land in a held-back epoch. Compare time and wrong tracks against WiseView. The same review record and inference switch should work with this second kind of evidence. Defer a Gaia dark-companion workflow until catalog crossmatching, alternative stellar explanations and uncertainty propagation have their own known and refuted controls. [WiseView](https://github.com/backyardworlds/wiseview) · [IRSA unWISE data](https://irsa.ipac.caltech.edu/data/WISE/unWISE/overview.html)

The open engineering decisions are the desktop UI technology, which archive adapter to add after TESS, and which model interfaces to ship. The research replay runs independently of those choices.

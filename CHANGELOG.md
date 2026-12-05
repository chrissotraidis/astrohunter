# Changelog

What changed in each version of AstroHunter, newest first. Versions follow [Semantic Versioning](https://semver.org/). The version is set in `app/Info.plist` and `pyproject.toml`.

## Unreleased

- An Apache 2.0 licence, a notice, a citation file, a code of conduct, and contributor and security guides for an open repository.
- Issue and pull request templates for astronomy.
- The agent is offered 48 tools in place of 105. The 57 tools left from Dighouse's search of the ground are no longer sent with every turn.
- About 1,100 lines of unused screens and 44 unused pictures from Dighouse are gone, so the app is 4 MB smaller.

## 0.3.0, 5 December 2026

The first version ready for use.

- **Install** with `./install.sh`: it checks the Mac, prepares the tools, builds the app and puts it in /Applications.
- **A new icon:** a star with a planet crossing it, over the dip in its light. The same transit marks the app while the agent works.
- **A rewritten README** for people using the app: install, the first ten minutes, questions and troubleshooting.

## 0.2.0, 5 December 2026

The visual pass.

- **An interactive light curve** on each star's Sky page: zoom, pan, bin, fold on any period and mark your own dips.
- **The pixels behind each window,** coloured by light lost, with Gaia stars drawn on them.
- **Blink** NEOWISE seasons with contrast, zoom, a difference view and your own mark.
- **A sky of telescope images** (DSS2 through Aladin Lite) for New project, zooming from the whole sky to one star.
- **Screen many stars:** up to 24 two-dip stars at once, predicted first and measured by code, ranked in a grid.
- **More tools:** box least squares periodogram, TESS data validation reports, ExoFOP, Gaia neighbours, and Kepler, K2 and ZTF light curves. A dip shallower than three times the local noise is marked as within the noise.
- **Practice spotting dips,** a personal scorecard, and a share card for a case.

## 0.1.0, 4 December 2026

The first build, adapted from Dighouse's Mac app.

- **A star's project:** pick a target, list and fetch TESS and NEOWISE observations, and hold the later ones back.
- **Predict, then reveal:** a two-dip transit or a moving point is predicted and sealed with a checksum before the held-back data opens. Each window is measured by code.
- **Checks** against SIMBAD, the variable star index, TESS eclipsing binaries, TESS Objects of Interest, known asteroids and arXiv, and **a second opinion** from a different model.
- **Decide:** a person records the decision and the reason.
- **Test it blind:** twelve cases with known answers, scored against a saved baseline.
- **Hand a case over:** a project folder or zip that replays offline on another Mac.

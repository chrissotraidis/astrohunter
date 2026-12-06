# Changelog

What changed in each version of AstroHunter, newest first. Versions follow [Semantic Versioning](https://semver.org/). The version is set in `app/Info.plist` and `pyproject.toml`.

## Unreleased

- An Apache 2.0 licence, a notice, a citation file, a code of conduct, and contributor and security guides for an open repository.
- Issue and pull request templates for astronomy.
- The agent is offered 48 tools in place of 105. The 57 tools left from Dighouse's search of the ground are no longer sent with every turn.
- About 1,100 lines of unused screens and 44 unused pictures from Dighouse are gone, so the app is 4 MB smaller.
- **Start here,** a new first part of the Toolbox: five steps from practising on light curves to a search of your own, ticked off as you go, then where a find goes and who else looks at the same data.
- **Tools,** a new part of the Toolbox listing every tool by stage of a search, with a filter.
- **The Sky page** shows every window of a prediction in one strip, coloured by what it showed and grouped by sector. Windows with too little data fold away under the measured ones, and the list of predictions shows a cell per window.
- **The Records tab** opens with a chain of the case's steps and their counts, groups the observations by sector, shortens each SHA-256 with a button to copy it, and gathers the steps still to come at the end.
- **Test it blind** fits its sheet to the case, shows progress through the cases, lists the twelve cases on request, and draws a moving point's track when a run has no season pictures.
- **A star's project folder** has its own layout: rules and a method for a star, case/README.md describing every file of the case record, and no folders from Dighouse's ground searches. Older star projects get it the next time the tools open them, keeping their lessons. The project overview lists the folder this way.
- A rewritten README: who AstroHunter is for, your first hour, inside a project folder, where a find goes, and a diagram of how the app, the engine and the tools fit together.
- **Decide** shows the reasons on a balance that tips toward the side with more of them, lists a reason found by several predictions once with the predictions under it, and offers the four decisions as cards that each say what the decision means.
- **The Data tab** opens with the number of files, the room they take, the sectors and whether all are downloaded, a bar of the room each kind of file takes, and the files grouped by sector.
- **Sources** groups the catalogues checked apart from the papers read, counts each status, and offers the literature search at the end.
- **Home** shows each waiting project's windows as cells, gives the smaller ways to start buttons of their own, and shows the two starting stars larger.
- **New project** offers four targets to try with one press.
- The research record shortens checksums and leaves the file names to case/observations.json, so Notes reads cleanly.
- **Astronomy only.** Dighouse's search of the ground is gone: its 57 tools, its modules, answer keys and scripts, the views and records for finds on the ground, its blind tests and its tutorial. The tool server offers 47 tools. The app's Swift is about 6,200 lines shorter and the tools' Python about 7,300, and four lidar packages are no longer installed.
- **Publish to GitHub works for a star.** The check before publishing refused any record holding a number like 131.96578, a guard for the location of a dig site, so every star's case record was refused. A star's position is public: the check now keeps only private/ and data/ out of the history.
- **The agent's instructions are for stars.** A chat with no project, and a timed session (Find something), told the agent to use tools for the ground. They now name start_target and the star's own tools.
- The Toolbox no longer says Kepler, K2 and ZTF are not read.
- The Sky page, Records, Data, New project and Decide fit a narrow pane: badges, controls and columns wrap or stack, and the window picker becomes a menu.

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

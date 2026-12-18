import AppKit
import Foundation

/// The toolkit in plain words. One source for the Toolbox page, the workflow menu, the welcome guide and the chat's step lines.
enum ToolGuide {
    struct Tool: Identifiable {
        let name: String, title: String, does: String
        var id: String { name }
    }

    /// One stage of a search: what happens, why it matters, and the tools that do it.
    struct Pack: Identifiable {
        let title: String, short: String, icon: String, summary: String, why: String
        /// A picture from the tour folder, or "reveal" for the forest and bare-ground pair.
        let image: String?
        /// The workflow that runs this stage.
        let flow: String
        let tools: [Tool]
        var id: String { title }
    }

    struct Handoff: Hashable {
        let who: String, does: String
    }

    struct Workflow: Identifiable {
        enum Scope { case general, project }
        let id: String, title: String, icon: String, summary: String, prompt: String
        let scope: Scope
        let steps: [Handoff]
    }

    struct DataSource: Identifiable {
        let name: String, what: String
        /// Where its data reaches, in a few words.
        let reach: String
        let gives: String, usedFor: String, url: String, probe: String
        /// A picture made from this source, what it shows, and a question that puts the source to work.
        var image = "", caption = "", ask = ""
        /// A second part of the service that some tools need, and what stops working when only that part is down.
        /// The part counts as up when any of its addresses answers.
        var alsoProbe: [String] = [], alsoNote = ""
        /// Other addresses of the same service, as the tools use them: it counts as up when any of them answers.
        var mirrors: [String] = []
        var id: String { name }
    }

    /// A tool the person's Codex setup already has, in plain words.
    struct Addon {
        let title: String, icon: String, use: String
        /// One request a person could make with it, in their own words.
        let tryIt: String
    }

    static var toolCount: Int { packs.map(\.tools.count).reduce(0, +) }

    static let packs: [Pack] = [
        Pack(title: "Choose a star", short: "Choose", icon: "binoculars",
             summary: "The agent weighs which stars have public data that can test something against what is already on record, so a search goes where it can add something.",
             why: "A search adds most where a survey has looked again since the first sign, and little is published.",
             image: nil, flow: "research",
             tools: [Tool(name: "suggest_two_dip_targets", title: "Suggest stars to test", does: "Ranks two-dip stars by testable surviving orbits, showing reveal worth, archive counts, pipeline DV searches, and spoiler risk."),
                     Tool(name: "find_target", title: "Find a star", does: "Turns a name, a TIC number or a position into the star, with its catalogue numbers and position."),
                     Tool(name: "whats_known", title: "What is already known", does: "Checks TOIs, ExoFOP follow-up, SPOC/QLP DV reports, SIMBAD, VSX, IJspeert EBs, ID papers, and Gaia neighbours within 42″ in one read-only call, with spoiler guard."),
                     Tool(name: "check_spoiler_guard", title: "Spoiler guard", does: "Classifies DV reports covering held-back sectors, TOI periods/epochs, and follow-up ephemeris notes as held before reveal or released after reveal."),
                     Tool(name: "archive_status", title: "Archive status", does: "Probes every public astronomy archive and lists any that cannot be reached and why."),
                     Tool(name: "target_coverage", title: "Which surveys cover it", does: "Lists the TESS sectors whose images hold a position, and NEOWISE's exposures and seasons there."),
                     Tool(name: "dip_previews", title: "Published dip previews", does: "Fetches a light-curve snippet and TESS pixel cutout for each published discovery dip before a project exists."),
                     Tool(name: "nearby_stars_sky_image", title: "Sky image with Gaia & TESS grid", does: "Fetches a DSS2 sky cutout with Gaia DR3 neighbours and the 21″ TESS pixel grid overlaid."),
                     Tool(name: "local_null_index", title: "Local tested-orbits index", does: "Lists stars and orbits already tested in local AstroHunter projects so tests are not duplicated (local only)."),
                     Tool(name: "start_target", title: "Start a project on a star", does: "Makes a project for a star, with the target in its case record."),
                     Tool(name: "start_example", title: "Set up a star to start with", does: "Sets up TIC 1504460 or WISE 0855−0714 with the later data held back and the prediction saved."),
                     Tool(name: "name_project", title: "Rename a project", does: "Changes the title and question while keeping the folder name."),
                     Tool(name: "planet_hosts", title: "Map confirmed planet hosts", does: "Lists stars with confirmed planets from the NASA Exoplanet Archive."),
                     Tool(name: "nearest_star", title: "Nearest TIC star", does: "Finds the nearest TESS Input Catalog star within a chosen radius."),
                     Tool(name: "start_batch", title: "Start a batch", does: "Selects up to 24 two-dip targets for screening."),
                     Tool(name: "screen_batch_star", title: "Screen a batch target", does: "Makes a project for one star and holds later TESS sectors back."),
                     Tool(name: "latest_batch", title: "Batch rankings", does: "Lists the latest batch and the rank of each target."),
                     Tool(name: "set_target", title: "Name the target", does: "Makes a star or position the open project's target.")]),
        Pack(title: "Get the observations", short: "Observations", icon: "tray.and.arrow.down",
             summary: "The agent lists what TESS and NEOWISE hold for the target and fetches it, with the later observations held back.",
             why: "Data held back can test a prediction. Data already looked at cannot.",
             image: nil, flow: "terrain",
             tools: [Tool(name: "list_observations", title: "List the observations", does: "Lists the SPOC and QLP light curves of each TESS sector, the NEOWISE exposures of each season, the Kepler quarters and K2 campaigns, or ZTF's light curves in each filter."),
                     Tool(name: "fetch_observation", title: "Fetch an observation", does: "Downloads one file into the project with its SHA-256, held back unless it is asked for open."),
                     Tool(name: "tess_cut", title: "TESScut target pixels", does: "Opens a square series 3 to 15 pixels across in a TESS sector with no held-back data."),
                     Tool(name: "tess_ffi", title: "TESS full frames", does: "Lists calibrated images for a detector and day. Opens a selected file and reports checksum warnings."),
                     Tool(name: "roman_visits", title: "Roman visits", does: "Lists observer codes and caveats for Roman commissioning observations."),
                     Tool(name: "rubin_broker_search", title: "Search alert brokers", does: "Looks for ALeRCE ZTF or Lasair LSST alerts near a position. Lasair needs a token."),
                     Tool(name: "ztf_hats_query", title: "ZTF photometry", does: "Queries IRSA for ZTF light curves near a position."),
                     Tool(name: "neowise_parquet_query", title: "NEOWISE photometry", does: "Looks up individual W1 and W2 measurements in IRSA."),
                     Tool(name: "desi_spectrum", title: "DESI redshifts", does: "Finds redshifts near a position and saves a selected DR1 spectrum from NOIRLab SPARCL."),
                     Tool(name: "roman_list", title: "List Roman WFI files", does: "Lists public Nancy Grace Roman Space Telescope files in STScI's anonymous S3 bucket with commissioning caveats."),
                     Tool(name: "roman_get", title: "Fetch Roman WFI data", does: "Downloads a Roman public S3 file or byte-range slice with SHA-256, TAI-vs-UTC note, and egress logging."),
                     Tool(name: "spherex_spectral_image", title: "SPHEREx DR1 spectra", does: "Queries IRSA SPHEREx DR1 spectral images or fetches a byte-range slice with IRSA DOI attribution."),
                     Tool(name: "ps1_cutout", title: "Pan-STARRS1 cutouts", does: "Lists Pan-STARRS1 stack cutouts at MAST for precovery and follow-up."),
                     Tool(name: "decam_precovery", title: "DECam / NSC precovery", does: "Queries NOIRLab Data Lab NSC DR2 single-epoch detections for second-epoch precovery.")]),
        Pack(title: "Predict before you look", short: "Predict", icon: "lock",
             summary: "Before anything held back is opened, the agent saves what each idea predicts: when a dip should come, or where a moving point should be.",
             why: "A prediction saved first cannot be bent to fit what turns up. It is sealed, so a change is caught.",
             image: nil, flow: "screen",
             tools: [Tool(name: "two_dip_orbits", title: "List the orbits", does: "Lists every orbit that fits a whole number of cycles between two dips, marking ruled-out, possible, and untestable orbits against TESS coverage."),
                     Tool(name: "sector_test_plan", title: "What each sector can test", does: "Lists every later TESS sector (including 61–69), which surviving orbits it tests, gap/flag hits, and why any sector is excluded."),
                     Tool(name: "orbit_timeline", title: "Orbit timeline", does: "Builds one row per orbit with predicted dip dots, TESS watching shading, and ruled-out / testable-now / not-testable-yet status."),
                     Tool(name: "save_transit_prediction", title: "Save a dip prediction", does: "Saves the windows an orbit predicts in the held-back sectors, sealed before they are opened."),
                     Tool(name: "save_motion_prediction", title: "Save a motion prediction", does: "Fits a straight track through earlier seasons and saves where the point should be in a held-back one.")]),
        Pack(title: "Reveal and measure", short: "Reveal", icon: "eye",
             summary: "The held-back observations are opened, and code measures every window the prediction named. Nothing is chosen after the fact.",
             why: "Two reductions of one sector are one observation of the sky, so they are compared, never counted twice.",
             image: nil, flow: "reveal",
             tools: [Tool(name: "light_curve", title: "Draw a light curve", does: "Returns opened samples at their original cadence or in time bins."),
                     Tool(name: "pixel_grid", title: "Inspect the pixels", does: "Measures the light lost in each target pixel during a window."),
                     Tool(name: "blink_stacks", title: "Compare seasons", does: "Returns the available stacked images for a motion prediction."),
                     Tool(name: "mark_light_curve", title: "Mark a dip", does: "Keeps a time and note on the light curve."),
                     Tool(name: "mark_blink", title: "Mark a position", does: "Keeps a pixel position and note on a blink season."),
                     Tool(name: "import_marks_csv", title: "Import marks", does: "Reads time or position marks from a CSV file as one change."),
                     Tool(name: "reveal_prediction", title: "Reveal a prediction", does: "Opens the observations a prediction names and measures each window: dims, no dip, reductions disagree or too little data.")]),
        Pack(title: "Check every find", short: "Check", icon: "checklist",
             summary: "Each find is checked against what is known and what can fake it: catalogues, papers, the pixels, the quality flags, known asteroids, and a second model.",
             why: "This is where false finds are caught, and it is the step a lone chatbot skips.",
             image: nil, flow: "check",
             tools: [Tool(name: "check_target", title: "Run the checks", does: "SIMBAD, the variable star index, the TESS eclipsing binaries, TESS Objects of Interest and arXiv, then the pixels and quality flags of each window or known asteroids for a mover."),
                     Tool(name: "bls_periodogram", title: "Box least squares periodogram", does: "Searches the opened TESS light curves for a repeating box-shaped dip and gives the strongest period, its depth and signal-to-noise."),
                     Tool(name: "tess_dv_reports", title: "TESS data validation reports", does: "Lists SPOC's validation reports for the star at MAST, the widest search first."),
                     Tool(name: "exofop_target", title: "ExoFOP", does: "Gives each TOI/CTOI with disposition and per-entry follow-up details (observer, date, instrument, type, notes)."),
                     Tool(name: "gaia_neighbours", title: "Gaia neighbours", does: "Lists the Gaia DR3 stars near a position, nearest first: a neighbour within a TESS pixel or two can share the light curve."),
                     Tool(name: "gaia_dr4_tap", title: "Gaia DR4 TAP", does: "Queries ESA Gaia DR4 TAP around a position while enforcing the MPC Gaia DR3 astCat guard."),
                     Tool(name: "evaluate_verification_gates", title: "Verification gates (G1–G8)", does: "Evaluates all eight three-state verification gates (passed, failed, untested) with coverage limits, corrections, and egress."),
                     Tool(name: "check_simbad", title: "Check SIMBAD", does: "Queries SIMBAD around a position with a paired Vega control; works with or without a project."),
                     Tool(name: "check_vsx", title: "Check variable stars (VSX)", does: "Queries the AAVSO Variable Star Index with a paired control; works with or without a project."),
                     Tool(name: "check_arxiv", title: "Check arXiv mentions", does: "Searches arXiv titles and abstracts for star names or IDs; works with or without a project."),
                     Tool(name: "run_prior_art_sweep", title: "Prior-art & control sweep", does: "Runs paired G5 control-query catalogues (SIMBAD, VSX, IJspeert 2024 EBs, NED) and G7 prior-art checks (Skydex, arXiv, TNS, MPC); works with or without a project."),
                     Tool(name: "run_transit_null_controls", title: "Transit nulls & injection", does: "Runs inverted light-curve, odd/even, secondary-eclipse, and synthetic injection–recovery controls (G3/G4)."),
                     Tool(name: "estimate_blend_fpp", title: "Blend false-positive risk", does: "Scores blend and eclipsing-binary risk from centroid shift, odd/even mismatch, secondary eclipse, and Gaia neighbours."),
                     Tool(name: "propagate_short_arc", title: "Propagate short arc", does: "Propagates a short moving-object arc to a precovery epoch with inner Centaur and outer TNO reflex branches."),
                     Tool(name: "lotss_cone", title: "LoTSS / RACS radio", does: "Cross-matches LoTSS and RACS-low radio catalogues around a target position."),
                     Tool(name: "scorecard_runs", title: "Blind test history", does: "Lists past runs on this Mac and the saved baseline."),
                     Tool(name: "check_tess_eb_ijspeert", title: "Check eclipsing binaries", does: "Queries the IJspeert TESS binary catalogue and a control."),
                     Tool(name: "search_skydex", title: "Search Skydex", does: "Looks for existing reports, audits and overlapping claims."),
                     Tool(name: "check_mpc_known", title: "Check known moving objects", does: "Queries the Minor Planet Center for a position and time."),
                     Tool(name: "search_tns", title: "Search transient reports", does: "Looks for earlier Transient Name Server reports near a position."),
                     Tool(name: "search_ned", title: "Search nearby galaxies", does: "Checks NED around a position and uses M31 as a control."),
                     Tool(name: "horizons_ephemeris", title: "Predict sky positions", does: "Queries JPL Horizons from the chosen observatory or spacecraft."),
                     Tool(name: "check_control_star_photometry", title: "Compare control stars", does: "Checks dimming against nearby stars on the same nights."),
                     Tool(name: "roman_parallax_check", title: "Roman parallax", does: "Checks whether a short arc distinguishes two possible distance ranges."),
                     Tool(name: "roman_benchmark_1083", title: "Roman 1083 benchmark", does: "Scores candidates against the exposure and difference image requirements."),
                     Tool(name: "run_science_check", title: "Optional science checks", does: "Runs a selected analysis on opened evidence without changing decisions or gates."),
                     Tool(name: "case_status", title: "Case status", does: "Summarizes the project's target, observations, sealed predictions, reveals, checks, reasons, and next step in one read-only call."),
                     Tool(name: "reasons_for_target", title: "For and against", does: "Lists the reasons for and against the find, what is still open, and what stands before Worth a closer look."),
                     Tool(name: "search_literature", title: "Search the literature", does: "Searches an open index of scholarly works and returns abstracts."),
                     Tool(name: "read_source", title: "Open a source", does: "Opens a web page or a PDF and returns its text."),
                     Tool(name: "view_source_page", title: "Look at a PDF page", does: "Opens a page of a paper so the agent can read its tables and figures."),
                     Tool(name: "log_source", title: "Log a source", does: "Logs a source as read, could not open, or not relevant, with what it says.")]),
        Pack(title: "Keep the record, and you decide", short: "Decide", icon: "hand.point.up",
             summary: "Everything the search did is kept in the project's case record. The agent can say what the evidence points to; you decide.",
             why: "A project is a plain folder with its own history, so a colleague can open it offline and check every step.",
             image: nil, flow: "decide",
             tools: [Tool(name: "record_verification_gate", title: "Record a gate result", does: "Keeps a passed, failed or untested result with its evidence."),
                     Tool(name: "record_calibration_lock", title: "Record calibration", does: "Records G1 with the timing check for TAI and UTC."),
                     Tool(name: "record_correction", title: "Add a correction", does: "Keeps a dated correction alongside the original conclusion."),
                     Tool(name: "record_exclusion", title: "Explain an exclusion", does: "Records why an object, exposure or window was left out."),
                     Tool(name: "write_sarc_packet", title: "Draft a SARC packet", does: "Builds and validates local files without submitting them."),
                     Tool(name: "write_tns_report", title: "Draft a transient report", does: "Writes a local TNS report and checks for an earlier search. Nothing is sent."),
                     Tool(name: "write_summary", title: "Write the run summary", does: "Writes what a run did and what is left as a note in the project."),
                     Tool(name: "write_report", title: "Write the search report", does: "Writes the report a search ends with from the case record, what needs your decision first, in at most 400 words."),
                     Tool(name: "document_project", title: "Update the research record", does: "Rebuilds RESEARCH.md, so anyone can carry the project on."),
                     Tool(name: "write_verification_report", title: "Write verification report", does: "Renders one single-source-of-truth G1–G8 verification report under reports/, separating measured from inferred quantities."),
                     Tool(name: "write_skydex_finding", title: "Draft Skydex finding", does: "Writes a local validated Skydex finding or audit/refutation follow-up draft under reports/. Never opens a PR automatically."),
                     Tool(name: "write_ades_psv", title: "Draft ADES PSV", does: "Writes a local validated IAU ADES PSV astrometry draft (with space-observer Location columns and Gaia DR3 / UTC guards)."),
                     Tool(name: "export_findings_table", title: "Export findings CSV", does: "Exports one unified CSV and JSON table separating measured vs. inferred columns with plain candidate status."),
                     Tool(name: "start_from_chat", title: "Start from a chat", does: "Writes what a chat settled into the project made from it."),
                     Tool(name: "check_before_publishing", title: "Check before publishing", does: "Checks that no key or private file would leave the Mac before you publish the project.")]),
    ]

    static let addons: [String: Addon] = [
        "notion": Addon(title: "Notion", icon: "note.text", use: "Keep a project notebook, or copy records into a shared workspace.", tryIt: "Copy these records into Notion."),
        "github": Addon(title: "GitHub", icon: "arrow.triangle.branch", use: "Keep a project folder under version control and share it.", tryIt: "Put this project on GitHub, private."),
        "gmail": Addon(title: "Gmail", icon: "envelope", use: "Draft a message to a colleague or an observer for you to review and send.", tryIt: "Draft a message asking an observer about this star."),
        "google-calendar": Addon(title: "Google Calendar", icon: "calendar", use: "Schedule follow-ups.", tryIt: "Remind me when the next TESS sector of this star is released."),
        "pdf": Addon(title: "PDF", icon: "doc.richtext", use: "Read and make PDFs, such as papers and reports.", tryIt: "Read this paper and log it as a source."),
        "documents": Addon(title: "Documents", icon: "doc.text", use: "Write a report as a Word document.", tryIt: "Write the report as a Word file."),
        "spreadsheets": Addon(title: "Spreadsheets", icon: "tablecells", use: "Export finds and measurements as a table.", tryIt: "Export the finds as a table."),
        "presentations": Addon(title: "Presentations", icon: "rectangle.on.rectangle", use: "Turn a project into slides.", tryIt: "Make slides from this project."),
        "browser": Addon(title: "Browser", icon: "globe", use: "Open web pages that need a real browser.", tryIt: "Open this page in a real browser."),
        "hugging-face": Addon(title: "Hugging Face", icon: "cube", use: "Look up open models and datasets.", tryIt: "Find open models that classify light curves."),
        "visualize": Addon(title: "Visualize", icon: "chart.xyaxis.line", use: "Draw charts and diagrams from a project's numbers.", tryIt: "Chart this star's light curve around each window."),
    ]

    /// The workflow a message was sent by, so the chat can show its name rather than its full instructions.
    static func workflow(sentAs text: String) -> Workflow? {
        // A whole search, as it is asked for now and as it was asked for before it ended with a report.
        if text.hasPrefix("Do the whole investigation for this project") { return workflows.first { $0.id == "full" } }
        // "What should I research?", as it is asked for now and as it was asked for before it ended with an offer.
        if text.hasPrefix("I want to contribute but do not know what to look at") { return workflows.first { $0.id == "research" } }
        return (workflows + [carryOn]).filter { !$0.prompt.isEmpty && text.hasPrefix($0.prompt) }.max { $0.prompt.count < $1.prompt.count }
    }

    /// The six stages of a whole search, by the tools that belong to each, so a run can say which stage it is on.
    static let stages: [(title: String, icon: String, tools: Set<String>)] = [
        ("Getting the observations", "tray.and.arrow.down", ["find_target", "set_target", "start_target", "list_observations", "fetch_observation", "tess_cut", "tess_ffi"]),
        ("Saving predictions", "lock", ["two_dip_orbits", "save_transit_prediction", "save_motion_prediction"]),
        ("Revealing and measuring", "eye", ["reveal_prediction"]),
        ("Running the checks", "checklist", ["check_target", "reasons_for_target"]),
        ("Writing the summary", "doc.richtext", ["write_summary", "write_report", "document_project"]),
    ]

    /// What the agent is asked when a shared project is picked up: say what was done, then do what needs no download.
    /// It is offered on the overview of such a project only, so it is not in the list of workflows.
    static let carryOn = Workflow(
        id: "carry", title: "Carry on", icon: "arrow.right.circle",
        summary: "The agent reads the research record, says what was done, and does what is left that needs no download.",
        prompt: "This project was shared with me. Read its case record with reasons_for_target and the files in case/, then tell me in a few lines what was already done and what is left. Then do what is left that needs no new prediction: run check_target if checks are missing or open, and say what is still open. Do not save or reveal predictions without asking me. End with write_summary.",
        scope: .project, steps: [])

    static let workflows: [Workflow] = [
        Workflow(id: "research", title: "What should I look at?", icon: "sparkle.magnifyingglass",
                 summary: "The agent reads the published lists and proposes three targets whose public data can test something.",
                 prompt: "I want to contribute but do not know what to look at. Work it out for me. Call suggest_two_dip_targets for stars that dipped twice in TESS and have later sectors that can test an orbit, and check the three most promising with find_target and what the archives list. For each of three proposals, give the target, what was published about it and where, which later observations could test it and how many orbits fit, and what a reveal could change. Say plainly what the public record cannot show, and that a proposal is not a discovery. Ask me at most one question first. When I pick one, make it a project with start_target, with the question it will answer.",
                 scope: .general,
                 steps: [Handoff(who: "Agent", does: "Reads the published lists"), Handoff(who: "Agent", does: "Checks what the archives hold"),
                         Handoff(who: "You", does: "Pick one"), Handoff(who: "Agent", does: "Creates the project")]),
        Workflow(id: "timed-research", title: "Find something", icon: "clock",
                 summary: "The agent picks stars with public data and little on record, tests them, and works for as long as you choose.",
                 prompt: "Run a timed research session on stars that dipped twice in TESS. This session starts in the project of the first star AstroHunter took from suggest_two_dip_targets. Run check_target on it first: if it is already a TESS Object of Interest or a known eclipsing binary, say so and move to the next suggested star, making its project with start_target. List its TESS light curves, fetch every later sector the published dips can be tested in with held_back set, list the orbits with two_dip_orbits, and save a prediction with save_transit_prediction for each orbit that puts a window in a held-back light curve, at most five, before revealing any. Then reveal each, run check_target, and keep a tally: stars, predictions, windows that dimmed in both reductions, windows that disagreed, windows with too little data. Move to the next star while more than a fifth of the session is left. Never call a dip a planet or a discovery, never decide for me, and leave second opinions to the app. End each star with write_summary, and save a final assessment before the deadline.",
                 scope: .general, steps: []),
        Workflow(id: "choose", title: "Pick a star", icon: "sky.transit",
                 summary: "Name a star, a catalogue number or a position, and start a project there.",
                 prompt: "Help me choose a star to look at. Ask me what kind of object or question I care about, then suggest two or three targets with public data, and say what is already known about each. When I pick one, create the project with start_target.",
                 scope: .general,
                 steps: [Handoff(who: "You", does: "Name the star or position"), Handoff(who: "AstroHunter", does: "Finds it and lists its data"),
                         Handoff(who: "You", does: "Create the project"), Handoff(who: "Agent", does: "Gets the observations")]),
        Workflow(id: "surveys", title: "Show the surveys", icon: "sparkles",
                 summary: "The agent explains which public surveys AstroHunter reads, what each records and where to find a target in them.",
                 prompt: "List the public surveys AstroHunter's tools read (TESS light curves at MAST, NEOWISE images at IRSA, and the catalogues they check against). For each, say what it records, how often, over which years, and what kind of change a person could look for in it.",
                 scope: .general, steps: [Handoff(who: "Agent", does: "Explains the surveys")]),
        Workflow(id: "place", title: "What is this star?", icon: "sky.transit",
                 summary: "See the sky and survey coverage for a star or position without starting a project.",
                 prompt: "I have a star or a position in mind. Ask me for it, find it with find_target, and tell me which TESS sectors and NEOWISE seasons cover it, what the catalogues say about it, and what a project on it could test. Do not make a project unless I ask.",
                 scope: .general, steps: [Handoff(who: "You", does: "Name the star"), Handoff(who: "Agent", does: "Finds it and what observed it")]),
        Workflow(id: "full", title: "Find and report back", icon: "sparkles",
                 summary: "The agent does every step for the target, then comes back with a report and the decision that is yours.",
                 prompt: "Do the whole investigation for this project's target from start to finish without stopping to ask me anything, then report back. Skip whatever the case already holds. For a star with published dips, list its TESS light curves, fetch the later ones held back, list the orbits, save a prediction for each orbit worth testing (at most five) before revealing any, then reveal them. For a moving point, list its NEOWISE seasons and save a motion prediction from three seasons with a later one held back, then reveal it. Run check_target. Spend at most ten minutes on any one check, then note it as open and move on. Do not decide and do not ask for a second opinion: AstroHunter asks a second model itself, and I decide. End with write_summary, then write_report with advice: two plain sentences on what you would try next and why. The report is built from the case record, decisions first. Once it is written, the goal is met: mark it complete and tell me in two lines what it says.",
                 scope: .project,
                 steps: [Handoff(who: "Agent", does: "Gets the observations, later ones held back"), Handoff(who: "Agent", does: "Saves the predictions"),
                         Handoff(who: "Agent", does: "Reveals and measures in code"), Handoff(who: "Agent", does: "Checks the catalogues, flags and pixels"),
                         Handoff(who: "Second model", does: "Independent second opinion"), Handoff(who: "You", does: "Decide")]),
        Workflow(id: "terrain", title: "Get the observations", icon: "tray.and.arrow.down",
                 summary: "Lists what TESS and NEOWISE hold for the target and fetches the later observations, held back.",
                 prompt: "List what TESS and NEOWISE hold for this project's target, and fetch the later observations a prediction could be about with held_back set. Tell me what is there and what was held back.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Lists and fetches, later ones held back")]),
        Workflow(id: "screen", title: "Save a prediction", icon: "lock",
                 summary: "Lists the orbits the dips allow, or the tracks through earlier seasons, and saves a prediction before anything is opened.",
                 prompt: "Save predictions for this project's held-back observations before any is opened: for a star with two dips, list the orbits with two_dip_orbits and save one prediction per orbit worth testing, at most five, with save_transit_prediction; for a moving point, save_motion_prediction from three seasons. Tell me what each predicts. Do not reveal.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Saves sealed predictions")]),
        Workflow(id: "check", title: "Run the checks", icon: "checklist",
                 summary: "Searches the catalogues and checks the quality flags, the pixels and known asteroids.",
                 prompt: "Run check_target for this project and tell me what each check found, which checks could not be done, and what is for and against.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Runs every check")]),
        Workflow(id: "second", title: "Get a second opinion", icon: "person.2",
                 summary: "A different model judges the same pictures and measurements, without seeing anyone else's opinion.",
                 prompt: "", scope: .project,
                 steps: [Handoff(who: "AstroHunter", does: "Sends the evidence to the second model"), Handoff(who: "Second model", does: "Agrees or disagrees, with a reason")]),
        Workflow(id: "prior", title: "Search what is published", icon: "books.vertical",
                 summary: "Searches papers and catalogues for the target, and logs what each says.",
                 prompt: "Search what is published about this project's target: its catalogue numbers in SIMBAD, the NASA Exoplanet Archive and ExoFOP, and papers on arXiv and in ADS that name it, including tables. Say what each source says about it, or that it says nothing, and which you could not open.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Searches, reads and logs sources")]),
        Workflow(id: "decide", title: "Suggest a decision", icon: "hand.point.up",
                 summary: "The agent says what the evidence points to, and why. You decide.",
                 prompt: "Read this project's reasons with reasons_for_target and the reveals, and tell me in a few lines which decision the evidence points to (Artefact, Known object, Other star or Worth a closer look) and why, what is still open, and what would change your mind. Do not record a decision.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Weighs the evidence"), Handoff(who: "You", does: "Decide")]),
        Workflow(id: "report", title: "Draft a report", icon: "envelope",
                 summary: "Drafts a report for ExoFOP, the Transient Name Server or the Minor Planet Center. You send it.",
                 prompt: "If I decided this target is worth a closer look, draft a short report in reports/ for the right place (ExoFOP for a TESS planet candidate, the Transient Name Server for a transient, the Minor Planet Center for a moving object): the target with its position and catalogue numbers, each prediction and what its reveal measured, the checks and what is open, the second opinions, and the published sources. Do not send anything.",
                 scope: .project, steps: [Handoff(who: "Agent", does: "Drafts the report"), Handoff(who: "You", does: "Review and send")]),
    ]


    static var allSources: [DataSource] { sources + moreSources }

    static let sources: [DataSource] = [
        DataSource(name: "MAST",
                   what: "The Mikulski Archive for Space Telescopes, at the Space Telescope Science Institute.", reach: "TESS: nearly all of the sky",
                   gives: "TESS light curves from SPOC and QLP, one per sector, the target pixel files behind them, and which sectors' images hold a position (TESScut).",
                   usedFor: "Finding a star · Getting the observations · Pixels",
                   url: "https://archive.stsci.edu/missions-and-data/tess", probe: "https://mast.stsci.edu/tesscut/api/v0.1/sector?ra=131.96578&dec=-23.98953&radius=0m",
                   image: "data-tess", caption: "TIC 1504460 in TESS sector 89, around the window a 30.53-day orbit predicted. Cyan SPOC, cream QLP; the window is shaded.",
                   ask: "Which TESS sectors observed TIC 1504460, and which light curves does MAST hold for each?"),
        DataSource(name: "IRSA",
                   what: "NASA's Infrared Science Archive, at IPAC.", reach: "The whole sky",
                   gives: "NEOWISE single exposures in W2, from 2014 to 2024, about twice a year everywhere, cut out around a target.",
                   usedFor: "Getting the observations · Blink",
                   url: "https://irsa.ipac.caltech.edu", probe: "https://irsa.ipac.caltech.edu/ibe/search/wise/neowiser/p1bm_frm?POS=133.8189,-7.2470&ct=csv&columns=scan_id&where=band=2%20and%20mjd<56800",
                   image: "wise0855-s1", caption: "WISE 0855−0714 in NEOWISE's 2014 season, stacked by AstroHunter from the season's W2 exposures.",
                   ask: "How many NEOWISE seasons cover WISE 0855−0714, and how far does it move between them?"),
        DataSource(name: "CDS: Sesame, SIMBAD and VizieR",
                   what: "The Strasbourg astronomical Data Centre, with mirrors at Harvard and IDIA.", reach: "The whole sky",
                   gives: "Names and positions (Sesame), what is known about each object (SIMBAD), and catalogues in VizieR: the variable star index and the TESS eclipsing binaries.",
                   usedFor: "Finding a star · Checks",
                   url: "https://cds.unistra.fr", probe: "https://simbad.cfa.harvard.edu/simbad/sim-tap/availability",
                   image: "data-cds", caption: "The sky around TIC 1504460 in DSS2 colour, 12 arcminutes across, from CDS's hips2fits service.",
                   ask: "What does SIMBAD record within 30 arcseconds of TIC 1504460?",
                   alsoProbe: ["https://vizier.cfa.harvard.edu/viz-bin/asu-tsv?-source=B/vsx/vsx&-out.max=1", "https://vizier.idia.ac.za/viz-bin/asu-tsv?-source=B/vsx/vsx&-out.max=1", "https://vizier.cds.unistra.fr/viz-bin/asu-tsv?-source=B/vsx/vsx&-out.max=1"],
                   alsoNote: "SIMBAD answers. VizieR does not, so the variable star and eclipsing binary checks stay open until it does.",
                   mirrors: ["https://simbad.idia.ac.za/simbad/sim-tap/availability", "https://simbad.cds.unistra.fr/simbad/sim-tap/availability"]),
        DataSource(name: "NASA Exoplanet Archive",
                   what: "NASA's archive of planets and planet candidates, at IPAC.", reach: "Every TESS star",
                   gives: "TESS Objects of Interest: whether a star already has a planet candidate, and what became of it.",
                   usedFor: "Checks",
                   url: "https://exoplanetarchive.ipac.caltech.edu", probe: "https://exoplanetarchive.ipac.caltech.edu/TAP/sync?query=select+top+1+toi+from+toi&format=json",
                   image: "planets", caption: "",
                   ask: "Is TIC 25155310 a TESS Object of Interest, and what became of it?"),
        DataSource(name: "IMCCE SkyBoT",
                   what: "The Paris Observatory's service for known asteroids and comets.", reach: "The whole sky, on any date",
                   gives: "Which known asteroids and comets were near a position at a given time, so a moving point can be ruled in or out.",
                   usedFor: "Checks",
                   url: "https://ssp.imcce.fr/webservices/skybot/", probe: "https://ssp.imcce.fr/webservices/skybot/api/conesearch.php?-ep=2460000.5&-ra=133.8&-dec=-7.2&-rd=0.01&-mime=json&-output=basic&-from=astrohunter",
                   image: "asteroids", caption: "",
                   ask: "Which known asteroids were within a degree of WISE 0855−0714 in January 2024?"),
        DataSource(name: "arXiv",
                   what: "The open preprint server where most astronomy papers appear.", reach: "Papers since 1991",
                   gives: "Titles and abstracts of papers that name the target or its catalogue numbers.",
                   usedFor: "Checks · What is published",
                   url: "https://arxiv.org", probe: "https://export.arxiv.org/api/query?search_query=all:TESS&max_results=1",
                   image: "papers", caption: "",
                   ask: "What has been published about TESS stars that dipped twice two years apart?"),
        DataSource(name: "OpenAlex",
                   what: "An open index of scholarly books and papers.", reach: "Every field",
                   gives: "Titles, abstracts and links to open copies. Without a key it allows about 100 searches a day; past that, Crossref is asked.",
                   usedFor: "What is published",
                   url: "https://openalex.org", probe: "https://api.openalex.org/works?per-page=1",
                   image: "papers", caption: "",
                   ask: "Find papers on duotransit candidates from TESS and say which have open copies."),
    ]

    static let moreSources: [DataSource] = [
        DataSource(name: "ExoFOP",
                   what: "The community follow-up site for TESS candidates, at IPAC.", reach: "Every TESS star",
                   gives: "Notes, observations and files others have posted about a star. The agent reads it as a web page; no tool of its own yet.",
                   usedFor: "What is published",
                   url: "https://exofop.ipac.caltech.edu/tess/", probe: "https://exofop.ipac.caltech.edu/tess/target.php?id=1504460&json",
                   image: "records", caption: "",
                   ask: "What has been posted on ExoFOP about TIC 1504460?"),
        DataSource(name: "Gaia Archive",
                   what: "ESA's archive of the Gaia mission (DR3 and DR4).", reach: "The whole sky",
                   gives: "Positions, motions, distances, and DR4 sources via TAP (keeping Gaia DR3 astCat for MPC submissions until MPC adopts DR4).",
                   usedFor: "Checks · Precovery",
                   url: "https://gea.esac.esa.int/archive/", probe: "https://gea.esac.esa.int/tap-server/tap/availability",
                   image: "records", caption: "",
                   ask: "Which Gaia stars lie within one TESS pixel of TIC 1504460, and how bright are they?"),
        DataSource(name: "Roman WFI (MAST / S3)",
                   what: "Nancy Grace Roman Space Telescope Wide Field Instrument public data on anonymous S3.", reach: "Commissioning fields (J, K, L, M & 18 sets)",
                   gives: "L2–L4 images and catalogues over anonymous HTTPS/S3 with byte-range reads and STScI commissioning caveats (MPC code 289).",
                   usedFor: "Observations · Benchmarks",
                   url: "https://archive.stsci.edu/missions-and-data/roman", probe: "https://stpubdata.s3.amazonaws.com/?list-type=2&prefix=roman/public/&max-keys=1",
                   image: "records", caption: "",
                   ask: "List the public Roman commissioning datasets and their caveats."),
        DataSource(name: "SPHEREx DR1 (IRSA)",
                   what: "NASA's all-sky near-infrared spectrophotometry mission, at IRSA.", reach: "The whole sky (0.75–5.0 µm)",
                   gives: "Spectral images for ice-absorption, brown-dwarf, and asteroid screening (MPC code 288; IRSA DOIs 678/679).",
                   usedFor: "Observations · Screening",
                   url: "https://irsa.ipac.caltech.edu/Missions/spherex.html", probe: "https://irsa.ipac.caltech.edu/TAP/availability",
                   image: "records", caption: "",
                   ask: "Check SPHEREx DR1 coverage at this star's position."),
        DataSource(name: "NOIRLab Data Lab (DECam / DESI)",
                   what: "NSF NOIRLab's archive of DECam NSC DR2 single-epoch catalogues and DESI spectra.", reach: "Southern sky (DECam) · Northern sky (DESI)",
                   gives: "Single-epoch DECam precovery detections and DESI spectroscopic redshifts.",
                   usedFor: "Precovery · Checks",
                   url: "https://datalab.noirlab.edu", probe: "https://datalab.noirlab.edu/tap/availability",
                   image: "records", caption: "",
                   ask: "Search DECam NSC DR2 for precovery detections along this short arc."),
        DataSource(name: "Pan-STARRS1 (MAST)",
                   what: "Wide-field grizy optical sky survey, at MAST.", reach: "Sky north of Dec −30°",
                   gives: "Multi-band FITS and JPEG stack cutouts for archival precovery and follow-up.",
                   usedFor: "Precovery · Checks",
                   url: "https://outerspace.stsci.edu/display/PANSTARRS/", probe: "https://ps1images.stsci.edu/cgi-bin/ps1filenames.py?ra=131.96&dec=-23.98&filters=r",
                   image: "records", caption: "",
                   ask: "Fetch Pan-STARRS1 cutouts at this target's position."),
        DataSource(name: "Transient Name Server",
                   what: "The IAU's register of new transients.", reach: "The whole sky",
                   gives: "Whether a brightening has already been reported. Draft reports for it are written for you to send.",
                   usedFor: "What is published · Reports",
                   url: "https://www.wis-tns.org", probe: "https://www.wis-tns.org",
                   image: "records", caption: "",
                   ask: "Has a transient been reported near WISE 0855−0714?"),
        DataSource(name: "Minor Planet Center",
                   what: "The IAU's centre for asteroids and comets.", reach: "The whole sky",
                   gives: "Known objects and their orbits. Draft reports of a moving point are written for you to send.",
                   usedFor: "Checks · Reports",
                   url: "https://minorplanetcenter.net", probe: "https://minorplanetcenter.net",
                   image: "records", caption: "",
                   ask: "How does the Minor Planet Center want a new moving object reported?"),
        DataSource(name: "Skydex",
                   what: "The open community ledger of astronomy findings and audits.", reach: "Published community findings",
                   gives: "Prior findings, audits and refutations so searches do not duplicate work.",
                   usedFor: "Checks · Prior art",
                   url: "https://skydex.org", probe: "https://api.github.com/repos/macrogrants/skydex/contents/findings",
                   image: "records", caption: "",
                   ask: "Search Skydex for any prior findings on this target.",
                   mirrors: ["https://skydex.org/sitemap.xml"]),
    ]

    static let notYet: [(String, String)] = [
        ("Pan-STARRS", "Years of images from a telescope on the ground. Not read yet."),
        ("Gaia epoch photometry", "Published for a small share of stars. Not read yet."),
        ("ADS", "NASA's literature search needs a personal key. arXiv and OpenAlex are read instead."),
        ("Spectra", "No spectra are read: a dip or a moving point is judged from light curves and images."),
    ]

    static let rules = [
        "A prediction is saved and sealed before the observations it is about are opened. A change made afterwards is caught.",
        "Two reductions of one TESS sector are one observation of the sky, never two.",
        "Nothing is ever called new. The record says which catalogues and papers were searched and that none matched.",
        "Worth a closer look needs the pixels or known asteroids checked, a catalogue search and a second opinion on the record.",
        "The second opinion comes from a different model than the one that made the prediction.",
        "You decide, and you send any report.",
    ]

    /// A step line for the chat: an icon and a sentence for one tool call.
    static func describe(_ tool: String, _ a: JSON) -> (String, String) {
        func s(_ key: String) -> String { a[key] as? String ?? "" }
        switch tool {
        case "find_target": return ("sky.transit", "Looked up \(s("query"))")
        case "set_target": return ("sky.transit", "Made \(s("query")) the target")
        case "target_coverage": return ("sky.transit", "Checked which surveys cover \(s("query"))")
        case "start_target": return ("folder.badge.plus", "Started a project on \(s("name").isEmpty ? s("query") : s("name"))")
        case "start_example": return ("folder.badge.plus", "Set up \(s("example") == "wise-0855" ? "WISE 0855−0714" : "TIC 1504460")")
        case "suggest_two_dip_targets": return ("binoculars", "Picked stars that dipped twice")
        case "list_observations":
            switch s("survey").lowercased() {
            case "wise", "neowise": return ("tray.full", "Listed the NEOWISE seasons")
            case "kepler": return ("tray.full", "Listed the Kepler quarters")
            case "k2": return ("tray.full", "Listed the K2 campaigns")
            case "ztf": return ("tray.full", "Listed the ZTF light curves")
            default: return ("tray.full", "Listed the TESS light curves")
            }
        case "tess_cut": return ("square.grid.3x3", "Requested a TESScut pixel series")
        case "tess_ffi": return ("photo", s("filename").isEmpty ? "Requested a list of TESS frames" : "Requested a calibrated TESS frame")
        case "fetch_observation": return ("arrow.down.circle", "Fetched \(s("observation_id").isEmpty ? "an observation" : s("observation_id"))" + (a["held_back"] as? Bool == true ? ", held back" : ""))
        case "two_dip_orbits": return ("circle.dashed", "Listed the orbits two dips allow")
        case "save_transit_prediction": return ("lock", "Saved a prediction: \(a["cycles"].map { "\($0)" } ?? "") cycles between the dips")
        case "save_motion_prediction": return ("lock", "Saved where the point should be")
        case "reveal_prediction": return ("eye", "Revealed \(s("prediction_id")) and measured its windows")
        case "check_target": return ("checklist", "Checked the catalogues, papers, pixels and quality flags")
        case "case_status": return ("doc.text.magnifyingglass", "Read the project record")
        case "reasons_for_target": return ("list.bullet", "Listed the reasons for and against")
        case "ask_sky_opinion": return ("person.2", "Asked a second model")
        case "decide_target": return ("hand.point.up", "Recorded a decision")
        case "search_literature": return ("magnifyingglass", "Searched the literature: \(s("query"))")
        case "read_source": return ("doc.text.magnifyingglass", "Opened a source: \(URL(string: s("url"))?.host ?? s("url"))")
        case "log_source": return ("text.book.closed", "Logged a source (\(s("status").replacingOccurrences(of: "_", with: " "))): \(s("title"))")
        case "write_summary": return ("doc.richtext", "Wrote the run summary")
        case "write_report": return ("doc.richtext", "Wrote the search report")
        case "document_project": return ("book.closed", "Updated the research record")
        case "view_source_page": return ("doc.text.magnifyingglass", "Looked at a page of a source")
        case "start_from_chat": return ("folder.badge.plus", "Wrote the chat into the project")
        case "check_before_publishing": return ("checkmark.shield", "Checked the project before publishing")
        case "evaluate_verification_gates": return ("checkmark.shield", "Evaluated verification gates (G1–G8)")
        case "record_calibration_lock": return ("lock.shield", "Recorded calibration lock (G1)")
        case "write_verification_report": return ("doc.text.magnifyingglass", "Wrote the G1–G8 verification report")
        case "run_prior_art_sweep": return ("magnifyingglass", "Ran G5/G7 paired-control and prior-art sweep")
        case "run_transit_null_controls": return ("waveform.path.ecg", "Ran inverted-curve and injection–recovery controls")
        case "roman_list": return ("sparkles", "Listed Roman WFI files for PID \(s("pid"))")
        case "roman_get": return ("arrow.down.circle", "Fetched Roman WFI data")
        case "propagate_short_arc": return ("arrow.triangle.branch", "Propagated short arc for precovery")
        case "write_skydex_finding": return ("doc.richtext", "Drafted local Skydex finding")
        case "write_ades_psv": return ("doc.plaintext", "Drafted local ADES PSV astrometry")
        case "export_findings_table": return ("tablecells", "Exported findings table (CSV and JSON)")
        default: return ("sky.transit", packs.lazy.flatMap(\.tools).first { $0.name == tool }?.title ?? tool)
        }
    }
}

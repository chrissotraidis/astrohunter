import SwiftUI

/// Parsed model for one suggested star comparison card, testable offline.
struct SuggestedStarCard: Identifiable, Equatable {
    struct ArchiveBadge: Identifiable, Equatable {
        let label: String
        let tone: String   // "matched", "clear", "warning", "open"
        var id: String { label }
    }

    let tic: String
    let name: String
    let dip1BTJD: Double
    let dip2BTJD: Double
    let sector1: Int
    let sector2: Int
    let gapDays: Double
    let depthPpt: Double
    let durationHours: Double
    let possibleOrbits: Int
    let testableOrbits: Int
    let testableSectors: [Int]
    let revealWorth: String
    let neighbours42: Int?
    let archivesChecked: Bool
    let pipelineDone: Bool?
    let pipelineSectors: [String]
    let spoilerRisk: String
    let contributionLine: String
    let alreadyTestedNote: String
    let badges: [ArchiveBadge]

    var id: String { tic }

    /// Filled-in research question passed to `start_target` when clicking "Start this one".
    func defaultQuestion() -> String {
        let secList = testableSectors.prefix(6).map(String.init).joined(separator: ", ")
        let secPhrase = secList.isEmpty ? "later TESS sectors" : "later TESS sectors (\(secList))"
        return String(
            format: "Test the %d surviving orbit%@ of %@ (dips at BTJD %.3f and %.3f, %.1f ppt) in %@ with a sealed prediction before reveal.",
            possibleOrbits,
            possibleOrbits == 1 ? "" : "s",
            name,
            dip1BTJD,
            dip2BTJD,
            depthPpt,
            secPhrase
        )
    }

    static func parse(_ json: JSON) -> SuggestedStarCard? {
        guard let tic = json["tic"] as? String, !tic.isEmpty else { return nil }
        let dips = json["dips_btjd"] as? [Double] ?? [0, 0]
        let secs = json["sectors"] as? [Int] ?? [0, 0]
        let counts = json["known_counts"] as? JSON ?? [:]
        let statuses = json["known_statuses"] as? [String: String] ?? [:]
        let checked = json["archives_checked"] as? Bool ?? false
        let pipeDone = json["pipeline_search_done"] as? Bool
        let pipeSecs = json["pipeline_sectors_searched"] as? [String] ?? []
        let spoiler = json["spoiler_risk"] as? String ?? "unknown"

        var badges: [ArchiveBadge] = []
        if checked {
            if let toiStatus = statuses["toi"] {
                let label = toiStatus == "matched" ? "TOI match" : (toiStatus == "no_match" ? "No TOI" : "TOI open")
                badges.append(ArchiveBadge(label: label, tone: toiStatus == "matched" ? "warning" : (toiStatus == "no_match" ? "clear" : "open")))
            }
            if let ef = counts["exofop_entries"] as? Int, let ctois = counts["ctois"] as? Int {
                let label = (ef > 0 || ctois > 0) ? "ExoFOP \(ctois) CTOI · \(ef) obs" : "ExoFOP clear"
                badges.append(ArchiveBadge(label: label, tone: (ef > 0 || ctois > 0) ? "matched" : "clear"))
            }
            if let pipeDone {
                let label = pipeDone ? "DV \(pipeSecs.first ?? "filed")" : "No DV report"
                badges.append(ArchiveBadge(label: label, tone: pipeDone ? "warning" : "clear"))
            }
            if spoiler == "high" {
                badges.append(ArchiveBadge(label: "Spoiler guard", tone: "warning"))
            }
            if let papers = counts["papers"] as? Int {
                badges.append(ArchiveBadge(label: papers > 0 ? "\(papers) paper\(papers == 1 ? "" : "s")" : "No ID papers", tone: papers > 0 ? "matched" : "clear"))
            }
        } else {
            badges.append(ArchiveBadge(label: "Archives unchecked", tone: "open"))
        }

        let testedSummary = (json["local_null_summary"] as? String) ?? ""
        return SuggestedStarCard(
            tic: tic,
            name: json["name"] as? String ?? "TIC \(tic)",
            dip1BTJD: dips.count > 0 ? dips[0] : 0,
            dip2BTJD: dips.count > 1 ? dips[1] : 0,
            sector1: secs.count > 0 ? secs[0] : 0,
            sector2: secs.count > 1 ? secs[1] : 0,
            gapDays: json["gap_days"] as? Double ?? max(0, (dips.count > 1 ? dips[1] - dips[0] : 0)),
            depthPpt: json["depth_ppt"] as? Double ?? 0,
            durationHours: json["duration_hours"] as? Double ?? 0,
            possibleOrbits: json["possible_orbits_count"] as? Int ?? (json["orbits_of_10_days_or_more"] as? Int ?? 0),
            testableOrbits: json["testable_orbits_count"] as? Int ?? 0,
            testableSectors: json["testable_sectors"] as? [Int] ?? (json["later_sectors"] as? [Int] ?? []),
            revealWorth: json["reveal_worth"] as? String ?? "",
            neighbours42: (json["gaia_neighbours_42arcsec"] as? Int) ?? (counts["gaia_neighbours_42arcsec"] as? Int),
            archivesChecked: checked,
            pipelineDone: pipeDone,
            pipelineSectors: pipeSecs,
            spoilerRisk: spoiler,
            contributionLine: json["what_youd_contribute"] as? String ?? "",
            alreadyTestedNote: testedSummary,
            badges: badges
        )
    }
}

/// Comparison cards for suggested two-dip stars, each with a "Start this one" button creating a project with a filled-in question.
struct SuggestedStarsSection: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    @State private var cards: [SuggestedStarCard]
    @State private var loading = false
    @State private var checkingArchives = false
    @State private var startingTIC: String?
    @State private var problem = ""

    init(initialCards: [SuggestedStarCard] = []) {
        _cards = State(initialValue: initialCards)
    }

    private let grid = [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)]

    var body: some View {
        PageSection(
            title: "Compare suggested stars",
            caption: "Ranked by surviving orbits that later TESS sectors can still test. Pick one to create a project with a filled-in question."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    if loading || checkingArchives {
                        ProgressView().controlSize(.small)
                        Text(checkingArchives ? "Checking live archives, Gaia neighbours and spoiler risk…" : "Loading suggested stars…")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    } else {
                        Button { Task { await load(checkArchives: true) } } label: {
                            Label("Check live archives & rank", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(SecondaryButton())
                        .help("Runs Item 3 archive checks, Gaia 42″ neighbours, DV report flags, and spoiler guard on the top suggestions.")
                    }
                    Spacer()
                }
                if !problem.isEmpty {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber)
                }
                if !cards.isEmpty {
                    LazyVGrid(columns: grid, alignment: .leading, spacing: 12) {
                        ForEach(cards) { card in
                            cardView(card)
                        }
                    }
                }
            }
        }
        .task {
            if cards.isEmpty { await load(checkArchives: false) }
        }
    }

    private func cardView(_ card: SuggestedStarCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.name).font(.system(size: 15 * Theme.scale, weight: .semibold))
                Spacer()
                Text(String(format: "%.1f ppt · %.1f h", card.depthPpt, card.durationHours))
                    .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                    .foregroundStyle(Theme.tan)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "Dips: S%d (%.2f) & S%d (%.2f) · %.0f d gap", card.sector1, card.dip1BTJD, card.sector2, card.dip2BTJD, card.gapDays))
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                Text("Orbits: \(card.testableOrbits) testable of \(card.possibleOrbits) possible")
                    .font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(Theme.text)
                if !card.revealWorth.isEmpty {
                    Text(card.revealWorth)
                        .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let nbrs = card.neighbours42 {
                    Text("Gaia neighbours (42″): \(nbrs)")
                        .font(.system(size: 11.5 * Theme.scale))
                        .foregroundStyle(nbrs > 0 ? Theme.amber : Theme.green)
                }
            }

            if !card.contributionLine.isEmpty {
                Text(card.contributionLine)
                    .font(.system(size: 11.5 * Theme.scale))
                    .foregroundStyle(Theme.sky)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !card.alreadyTestedNote.isEmpty {
                Label(card.alreadyTestedNote, systemImage: "checkmark.circle")
                    .font(.system(size: 11.5 * Theme.scale))
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Flow(spacing: 6) {
                ForEach(card.badges) { b in
                    Badge(text: b.label, color: badgeColor(b.tone))
                }
            }

            Spacer(minLength: 2)

            HStack {
                Button { Task { await start(card) } } label: {
                    Label(startingTIC == card.tic ? "Starting…" : "Start this one", systemImage: "plus.circle")
                }
                .buttonStyle(SecondaryButton())
                .disabled(startingTIC != nil)
                .help("Creates a new AstroHunter project for \(card.name) with a filled-in question.")
                Spacer()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panel(padding: 0, radius: 14)
    }

    private func badgeColor(_ tone: String) -> Color {
        switch tone {
        case "clear": return Theme.green
        case "warning": return Theme.amber
        case "matched": return Theme.sky
        default: return Theme.faint
        }
    }

    private func load(checkArchives: Bool) async {
        if checkArchives { checkingArchives = true } else { loading = true }
        problem = ""
        defer {
            loading = false
            checkingArchives = false
        }
        do {
            let text = try await app.engine.callTool("suggest_two_dip_targets", ["count": 6, "check_archives": checkArchives])
            guard let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else {
                problem = "Could not read suggested stars."
                return
            }
            let list = (got["targets"] as? [JSON] ?? []).compactMap(SuggestedStarCard.parse)
            cards = list
        } catch {
            problem = error.localizedDescription
        }
    }

    private func start(_ card: SuggestedStarCard) async {
        startingTIC = card.tic
        problem = ""
        defer { startingTIC = nil }
        do {
            let text = try await app.engine.callTool("start_target", [
                "query": "TIC \(card.tic)",
                "name": card.name,
                "question": card.defaultQuestion(),
            ])
            guard let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON,
                  let path = got["project"] as? String else {
                problem = "Could not create project for \(card.name)."
                return
            }
            store.register(path: path)
            if let project = store.project(at: path) {
                app.open(project)
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}

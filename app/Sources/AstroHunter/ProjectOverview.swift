import SwiftUI

/// What a project shows before a chat is opened: its question, how far the search has got, what the last run
/// found, and the next step explained for someone new to it.
struct ProjectOverview: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    private struct Stage: Identifiable {
        let id: String, icon: String, title: String, plain: String
        let done: Bool, detail: String
    }

    private var question: String {
        guard let root = store.current?.path, let text = try? String(contentsOfFile: root + "/PROJECT.md", encoding: .utf8),
              let range = text.range(of: "## Question") else { return "" }
        // The first line under the heading, unless the section is empty and the next heading comes first.
        let line = text[range.upperBound...].split(separator: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        return line.hasPrefix("#") ? "" : line
    }

    /// What a search here can do, worked out by the tools when the area was set: find and check, find only, or nothing yet.
    private var shade: (kind: String, words: String)? {
        guard let root = store.current?.path, let data = FileManager.default.contents(atPath: root + "/private/state/project.json"),
              let info = (try? JSONSerialization.jsonObject(with: data)) as? JSON,
              let kind = info["shade"] as? String, let words = info["shade_words"] as? String else { return nil }
        return (kind, words)
    }

    /// The newest run summary's first paragraph under "What was done", or its first lines.
    private var lastRun: (date: String, text: String)? {
        guard let root = store.current?.path,
              let files = try? FileManager.default.contentsOfDirectory(atPath: root + "/notes") else { return nil }
        guard let newest = files.filter({ $0.contains("-run-") && $0.hasSuffix(".md") }).sorted().last,
              let text = try? String(contentsOfFile: root + "/notes/" + newest, encoding: .utf8) else { return nil }
        let lines = text.split(separator: "\n").map(String.init).filter { !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // A short excerpt, so Markdown marks are taken out rather than drawn: bold, code and list bullets.
        let body = lines.prefix(4).map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }.joined(separator: " ")
            .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\u{60}", with: "")
        // "2026-11-13-run-1430.md" reads "2026-11-13 at 14:30".
        let parts = newest.replacingOccurrences(of: ".md", with: "").components(separatedBy: "-run-")
        let time = parts.count > 1 && parts[1].count == 4 ? String(parts[1].prefix(2)) + ":" + String(parts[1].suffix(2)) : (parts.count > 1 ? parts[1] : "")
        let date = parts[0] + (time.isEmpty ? "" : " at " + time)
        return (date, String(body.prefix(520)) + (body.count > 520 ? "…" : ""))
    }

    /// A star's search, stage by stage, from its case record.
    private func skyStages(_ root: String, _ sky: SkyCase) -> [Stage] {
        func count(_ file: String) -> Int {
            (FileManager.default.contents(atPath: root + "/case/" + file).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [Any])?.count ?? 0
        }
        let observations = count("observations.json"), checks = count("checks.json"), opinions = count("opinions.json")
        let predictions = sky.predictions.count, revealed = sky.reveals.count
        let open = (sky.reasons["open"] as? [String])?.count ?? 0
        return [
            Stage(id: "terrain", icon: "tray.and.arrow.down", title: "Observations", plain: "What TESS and NEOWISE hold for the star, the later ones held back.",
                  done: observations > 0, detail: observations == 0 ? "Not yet" : "\(observations) fetched"),
            Stage(id: "screen", icon: "lock", title: "Predictions", plain: "Saved and sealed before anything held back is opened.",
                  done: predictions > 0, detail: predictions == 0 ? "Not yet" : "\(predictions) saved"),
            Stage(id: "reveal", icon: "eye", title: "Reveals", plain: "The held-back data opened, and every window measured.",
                  done: predictions > 0 && revealed == predictions, detail: predictions == 0 ? "Nothing to reveal" : "\(revealed) of \(predictions) revealed"),
            Stage(id: "check", icon: "checklist", title: "Checks", plain: "Catalogues, papers, the pixels, the quality flags and known asteroids.",
                  done: checks > 0 && open == 0, detail: checks == 0 ? "Not yet" : open == 0 ? "\(checks) done" : "\(checks) done, \(open) still open"),
            Stage(id: "second", icon: "person.2", title: "Second opinion", plain: "A different AI model looks at the find on its own.",
                  done: opinions > 0, detail: opinions == 0 ? (revealed == 0 ? "After a reveal" : "Not yet") : "\(opinions) given"),
            Stage(id: "decide", icon: "hand.point.up", title: "Your decision", plain: "You decide what the find is, with a reason.",
                  done: !sky.decisions.isEmpty, detail: (sky.decisions.last?["words"] as? String) ?? "Not yet"),
        ]
    }

    private var stages: [Stage] {
        if let root = store.current?.path, let sky = SkyCase.read(root) { return skyStages(root, sky) }
        let s = store.status, all = store.candidates
        let t = store.tally
        let decided = all.count - t.open, checked = t.checked, second = t.seconded, sourced = t.sourced
        // A shared project: its ground was fetched and looked at on the Mac it came from.
        let before = store.terrains.isEmpty ? store.screenedBefore : nil
        let finds = "\(all.count) find\(all.count == 1 ? "" : "s")"
        let none = "No finds yet"
        return [
            Stage(id: "terrain", icon: "moon.stars", title: "Bare ground", plain: "The laser scans, with the trees taken away.",
                  done: !store.terrains.isEmpty || before != nil,
                  detail: before != nil ? "Done on the other Mac" : store.terrains.isEmpty ? "Not yet"
                    : (store.areaCount > 1 ? "\(store.areaCount) areas, " : "") + "\(s.tiles) tile\(s.tiles == 1 ? "" : "s")"),
            Stage(id: "screen", icon: "square.grid.3x3", title: "A first look", plain: "The agent looks at every tile for shapes people built.",
                  done: (s.tiles > 0 && s.unscreened == 0) || before != nil,
                  detail: before.map { "\($0) tile\($0 == 1 ? "" : "s") on the other Mac, \(finds)" }
                    ?? (s.tiles == 0 ? "Waiting for the ground" : "\(s.screened) of \(s.readable) tiles, \(finds)")),
            Stage(id: "check", icon: "checklist", title: "Checks", plain: "Is each find in the ground, and is it a road or a building?",
                  done: !all.isEmpty && checked == all.count, detail: all.isEmpty ? none : "\(checked) of \(all.count) checked"),
            Stage(id: "second", icon: "person.2", title: "Second opinion", plain: "A different AI model looks at each find on its own.",
                  done: !all.isEmpty && second == all.count, detail: all.isEmpty ? none : "\(second) of \(all.count)"),
            Stage(id: "prior", icon: "magnifyingglass", title: "What is published", plain: "Books, papers and site records searched for each find.",
                  done: !all.isEmpty && sourced == all.count, detail: all.isEmpty ? none : "\(sourced) of \(all.count) searched"),
            Stage(id: "decide", icon: "hand.raised", title: "Your decisions", plain: "You decide what each find is.",
                  done: !all.isEmpty && decided == all.count - store.onMap,
                  detail: all.isEmpty ? none : "\(decided) of \(all.count - store.onMap) decided" + (store.onMap > 0 ? ", \(store.onMap) on the map" : "")),
        ]
    }

    /// The card at the top of a project: what happens next, what comes after it, and the button that does it.
    private struct Next {
        let title: String, what: String, after: String, icon: String
        let label: String
        let action: () -> Void
        /// A smaller choice beside the main button, such as doing one step alone.
        var other: (label: String, help: String, action: () -> Void)? = nil
        var coach: Tutorial.Target? = nil
    }

    @ViewBuilder private func nextButtons(_ next: Next) -> some View {
        Button(next.label, action: next.action).buttonStyle(PrimaryButton()).coach(next.coach)
        if let other = next.other {
            Button(other.label, action: other.action).buttonStyle(SecondaryButton()).help(other.help)
        }
    }

    /// A provider's refusal in one plain sentence: the part a person can act on, without codes and links.
    static func shortReason(_ text: String) -> String {
        var t = text
        if let r = t.range(of: "Provider error ") { t = String(t[r.upperBound...]) }
        if let r = t.range(of: ", url") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"^\d{3}:?\s*"#, with: "", options: .regularExpression)
        return String(t.prefix(220)).trimmingCharacters(in: .whitespaces)
    }

    /// What one step of a search does, in words a newcomer has, and what is left after it.
    static func step(_ id: String, tiles: Int, finds: Int) -> (title: String, what: String, after: String) {
        let f = "\(finds) find\(finds == 1 ? "" : "s")"
        switch id {
        case "terrain":
            return ("get the ground", "The agent downloads the open laser scans for this area and takes the trees away, leaving the bare ground.",
                    "After that it looks at the ground, checks what it marks and reports back. About 5 to 15 minutes in all.")
        case "screen":
            return ("look at \(tiles) tile\(tiles == 1 ? "" : "s")", "The ground is cut into squares called tiles. The agent looks at each one and marks any shape that looks built.",
                    "After that it checks each find and reports back. About 5 to 15 minutes in all.")
        case "check":
            return ("check \(f)", "The agent cuts a slice, straight down through the laser points, to see if each find is in the ground or only in the treetops. It also looks on open maps for roads and buildings.",
                    "After that: a second opinion, what is published, and a report. About 5 minutes in all.")
        case "second":
            return ("get a second opinion", "A different AI model looks at each find without seeing the first opinion. Two that agree are harder to fool.",
                    "After that: what is published, and a report. A few minutes.")
        case "prior":
            return ("see what is published", "The agent searches books, papers and site records for each find. Most turn out to be known already, and that is a result too.",
                    "After that: a report, and the decisions are yours. A few minutes.")
        default:
            return ("get the agent's suggestions", "The agent reads each find's record and suggests what it is, with a reason you can check.",
                    "After that the decisions are yours. A minute or two.")
        }
    }

    /// What comes next for a star's project: the whole search, the reveal, the decision, or the report.
    private func skyNext(_ sky: SkyCase, whole: ToolGuide.Workflow?) -> Next? {
        let openSky = { app.tab = .map; if app.layout == .chat { app.layout = .split } }
        if sky.predictions.isEmpty {
            guard let whole, app.chat.live.isEmpty, app.chat.goals.isEmpty else { return nil }
            return Next(title: "Start the search",
                        what: "The agent lists what TESS and NEOWISE hold for this star, fetches the later observations held back, saves what each idea predicts, then reveals them and runs the checks.",
                        after: "You get a short report, and the decision is yours. About 5 to 10 minutes.",
                        icon: whole.icon, label: whole.title, action: { app.run(whole) })
        }
        if sky.reveals.count < sky.predictions.count {
            return Next(title: "Reveal the later data",
                        what: "\(sky.predictions.count - sky.reveals.count) prediction\(sky.predictions.count - sky.reveals.count == 1 ? " is" : "s are") saved and sealed. Open the held-back observations on the Sky page and see what each window shows.",
                        after: "A prediction cannot change once its data is opened.", icon: "eye", label: "Open Sky", action: openSky)
        }
        if sky.decisions.isEmpty {
            return Next(title: "Your turn\(app.firstName.isEmpty ? "" : ", " + app.firstName): decide \(sky.target["name"] as? String ?? "the target")",
                        what: "Every prediction is revealed. The Sky page has what each window showed, the reasons for and against, and what is still open.",
                        after: "Artefact, Known object, Other star or Worth a closer look, with your reason.", icon: "hand.point.up", label: "Decide", action: openSky,
                        other: app.latestReport.map { report in ("Read the report", "The report this search ended with.", { app.reportShown = report }) })
        }
        return Next(title: "This search is finished",
                    what: "Decided: \((sky.decisions.last?["words"] as? String) ?? ""). The report says what was found, and the research record keeps the detail.",
                    after: "", icon: "checkmark.seal", label: app.latestReport == nil ? "Research record" : "Read the report",
                    action: { if let report = app.latestReport { app.reportShown = report } else { app.showNotes("record") } })
    }

    private var next: Next? {
        let all = store.candidates
        let open = all.filter { $0.status == "flagged" || $0.status == "ground_confirmed" }
        let finds = "\(open.count) find\(open.count == 1 ? "" : "s")"
        let whole = ToolGuide.workflows.first { $0.id == "full" }
        // A scored blind test is finished: it shows its score, and asks for no second opinion or decision.
        if store.isBlindTest, let root = store.current?.path,
           let data = FileManager.default.contents(atPath: root + "/private/state/score.json"),
           let score = (try? JSONSerialization.jsonObject(with: data)) as? JSON {
            let site = (score["key"] as? JSON)?["name"] as? String ?? score["site"] as? String ?? "a known site"
            return Next(title: "Blind test scored: \(score["found"] as? Int ?? 0) of \(score["known"] as? Int ?? 0) found",
                        what: "It was \(site). Each find is scored against the published features, so none waits for your decision.",
                        after: "The scorecard shows what was missed, where it was lost, and what was found that the key does not list.",
                        icon: "square.grid.3x3", label: "See the scorecard",
                        action: { if let report = app.latestReport { app.reportShown = report } else { app.showNotes("record") } },
                        other: ("Test another site", "Pick another known site to test on.", { app.testPicking = true }))
        }
        if let root = store.current?.path, let sky = SkyCase.read(root) { return skyNext(sky, whole: whole) }
        // A project someone shared: the ground was looked at on their Mac, and what is left needs no download.
        if store.terrains.isEmpty, let before = store.screenedBefore {
            return Next(title: "Pick up where it was left",
                        what: "This project was shared with you. The agent reads its research record, tells you what was done, and does what is left.",
                        after: "\(before) tile\(before == 1 ? " was" : "s were") looked at on the other Mac. Nothing needs downloading.",
                        icon: "checklist", label: "Carry on") { app.ask(ToolGuide.carryOn.prompt, title: ToolGuide.carryOn.title) }
        }
        let suggested = !open.isEmpty && open.allSatisfy { $0.likely != nil }
        let decide = Next(title: "Your turn\(app.firstName.isEmpty ? "" : ", " + app.firstName): \(store.decideWords.isEmpty ? "decide \(finds)" : store.decideWords)",
                          what: suggested ? "The agent checked each find and suggests what it is, with its reason. Look at the pictures, then agree or change it."
                                          : "Look at each find and decide what it is.",
                          after: "About \(store.decideMinutes) minute\(store.decideMinutes == 1 ? "" : "s"). Nothing is final until you decide."
                            + (store.onMap > 0 ? " \(store.onMap) find\(store.onMap == 1 ? " stays" : "s stay") on the map." : ""),
                          icon: "hand.raised", label: "Decide", action: { app.openDecide() },
                          other: store.needsYou.count > AppState.shortSession
                            ? ("The strongest \(AppState.shortSession)", "Decide only the \(AppState.shortSession) finds most checks agree on, then stop.",
                               { app.openDecide(limit: AppState.shortSession) })
                            : nil)
        // The second model refuses: asking again would fail the same way, so the card says why and offers the way out.
        if let refusal = app.refusedSecondModel, app.secondOpinionModels.isEmpty, open.contains(where: { $0.checks["second_look"] == nil }), app.chat.live.isEmpty,
           app.nextStep == nil || app.nextStep?.id == "decide" {
            return Next(title: "The second model is refused", what: "\(app.secondModelName) answered the last request with: \(Self.shortReason(refusal))",
                        after: "Choose a model from a different maker in Settings, then ask again. Or decide without a second opinion.",
                        icon: "person.2", label: "Choose another model", action: { app.settingsSection = .account; app.show(.settings) },
                        other: (decide.label, "Go to the review without a second opinion.", decide.action))
        }
        if let flow = app.nextStep {
            let unchecked = open.filter { $0.checks["section"] == nil || $0.checks["modern"] == nil }.count
            let words = Self.step(flow.id, tiles: store.status.unscreened, finds: unchecked)
            if flow.id == "second" {
                // The second opinion is asked by AstroHunter itself, of another model, so the whole search is not the way to get it.
                return Next(title: "Next: \(words.title)", what: words.what,
                            after: suggested ? "After that the decisions are yours. About a minute a find." : words.after,
                            icon: flow.icon, label: flow.title, action: { app.run(flow) },
                            other: suggested ? (decide.label, "Go to the review without a second opinion.", decide.action) : nil)
            }
            if flow.id == "decide" {
                // Only the suggestions are left, so the step itself is the main button, and going straight to the review is the other.
                return Next(title: "Next: \(words.title)", what: words.what, after: words.after, icon: flow.icon, label: flow.title,
                            action: { app.run(flow) }, other: (decide.label, "Go to the review without the agent's suggestions.", decide.action))
            }
            // In the tutorial the steps are taken one at a time. Otherwise the agent carries the search to its end,
            // and doing one step alone is the smaller choice.
            if app.tutorialStep == nil, let whole, app.state(of: whole).ready {
                let first = store.terrains.isEmpty
                return Next(title: first ? "Start the search" : "Next: \(words.title)",
                            what: first ? "The agent downloads the open laser scans for this area, takes the trees away, and looks over the bare ground for shapes people built." : words.what,
                            after: first ? "You get a short report and the finds to decide. About 5 to 15 minutes for a small area." : words.after,
                            icon: first ? whole.icon : flow.icon, label: whole.title, action: { app.run(whole) },
                            other: ("Only \(words.title)", "Do this one step and stop.", { app.run(flow) }))
            }
            return Next(title: "Next: \(words.title)", what: words.what, after: "", icon: flow.icon, label: flow.title, action: { app.run(flow) },
                        coach: flow.id == "terrain" && app.layout != .workspace ? .getTerrain : nil)
        }
        if !store.needsYou.isEmpty || !store.toAgree.isEmpty { return decide }
        guard store.status.tiles > 0, app.chat.live.isEmpty, app.chat.goals.isEmpty else { return nil }
        let widen: (label: String, help: String, action: () -> Void) =
            ("Widen the search", "Fetch the ground around this area and look at it too.", { app.ask(ToolGuide.widen, title: "Widen the search") })
        if all.isEmpty {
            return Next(title: "Nothing here looked built", what: "The agent looked at every tile and marked nothing. That is a result too: it saves the next person the same search.",
                        after: "", icon: "square.grid.3x3", label: widen.label, action: widen.action)
        }
        return Next(title: "This search is finished",
                    what: "Every find put to you is decided" + (store.onMap > 0 ? ", and \(store.onMap) find\(store.onMap == 1 ? " stays" : "s stay") on the map" : "") + ". The report says what was found, and the research record keeps the detail.",
                    after: "", icon: "sky.transit", label: app.latestReport == nil ? "Research record" : "Read the report",
                    action: { if let report = app.latestReport { app.reportShown = report } else { app.showNotes("record") } }, other: widen)
    }

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(store.current?.name ?? "").font(.system(size: 26 * Theme.scale, weight: .bold))
                    if !question.isEmpty {
                        Text(question).font(.system(size: 15 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
                    }
                    if let shade {
                        Label(shade.words, systemImage: shade.kind == "find_and_check" ? "checkmark.seal" : shade.kind == "find" ? "eye" : "exclamationmark.triangle")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(shade.kind == "find_and_check" ? Theme.green : Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                            .help("Where a site register is open, each find is checked against it. Elsewhere the open lists hold only part of what is known, so a find cannot be called unrecorded.")
                    }
                }
                .arrives()
                // A star's position is on its Sky page; the map of an area is for Dighouse's ground searches.
                if !(store.current.map { SkyCase.exists($0.path) } ?? false) { WherePanel().arrives() }
                if let next {
                    let words = HStack(alignment: .top, spacing: 14) {
                        IconTile(name: next.icon, size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(next.title).font(.system(size: 16 * Theme.scale, weight: .semibold))
                            Text(next.what).font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.86)).lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                            if !next.after.isEmpty {
                                Text(next.after).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        words
                        // Side by side under the words where there is room, one above the other in a narrow chat.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) { nextButtons(next) }.padding(.leading, 52)   // aligns under an icon
                            VStack(alignment: .leading, spacing: 8) { nextButtons(next) }
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.tan.opacity(0.08)))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.tan.opacity(0.3)))
                    .arrives(1)
                }
                if !store.candidates.isEmpty { FoundStrip().arrives(2) }
                if let root = store.current?.path, SkyCase.exists(root) { CaseTimeline(root: root).arrives(2) }
                ProjectChats().arrives(2)
                VStack(alignment: .leading, spacing: 8) {
                    Text("The search so far").font(.system(size: 14 * Theme.scale, weight: .semibold))
                    VStack(spacing: 0) {
                        ForEach(Array(stages.enumerated()), id: \.element.id) { i, stage in
                            if i > 0 { Hairline() }
                            HStack(spacing: 12) {
                                // Each stage has its own drawing; a finished one is in colour with a tick at the end of its row.
                                Glyph(name: stage.icon, size: 15 * Theme.scale).foregroundStyle(stage.done ? Theme.tan : Theme.faint)
                                    .frame(width: 30, height: 30)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(stage.done ? 0.07 : 0.03)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(stage.title).font(.system(size: 13.5 * Theme.scale, weight: .medium))
                                    Text(stage.plain).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Spacer(minLength: 8)
                                // A count rolls to its new value, and the tick lands, when a run moves a stage on.
                                Text(stage.detail).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
                                    .frame(minWidth: 70, maxWidth: 120, alignment: .trailing)
                                    .contentTransition(.numericText()).animation(Motion.ease(0.25), value: stage.detail)
                                Image(systemName: "checkmark").font(.system(size: 11 * Theme.scale, weight: .bold)).foregroundStyle(Theme.green)
                                    .opacity(stage.done ? 1 : 0).scaleEffect(stage.done ? 1 : 0.3).animation(Motion.settle, value: stage.done)
                                    .accessibilityLabel(stage.done ? "Done" : "Not done yet")
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                        }
                    }
                    .panel()
                    HStack(alignment: .center, spacing: 12) {
                        if let report = app.latestReport {
                            Button { app.reportShown = report } label: { Label("Search report", glyph: "sky.transit") }
                                .buttonStyle(SecondaryButton()).help("The short report of what the last whole search found.")
                        }
                        if store.current.map({ SkyCase.exists($0.path) }) ?? false {
                            Button { app.showRecords() } label: { Label("Case record", systemImage: "book.closed") }
                                .buttonStyle(SecondaryButton()).help("Every file fetched, each prediction and its seal, every reveal, check and decision.")
                        } else {
                            Button { app.showNotes("record") } label: { Label("Research record", systemImage: "book.closed") }
                                .buttonStyle(SecondaryButton()).help("Everything looked at, read and decided in this project.")
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 4)
                }
                if let lastRun {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("The last run, \(lastRun.date)").font(.system(size: 14 * Theme.scale, weight: .semibold))
                        Text(lastRun.text).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        Button("Read the run summaries") { app.showNotes("runs") }.buttonStyle(SecondaryButton())
                    }
                }
                if let root = store.current?.path {
                    ProjectHistory(root: root, refresh: "\(store.status.tiles)-\(store.candidates.count)-\(lastRun?.date ?? "")").id("history")
                }
                Text("Or ask the agent anything about this project, below. Type / for commands.")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            .padding(24).frame(maxWidth: 640, alignment: .leading).frame(maxWidth: .infinity)
        }
        // Publishing, from /publish or the sidebar, shows its panel under the history, so bring it into view.
        .onChange(of: app.publishing.map { "\($0.path) \($0.step)" }) { _, now in
            // After the panel has its new height.
            if now != nil { DispatchQueue.main.async { withAnimation(Motion.ease(0.3)) { reader.scrollTo("history", anchor: .bottom) } } }
        }
        .onAppear { if app.publishing != nil, app.publishing?.path == store.current?.path { reader.scrollTo("history", anchor: .bottom) } }
        }
    }
}

/// What the search found, best first: the finds waiting for a person, then the strongest of the rest, each with its
/// picture and where it stands. A press opens it in Decide, or its record once it is decided or kept on the map.
private struct FoundStrip: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        let all = store.candidates
        let needs = store.needsYou
        let waitingIDs = Set(needs.map(\.id))
        let best = store.strongest(4, first: waitingIDs)
        let decided = all.filter { !$0.waiting }.count
        let parts = ["\(needs.count) need\(needs.count == 1 ? "s" : "") you", "\(store.toAgree.count) to agree with",
                     "\(store.onMap) kept on the map", "\(decided) decided"]
            .filter { !$0.hasPrefix("0 ") }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("What was found").font(.system(size: 14 * Theme.scale, weight: .semibold))
                    Text("\(all.count) find\(all.count == 1 ? "" : "s")" + (parts.isEmpty ? "" : ": " + parts.joined(separator: ", ")) + ". The strongest first.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if !needs.isEmpty {
                    let n = min(AppState.shortSession, needs.count)
                    Button { app.openDecide(limit: AppState.shortSession) } label: {
                        Label { Text("Decide the strongest \(n)") } icon: { Glyph(name: "hand.raised", size: 12 * Theme.scale) }
                    }
                        .buttonStyle(SecondaryButton())
                        .help("The \(n) finds most checks agree on, one at a time, then stop. Ten minutes or so.")
                }
                Button { app.tab = .map; app.route = .chat; if app.layout == .chat { app.layout = .split } } label: {
                    Label("On the map", systemImage: "map")
                }
                .buttonStyle(SecondaryButton()).help("Every find on the map of the project.")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128 * Theme.scale, maximum: 190 * Theme.scale), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                ForEach(best) { c in card(c, waiting: waitingIDs.contains(c.id)) }
            }
        }
    }

    private func card(_ c: Candidate, waiting: Bool) -> some View {
        Button {
            if waiting { app.openDecide(on: c.id) } else { app.showRecords(c.id) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    Group {
                        if let image = Images.crop(c.relief, x: c.x, y: c.y, side: store.closeSide(c)) {
                            Image(nsImage: image).resizable().interpolation(.high).aspectRatio(1, contentMode: .fill)
                        } else {
                            Rectangle().fill(Theme.ink.opacity(0.06)).overlay(Glyph(name: "moon.stars", size: 18).foregroundStyle(Theme.faint))
                        }
                    }
                    .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 9))
                    Text(c.rank).font(.system(size: 11 * Theme.scale, weight: .bold, design: .rounded))
                        .foregroundStyle(.black).frame(width: 20, height: 20)
                        .background(Circle().fill(c.rank == "A" ? Theme.green : c.rank == "B" ? Theme.tan : Theme.ink.opacity(0.5)))
                        .padding(6)
                        .help(c.rank == "A" ? "The shape, the agent's eye and the second opinion all say built." : c.rank == "B" ? "Two of the three checks say built." : "One check or none says built.")
                }
                VStack(alignment: .leading, spacing: 1) {
                    // In a project of several areas, each find says which one it is in.
                    let area = store.areaCount > 1 ? store.terrains.first { g in store.tiles.first { $0.id == c.tile }?.terrain == g.id }?.area : nil
                    (Text(c.id).font(.system(size: 12.5 * Theme.scale, weight: .semibold))
                        + Text(area.map { "  \($0)" } ?? "").font(.system(size: 11.5 * Theme.scale)).foregroundColor(Theme.faint)).lineLimit(1)
                    Text(c.name).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1).help(c.name)
                    Text(waiting ? "Needs you" : c.inLayer ? "Kept on the map" : c.statusLabel)
                        .font(.system(size: 12 * Theme.scale)).foregroundStyle(waiting ? Theme.accent : Theme.dim).lineLimit(1)
                }
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(SurfaceButton())
        .accessibilityLabel("\(c.id), \(c.name), rank \(c.rank), \(waiting ? "needs you" : c.statusLabel)")
    }
}

/// A suggestion the review can make from the record itself, when the agent left none.

/// The project's folder: what each of its documents holds, with live counts, then its history in its own repository
/// (the last five changes) and publishing it.
private struct ProjectHistory: View {
    let root: String
    let refresh: String
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    /// Finds not on any published record, whose pictures would go out with the project.
    private var unpublishedFinds: Int { store.candidates.filter { !["already_published", "modern", "natural"].contains($0.status) }.count }
    @State private var changes: [(what: String, when: String)] = []
    @State private var remote = ""
    @State private var counts: [String: Int] = [:]
    @State private var recordUpdated: Date?

    private struct Doc: Identifiable {
        let name: String, what: String, detail: String
        let open: () -> Void
        var id: String { name }
    }

    private var docs: [Doc] {
        func n(_ key: String, _ one: String, _ many: String) -> String {
            let c = counts[key] ?? 0
            return c == 0 ? "none yet" : "\(c) \(c == 1 ? one : many)"
        }
        // A file written a moment ago can carry a time a little ahead of the clock; it reads "just now", never "in 0 seconds".
        let updated = recordUpdated.map { Date().timeIntervalSince($0) < 60 ? "updated just now"
            : "updated " + RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date()) } ?? "not written yet"
        let showTab = { (tab: WorkTab) in
            app.tab = tab
            app.route = .chat
            if app.layout == .chat { app.layout = .split }
        }
        if SkyCase.exists(root) {
            return [
                Doc(name: "PROJECT.md", what: "The question, and the rules the agent keeps", detail: "") { app.showNotes("method", file: "PROJECT.md") },
                Doc(name: "METHODOLOGY.md", what: "The order of work for a star. The agent follows it", detail: "") { app.showNotes("method", file: "METHODOLOGY.md") },
                Doc(name: "case/", what: "The case record: each observation, prediction, reveal, check and decision",
                    detail: n("predictions", "prediction", "predictions")) { app.showRecords() },
                Doc(name: "data/archive/", what: "The files as the archives serve them, each with its SHA-256",
                    detail: n("archive", "file", "files")) { showTab(.data) },
                Doc(name: "notes/", what: "A summary of each run, and a dated log of every step", detail: n("runs", "run", "runs")) { app.showNotes("runs") },
                // The Sources tab's count: the papers and pages read, and the catalogues the checks searched.
                Doc(name: "sources/", what: "Every paper and page read", detail: store.allSources.isEmpty ? "none yet" : counted(store.allSources.count, "source")) { showTab(.sources) },
                Doc(name: "reports/", what: "The search report, share cards and drafts only you send", detail: n("reports", "report", "reports")) {
                    if let report = app.latestReport { app.reportShown = report } else { app.showNotes("log") }
                },
            ]
        }
        return [
            Doc(name: "PROJECT.md", what: "The question, why this area, and how the folder is kept", detail: "") { app.showNotes("method", file: "PROJECT.md") },
            Doc(name: "METHODOLOGY.md", what: "How searches are done here. The agent follows it", detail: "") { app.showNotes("method", file: "METHODOLOGY.md") },
            Doc(name: "RESEARCH.md", what: "Everything looked at, read and decided, and what is left", detail: updated) { app.showNotes("record") },
            Doc(name: "candidates/", what: "A page for each find, with its pictures, checks and decision", detail: n("finds", "find", "finds")) { app.showRecords() },
            Doc(name: "notes/", what: "A summary of each run, and a dated log of every step", detail: n("runs", "run", "runs")) { app.showNotes("runs") },
            Doc(name: "sources/", what: "Every source, read or could not be opened", detail: n("sources", "source", "sources")) { app.tab = .sources; app.route = .chat; if app.layout == .chat { app.layout = .split } },
            Doc(name: "reports/", what: "The search report, and drafts only you send", detail: n("reports", "report", "reports")) {
                if let report = app.latestReport { app.reportShown = report } else { app.showNotes("log") }
            },
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The project folder").font(.system(size: 14 * Theme.scale, weight: .semibold))
            Text("Everything this project does is written here, at \(Paths.short(root)), with its own history. Anyone, person or agent, can open the folder and carry on.")
                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(docs.enumerated()), id: \.element.id) { i, doc in
                    if i > 0 { Hairline() }
                    Button(action: doc.open) {
                        // Name, what it holds and its count in a row; in a narrow chat the name sits above the rest.
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                docName(doc).frame(width: 150, alignment: .leading)
                                docWhat(doc).frame(minWidth: 160, alignment: .leading)
                                Spacer(minLength: 8)
                                docDetail(doc)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .firstTextBaseline) { docName(doc); Spacer(minLength: 8); docDetail(doc) }
                                docWhat(doc)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(RowButton())
                    .help("Open \(doc.name) in the workspace")
                }
            }
            .panel()
            if !changes.isEmpty {
                Text("History").font(.system(size: 12.5 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.dim).padding(.top, 6)
                VStack(spacing: 0) {
                    ForEach(Array(changes.enumerated()), id: \.offset) { i, change in
                        if i > 0 { Hairline() }
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(change.what).font(.system(size: 12.5 * Theme.scale)).lineLimit(2)
                            Spacer(minLength: 8)
                            Text(change.when).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                }
                .panel()
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { folderButtons }
                VStack(alignment: .leading, spacing: 8) { folderButtons }
            }
            if let step { panel(step).transition(.opacity) }
        }
        .animation(Motion.ease(0.2), value: step)
        .onChange(of: finished) { _, done in if done { Task { await load() } } }
        .task(id: root + refresh) { await load() }
    }

    private var step: AppState.PublishStep? { app.publishing?.path == root ? app.publishing?.step : nil }

    private func docName(_ doc: Doc) -> some View {
        HStack(spacing: 6) {
            Image(systemName: doc.name.hasSuffix("/") ? "folder" : "doc.text").font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
                .frame(width: 14)
            Text(doc.name).font(.system(size: 12.5 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.tan)
        }
        .fixedSize()
    }

    private func docWhat(_ doc: Doc) -> some View {
        Text(doc.what).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.85))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func docDetail(_ doc: Doc) -> some View {
        HStack(spacing: 6) {
            Text(doc.detail).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
            Image(systemName: "chevron.right").font(.system(size: 9 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
        }
        .fixedSize()
    }

    @ViewBuilder private var folderButtons: some View {
        Button { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: root) } label: { Label("Show in Finder", systemImage: "folder") }
            .buttonStyle(SecondaryButton())
        Button { Task { @MainActor in await app.beginPublish() } } label: {
            Label(remote.isEmpty ? "Publish to GitHub…" : "Push changes", systemImage: "arrow.up.circle")
        }
        .buttonStyle(SecondaryButton()).disabled(step != nil && !finished)
        .help(remote.isEmpty ? "Makes a private repository on your GitHub account, after checking that no location leaves this Mac."
                             : "Sends the new history to GitHub. private/ and data/ stay on this Mac.")
        if let web = webURL { Link("Open on GitHub", destination: web).font(.system(size: 12.5 * Theme.scale)) }
    }

    private var finished: Bool {
        switch step {
        case .done, .failed, .blocked: return true
        default: return false
        }
    }

    private var webURL: URL? {
        guard !remote.isEmpty else { return nil }
        let url = URL(string: remote.replacingOccurrences(of: "git@github.com:", with: "https://github.com/").replacingOccurrences(of: ".git", with: ""))
        return url?.scheme == "https" ? url : nil
    }

    /// Publishing, one step at a time, in place on the overview: nothing pops up over the app.
    @ViewBuilder private func panel(_ step: AppState.PublishStep) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch step {
            case .checking:
                HStack(spacing: 8) { TransitIndicator(); Text("Checking that no location would leave this Mac").foregroundStyle(Theme.dim) }
            case .working(let what):
                HStack(spacing: 8) { TransitIndicator(); Text(what).foregroundStyle(Theme.dim) }
            case .blocked(let problems):
                Label("Not published. These need fixing first, so that no location leaves this Mac:", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(problems, id: \.self) { Text("• " + $0).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
                }
                Button("Close") { app.publishing = nil }.buttonStyle(SecondaryButton())
            case .confirm(let name):
                Text("Publish privately to GitHub?").font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                Text("This makes a private repository called \(name) on your GitHub account"
                     + (name == URL(fileURLWithPath: root).lastPathComponent ? "" : " (the folder's own name is already taken there)")
                     + " and sends the project's history: the "
                     + "question, the method, the research record, the finds, notes, sources and reports. private/ and data/, which "
                     + "hold the locations and the downloads, stay on this Mac. Nobody else can see it unless you change that on GitHub.")
                    .foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                if unpublishedFinds > 0 {
                    Text("The finds' pictures and measurements go too. " + "\(unpublishedFinds) " + (unpublishedFinds == 1 ? "find is" : "finds are") + " not on any published record; keep the repository private until they are reported.")
                        .foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button("Publish privately") { Task { @MainActor in await app.confirmPublish() } }.buttonStyle(PrimaryButton())
                    Button("Cancel") { app.publishing = nil }.buttonStyle(SecondaryButton())
                }
            case .done(let what):
                Label(what, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green).fixedSize(horizontal: false, vertical: true)
                Button("Close") { app.publishing = nil }.buttonStyle(SecondaryButton())
            case .failed(let why):
                Label("Not published: " + why, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Close") { app.publishing = nil }.buttonStyle(SecondaryButton())
            }
        }
        .font(.system(size: 12.5 * Theme.scale))
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .panel(radius: 12)
    }

    private func load() async {
        let fm = FileManager.default
        func list(_ dir: String) -> [String] { (try? fm.contentsOfDirectory(atPath: root + "/" + dir)) ?? [] }
        let read = (try? String(contentsOfFile: root + "/sources/read-log.md", encoding: .utf8)) ?? ""
        counts = ["finds": list("candidates").filter { $0.hasSuffix(".md") }.count,
                  "runs": list("notes").filter { $0.contains("-run-") && $0.hasSuffix(".md") }.count,
                  // The log has a line for each find a source was logged against; count each source once, as the Sources tab does.
                  "sources": Set(read.split(separator: "\n").filter { $0.hasPrefix("- ") }.map { line -> String in
                      let parts = line.components(separatedBy: " · ")
                      return parts.count > 3 ? parts[3] : String(line)
                  }).count,
                  "reports": list("reports").filter { $0.hasSuffix(".md") }.count]
        counts["predictions"] = list("case/predictions").filter { $0.hasSuffix(".json") }.count
        counts["archive"] = list("data/archive").filter { !$0.hasPrefix(".") }.count
        recordUpdated = FileInfo.modified(root + "/RESEARCH.md")
        let log = await Shell.run("/usr/bin/git", ["-C", root, "log", "-5", "--format=%s%x1f%cr"])
        changes = log.code == 0 ? log.out.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\u{1f}", maxSplits: 1).map(String.init)
            return parts.count == 2 ? (parts[0], parts[1]) : nil
        } : []
        let origin = await Shell.run("/usr/bin/git", ["-C", root, "remote", "get-url", "origin"])
        remote = origin.code == 0 ? origin.out.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }
}



/// The project's chats: the runs that searched it and the conversations about it, each with what it is doing now.
/// A new chat starts from the message box below, inside the project.
struct ProjectChats: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var chat: ChatModel
    @State private var all = false

    var body: some View {
        let threads = chat.threads
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(threads.isEmpty ? "Chats" : "Chats · \(threads.count)").font(.system(size: 14 * Theme.scale, weight: .semibold))
                Spacer()
                Text("Type below to start another").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            if threads.isEmpty {
                Text("No chats yet. Anything you ask below becomes a chat here, and each one starts from the research record.")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array((all ? threads : Array(threads.prefix(5))).enumerated()), id: \.element.id) { i, thread in
                        if i > 0 { Hairline() }
                        Button { app.openChat(thread, in: store.current) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "bubble.left").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).frame(width: 18)
                                Text(thread.label).font(.system(size: 13 * Theme.scale)).lineLimit(1)
                                Spacer(minLength: 8)
                                if let state = state(of: thread) {
                                    if chat.live[thread.id] != nil { TransitIndicator(size: 12) }
                                    Text(state).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1)
                                }
                                Image(systemName: "chevron.right").font(.system(size: 9 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Open this chat")
                    }
                }
                .panel()
                if threads.count > 5 {
                    Button(all ? "Show fewer" : "Show all \(threads.count)") { all.toggle() }
                        .buttonStyle(.plain).font(.system(size: 12.5 * Theme.scale, weight: .medium)).foregroundStyle(Theme.tan)
                }
            }
        }
    }

    /// What a chat is doing, in a few words, or nil when it is resting.
    private func state(of thread: ChatThread) -> String? {
        if let timed = chat.timed.status(for: thread.id) {
            return timed.contains("Ends at") ? "Searching on its own · ends " + (timed.components(separatedBy: "Ends at ").last ?? "") : timed
        }
        if chat.goals.contains(thread.id) { return "Working on its goal" }
        if chat.live[thread.id] != nil { return "Working" }
        return nil
    }
}

import Combine
import UniformTypeIdentifiers
import SwiftUI

/// A star's Records tab: the case record itself, step by step, as a colleague checks it. A chain of the steps on top,
/// then each step with what it holds: the observations by sector with their SHA-256, each prediction with its seal,
/// each reveal and what it opened, the checks, the opinions, the marks and the decisions. Steps with nothing in them yet
/// wait together at the end, each saying what fills it.
struct SkyRecordsView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var record: JSON = [:]
    @State private var sky: SkyCase?
    @State private var copied = ""
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    /// The steps of a case, in the order they happen: its key in the record, its name, its drawing, and what fills it.
    private static let steps: [(key: String, title: String, icon: String, fills: String)] = [
        ("observations", "Observations", "tray.and.arrow.down", "Fetched from MAST or IRSA, the later ones held back."),
        ("predictions", "Predictions", "lock", "Saved and sealed before anything held back is opened."),
        ("reveals", "Reveals", "eye", "Reveal later data, on the Sky page, opens the held-back files and measures each window."),
        ("checks", "Checks", "checklist", "Run the checks, on the Sky page, searches the catalogues, known asteroids and papers."),
        ("opinions", "Second opinions", "person.2", "Ask a second opinion, on the Sky page, has a different model look at the same evidence."),
        ("marks", "Marks", "hand.point.up.left", "Your own marks on a light curve or a blink, made on the Sky page."),
        ("decisions", "Decisions", "hand.raised", "Your decision, with its reason, made at the end of the Sky page."),
    ]

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The case record").font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text("Everything in case/, in the order it happened. Each prediction is sealed with a SHA-256 of what it said, and each file is kept with a SHA-256 of what was downloaded, so anyone can check them.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                chain { key in withAnimation(Motion.ease(0.3)) { reader.scrollTo(key, anchor: .top) } }
                if let sky, let root = store.current?.path {
                    ProjectProgressView(root: root, sky: sky)
                    verificationSection(sky)
                }
                ForEach(Self.steps.filter { !list($0.key).isEmpty }, id: \.key) { step in
                    section(step).id(step.key)
                }
                let waiting = Self.steps.filter { list($0.key).isEmpty }
                if !waiting.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Still to come").font(.system(size: 14 * Theme.scale, weight: .semibold))
                        VStack(spacing: 0) {
                            ForEach(Array(waiting.enumerated()), id: \.element.key) { i, step in
                                if i > 0 { Hairline() }
                                HStack(alignment: .top, spacing: 12) {
                                    Glyph(name: step.icon, size: 13 * Theme.scale).foregroundStyle(Theme.faint).frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(step.title).font(.system(size: 13 * Theme.scale, weight: .medium))
                                        Text(step.fills).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10).id(step.key)
                            }
                        }
                        .panel()
                    }
                }
            }
            .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
        }
        .onAppear(perform: load)
        .onChange(of: store.current?.path) { load() }
        .onReceive(tick) { _ in load() }
    }

    // MARK: the chain of steps

    private static let short = ["observations": "Files", "predictions": "Sealed", "reveals": "Revealed", "checks": "Checks",
                                "opinions": "Opinions", "marks": "Marks", "decisions": "Decisions"]

    private func chain(_ go: @escaping (String) -> Void) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(Self.steps.enumerated()), id: \.element.key) { i, step in
                let count = list(step.key).count
                Button { go(step.key) } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            HStack(spacing: 0) {
                                Rectangle().fill(i == 0 ? Color.clear : Theme.line).frame(height: 1.5)
                                Rectangle().fill(i == Self.steps.count - 1 ? Color.clear : Theme.line).frame(height: 1.5)
                            }
                            ZStack {
                                Circle().fill(count > 0 ? Theme.tan.opacity(0.16) : Theme.bg)
                                Circle().strokeBorder(count > 0 ? Theme.tan : Theme.line, lineWidth: 1.5)
                                Glyph(name: step.icon, size: 13 * Theme.scale, weight: .medium).foregroundStyle(count > 0 ? Theme.tan : Theme.faint)
                            }
                            .frame(width: 34, height: 34)
                        }
                        Text(count > 0 ? "\(count)" : "–").font(.system(size: 15 * Theme.scale, weight: .bold).monospacedDigit())
                            .foregroundStyle(count > 0 ? Theme.text : Theme.faint)
                            .contentTransition(.numericText()).animation(Motion.ease(0.25), value: count)
                        // One word each, so a narrow pane never breaks a name in two.
                        Text(Self.short[step.key] ?? step.title).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.dim)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(count > 0 ? "Go to the \(step.title.lowercased())" : step.fills)
            }
        }
        .padding(.vertical, 14).padding(.horizontal, 6).panel()
    }

    // MARK: each step

    @ViewBuilder private func section(_ step: (key: String, title: String, icon: String, fills: String)) -> some View {
        let items = list(step.key)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Glyph(name: step.icon, size: 13 * Theme.scale).foregroundStyle(Theme.tan)
                Text("\(step.title) · \(items.count)").font(.system(size: 14 * Theme.scale, weight: .semibold))
            }
            VStack(spacing: 0) {
                switch step.key {
                case "observations":
                    ForEach(Array(observationGroups.enumerated()), id: \.offset) { i, group in
                        if i > 0 { Hairline() }
                        observationRow(group.title, group.files)
                    }
                default:
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        if i > 0 { Hairline() }
                        itemRow(step.key, item)
                    }
                }
            }
            .panel()
        }
    }

    /// The observations by sector or season: the reductions of one sector are one look at the sky.
    private var observationGroups: [(title: String, files: [JSON])] {
        var order: [String] = []
        var grouped: [String: [JSON]] = [:]
        for o in list("observations") {
            let title = (o["sector"] as? String).map { "Sector \(Int($0) ?? 0)" }
                ?? (o["season"]).map { "Season \($0)" } ?? (o["id"] as? String ?? "")
            if grouped[title] == nil { order.append(title) }
            grouped[title, default: []].append(o)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }

    private func observationRow(_ title: String, _ files: [JSON]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 13 * Theme.scale, weight: .semibold))
                Text(files.first.map(heldWords) ?? "").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                Spacer(minLength: 0)
            }
            ForEach(Array(files.enumerated()), id: \.offset) { _, o in
                let name = Text((o["reduction"] as? String) ?? (o["instrument"] as? String) ?? "").font(.system(size: 12 * Theme.scale, weight: .medium)).lineLimit(1)
                let size = Text((o["bytes"] as? Int).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "")
                    .font(.system(size: 12 * Theme.scale).monospacedDigit()).foregroundStyle(Theme.faint)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        name.frame(width: 140, alignment: .leading)
                        size.frame(width: 64, alignment: .leading)
                        digest("SHA-256", o["sha256"] as? String ?? "").fixedSize()
                        Spacer(minLength: 0)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 10) { name; size }
                        digest("SHA-256", o["sha256"] as? String ?? "").fixedSize()
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func itemRow(_ key: String, _ item: JSON) -> some View {
        switch key {
        case "predictions":
            row(item["id"] as? String ?? "", ["saved by \(item["saved_by"] as? String ?? "?")", day(item["saved"])], seal: ("Seal", item["digest"] as? String ?? ""))
        case "reveals":
            row(item["prediction"] as? String ?? "", ["revealed by \(item["revealed_by"] as? String ?? "?")", "opened " + counted((item["opened"] as? [String] ?? []).count, "file")],
                seal: ("Opened against seal", item["prediction_digest"] as? String ?? ""))
        case "checks":
            row("\(item["source"] as? String ?? "")\(item["about"].map { ", \($0)" } ?? "")", [Self.status[item["status"] as? String ?? ""] ?? "", item["words"] as? String ?? ""])
        case "opinions":
            row(item["model"] as? String ?? "", [item["agrees"] as? Bool == true ? "agrees" : "does not agree", item["summary"] as? String ?? ""])
        case "marks":
            row(item["kind"] as? String == "blink" ? BlinkView.markWords(item) : SkyLightCurve.markWords(item), [day(item["marked"])])
        default:
            let prefix = item["undone_at"] == nil ? "" : "Undone · "
            row(prefix + (item["words"] as? String ?? ""), ["by \(item["by"] as? String ?? "?")", day(item["decided"]), item["reason"] as? String ?? "", (item["evidence"] as? [String] ?? []).joined(separator: " · "), day(item["undone_at"])])
        }
    }

    private func row(_ title: String, _ words: [String], seal: (label: String, value: String)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 13 * Theme.scale, weight: .medium))
                Text(words.filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let seal, !seal.value.isEmpty { digest(seal.label, seal.value) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A SHA-256 shortened to its ends, with a button that copies the whole of it.
    private func digest(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
            Text(value.count > 20 ? value.prefix(10) + "…" + value.suffix(8) : value)
                .font(.system(size: 11 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.faint)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
                copied = value
            } label: {
                Image(systemName: copied == value ? "checkmark" : "doc.on.doc").font(.system(size: 10 * Theme.scale))
                    .foregroundStyle(copied == value ? Theme.green : Theme.faint)
            }
            .buttonStyle(.plain).help("Copy the whole SHA-256").accessibilityLabel("Copy the \(label)")
        }
    }

    private static let status = ["matched": "Matched", "no_match": "No match", "could_not_check": "Could not check"]

    private func list(_ key: String) -> [JSON] { record[key] as? [JSON] ?? [] }

    /// A saved time as a date on this Mac's calendar.
    private func day(_ value: Any?) -> String {
        guard let iso = value as? String else { return "" }
        guard let date = ISO8601DateFormatter().date(from: iso) else { return String(iso.prefix(10)) }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Whether a file was open from the start, is still held back, or was opened by a reveal, and which.
    private func heldWords(_ o: JSON) -> String {
        guard o["held_back"] as? Bool == true else { return "open from the start" }
        let id = o["id"] as? String ?? ""
        let opener = list("reveals").first { ($0["opened"] as? [String] ?? []).contains(id) }
        return opener.map { "held back, opened by the reveal of \($0["prediction"] as? String ?? "?")" } ?? "held back until a reveal"
    }

    private func load() {
        guard let root = store.current?.path else { sky = nil; return }
        sky = SkyCase.read(root)
        func json(_ path: String) -> Any? { FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        func folder(_ name: String) -> [JSON] {
            ((try? FileManager.default.contentsOfDirectory(atPath: root + "/case/" + name)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
                .compactMap { json(root + "/case/" + name + "/" + $0) as? JSON }
        }
        record = ["observations": json(root + "/case/observations.json") ?? [], "predictions": folder("predictions"), "reveals": folder("reveals"),
                  "checks": json(root + "/case/checks.json") ?? [], "opinions": json(root + "/case/opinions.json") ?? [],
                  "decisions": json(root + "/case/decisions.json") ?? [], "marks": json(root + "/case/marks.json") ?? []]
    }

    private func verificationSection(_ sky: SkyCase) -> some View {
        let counts = sky.gateCounts
        let bytes = sky.egress["total_bytes"] as? Int ?? 0
        let queries = sky.egress["queries"] as? Int ?? 0
        let cap = sky.egress["candidate_cap"] as? Int ?? 25
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Glyph(name: "checkmark.shield", size: 13 * Theme.scale).foregroundStyle(Theme.tan)
                Text("Verification gates (G1–G8)").font(.system(size: 14 * Theme.scale, weight: .semibold))
                Spacer(minLength: 8)
                Text("\(counts.passed) passed · \(counts.failed) failed · \(counts.untested) untested")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
            }
            VStack(spacing: 0) {
                ForEach(Array(sky.gates.enumerated()), id: \.element.id) { idx, g in
                    if idx > 0 { Hairline() }
                    HStack(alignment: .top, spacing: 10) {
                        Text(g.id).font(.system(size: 11.5 * Theme.scale, weight: .bold, design: .monospaced))
                            .foregroundStyle(Theme.tan).frame(width: 28, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.title).font(.system(size: 13 * Theme.scale, weight: .medium))
                            Text(g.summary).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                                .fixedSize(horizontal: false, vertical: true)
                            if !g.coverageLimit.isEmpty {
                                Text("Coverage / caveats: \(g.coverageLimit)").font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        let color: Color = g.status == "passed" ? Theme.green : g.status == "failed" ? Theme.amber : Theme.faint
                        Badge(text: g.status.capitalized, color: color)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                if !sky.excluded.isEmpty {
                    Hairline()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Left out / excluded").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.dim)
                        ForEach(Array(sky.excluded.enumerated()), id: \.offset) { _, ex in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(ex["item"] as? String ?? "Item").font(.system(size: 12 * Theme.scale, weight: .medium))
                                Text(ex["reason"] as? String ?? "").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !sky.corrections.isEmpty {
                    Hairline()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Corrections & superseded conclusions").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.dim)
                        ForEach(Array(sky.corrections.enumerated()), id: \.offset) { _, cor in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cor["what_changed"] as? String ?? "").font(.system(size: 12 * Theme.scale, weight: .medium))
                                    .fixedSize(horizontal: false, vertical: true)
                                let prev = cor["previous_claim"] as? String ?? ""
                                let next = cor["updated_claim"] as? String ?? ""
                                if !prev.isEmpty || !next.isEmpty {
                                    Text("\(prev.isEmpty ? "—" : prev) → \(next.isEmpty ? "—" : next)")
                                        .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
                }
                if queries > 0 || !sky.corrections.isEmpty || !sky.excluded.isEmpty {
                    Hairline()
                    HStack(spacing: 14) {
                        if queries > 0 {
                            Text("Egress: \(queries) quer\(queries == 1 ? "y" : "ies") (\(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))) · cap \(cap)")
                        }
                        if !sky.excluded.isEmpty { Text("\(sky.excluded.count) excluded") }
                        if !sky.corrections.isEmpty { Text("\(sky.corrections.count) correction\(sky.corrections.count == 1 ? "" : "s")") }
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                }
            }
            .panel()
        }
    }
}


/// A star's Data tab: the archive files the case measured, how much room they take and where they came from, and the
/// ways to take the case elsewhere.
struct SkyDataView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var note = ""
    @State private var draftNote = ""
    @State private var drafting = false
    @State private var followUp = false

    /// What kind of file an observation is, from its id and instrument.
    static func kind(_ o: JSON) -> (name: String, icon: String, color: Color) {
        let id = o["id"] as? String ?? ""
        let inst = (o["instrument"] as? String ?? "").uppercased()
        if o["reduction"] as? String == "Calibrated FFI" { return ("Full frame", "photo", Theme.sky) }
        if id.hasSuffix("PIXELS") { return ("Target pixels", "square.grid.3x3.fill", Theme.amber) }
        if inst.contains("ROMAN") { return ("Roman WFI", "sparkles", Theme.sky) }
        if inst.contains("DESI") { return ("DESI spectrum", "waveform", Theme.tan) }
        if inst.contains("SPHEREX") { return ("SPHEREx spectrum", "waveform", Theme.tan) }
        if inst.contains("WISE") { return ("Image", "photo", Theme.sky) }
        return ("Light curve", "waveform.path.ecg", Theme.green)
    }

    var body: some View {
        let root = store.current?.path ?? ""
        let files = ((FileManager.default.contents(atPath: root + "/case/observations.json")).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [JSON]) ?? []
        let total = files.reduce(0) { $0 + ($1["bytes"] as? Int ?? 0) }
        let here = files.filter { FileManager.default.fileExists(atPath: root + "/data/archive/" + ($0["product"] as? String ?? "-")) }.count
        let groups = Self.groups(files)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The data").font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text("The files this case measured, as MAST and IRSA serve them, in data/archive. Each one's SHA-256 is in the case record, so anyone can fetch it again and compare.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    tile("\(files.count)", "files", "doc.on.doc")
                    tile(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file), "on this Mac", "internaldrive")
                    tile("\(groups.count)", groups.count == 1 ? "sector or season" : "sectors and seasons", "calendar")
                    tile(here == files.count ? "All" : "\(here) of \(files.count)", "downloaded", here == files.count ? "checkmark.circle" : "arrow.down.circle")
                }
                if total > 0 { share(files, total: total) }
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("By sector").font(.system(size: 14 * Theme.scale, weight: .semibold))
                        Spacer()
                        Button { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: root + "/data/archive") } label: { Label("Show in Finder", systemImage: "folder") }
                            .buttonStyle(SecondaryButton())
                    }
                    VStack(spacing: 0) {
                        if groups.isEmpty {
                            Text("No archive files downloaded yet. Ask the agent to fetch observations, or start an example from Toolbox.")
                                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            ForEach(Array(groups.enumerated()), id: \.offset) { i, group in
                                if i > 0 { Hairline() }
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(group.title).font(.system(size: 13 * Theme.scale, weight: .semibold))
                                    ForEach(Array(group.files.enumerated()), id: \.offset) { _, f in fileRow(f) }
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                        }
                    }
                    .panel()
                }
                HStack(alignment: .top, spacing: 12) {
                    action(icon: "checkmark.shield", title: "Verification & local drafts",
                           text: "Generated strictly from the sealed case record under reports/. Nothing is ever sent without you.") {
                        Flow(spacing: 8) {
                            Button("Verification report") { Task { await runLocalDraft("write_verification_report", label: "Verification report") } }
                                .buttonStyle(SecondaryButton()).disabled(drafting || !app.engine.toolsReady)
                            Button("Report follow-up") { followUp = true }
                                .buttonStyle(SecondaryButton()).disabled(drafting || !app.engine.toolsReady)
                            Button("Skydex draft") { Task { await runLocalDraft("write_skydex_finding", extra: ["kind": "candidate"], label: "Skydex draft") } }
                                .buttonStyle(SecondaryButton()).disabled(drafting || !app.engine.toolsReady)
                            Button("Export findings CSV") { Task { await runLocalDraft("export_findings_table", label: "Findings table") } }
                                .buttonStyle(SecondaryButton()).disabled(drafting || !app.engine.toolsReady)
                            if store.projects.count > 1 {
                                Button("All projects CSV…") { Task { await exportAll() } }
                                    .buttonStyle(SecondaryButton()).disabled(drafting || !app.engine.toolsReady)
                            }
                        }
                        if !draftNote.isEmpty {
                            Text(draftNote).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    action(icon: "shippingbox", title: "Hand the case over",
                           text: "A zip of the case record, notes, reports and history, with the archive files, so a colleague can check every measurement offline. Nothing from private/ goes.") {
                        Button("Export project…") { Task { note = await app.exportProject() ?? "" } }.buttonStyle(PrimaryButton())
                        if let flow = ToolGuide.workflows.first(where: { $0.id == "report" }) {
                            Button("Draft clearing-house report") { app.run(flow) }.buttonStyle(SecondaryButton())
                        }
                        if !note.isEmpty { Text(note).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
            .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $followUp) { ReportFollowUp(root: root).id(root) }
    }

    private static func groups(_ files: [JSON]) -> [(title: String, files: [JSON])] {
        var order: [String] = []
        var grouped: [String: [JSON]] = [:]
        for o in files {
            let title = (o["sector"] as? String).map { "Sector \(Int($0) ?? 0)" } ?? (o["season"]).map { "Season \($0)" } ?? (o["id"] as? String ?? "")
            if grouped[title] == nil { order.append(title) }
            grouped[title, default: []].append(o)
        }
        return order.map { ($0, grouped[$0] ?? []) }
    }

    private func tile(_ value: String, _ label: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.tan).frame(height: 16)
            Text(value).font(.system(size: 20 * Theme.scale, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    /// One bar for the room the files take, split by kind of file.
    private func share(_ files: [JSON], total: Int) -> some View {
        var byKind: [String: (bytes: Int, color: Color)] = [:]
        for f in files {
            let k = Self.kind(f)
            byKind[k.name] = ((byKind[k.name]?.bytes ?? 0) + (f["bytes"] as? Int ?? 0), k.color)
        }
        let parts = byKind.sorted { $0.value.bytes > $1.value.bytes }
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(parts, id: \.key) { part in
                        RoundedRectangle(cornerRadius: 3).fill(part.value.color.opacity(0.8))
                            .frame(width: max(4, (geo.size.width - CGFloat(parts.count - 1) * 2) * CGFloat(part.value.bytes) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                ForEach(parts, id: \.key) { part in
                    HStack(spacing: 6) {
                        Circle().fill(part.value.color).frame(width: 8, height: 8)
                        Text(part.key).foregroundStyle(Theme.dim)
                        Text(ByteCountFormatter.string(fromByteCount: Int64(part.value.bytes), countStyle: .file)).foregroundStyle(Theme.faint).monospacedDigit()
                    }
                    .font(.system(size: 12 * Theme.scale))
                }
            }
        }
    }

    private func fileRow(_ f: JSON) -> some View {
        let k = Self.kind(f)
        // The pixels' reduction is written "SPOC target pixels"; the kind already says target pixels.
        let reduction = (f["reduction"] as? String).map { " · " + $0.replacingOccurrences(of: " target pixels", with: "") } ?? ""
        return HStack(spacing: 10) {
            Image(systemName: k.icon).font(.system(size: 12 * Theme.scale)).foregroundStyle(k.color).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(k.name + reduction).font(.system(size: 12.5 * Theme.scale, weight: .medium)).lineLimit(1)
                Text(f["product"] as? String ?? "").font(.system(size: 11 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.faint)
                    .lineLimit(1).truncationMode(.middle).help(f["product"] as? String ?? "")
                if let warning = f["warning"] as? String {
                    Text(warning).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.amber)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Text((f["bytes"] as? Int).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "")
                .font(.system(size: 12 * Theme.scale).monospacedDigit()).foregroundStyle(Theme.dim)
            if let url = URL(string: f["url"] as? String ?? "") {
                Link(destination: url) { Image(systemName: "arrow.up.right.square") }.foregroundStyle(Theme.accent).help("Open at the archive")
            }
        }
    }

    private func action<Buttons: View>(icon: String, title: String, text: String, @ViewBuilder buttons: () -> Buttons) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(name: icon, size: 32)
                Text(title).font(.system(size: 14 * Theme.scale, weight: .semibold))
            }
            Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            buttons()
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
    }

    private func exportAll() async {
        guard let root = store.current?.path else { return }
        let others = store.projects.map(\.path).filter { $0 != root }
        guard !others.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "astrohunter-projects.csv"
        panel.message = "One row per project in the sidebar, with target positions and gate counts."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        drafting = true
        defer { drafting = false }
        do {
            let reply = try await app.engine.callTool("export_findings_table", ["project": root, "additional_projects": others])
            guard let parsed = try JSONSerialization.jsonObject(with: Data(reply.utf8)) as? JSON,
                  let csv = parsed["contents"] as? String, let count = parsed["row_count"] as? Int else {
                throw EngineError(message: "The tools did not return a combined table.")
            }
            try csv.write(to: url, atomically: true, encoding: .utf8)
            draftNote = "Saved \(count) projects to \(url.lastPathComponent)."
        } catch {
            draftNote = "Export failed. \(error.localizedDescription)"
        }
    }

    private func runLocalDraft(_ tool: String, extra: JSON = [:], label: String) async {
        guard let root = store.current?.path else { return }
        drafting = true
        draftNote = ""
        defer { drafting = false }
        var args = extra
        args["project"] = root
        do {
            let reply = try await app.engine.callTool(tool, args)
            let parsed = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON ?? [:]
            let rel = (parsed["written"] as? String) ?? (parsed["csv"] as? String) ?? ""
            if !rel.isEmpty {
                draftNote = "\(label) saved to \(rel) (local draft only)."
                NSWorkspace.shared.selectFile(root + "/" + rel, inFileViewerRootedAtPath: root)
            } else {
                draftNote = "\(label) generated."
            }
        } catch {
            draftNote = "\(label) failed: \(error.localizedDescription)"
        }
    }
}

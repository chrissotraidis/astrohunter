import SwiftUI

/// A star's Records tab: the case record itself, step by step, as a colleague checks it. A chain of the steps on top,
/// then each step with what it holds: the observations by sector with their SHA-256, each prediction with its seal,
/// each reveal and what it opened, the checks, the opinions, the marks and the decisions. Steps with nothing in them yet
/// wait together at the end, each saying what fills it.
struct SkyRecordsView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var record: JSON = [:]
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
                        Text(step.title).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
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
                HStack(spacing: 10) {
                    Text((o["reduction"] as? String) ?? (o["instrument"] as? String) ?? "").font(.system(size: 12 * Theme.scale, weight: .medium))
                        .lineLimit(1).frame(width: 140, alignment: .leading)
                    Text((o["bytes"] as? Int).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "")
                        .font(.system(size: 12 * Theme.scale).monospacedDigit()).foregroundStyle(Theme.faint).frame(width: 64, alignment: .leading)
                    digest("SHA-256", o["sha256"] as? String ?? "")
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
            row(item["words"] as? String ?? "", ["by \(item["by"] as? String ?? "?")", day(item["decided"]), item["reason"] as? String ?? ""])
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
        guard let root = store.current?.path else { return }
        func json(_ path: String) -> Any? { FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        func folder(_ name: String) -> [JSON] {
            ((try? FileManager.default.contentsOfDirectory(atPath: root + "/case/" + name)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
                .compactMap { json(root + "/case/" + name + "/" + $0) as? JSON }
        }
        record = ["observations": json(root + "/case/observations.json") ?? [], "predictions": folder("predictions"), "reveals": folder("reveals"),
                  "checks": json(root + "/case/checks.json") ?? [], "opinions": json(root + "/case/opinions.json") ?? [],
                  "decisions": json(root + "/case/decisions.json") ?? [], "marks": json(root + "/case/marks.json") ?? []]
    }
}


/// A star's Data tab: the archive files the case measured, where they are, and the ways to take the case elsewhere.
struct SkyDataView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var note = ""

    var body: some View {
        let root = store.current?.path ?? ""
        let files = ((FileManager.default.contents(atPath: root + "/case/observations.json")).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [JSON]) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("The archive files").font(.system(size: 14 * Theme.scale, weight: .semibold))
                    Text("\(files.count) file\(files.count == 1 ? "" : "s") in data/archive, as MAST and IRSA serve them, each checked against its SHA-256 in the case record.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 0) {
                        ForEach(Array(files.enumerated()), id: \.offset) { i, f in
                            if i > 0 { Hairline() }
                            HStack(spacing: 10) {
                                Text(f["id"] as? String ?? "").font(.system(size: 13 * Theme.scale, weight: .medium))
                                Text(f["product"] as? String ?? "").font(.system(size: 11.5 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.faint)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if let url = URL(string: f["url"] as? String ?? "") {
                                    Link("Archive", destination: url).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 8)
                        }
                    }
                    .panel()
                    Button("Show in Finder") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: root + "/data/archive") }.buttonStyle(SecondaryButton())
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Report what you decided").font(.system(size: 14 * Theme.scale, weight: .semibold))
                    Text("Drafts only, for ExoFOP, the Transient Name Server or the Minor Planet Center. You read each one and send it yourself.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    if let flow = ToolGuide.workflows.first(where: { $0.id == "report" }) {
                        Button("Draft a report") { app.run(flow) }.buttonStyle(SecondaryButton())
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("The case, to hand over").font(.system(size: 14 * Theme.scale, weight: .semibold))
                    Text("A zip of the case record, notes, reports and history, with the archive files, so a colleague can check every measurement offline. Nothing from private/ goes.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    Button("Export project…") { Task { note = await app.exportProject() ?? "" } }.buttonStyle(PrimaryButton())
                    if !note.isEmpty { Text(note).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true) }
                }
            }
            .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
    }
}

import SwiftUI

/// A star's Records tab: the case record itself, step by step, as a colleague checks it. Each observation with its
/// SHA-256, each prediction with its seal, each reveal and what it opened, the checks, the opinions and the decisions.
struct SkyRecordsView: View {
    @EnvironmentObject var store: ProjectStore
    @State private var record: JSON = [:]
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The case record").font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text("Everything in case/, in the order it happened. Each prediction is sealed with a SHA-256 of what it said, and each file with a SHA-256 of what was downloaded, so anyone can check them.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                section("Observations", list("observations"), empty: "None fetched yet.") { o in
                    row(o["id"] as? String ?? "", [heldWords(o),
                                                    (o["bytes"] as? Int).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""],
                        mono: "SHA-256 " + (o["sha256"] as? String ?? ""))
                }
                section("Predictions", list("predictions"), empty: "No prediction saved yet.") { p in
                    row(p["id"] as? String ?? "", ["saved by \(p["saved_by"] as? String ?? "?")", String((p["saved"] as? String ?? "").prefix(10))],
                        mono: "Seal " + (p["digest"] as? String ?? ""))
                }
                section("Reveals", list("reveals"), empty: "Nothing revealed yet.") { r in
                    row(r["prediction"] as? String ?? "", ["revealed by \(r["revealed_by"] as? String ?? "?")", "opened " + counted((r["opened"] as? [String] ?? []).count, "file")],
                        mono: "Opened against seal " + (r["prediction_digest"] as? String ?? ""))
                }
                section("Checks", list("checks"), empty: "No checks run yet.") { c in
                    row("\(c["source"] as? String ?? "")\(c["about"].map { ", \($0)" } ?? "")", [Self.status[c["status"] as? String ?? ""] ?? "", c["words"] as? String ?? ""])
                }
                section("Second opinions", list("opinions"), empty: "No second opinion yet.") { o in
                    row(o["model"] as? String ?? "", [o["agrees"] as? Bool == true ? "agrees" : "does not agree", o["summary"] as? String ?? ""])
                }
                section("Marks", list("marks"), empty: "No marks on the light curve yet.") { m in
                    row(m["kind"] as? String == "blink" ? BlinkView.markWords(m) : SkyLightCurve.markWords(m), [String((m["marked"] as? String ?? "").prefix(10))])
                }
                section("Decisions", list("decisions"), empty: "Not decided yet.") { d in
                    row(d["words"] as? String ?? "", ["by \(d["by"] as? String ?? "?")", String((d["decided"] as? String ?? "").prefix(10)), d["reason"] as? String ?? ""])
                }
            }
            .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
        .onAppear(perform: load)
        .onChange(of: store.current?.path) { load() }
        .onReceive(tick) { _ in load() }
    }

    private static let status = ["matched": "Matched", "no_match": "No match", "could_not_check": "Could not check"]

    private func list(_ key: String) -> [JSON] { record[key] as? [JSON] ?? [] }

    /// Whether a file was open from the start, is still held back, or was opened by a reveal, and which.
    private func heldWords(_ o: JSON) -> String {
        guard o["held_back"] as? Bool == true else { return "open" }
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

    private func section(_ title: String, _ items: [JSON], empty: String, @ViewBuilder _ content: @escaping (JSON) -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(title) · \(items.count)").font(.system(size: 14 * Theme.scale, weight: .semibold))
            if items.isEmpty {
                Text(empty).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                        if i > 0 { Hairline() }
                        content(item)
                    }
                }
                .panel()
            }
        }
    }

    private func row(_ title: String, _ words: [String], mono: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title).font(.system(size: 13 * Theme.scale, weight: .medium))
                Text(words.filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !mono.isEmpty {
                Text(mono).font(.system(size: 11 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.faint).textSelection(.enabled).lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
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

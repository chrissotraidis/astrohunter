import SwiftUI

/// What the person did after drafting a report. No action here contacts a service.
struct ReportFollowUp: View {
    struct Version: Hashable, Decodable {
        let file: String
        let sha256: String
        var title: String { "\(file) · \(sha256.prefix(10))" }
    }

    struct Event: Decodable {
        let file, sha256, action, by, note, recorded: String
        let undo_reason: String?
        var version: Version { Version(file: file, sha256: sha256) }
        var title: String {
            switch action {
            case "submitted": return "Submitted separately"
            case "reply": return "Reply received"
            case "observed": return "Follow-up observation"
            default: return action
            }
        }
    }

    struct Log: Decodable {
        let reports: [Version]
        let history: [Event]
        let revision: String
        var choices: [Version] {
            var choices = reports
            for event in history where event.undo_reason == nil && !choices.contains(event.version) {
                choices.append(event.version)
            }
            return choices
        }
        func submitted(_ version: Version) -> Bool {
            history.contains { $0.version == version && $0.action == "submitted" && $0.undo_reason == nil }
        }
    }

    let root: String
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var log = Log(reports: [], history: [], revision: "")
    @State private var selected: Version?
    @State private var note = ""
    @State private var busy = false
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Report follow-up").font(.system(size: 18 * Theme.scale, weight: .semibold))
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            Text("Record events that already happened. Nothing is sent. Your name and note travel with the project.")
                .foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if let version = selected {
                Picker("Report version", selection: $selected) {
                    ForEach(log.choices, id: \.self) { item in
                        Text(item.title).tag(Optional(item))
                    }
                }
                .onChange(of: selected) { note = "" }
                if !log.reports.contains(version) {
                    Text("Earlier version. Its original file has changed or is missing.").foregroundStyle(Theme.amber)
                }
                TextField("Note, such as a reference or reply summary", text: $note)
                    .textFieldStyle(.plain).field()
                Text("Recorded by \(app.userName)").foregroundStyle(Theme.dim)
                Flow(spacing: 8) {
                    if log.submitted(version) {
                        entry("Log reply", "reply")
                    } else {
                        entry("Log past submission", "submitted")
                    }
                    if log.reports.contains(version) { entry("Log observation", "observed") }
                    if log.history.last(where: { $0.version == version && $0.undo_reason == nil })?.by == app.userName {
                        entry("Undo last entry", "undo")
                    }
                }
                .disabled(busy || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          app.userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if !busy && problem.isEmpty {
                Text("Save a local report in Data to start tracking it.").foregroundStyle(Theme.dim)
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true) }
            Hairline()
            Text("Project history").fontWeight(.semibold)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if log.history.isEmpty { Text("No follow-up recorded yet.").foregroundStyle(Theme.dim) }
                    ForEach(log.history.indices.reversed(), id: \.self) { index in
                        let event = log.history[index]
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(event.title) · \(event.by)").fontWeight(.medium)
                            if let reason = event.undo_reason {
                                Text("Undone · \(reason)").foregroundStyle(Theme.amber)
                            }
                            Text(event.note).textSelection(.enabled)
                            Text("\(event.recorded) · \(event.version.title)").font(.caption).foregroundStyle(Theme.dim)
                        }
                        Hairline()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 165)
        }
        .padding(24).frame(width: 640).background(Theme.bg).foregroundStyle(Theme.text)
        .disabled(busy)
        .task { await update("read") }
    }

    private func entry(_ title: String, _ action: String) -> some View {
        Button(title) { Task { await update(action) } }.buttonStyle(SecondaryButton())
    }

    private func update(_ action: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let reply = try await app.engine.callTool("report_follow_up", [
                "project": root, "action": action, "file": selected?.file ?? "",
                "sha256": selected?.sha256 ?? "", "by": app.userName, "note": note, "revision": log.revision
            ])
            log = try JSONDecoder().decode(Log.self, from: Data(reply.utf8))
            if selected.map(log.choices.contains) != true { selected = log.choices.first }
            note = ""
            problem = ""
        } catch { problem = error.localizedDescription }
    }
}

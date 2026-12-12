import SwiftUI
import UniformTypeIdentifiers

struct ImportMarks: View {
    @EnvironmentObject var app: AppState
    let root: String
    var prediction = ""
    let reload: () -> Void
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(busy ? "Importing…" : "Import CSV") { choose() }
                .buttonStyle(SecondaryButton()).disabled(busy || !app.engine.toolsReady || app.userName.isEmpty)
            Text(prediction.isEmpty ? "Columns: time_btjd, note (optional)" :
                    "Columns: season_index, x_px, y_px, note (optional). Count from 0 at the bottom left.")
                .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
            if !message.isEmpty {
                Text(message).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "Add marks to this case under your name. Measurements stay unchanged."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        message = ""
        Task {
            defer { busy = false }
            do {
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let data = try file.read(upToCount: 1_000_001) ?? Data()
                guard data.count <= 1_000_000, let text = String(data: data, encoding: .utf8) else {
                    message = "Choose a UTF-8 CSV file up to 1 MB."
                    return
                }
                let reply = try await app.engine.callTool("import_marks_csv", [
                    "project": root, "prediction_id": prediction, "contents": text, "by": app.userName
                ])
                guard let count = Engine.rows(reply).first?["imported"] as? Int else {
                    message = "Could not confirm the import. Check Records before trying again."
                    return
                }
                reload()
                message = "Imported " + counted(count, "mark") + "."
            } catch { message = error.localizedDescription }
        }
    }
}

struct AskAboutMark: View {
    @EnvironmentObject var app: AppState
    let mark: JSON

    static func question(_ mark: JSON) -> String? {
        let location: String
        if let time = mark["time_btjd"] as? Double {
            location = String(format: "BTJD %.5f", time)
        } else if let xy = mark["xy"] as? [Double], xy.count == 2, let index = mark["season_index"] as? Int,
                  let prediction = mark["prediction"] as? String {
            location = String(format: "x %.2f, y %.2f in season %d of ", xy[0], xy[1], index + 1) + prediction
        } else { return nil }
        return "What does the opened evidence show at my mark at " + location + "? Which other explanations fit?"
    }

    var body: some View {
        if let question = Self.question(mark) {
            Button("Ask about this mark") {
                if app.layout == .workspace { app.layout = .split }
                app.chat.draft += (app.chat.draft.isEmpty ? "" : "\n") + question
            }
            .buttonStyle(.link).help("Add a question to your chat draft")
        }
    }
}

import SwiftUI

/// The search report a whole search ends with, and the way to the star's decision.
struct ReportSheet: View {
    let file: String
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        // The file's first line is its title, which the header already shows.
        let text = ((try? String(contentsOfFile: file, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false)
            .drop { $0.hasPrefix("# ") || $0.isEmpty }.joined(separator: "\n")
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Glyph(name: "sky.transit", size: 16 * Theme.scale).foregroundStyle(Theme.tan)
                Text("Search report").font(.system(size: 17 * Theme.scale, weight: .semibold))
                Text(store.current?.name ?? "").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1)
                Spacer()
                Button { NSWorkspace.shared.selectFile(file, inFileViewerRootedAtPath: "") } label: { Image(systemName: "folder") }
                    .buttonStyle(IconButton(size: 28)).help("Show the report's file in Finder")
                Button("Done") { app.reportShown = nil }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    MarkdownText(text: text)
                }
                .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
            // A link to a file in the project opens the research record.
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == nil || url.isFileURL else { return .systemAction }
                app.reportShown = nil
                app.showNotes("record")
                return .handled
            })
            Hairline()
            VStack(alignment: .leading, spacing: 8) {
                if let root = store.current?.path, let sky = SkyCase.read(root) {
                    // A star's project: the target is the one thing to decide, on its Sky page.
                    HStack(spacing: 12) {
                        Text(sky.decisions.isEmpty ? "\(sky.target["name"] as? String ?? "The target") waits for your decision."
                             : "Decided: \((sky.decisions.last?["words"] as? String) ?? "").")
                            .font(.system(size: 13 * Theme.scale, weight: sky.decisions.isEmpty ? .medium : .regular))
                            .foregroundStyle(sky.decisions.isEmpty ? Theme.text : Theme.dim)
                        Spacer(minLength: 8)
                        if sky.decisions.isEmpty {
                            Button("Decide") {
                                app.reportShown = nil
                                app.tab = .map
                            }
                            .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                            .help("Opens the Sky page, where the target is decided.")
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(width: min(760, max(480, app.windowSize.width - 40)), height: min(740, max(400, app.windowSize.height - 40)))
        .background(Theme.bg).foregroundStyle(Theme.text)
        .closesOnOutsideClick { app.reportShown = nil }
    }
}

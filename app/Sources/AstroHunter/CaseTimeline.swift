import SwiftUI

/// A star's case as a timeline, newest first, from the project's own history: each prediction saved before its data
/// was opened, each reveal, the checks, second opinions, marks and decisions. Bookkeeping commits are left out.
struct CaseTimeline: View {
    let root: String
    @State private var events: [(when: Date, words: String)] = []
    @State private var all = false

    private nonisolated static let skipped = ["Update the research record", "Light curves around", "Search report", "Pictures of the training"]
    private static let icons: [(prefix: String, icon: String)] = [
        ("Prediction", "lock"), ("Reveal", "eye"), ("Results", "chart.xyaxis.line"), ("Checks", "checklist"), ("Second opinion", "person.2"),
        ("Mark", "pin"), ("Blink mark", "pin"), ("Decision", "hand.raised"), ("Decided", "hand.raised"), ("Fetch", "tray.and.arrow.down"),
        ("Target", "sky.transit"), ("Run summary", "text.alignleft"), ("Start", "sparkle"), ("Pictures of", "photo.stack"),
        ("Light curves around", "chart.xyaxis.line"),
    ]

    var body: some View {
        // A stack is drawn even while it is empty, so its task runs and reads the history.
        VStack(alignment: .leading, spacing: 0) {
            if !events.isEmpty { timeline }
        }
        .task(id: root) { events = await Self.read(root) }
    }

    private var timeline: some View {
            PageSection(title: "Timeline", caption: "Every step of the case, newest first, from the project's history.") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array((all ? events : Array(events.prefix(8))).enumerated()), id: \.offset) { i, event in
                        HStack(alignment: .top, spacing: 12) {
                            VStack(spacing: 0) {
                                Image(systemName: Self.icon(event.words)).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.tan)
                                    .frame(width: 26, height: 26).background(Circle().fill(Theme.tan.opacity(0.14)))
                                if i < (all ? events.count : min(events.count, 8)) - 1 {
                                    Rectangle().fill(Theme.line).frame(width: 1).frame(maxHeight: .infinity)
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.words).font(.system(size: 13 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                                Text(event.when.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                            }
                            .padding(.bottom, 12)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if events.count > 8 {
                        Button(all ? "Show fewer" : "Show all \(events.count) steps") { all.toggle() }
                            .buttonStyle(.plain).font(.system(size: 12.5 * Theme.scale, weight: .medium)).foregroundStyle(Theme.tan)
                    }
                }
                .padding(14).panel()
            }
    }

    private static func icon(_ words: String) -> String {
        icons.first { words.hasPrefix($0.prefix) }?.icon ?? "circle.fill"
    }

    /// The project's commits, newest first, as dates and subjects.
    private static func read(_ root: String) async -> [(when: Date, words: String)] {
        await Task.detached {
            let git = Process()
            git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            git.arguments = ["-C", root, "log", "--format=%cI%x09%s", "-n", "200"]
            let out = Pipe()
            git.standardOutput = out
            git.standardError = Pipe()
            guard (try? git.run()) != nil else { return [] }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            git.waitUntilExit()
            let dates = ISO8601DateFormatter()
            return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
                let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                guard parts.count == 2, let when = dates.date(from: parts[0]),
                      !skipped.contains(where: { parts[1].hasPrefix($0) }) else { return nil }
                return (when, readable(parts[1]))
            }
        }.value
    }

    /// A commit subject as a line of the timeline. Older run summaries were cut at a fixed length, sometimes mid-word;
    /// such a line ends with an ellipsis after its last whole word.
    private nonisolated static func readable(_ subject: String) -> String {
        // Older commits wrote plurals as "measurement(s)": "1 measurement", "21 measurements".
        let words = subject.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var plain = zip([""] + words, words).map { before, word in
            guard word.hasSuffix("(s)") else { return word }
            let stem = String(word.dropLast(3))
            return before == "1" ? stem : stem + "s"
        }.joined(separator: " ")
        if plain.hasPrefix("Run summary"), !plain.hasSuffix("."), !plain.hasSuffix("…") {
            plain = plain.split(separator: " ").dropLast().joined(separator: " ") + "…"
        }
        return plain
    }
}

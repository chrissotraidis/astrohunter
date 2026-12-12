import SwiftUI

/// One decision per target. A batch is always an explicit selection of reviewed matches.
struct DecisionReview: View {
    let projects: [ProjectRef]
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    struct Card: Decodable {
        struct Decision: Decodable {
            let words, by, reason: String
        }
        let name, revision, suggestion: String
        let evidence: [String]
        let predictions, revealed: Int
        let latest: Decision?
    }

    @State private var cards: [String: Card] = [:]
    @State private var selected = Set<String>()
    @State private var reason = ""
    @State private var busy = true
    @State private var note = ""
    @State private var errors: [String] = []

    private var operatorName: String { app.userName.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Review decisions").font(.system(size: 21 * Theme.scale, weight: .bold))
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("Close") { dismiss() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction).disabled(busy)
            }
            Text("Check each match before agreeing. A catalogue entry alone does not explain a dip.")
                .foregroundStyle(Theme.dim)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    section("Agree in bulk", projects.filter { cards[$0.path]?.suggestion == "known_object" })
                    section("Needs you", projects.filter { cards[$0.path]?.suggestion == "" && cards[$0.path]?.latest == nil })
                    section("Done", projects.filter { cards[$0.path]?.latest != nil })
                    ForEach(errors.indices, id: \.self) { i in Text(errors[i]).foregroundStyle(Theme.amber) }
                }
            }
            Hairline()
            if !note.isEmpty { Text(note).foregroundStyle(Theme.dim) }
            if operatorName.isEmpty {
                Text("Set your name in Settings before deciding.").foregroundStyle(Theme.amber)
            } else if cards.values.contains(where: { !$0.suggestion.isEmpty }) {
                TextField("Your reason for the selected decisions", text: $reason)
                    .textFieldStyle(.roundedBorder).disabled(busy)
                HStack {
                    Text("Known object · " + operatorName).foregroundStyle(Theme.dim)
                    Spacer()
                    Button("Agree with \(selected.count)") {
                        let chosen = projects.filter { selected.contains($0.path) }
                        Task { await apply("agree", to: chosen) }
                    }.buttonStyle(PrimaryButton())
                        .disabled(busy || selected.isEmpty || reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.text)
        .padding(24).frame(width: 660, height: 570).background(Theme.bg)
        .interactiveDismissDisabled(busy)
        .task { await apply("read", to: projects) }
    }

    @ViewBuilder private func section(_ title: String, _ group: [ProjectRef]) -> some View {
        if !group.isEmpty {
            Text("\(title) · \(group.count)").font(.system(size: 15 * Theme.scale, weight: .semibold)).padding(.top, 6)
            ForEach(group) { ref in
                if let card = cards[ref.path] {
                    HStack(alignment: .top, spacing: 12) {
                        if !card.suggestion.isEmpty {
                            Toggle("Select \(card.name)", isOn: Binding(
                                get: { selected.contains(ref.path) },
                                set: { if $0 { selected.insert(ref.path) } else { selected.remove(ref.path) } }
                            )).toggleStyle(.checkbox).labelsHidden()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(card.name).bold()
                            Text("\(ref.name) · \(card.revealed)/\(card.predictions) revealed").foregroundStyle(Theme.dim)
                            if let last = card.latest {
                                Text("\(last.words) · \(last.by)\n\(last.reason)")
                            } else if !card.evidence.isEmpty {
                                Text(card.evidence.joined(separator: "\n"))
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if let last = card.latest, last.by == operatorName && !operatorName.isEmpty {
                            Button("Undo") { Task { await apply("undo", to: [ref]) } }.buttonStyle(SecondaryButton())
                                .help("Withdraw your latest decision and keep its history")
                        }
                        Button("Open") { dismiss(); app.decide(in: ref) }.buttonStyle(SecondaryButton())
                    }.padding(12).panel().disabled(busy)
                }
            }
        }
    }

    private func apply(_ action: String, to refs: [ProjectRef]) async {
        busy = true
        defer { busy = false }
        errors = []
        let signer = operatorName, why = reason
        var saved = 0
        for ref in refs {
            if Task.isCancelled { break }
            let args: JSON = ["project": ref.path, "action": action, "by": signer, "reason": why,
                              "revision": cards[ref.path]?.revision ?? ""]
            do {
                let text = try await app.engine.callTool("review_target", args)
                cards[ref.path] = try JSONDecoder().decode(Card.self, from: Data(text.utf8))
                saved += 1
            } catch {
                cards[ref.path] = nil
                errors.append("\(ref.name) · \(error.localizedDescription) Reopen this review to refresh.")
            }
        }
        selected.removeAll()
        reason = ""
        if action == "agree" { note = "Saved \(saved) of \(refs.count) decisions." }
        if action == "undo" { note = saved == 1 ? "Decision withdrawn. History is in Records." : "" }
    }
}

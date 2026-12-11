import Combine
import SwiftUI

/// Home's picture: WISE 0855−0714 in the NEOWISE seasons of 2014, 2017, 2020 and 2024, made by AstroHunter's tools from
/// the archive's exposures. It steps through the years on its own, and the handle steps through them by hand.
struct HeroBlink: View {
    private static let years = ["2014", "2017", "2020", "2024"]
    private let frames: [NSImage] = (1...4).compactMap { Tour.image("wise0855-s\($0)") }
    @State private var index = 0.0
    @State private var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tick = Timer.publish(every: 0.9, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                if let image = frames[safe: Int(index.rounded())] {
                    Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fit)
                }
                Text(Self.years[safe: Int(index.rounded())] ?? "")
                    .font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4).background(Capsule().fill(.black.opacity(0.6))).padding(10)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            Slider(value: $index, in: 0...Double(max(frames.count - 1, 1)), step: 1) { editing in held = editing }
                .accessibilityLabel("Year")
                .accessibilityValue(Self.years[safe: Int(index.rounded())] ?? "")
        }
        .onReceive(tick) { _ in
            guard !held, !reduceMotion, frames.count > 1 else { return }
            index = (index + 1).truncatingRemainder(dividingBy: Double(frames.count))
        }
    }
}

/// A star to start with: its picture, a line about it, and one press to set up its project.
struct ExampleCard: View {
    @EnvironmentObject var app: AppState
    let id: String, title: String, text: String

    var body: some View {
        Button { Task { await app.startExample(id) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                if let image = StartingPoints.image(named: id) {
                    Color.clear.frame(maxWidth: .infinity).frame(height: 150)
                        .overlay(Image(nsImage: image).resizable().aspectRatio(contentMode: .fill))
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                Text(app.startingExample == id ? "Setting up \(title)…" : title).font(.system(size: 14 * Theme.scale, weight: .semibold))
                Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButton())
        .disabled(app.startingExample != nil)
        .help("Sets up the project with its prediction saved and the later data held back, then opens it.")
    }
}

extension AppState {
    /// Set up a worked example through the tools, then open it on its Sky page.
    func startExample(_ id: String) async {
        guard startingExample == nil else { return }
        startingExample = id
        exampleProblem = nil
        defer { startingExample = nil }
        do {
            let reply = try await engine.callTool("start_example", ["example": id])
            guard let path = (Engine.rows(reply).first)?["project"] as? String else { return }
            store.register(path: path)
            if let project = store.projects.first(where: { $0.path == path }) {
                open(project)
                tab = .map
            }
        } catch {
            exampleProblem = "The example was not set up: \(error.localizedDescription)"
        }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

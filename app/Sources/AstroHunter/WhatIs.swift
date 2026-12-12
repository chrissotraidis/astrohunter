import SwiftUI

extension AppState {
    /// Reuse the sky picker without creating a chat or a project.
    func whatIs(_ place: String) {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        startProject(from: StartingPoint(id: "lookup-" + name, search: name, quickLook: true))
    }
}

struct StarCatalogueSummary: View {
    @EnvironmentObject var app: AppState
    let tic: String
    @State private var result = "Checking ExoFOP…"

    var body: some View {
        Text(result).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .task(id: tic) {
                result = "Checking ExoFOP…"
                let response = try? await app.engine.callTool("exofop_target", ["tic": tic])
                guard !Task.isCancelled else { return }
                result = response.flatMap { Engine.rows($0).first?["detail"] as? String } ?? "Could not check ExoFOP."
            }
    }
}

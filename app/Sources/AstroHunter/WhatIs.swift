import SwiftUI

extension AppState {
    /// What is this? A quick look at a place in a general chat, with the cheap model's plain description.
    func whatIs(_ place: String) {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if store.current != nil { store.close() }
        chat.draft = ""
        Task { @MainActor in
            await chat.open(project: nil)
            ask("What is this star? Call find_target with \"\(name)\", then target_coverage for its position, and exofop_target and tess_dv_reports if it has a TIC number. Then, in a few short plain sentences: what it is and what catalogues record it as, which TESS sectors and NEOWISE seasons observed it, whether it is a known planet host, a TESS Object of Interest or an eclipsing binary, and what a project could test. Never call anything a discovery. Do not start a project.", title: "What is \(name)?")
        }
    }
}

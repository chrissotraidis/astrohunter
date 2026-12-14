import SwiftUI

/// Evaluates the 10 AstroHunter workflow stages and verification gates G1–G8 as `done`, `open`, or `failed`,
/// plus a plain-language next step, directly from a project's `case/` record (works offline).
struct ProjectProgress: Equatable {
    enum State: String, Equatable {
        case done
        case open
        case failed

        var label: String {
            switch self {
            case .done: return "Done"
            case .open: return "Open"
            case .failed: return "Failed"
            }
        }

        var icon: String {
            switch self {
            case .done: return "checkmark.circle.fill"
            case .open: return "circle"
            case .failed: return "xmark.octagon.fill"
            }
        }
    }

    struct StageItem: Identifiable, Equatable {
        let number: Int
        let id: String
        let title: String
        let state: State
        let detail: String
        let actionHint: String
    }

    struct GateItem: Identifiable, Equatable {
        let id: String
        let title: String
        let state: State
        let summary: String
    }

    let stages: [StageItem]
    let gates: [GateItem]
    let nextStepTitle: String
    let nextStepDetail: String

    var doneStagesCount: Int { stages.filter { $0.state == .done }.count }
    var failedStagesCount: Int { stages.filter { $0.state == .failed }.count }
    var doneGatesCount: Int { gates.filter { $0.state == .done }.count }
    var failedGatesCount: Int { gates.filter { $0.state == .failed }.count }

    static func evaluate(root: String, sky: SkyCase) -> ProjectProgress {
        func readArray(_ rel: String) -> [JSON] {
            (FileManager.default.contents(atPath: root + "/" + rel)
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [JSON] }) ?? []
        }
        let observations = readArray("case/observations.json")
        let checks = readArray("case/checks.json")
        let opinions = readArray("case/opinions.json")
        let reportFiles = ((try? FileManager.default.contentsOfDirectory(atPath: root + "/reports")) ?? [])
            .filter { $0.hasSuffix(".md") || $0.hasSuffix(".csv") || $0.hasSuffix(".json") }

        return evaluate(
            sky: sky,
            observationCount: observations.count,
            checks: checks,
            opinionCount: opinions.count,
            reportCount: reportFiles.count
        )
    }

    static func evaluate(
        sky: SkyCase,
        observationCount: Int,
        checks: [JSON],
        opinionCount: Int,
        reportCount: Int
    ) -> ProjectProgress {
        let gateList: [GateItem] = sky.gates.map { g in
            let st: State = g.status == "passed" ? .done : (g.status == "failed" ? .failed : .open)
            return GateItem(id: g.id, title: g.title, state: st, summary: g.summary)
        }
        let gateByID = Dictionary(uniqueKeysWithValues: gateList.map { ($0.id, $0) })

        let hasTarget = !(sky.target["name"] as? String ?? "").isEmpty
        let predCount = sky.predictions.count
        let revCount = sky.reveals.count

        // 1. Scout
        let s1: State = hasTarget ? .done : .open
        // 2. Pre-register
        let s2: State = predCount > 0 ? .done : .open
        // 3. Fetch
        let s3: State = observationCount > 0 ? .done : .open
        // 4. Detect (reveal & deterministic measurement)
        let s4: State = (predCount > 0 && revCount >= predCount) ? .done : .open

        // 5. Controls (G1–G4)
        let ctrlGates = ["G1", "G2", "G3", "G4"].compactMap { gateByID[$0] }
        let s5: State
        let s5Detail: String
        let ctrlDone = ctrlGates.filter { $0.state == .done }.count
        if let failed = ctrlGates.first(where: { $0.state == .failed }) {
            s5 = .failed
            s5Detail = "\(failed.id) failed: \(failed.summary)"
        } else if ctrlDone == ctrlGates.count && ctrlDone > 0 {
            s5 = .done
            s5Detail = "\(ctrlDone) of 4 control gates passed"
        } else {
            s5 = .open
            s5Detail = "\(ctrlDone) of 4 control gates passed"
        }

        // 6. Clear (G5 catalogues & G7 prior art)
        let g5 = gateByID["G5"]
        let g7 = gateByID["G7"]
        let catChecks = checks.filter { ["simbad", "vsx", "tess_eb", "toi", "tess_eb_ijspeert", "ned", "skydex"].contains($0["check"] as? String ?? "") }
        let s6: State
        let s6Detail: String
        if g5?.state == .failed || g7?.state == .failed {
            s6 = .failed
            s6Detail = g5?.state == .failed ? "Known object / catalogue match (G5 failed)" : "Prior art overlap found (G7 failed)"
        } else if g5?.state == .done || (catChecks.count >= 2 && catChecks.allSatisfy { ($0["status"] as? String) != "could_not_check" }) {
            s6 = .done
            if catChecks.isEmpty {
                s6Detail = g7?.state == .done ? "G5 & G7 gates passed" : "G5 catalogue gate passed"
            } else {
                s6Detail = "\(catChecks.count) catalogue / prior-art check\(catChecks.count == 1 ? "" : "s") recorded"
            }
        } else {
            s6 = .open
            s6Detail = catChecks.isEmpty ? "Run catalogue and prior-art sweep" : "\(catChecks.count) check(s); some still open"
        }

        // 7. Pixel (G6)
        let g6 = gateByID["G6"]
        let pixChecks = checks.filter { ["pixels", "skybot"].contains($0["check"] as? String ?? "") }
        let s7: State
        let s7Detail: String
        if g6?.state == .failed {
            s7 = .failed
            s7Detail = g6?.summary ?? "Pixel check failed"
        } else if g6?.state == .done || pixChecks.contains(where: { ($0["status"] as? String) == "matched" }) {
            s7 = .done
            s7Detail = "Pixel / centroid evidence recorded"
        } else {
            s7 = .open
            s7Detail = "Inspect target pixels around each revealed window"
        }

        // 8. Adversary (independent second opinion)
        let s8: State = opinionCount > 0 ? .done : .open
        let s8Detail = opinionCount > 0 ? "\(opinionCount) second opinion\(opinionCount == 1 ? "" : "s") recorded" : "Ask a different model for a second opinion"

        // 9. Package (G8 / local verification report)
        let g8 = gateByID["G8"]
        let s9: State
        let s9Detail: String
        if g8?.state == .failed {
            s9 = .failed
            s9Detail = g8?.summary ?? "Verification package failed"
        } else if g8?.state == .done || reportCount > 0 {
            s9 = .done
            s9Detail = reportCount > 0 ? "\(reportCount) report file\(reportCount == 1 ? "" : "s") written locally" : "G8 passed"
        } else {
            s9 = .open
            s9Detail = "Write local verification report from case record"
        }

        // 10. Human gate
        let s10: State = !sky.decisions.isEmpty ? .done : .open
        let s10Detail = (sky.decisions.last?["words"] as? String) ?? "A person records the final decision"

        let stages: [StageItem] = [
            StageItem(number: 1, id: "scout", title: "Scout", state: s1, detail: hasTarget ? (sky.target["name"] as? String ?? "Target set") : "Pick target & check what's known", actionHint: "Set the target and run a read-only 'what is already known' check."),
            StageItem(number: 2, id: "preregister", title: "Pre-register", state: s2, detail: predCount > 0 ? "\(predCount) sealed prediction\(predCount == 1 ? "" : "s")" : "No sealed prediction yet", actionHint: "Save and seal a prediction before opening held-back sectors."),
            StageItem(number: 3, id: "fetch", title: "Fetch", state: s3, detail: observationCount > 0 ? "\(observationCount) archived observation\(observationCount == 1 ? "" : "s")" : "No observations fetched yet", actionHint: "Fetch later TESS or NEOWISE observations with held_back set."),
            StageItem(number: 4, id: "detect", title: "Detect", state: s4, detail: predCount == 0 ? "Waiting on prediction" : "\(revCount) of \(predCount) revealed", actionHint: "Press Reveal later data on the Sky page to measure predicted windows in code."),
            StageItem(number: 5, id: "controls", title: "Controls", state: s5, detail: s5Detail, actionHint: "Run calibration lock (G1) and transit null / injection controls (G3–G4)."),
            StageItem(number: 6, id: "clear", title: "Clear", state: s6, detail: s6Detail, actionHint: "Run paired-control catalogue checks (G5) and prior-art sweep (G7)."),
            StageItem(number: 7, id: "pixel", title: "Pixel", state: s7, detail: s7Detail, actionHint: "Inspect target pixel difference images around each revealed dip (G6)."),
            StageItem(number: 8, id: "adversary", title: "Adversary", state: s8, detail: s8Detail, actionHint: "Ask a second model from a different family for an independent opinion."),
            StageItem(number: 9, id: "package", title: "Package", state: s9, detail: s9Detail, actionHint: "Generate the local verification report under Data → Verification report (G8)."),
            StageItem(number: 10, id: "human", title: "Human gate", state: s10, detail: s10Detail, actionHint: "Review the balance of evidence on Sky and record your signed decision."),
        ]

        let nextStage = stages.first(where: { $0.state == .failed }) ?? stages.first(where: { $0.state == .open })
        let nextTitle: String
        let nextDetail: String
        if let nextStage {
            nextTitle = nextStage.state == .failed
                ? "Address failed stage \(nextStage.number): \(nextStage.title)"
                : "Next step (Stage \(nextStage.number) of 10): \(nextStage.title)"
            nextDetail = nextStage.state == .failed ? nextStage.detail : nextStage.actionHint
        } else {
            nextTitle = "All 10 stages complete"
            nextDetail = "Every workflow stage is recorded and decided locally. Nothing is sent externally unless you choose to."
        }

        return ProjectProgress(stages: stages, gates: gateList, nextStepTitle: nextTitle, nextStepDetail: nextDetail)
    }
}

/// Visual progress checklist for a project: all 10 workflow stages, gates G1–G8 as Done / Open / Failed, and the next step.
struct ProjectProgressView: View {
    let root: String
    let sky: SkyCase

    private func color(for state: ProjectProgress.State) -> Color {
        switch state {
        case .done: return Theme.green
        case .open: return Theme.faint
        case .failed: return Theme.amber
        }
    }

    var body: some View {
        let progress = ProjectProgress.evaluate(root: root, sky: sky)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Workflow progress").font(.system(size: 14 * Theme.scale, weight: .semibold))
                Spacer()
                Text("\(progress.doneStagesCount)/10 stages · \(progress.doneGatesCount)/8 gates done"
                     + (progress.failedGatesCount > 0 ? " · \(progress.failedGatesCount) failed" : ""))
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(progress.failedGatesCount > 0 ? Theme.amber : Theme.dim)
            }

            // Highlighted next step
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: progress.failedStagesCount > 0 ? "exclamationmark.triangle.fill" : "arrow.right.circle.fill")
                    .font(.system(size: 14 * Theme.scale))
                    .foregroundStyle(progress.failedStagesCount > 0 ? Theme.amber : Theme.tan)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.nextStepTitle).font(.system(size: 13 * Theme.scale, weight: .semibold))
                    Text(progress.nextStepDetail).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))

            // 10 workflow stages in two clean columns
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)], spacing: 8) {
                ForEach(progress.stages) { stage in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: stage.state.icon)
                            .font(.system(size: 12 * Theme.scale))
                            .foregroundStyle(color(for: stage.state))
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("\(stage.number). \(stage.title)")
                                    .font(.system(size: 12.5 * Theme.scale, weight: .semibold))
                                Text(stage.state.label)
                                    .font(.system(size: 10.5 * Theme.scale, weight: .medium))
                                    .foregroundStyle(color(for: stage.state))
                            }
                            Text(stage.detail)
                                .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            Hairline()

            // Gates G1–G8 compact strip
            VStack(alignment: .leading, spacing: 6) {
                Text("Gates G1–G8").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.dim)
                Flow(spacing: 6) {
                    ForEach(progress.gates) { gate in
                        HStack(spacing: 4) {
                            Image(systemName: gate.state.icon).font(.system(size: 10 * Theme.scale))
                            Text("\(gate.id) \(gate.state.label)").font(.system(size: 11 * Theme.scale, weight: .medium))
                        }
                        .foregroundStyle(color(for: gate.state))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Capsule().fill(color(for: gate.state).opacity(0.12)))
                        .help("\(gate.id) \(gate.title): \(gate.summary)")
                        .accessibilityLabel("\(gate.id) \(gate.title), \(gate.state.label): \(gate.summary)")
                    }
                }
            }
        }
        .padding(14).panel()
    }
}

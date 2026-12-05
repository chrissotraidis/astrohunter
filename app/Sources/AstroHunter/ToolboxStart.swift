import AppKit
import SwiftUI

/// The Toolbox's first part, for someone new: five steps from training the eye to a search of their own, each with a
/// picture, how long it takes and one press to do it, ticked off as they are done. Then what happens to a find, and
/// where else people look at the same data.
struct StartHereTab: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var practiced = false
    @State private var scored = false

    private struct Step: Identifiable {
        let id: String, title: String, text: String, time: String, picture: String, action: String
        let done: Bool
        let run: () -> Void
    }

    private var steps: [Step] {
        [
            Step(id: "practice", title: "Train your eye", text: "Five windows of a real TESS light curve. Some have a dip added. Say what you see, then see what was there.",
                 time: "5 minutes", picture: "data-tess", action: "Practice spotting dips", done: practiced) { app.practicing = true },
            Step(id: "dips", title: "Follow a real case", text: "TIC 1504460 dipped twice, 733 days apart. Its prediction is saved and the later sectors held back. Reveal them, look at the pixels, run the checks and decide.",
                 time: "10 minutes", picture: "start:tic-1504460", action: "Open TIC 1504460", done: decided("tic-1504460")) { Task { await app.startExample("tic-1504460") } },
            Step(id: "mover", title: "Catch something that moves", text: "WISE 0855−0714, a cold brown dwarf, crosses ten years of NEOWISE images. Three seasons predict where it is in the fourth.",
                 time: "5 minutes", picture: "wise0855-s1", action: "Open WISE 0855−0714", done: decided("wise-0855")) { Task { await app.startExample("wise-0855") } },
            Step(id: "blind", title: "See how the screen is scored", text: "Twelve cases whose answers are known. Judge the ones the screen would send you, then see what it found, missed and was fooled by.",
                 time: "5 minutes", picture: "data-cds", action: "Test it blind", done: scored) { app.testPicking = true },
            Step(id: "own", title: "Search on your own", text: "Name a star or click one on the sky, or let the agent pick stars with public data and little on record.",
                 time: "As long as you like", picture: "", action: "Pick a star", done: ownProjects > 0) { app.startProject() },
        ]
    }

    /// Projects that are not one of the worked examples.
    private var ownProjects: Int {
        store.projects.filter { !["tic-1504460", "wise-0855"].contains(URL(fileURLWithPath: $0.path).lastPathComponent) && !store.blindTests.contains($0.path) }.count
    }

    var body: some View {
        let all = steps
        let done = all.filter(\.done).count
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Your first search, in five steps").font(.system(size: 17 * Theme.scale, weight: .semibold))
                        Text("No astronomy needed. Each step uses real telescope data and takes a few minutes.")
                            .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    Text("\(done) of \(all.count) done").font(.system(size: 12.5 * Theme.scale, weight: .medium).monospacedDigit())
                        .foregroundStyle(done == all.count ? Theme.green : Theme.dim)
                }
                // How far along: one bar per step.
                HStack(spacing: 4) {
                    ForEach(all) { step in
                        Capsule().fill(step.done ? Theme.tan : Theme.line).frame(height: 4)
                    }
                }
                .animation(Motion.ease(0.3), value: done)
            }
            VStack(spacing: 10) {
                ForEach(Array(all.enumerated()), id: \.element.id) { index, step in
                    card(step, number: index + 1, next: !step.done && all.prefix(index).allSatisfy(\.done))
                }
            }
            afterAFind
            elsewhere
        }
        .task { refresh() }
        .onChange(of: app.practicing) { refresh() }
        .onChange(of: app.testPicking) { refresh() }
    }

    private func card(_ step: Step, number: Int, next: Bool) -> some View {
        HStack(alignment: .center, spacing: 16) {
            ZStack(alignment: .topLeading) {
                picture(step.picture).frame(width: 150, height: 96).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("\(number)").font(.system(size: 13 * Theme.scale, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 24, height: 24).background(Circle().fill(step.done ? Theme.green : Theme.tan)).padding(6)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(step.title).font(.system(size: 15 * Theme.scale, weight: .semibold))
                    if step.done { Badge(text: "Done", color: Theme.green) } else if next { Badge(text: "Next", color: Theme.tan) }
                }
                Text(step.text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Label(step.time, systemImage: "clock").font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if next {
                Button(step.action, action: step.run).buttonStyle(PrimaryButton())
            } else {
                Button(step.action, action: step.run).buttonStyle(SecondaryButton())
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).surface()
        .overlay { if next { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.tan.opacity(0.55)) } }
        .disabled(app.startingExample != nil)
    }

    @ViewBuilder private func picture(_ name: String) -> some View {
        let image = name.hasPrefix("start:") ? StartingPoints.image(named: String(name.dropFirst(6))) : name.isEmpty ? nil : Tour.image(name)
        if let image {
            Color.clear.overlay(Image(nsImage: image).resizable().aspectRatio(contentMode: .fill))
        } else {
            ZStack {
                LinearGradient(colors: [Theme.sky.opacity(0.35), Theme.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                Glyph(name: "sky.transit", size: 30 * Theme.scale).foregroundStyle(Theme.tan)
            }
        }
    }

    // MARK: what happens next, and where else to look

    private var afterAFind: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("When you find something").font(.system(size: 17 * Theme.scale, weight: .semibold))
                Text("You decide every find, with your reason. A find you call worth a closer look gets a draft report for the people who follow it up. You read it and send it yourself.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 10) {
                destination("A dip in a TESS star", "ExoFOP", "Where TESS candidates are followed up by observers with telescopes and spectrographs.", "https://exofop.ipac.caltech.edu/tess/")
                destination("A new transient", "Transient Name Server", "The official list of new supernovae and other sudden brightenings.", "https://www.wis-tns.org/")
                destination("Something that moves", "Minor Planet Center", "Where positions of asteroids, comets and other moving objects are reported.", "https://minorplanetcenter.net/")
            }
        }
    }

    private func destination(_ what: String, _ name: String, _ text: String, _ url: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(what).font(.system(size: 11.5 * Theme.scale, weight: .medium)).foregroundStyle(Theme.faint)
            Text(name).font(.system(size: 14 * Theme.scale, weight: .semibold))
            Text(text).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let link = URL(string: url) { Link("Open", destination: link).font(.system(size: 12.5 * Theme.scale, weight: .medium)).foregroundStyle(Theme.accent) }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
    }

    private var elsewhere: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Others looking at the same sky").font(.system(size: 14 * Theme.scale, weight: .semibold))
            VStack(spacing: 0) {
                link("Planet Hunters TESS", "Volunteers looking for transits in TESS light curves, on Zooniverse.", "https://www.zooniverse.org/projects/nora-dot-eisner/planet-hunters-tess")
                Hairline()
                link("Backyard Worlds: Planet 9", "Volunteers looking for brown dwarfs and other movers in WISE images, on Zooniverse.", "https://www.zooniverse.org/projects/marckuchner/backyard-worlds-planet-9")
                Hairline()
                link("The TESS mission", "What TESS observes, and when, from MIT.", "https://tess.mit.edu/")
            }
            .panel()
        }
    }

    private func link(_ title: String, _ text: String, _ url: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.system(size: 13 * Theme.scale, weight: .medium))
            Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let link = URL(string: url) {
                Link(destination: link) { Image(systemName: "arrow.up.right.square") }.foregroundStyle(Theme.accent).help(url)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    // MARK: what is done

    /// Whether a worked example has a decision on record.
    private func decided(_ example: String) -> Bool {
        guard let ref = store.projects.first(where: { URL(fileURLWithPath: $0.path).lastPathComponent == example }),
              let data = FileManager.default.contents(atPath: ref.path + "/case/decisions.json"),
              let list = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return false }
        return !list.isEmpty
    }

    private func refresh() {
        let history = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/astrohunter/practice/history.json").path
        practiced = (FileManager.default.contents(atPath: history).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [Any] })?.isEmpty == false
        let runs = (try? FileManager.default.contentsOfDirectory(atPath: Paths.projectsHome.path + "/scorecards")) ?? []
        scored = runs.contains { $0.hasSuffix(".json") && $0 != "baseline.json" }
    }
}

/// Every tool the agent has, by the stage of a search it belongs to, with a filter. The names are the ones the agent
/// calls, for anyone who drives the tools from another harness.
struct ToolsTab: View {
    @State private var query = ""

    var body: some View {
        let words = query.lowercased().split(separator: " ").map(String.init)
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Text("\(ToolGuide.toolCount) tools the agent uses, by stage. Any harness that speaks the Model Context Protocol can use them too, with `uv run astrohunter-tools` from the checkout.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.faint)
                    TextField("Filter tools", text: $query).textFieldStyle(.plain).frame(width: 160)
                }
                .font(.system(size: 13 * Theme.scale)).padding(.horizontal, 10).frame(height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(0.06)))
            }
            ForEach(Array(ToolGuide.packs.enumerated()), id: \.offset) { index, pack in
                let tools = pack.tools.filter { tool in
                    words.allSatisfy { (tool.title + " " + tool.does + " " + tool.name).lowercased().contains($0) }
                }
                if !tools.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            IconTile(name: pack.icon, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(index + 1). \(pack.title)").font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                                Text(pack.summary).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .top), GridItem(.flexible(), spacing: 8, alignment: .top)], spacing: 8) {
                            ForEach(tools) { tool in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tool.title).font(.system(size: 13 * Theme.scale, weight: .medium))
                                    Text(tool.does).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                                    Text(tool.name).font(.system(size: 11 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.faint).textSelection(.enabled)
                                }
                                .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
                            }
                        }
                    }
                }
            }
        }
    }
}


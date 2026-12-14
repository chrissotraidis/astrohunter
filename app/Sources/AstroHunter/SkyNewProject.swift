import SwiftUI

/// New project, for the sky: find a star, a catalogue number or a position, see which surveys cover it, and make its
/// project. The map beside the form is the whole sky, with your projects' targets on it; a click picks a position.
struct NewSkyProjectView: View {
    let point: StartingPoint
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    @State private var query = ""
    @State private var name = ""
    @State private var question = ""
    @State private var found: JSON?
    /// What was typed when the target was found, sent again to make the project, so it keeps the name it was found by.
    @State private var lookedUp = ""
    /// The name and question last filled in for a found target, replaced by the next find unless the person edited them.
    @State private var filledName = ""
    @State private var filledQuestion = ""
    /// How far around the target SIMBAD and the variable star index are searched, in arcseconds.
    @State private var radius = 10.0
    @State private var inGitHub = false
    @State private var looking = false
    @State private var lookupID = UUID()
    @State private var making = false
    @State private var problem: String?
    @State private var others: [SkyMap.Dot] = []
    /// Telescope images that zoom, or the whole-sky map of where TESS has looked.
    @State private var images = true
    @State private var hosts: [SkyMap.Dot] = []

    var body: some View {
        GeometryReader { geo in
            if geo.size.width >= 820 {
                HStack(spacing: 0) {
                    ScrollView { form.padding(24) }.frame(width: 400)
                    Hairline(vertical: true)
                    sky.padding(24)
                }
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        sky.frame(height: 300).padding(16)
                        form.padding(20)
                    }
                }
            }
        }
        .background(Theme.bg)
        .task {
            others = Self.targets(of: store.projects)
            if let text = try? await app.engine.callTool("planet_hosts", [:]),
               let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON {
                hosts = (got["hosts"] as? [JSON] ?? []).compactMap { h in
                    guard let ra = h["ra"] as? Double, let dec = h["dec"] as? Double else { return nil }
                    return SkyMap.Dot(name: h["name"] as? String ?? "", ra: ra, dec: dec)
                }
            }
        }
        .task {
            if let typed = point.search, !typed.isEmpty { query = typed; await look() }
        }
    }

    // MARK: the form

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text(point.quickLook ? "What is this star?" : "New project").font(.system(size: 22 * Theme.scale, weight: .bold))
                Text(point.quickLook ? "Check the sky and survey coverage without opening later observations." : "A project is one star or field, with its observations, predictions and decisions in a folder of its own.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            labeled("Star, catalogue number or position") {
                HStack(spacing: 8) {
                    TextField("TIC 1504460, WASP-126 or 131.9658 -23.9895", text: $query)
                        .field().onSubmit { Task { await look() } }
                    Button(looking ? "Looking…" : "Find") { Task { await look() } }
                        .buttonStyle(SecondaryButton()).disabled(looking || query.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if looking { TransitIndicator() }
                Text("Positions are RA and Dec in degrees, or as 08h47m51.8s −23d59m22s. Click the sky map to pick one.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                if found == nil && !looking {
                    // Targets worth a first look, each a different kind of search.
                    Flow(spacing: 6) {
                        Text("Try").font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(Theme.faint).frame(height: 26)
                        // The name shown, what to look up (SIMBAD knows WISE 0855−0714 only by its full designation), and a line about it.
                        ForEach([("TIC 1504460", "TIC 1504460", "two dips, an orbit unknown"), ("WASP-126", "WASP-126", "a known planet"),
                                 ("WISE 0855−0714", "WISE J085510.83-071442.5", "a brown dwarf that moves"),
                                 ("Barnard's Star", "Barnard's Star", "the fastest star on the sky")], id: \.0) { name, lookup, what in
                            Button { query = lookup; Task { await look() } } label: {
                                Text(name).font(.system(size: 12 * Theme.scale, weight: .medium))
                                    .padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Theme.ink.opacity(0.06)))
                                    .overlay(Capsule().strokeBorder(Theme.line))
                            }
                            .buttonStyle(.plain).help("\(name): \(what)")
                        }
                    }
                }
            }
            if let found { result(found) }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if point.quickLook {
                if let target = found?["target"] as? JSON, let tic = (target["ids"] as? JSON)?["TIC"] as? String {
                    StarCatalogueSummary(tic: tic)
                }
                HStack {
                    Button("Done") { app.goHome() }.buttonStyle(SecondaryButton())
                    Spacer()
                    Button("Start a project") { app.startProject(at: lookedUp) }
                        .buttonStyle(PrimaryButton()).disabled(!currentResult)
                }
            } else {
                projectFields
            }
        }
        .font(.system(size: 13 * Theme.scale))
    }

    private var currentResult: Bool {
        !looking && found != nil && query.trimmingCharacters(in: .whitespacesAndNewlines) == lookedUp
    }

    private var projectFields: some View {
        VStack(alignment: .leading, spacing: 20) {
            labeled("Name") { TextField("Project name", text: $name).field() }
            labeled("Question") {
                TextField("What do you want to find out?", text: $question, axis: .vertical).lineLimit(2...4).field()
            }
            labeled("Catalogue search") {
                HStack(spacing: 8) {
                    Text("Radius").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    ForEach([10.0, 30, 60, 120], id: \.self) { arcsec in
                        choice(arcsec < 60 ? "\(Int(arcsec))″" : "\(Int(arcsec / 60))′", selected: radius == arcsec) { radius = arcsec }
                    }
                }
                Text("SIMBAD and the variable star index are searched this far around the target when it is checked.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            }
            labeled("Folder") {
                HStack(spacing: 6) {
                    choice(Paths.short(Paths.projectsHome.path), selected: !inGitHub, bordered: true) { inGitHub = false }
                    choice("Work out of my GitHub folder", selected: inGitHub, bordered: true) { inGitHub = true }
                        .disabled(Paths.githubProblem != nil)
                        .help(Paths.githubProblem ?? "Makes the project in \(Paths.short(Paths.githubHome.path)), for people who keep their work there.")
                }
                Text("Makes \(Paths.short(folder)), its own folder with its own history.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button("Cancel") { app.goHome() }.buttonStyle(SecondaryButton())
                Spacer()
                if making { TransitIndicator() }
                Button("Create project") { Task { await make() } }
                    .buttonStyle(PrimaryButton()).disabled(making || !currentResult || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Makes the project with its target saved in the case record.")
            }
            if found == nil {
                Text("Find a star or position first.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .font(.system(size: 13 * Theme.scale))
    }

    /// Where the project will be made, from its name and the folder choice, as Dighouse's New project names it.
    private var folder: String { AppState.folder(for: name.trimmingCharacters(in: .whitespaces), inGitHub: inGitHub) }

    private func labeled(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 12.5 * Theme.scale, weight: .semibold))
            content()
        }
    }

    private func choice(_ title: String, selected: Bool, bordered: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12 * Theme.scale))
                .foregroundStyle(selected ? Theme.text : Theme.dim)
                .padding(.horizontal, 10).frame(height: bordered ? 26 : 24)
                .background(Capsule().fill(selected ? Theme.ink.opacity(0.12) : .clear))
                .overlay(Capsule().strokeBorder(bordered ? Theme.line : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func result(_ f: JSON) -> some View {
        let t = f["target"] as? JSON ?? [:]
        let tess = f["tess"] as? JSON ?? [:], wise = f["neowise"] as? JSON ?? [:]
        let sectors = (tess["sectors"] as? [Int]) ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Text(t["name"] as? String ?? "").font(.system(size: 15 * Theme.scale, weight: .semibold))
            Text(String(format: "RA %.5f° · Dec %+.5f° · ICRS, J2000", t["ra_deg"] as? Double ?? 0, t["dec_deg"] as? Double ?? 0)
                .replacingOccurrences(of: "-", with: "−"))
                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).textSelection(.enabled)
            coverageRow("TESS", status: tess["status"] as? String ?? "",
                        words: sectors.isEmpty ? (tess["detail"] as? String ?? "") : "Observed in \(sectors.count) sector\(sectors.count == 1 ? "" : "s"): " + sectors.map(String.init).joined(separator: ", "))
            coverageRow("NEOWISE", status: wise["status"] as? String ?? "",
                        words: (wise["exposures"] as? Int ?? 0) > 0 ? "\(wise["exposures"] as? Int ?? 0) W2 exposures in \(wise["seasons"] as? Int ?? 0) seasons" : (wise["detail"] as? String ?? ""))
            if let dips = f["published_two_dips"] as? JSON, let times = dips["dips_btjd"] as? [Double], times.count == 2 {
                Label(String(format: "Published two-dip star: dips at BTJD %.3f and %.3f (Hawthorn et al. 2024)", times[0], times[1]), systemImage: "book")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                if let worth = dips["reveal_worth"] as? String, !worth.isEmpty {
                    Text(worth).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.tan).fixedSize(horizontal: false, vertical: true)
                }
                if let contrib = dips["what_youd_contribute"] as? String, !contrib.isEmpty {
                    Text(contrib).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.sky).fixedSize(horizontal: false, vertical: true)
                }
                if let tic = (t["ids"] as? [String: String])?["TIC"], !tic.isEmpty {
                    DipPreviewStrip(tic: tic)
                }
            }
            if let ra = t["ra_deg"] as? Double, let dec = t["dec_deg"] as? Double {
                NearbyStarsSkyView(query: t["name"] as? String ?? "", ra: ra, dec: dec, compact: true)
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    /// One survey's answer, with a word and an icon: covered, never looked here, looked but nothing usable, or did not answer.
    private func coverageRow(_ survey: String, status: String, words: String) -> some View {
        let icon = ["found": "checkmark.circle.fill", "off_coverage": "xmark.circle", "empty": "circle.dashed", "failed": "exclamationmark.triangle"][status] ?? "questionmark.circle"
        let color = ["found": Theme.green, "off_coverage": Theme.amber, "empty": Theme.faint, "failed": Theme.amber][status] ?? Theme.dim
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(color)
            Text(survey).font(.system(size: 12.5 * Theme.scale, weight: .semibold)).frame(width: 70, alignment: .leading)
            Text(words).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: the sky

    private var sky: some View {
        let t = found?["target"] as? JSON
        let chosen = t.flatMap { t -> SkyMap.Dot? in
            guard let ra = t["ra_deg"] as? Double, let dec = t["dec_deg"] as? Double else { return nil }
            return SkyMap.Dot(name: t["name"] as? String ?? "", ra: ra, dec: dec)
        }
        return Group {
            if images {
                ZoomableSky(targets: others, hosts: hosts, chosen: chosen) { ra, dec in
                    Task { await pick(ra, dec) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                SkyMap(dots: others, chosen: chosen) { ra, dec in
                    query = String(format: "%.4f %+.4f", ra, dec)
                    Task { await look() }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            let hint = Text(images ? "Scroll or pinch to zoom, drag to move, click a star to look it up."
                            : (found == nil ? "Shaded sky has TESS images. Click anywhere to look there." : "Click anywhere else to look there."))
                .font(.system(size: 12.5 * Theme.scale, weight: .semibold)).fixedSize()
            HStack(spacing: 10) {
                Picker("Sky", selection: $images) {
                    Text("Telescope images").tag(true)
                    Text("Where TESS looked").tag(false)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .controlSize(Theme.scale >= 1.2 ? .large : .regular)
                // The hint shows only where it fits whole.
                ViewThatFits(in: .horizontal) { hint; Color.clear.frame(width: 0, height: 0) }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .panel(radius: 14)
            .padding(.top, 8)
        }
        .overlay(alignment: .bottomLeading) { images ? AnyView(imageLegend) : AnyView(legend) }
    }

    /// A click on the images names the nearest TESS Input Catalog star and looks it up, or looks up the position
    /// itself when no star is that close.
    private func pick(_ ra: Double, _ dec: Double) async {
        var named = String(format: "%.5f %+.5f", ra, dec)
        if let text = try? await app.engine.callTool("nearest_star", ["ra": ra, "dec": dec, "radius_arcsec": 20]),
           let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON,
           got["status"] as? String == "found", let name = got["name"] as? String {
            named = name
        }
        query = named
        await look()
    }

    private var imageLegend: some View {
        VStack(alignment: .leading, spacing: 6) {
            legendRow(Rectangle().strokeBorder(Theme.primary, lineWidth: 1.5).frame(width: 10, height: 10), "Your projects")
            legendRow(Circle().strokeBorder(Color(red: 0.5, green: 0.83, blue: 1), lineWidth: 1.5).frame(width: 10, height: 10),
                      "Stars with known planets (NASA Exoplanet Archive, \(hosts.count))")
            legendRow(Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.amber), "The star you found")
            Text("DSS2 colour images through CDS HiPS, drawn by Aladin Lite. Needs the internet.")
                .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
        }
        .padding(12).background(Theme.bg.opacity(0.82), in: RoundedRectangle(cornerRadius: 10)).panel(radius: 10).padding(8)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            legendRow(Rectangle().fill(Theme.primary.opacity(0.35)).frame(width: 10, height: 10),
                      "TESS, sectors 1 to \(TESSCoverage.lastSector): brighter where it looked more often")
            legendRow(Circle().strokeBorder(Theme.faint).frame(width: 10, height: 10), "NEOWISE: the whole sky, every six months")
            legendRow(Rectangle().fill(Theme.amber.opacity(0.8)).frame(width: 10, height: 2), "The ecliptic, where planets and most asteroids move")
            legendRow(Rectangle().fill(Theme.accent.opacity(0.8)).frame(width: 10, height: 2), "The plane of the Milky Way")
            legendRow(Circle().fill(Theme.primary.opacity(0.8)).frame(width: 7, height: 7), "Your projects")
            Text("RA increases to the left, centred on RA 0°. Grid every 2 hours and 30°.")
                .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
        }
        .padding(12).panel(radius: 10)
    }

    private func legendRow(_ mark: some View, _ words: String) -> some View {
        HStack(spacing: 8) {
            // The mark is a sample of what is drawn; the words say what it means.
            mark.frame(width: 12).accessibilityHidden(true)
            Text(words).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.text)
        }
    }

    static func targets(of projects: [ProjectRef]) -> [SkyMap.Dot] {
        projects.compactMap { p in
            guard let data = FileManager.default.contents(atPath: p.path + "/case/target.json"),
                  let t = (try? JSONSerialization.jsonObject(with: data)) as? JSON,
                  let ra = t["ra_deg"] as? Double, let dec = t["dec_deg"] as? Double else { return nil }
            return SkyMap.Dot(name: p.name, ra: ra, dec: dec)
        }
    }

    // MARK: through the tools

    private func look() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let request = UUID()
        lookupID = request
        looking = true
        problem = nil
        found = nil
        defer { if lookupID == request { looking = false } }
        do {
            let reply = Engine.rows(try await app.engine.callTool("target_coverage", ["query": q])).first ?? [:]
            guard lookupID == request, q == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            guard reply["status"] as? String == "found" else {
                found = nil
                problem = reply["detail"] as? String ?? "Nothing was found."
                return
            }
            found = reply
            lookedUp = q
            let t = reply["target"] as? JSON ?? [:]
            if name.isEmpty || name == filledName {
                name = t["name"] as? String ?? q
                filledName = name
            }
            if question.isEmpty || question == filledQuestion {
                question = reply["published_two_dips"] is JSON ? "Does a later TESS sector show a dip one of its orbits predicts?"
                    : "What has changed at \(t["name"] as? String ?? q)?"
                filledQuestion = question
            }
        } catch { if lookupID == request { problem = "The lookup did not finish: \(error.localizedDescription)" } }
    }

    private func make() async {
        guard currentResult else { return }
        making = true; problem = nil
        defer { making = false }
        do {
            let reply = Engine.rows(try await app.engine.callTool("start_target", ["query": lookedUp, "question": question, "name": name,
                                                                                     "radius_arcsec": radius, "folder": folder])).first ?? [:]
            guard let path = reply["project"] as? String else { problem = reply["detail"] as? String ?? "The project was not made."; return }
            store.register(path: path)
            if let project = store.project(at: path) {
                app.open(project)
                app.tab = .map
            }
        } catch { problem = "The project was not made: \(error.localizedDescription)" }
    }
}

/// The whole sky in a Mollweide projection, drawn from coordinates: a grid, the ecliptic, the plane of the Milky Way,
/// dots for targets and a ring on the chosen one. A click gives back the RA and Dec under the pointer.
struct SkyMap: View {
    struct Dot: Hashable { let name: String; let ra: Double; let dec: Double }
    let dots: [Dot]
    let chosen: Dot?
    let pick: (Double, Double) -> Void

    @State private var zoom: CGFloat = 1
    @State private var focus = UnitPoint.center
    @GestureState private var drag = CGSize.zero
    @State private var coverage = true
    @State private var guides = true
    @State private var projects = true

    var body: some View {
        GeometryReader { geo in
            let base = Self.frame(in: geo.size)
            let center = CGPoint(x: base.minX + focus.x * base.width - drag.width / zoom,
                                 y: base.minY + focus.y * base.height - drag.height / zoom)
            let frame = Self.viewport(base, zoom: zoom, center: center)
            Canvas { context, _ in draw(context, frame) }
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    if let (ra, dec) = Self.sky(at: point, in: frame) { pick(ra, dec) }
                }
                .gesture(DragGesture().updating($drag) { value, state, _ in
                    state = value.translation
                }.onEnded { value in
                    guard zoom > 1 else { return }
                    focus = UnitPoint(x: bounded(focus.x - value.translation.width / (base.width * zoom)),
                                      y: bounded(focus.y - value.translation.height / (base.height * zoom)))
                }, including: zoom > 1 ? .all : .subviews)
                .accessibilityElement()
                .accessibilityLabel("Sky map, \(Int(zoom))×")
                .accessibilityValue(chosen.map { String(format: "%@ at RA %.2f, Dec %.2f", $0.name, $0.ra, $0.dec) } ?? "No target chosen")
                .overlay(alignment: .bottomTrailing) { controls.padding(8) }
        }
        .aspectRatio(2, contentMode: .fit)
    }

    private func bounded(_ value: CGFloat) -> CGFloat {
        min(1 - 0.5 / zoom, max(0.5 / zoom, value))
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Menu {
                Toggle("TESS coverage", isOn: $coverage)
                Toggle("Ecliptic and Milky Way", isOn: $guides)
                Toggle("Project stars", isOn: $projects)
            } label: { Image(systemName: "square.3.layers.3d") }
            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Sky layers")
            Button { zoom /= 2; focus = UnitPoint(x: bounded(focus.x), y: bounded(focus.y)) }
                label: { Image(systemName: "minus") }
                .disabled(zoom == 1).accessibilityLabel("Zoom out")
            Button("\(Int(zoom))×") { zoom = 1; focus = .center }
                .monospacedDigit().help("Show the whole sky").accessibilityLabel("Reset zoom")
            Button {
                zoom *= 2
                if zoom == 2, let chosen {
                    let p = Self.point(ra: chosen.ra, dec: chosen.dec, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                    focus = UnitPoint(x: bounded(p.x), y: bounded(p.y))
                }
            } label: { Image(systemName: "plus") }
            .disabled(zoom == 8).accessibilityLabel("Zoom in").help("Zoom in, then drag to move")
        }
        .buttonStyle(.plain).padding(8).panel(radius: 10)
    }

    static func viewport(_ base: CGRect, zoom: CGFloat, center: CGPoint) -> CGRect {
        let w = base.width * zoom, h = base.height * zoom
        return CGRect(x: min(base.minX, max(base.maxX - w, base.midX - (center.x - base.minX) * zoom)),
                      y: min(base.minY, max(base.maxY - h, base.midY - (center.y - base.minY) * zoom)),
                      width: w, height: h)
    }

    /// The ellipse of the projection, twice as wide as tall, centred in the view.
    static func frame(in size: CGSize) -> CGRect {
        let w = min(size.width, size.height * 2)
        return CGRect(x: (size.width - w) / 2, y: (size.height - w / 2) / 2, width: w, height: w / 2)
    }

    /// Where a sky position falls in the frame, with RA 0 in the middle and RA increasing to the left.
    static func point(ra: Double, dec: Double, in frame: CGRect) -> CGPoint {
        var lon = ra > 180 ? ra - 360 : ra
        lon = -lon * .pi / 180
        let lat = dec * .pi / 180
        var theta = lat
        for _ in 0..<12 {   // solve 2θ + sin 2θ = π sin φ
            let f = 2 * theta + sin(2 * theta) - .pi * sin(lat)
            let d = 2 + 2 * cos(2 * theta)
            if abs(d) < 1e-9 { break }
            theta -= f / d
        }
        let x = 2 * sqrt(2) / .pi * lon * cos(theta)   // −2√2 … 2√2
        let y = sqrt(2) * sin(theta)                   // −√2 … √2
        return CGPoint(x: frame.midX + x / (2 * sqrt(2)) * frame.width / 2, y: frame.midY - y / sqrt(2) * frame.height / 2)
    }

    /// The sky position under a point in the frame, or nil outside the ellipse.
    static func sky(at p: CGPoint, in frame: CGRect) -> (Double, Double)? {
        let x = (p.x - frame.midX) / (frame.width / 2) * 2 * sqrt(2)
        let y = -(p.y - frame.midY) / (frame.height / 2) * sqrt(2)
        guard (x * x) / 8 + (y * y) / 2 <= 1 else { return nil }
        let theta = asin(y / sqrt(2))
        let lat = asin((2 * theta + sin(2 * theta)) / .pi)
        let lon = .pi * x / (2 * sqrt(2) * cos(theta))
        var ra = -lon * 180 / .pi
        if ra < 0 { ra += 360 }
        return (ra, lat * 180 / .pi)
    }

    private func line(_ points: [(Double, Double)], _ frame: CGRect) -> Path {
        var path = Path()
        var last: CGPoint?
        for (ra, dec) in points {
            let p = Self.point(ra: ra, dec: dec, in: frame)
            // Break the line where it wraps from one edge of the sky to the other.
            if let l = last, abs(l.x - p.x) < frame.width / 2 { path.addLine(to: p) } else { path.move(to: p) }
            last = p
        }
        return path
    }

    private func draw(_ context: GraphicsContext, _ frame: CGRect) {
        context.fill(Path(ellipseIn: frame), with: .color(Theme.side))
        if coverage { drawTESS(context, frame) }
        context.stroke(Path(ellipseIn: frame), with: .color(Theme.line), lineWidth: 1)
        for hour in stride(from: 0.0, to: 360, by: 30) {
            context.stroke(line(stride(from: -90.0, through: 90, by: 2).map { (hour == 180 ? 179.999 : hour, $0) }, frame), with: .color(Theme.ink.opacity(0.08)), lineWidth: 1)
        }
        for dec in [-60.0, -30, 0, 30, 60] {
            context.stroke(line(stride(from: 180.001, through: 539.999, by: 2).map { ($0.truncatingRemainder(dividingBy: 360), dec) }, frame),
                           with: .color(Theme.ink.opacity(dec == 0 ? 0.18 : 0.08)), lineWidth: 1)
        }
        if guides { drawGuides(context, frame) }
        for dot in projects ? dots : [] {
            let p = Self.point(ra: dot.ra, dec: dot.dec, in: frame)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(Theme.primary.opacity(0.8)))
        }
        if let chosen {
            let p = Self.point(ra: chosen.ra, dec: chosen.dec, in: frame)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(Theme.amber))
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(Theme.amber), lineWidth: 2)
        }
    }

    private func drawGuides(_ context: GraphicsContext, _ frame: CGRect) {
        let tilt = 23.4393 * .pi / 180
        let ecliptic = stride(from: 0.0, through: 360, by: 2).map { l -> (Double, Double) in
            let lam = l * .pi / 180
            var ra = atan2(sin(lam) * cos(tilt), cos(lam)) * 180 / .pi
            if ra < 0 { ra += 360 }
            return (ra, asin(sin(tilt) * sin(lam)) * 180 / .pi)
        }
        context.stroke(line(ecliptic, frame), with: .color(Theme.amber.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        let ngpRA = 192.85948 * .pi / 180, ngpDec = 27.12825 * .pi / 180, lNCP = 122.93192 * .pi / 180
        let plane = stride(from: 0.0, through: 360, by: 2).map { l -> (Double, Double) in
            let dl = lNCP - l * .pi / 180
            let dec = asin(cos(ngpDec) * cos(dl))
            var ra = (ngpRA + atan2(sin(dl), -sin(ngpDec) * cos(dl))) * 180 / .pi
            ra = ra.truncatingRemainder(dividingBy: 360); if ra < 0 { ra += 360 }
            return (ra, dec * 180 / .pi)
        }
        context.stroke(line(plane, frame), with: .color(Theme.accent.opacity(0.5)), style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
    }

    /// TESS's sky: each cell it has looked at is shaded, more strongly the more sectors looked, up to twelve.
    private func drawTESS(_ context: GraphicsContext, _ frame: CGRect) {
        let step = TESSCoverage.cellDegrees
        let digits = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        var shades = Array(repeating: Path(), count: 4)
        for (row, cells) in TESSCoverage.rows.enumerated() {
            let dec0 = -90 + Double(row) * step
            for (column, cell) in cells.enumerated() {
                let sectors = digits.firstIndex(of: cell) ?? 0
                guard sectors > 0 else { continue }
                // RA 180 is the edge of the map, so a cell edge there is nudged inside it rather than wrapping across.
                let west = Double(column) * step, east = west + step
                let ra0 = west == 180 ? 180.001 : west, ra1 = east == 180 ? 179.999 : east
                let corners = [(ra0, dec0), (ra1, dec0), (ra1, dec0 + step), (ra0, dec0 + step)].map { Self.point(ra: $0.0, dec: $0.1, in: frame) }
                var cellPath = Path()
                cellPath.addLines(corners)
                cellPath.closeSubpath()
                shades[min(sectors, 12) / 4].addPath(cellPath)
            }
        }
        for (level, path) in shades.enumerated() {
            context.fill(path, with: .color(Theme.primary.opacity(0.1 + 0.08 * Double(level))))
        }
    }
}

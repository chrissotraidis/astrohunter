import SwiftUI

/// The first-run guide, in three steps: what AstroHunter is, setting it up with a model, and a first search.
struct WelcomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var setup: Setup
    @State private var page = 0

    private let titles = ["Welcome", "Set up", "First search"]

    var body: some View {
        VStack(spacing: 0) {
            steps.padding(.top, 48)

            // Each page sits in the middle of the window, and scrolls only when the window is shorter than the page.
            GeometryReader { geo in
                ScrollView {
                    Group {
                        switch page {
                        case 0: intro
                        case 1: setupPage
                        default: app.modelReady || !app.searchesFromClaude ? AnyView(first) : AnyView(firstFromClaude)
                        }
                    }
                    .id(page).arrives()
                    // As wide as the column, or as the window allows on a narrow one.
                    .frame(width: min(Self.column, max(0, geo.size.width - 48)), alignment: .leading).padding(.vertical, 24)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
            }

            Rectangle().fill(Theme.line).frame(height: 1)
            HStack(spacing: 10) {
                if page > 0 { Button("Back") { page -= 1 }.buttonStyle(SecondaryButton()) }
                // The fetching starts on the first page, so the first page says what is being fetched, and from where.
                if page == 0, setup.engineBusy || setup.toolsBusy {
                    TransitIndicator(size: 13)
                    Text(setup.engineBusy ? "Getting ready: downloading the Codex engine from OpenAI's releases on GitHub."
                         : "Getting ready: preparing the astronomy tools, a few minutes.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if page == 1, !canContinue {
                    Text("Continue lights up when a model is ready.").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
                }
                if app.onboarded { Button("Close guide") { app.showWelcome = false }.buttonStyle(SecondaryButton()) }
                else if page == 2, app.modelReady || !app.searchesFromClaude {
                    Button("Skip for now") { app.finishOnboarding() }.buttonStyle(SecondaryButton()).help("Go to Home. The stars to start with stay there.")
                }
                if page == 2, !app.modelReady, app.searchesFromClaude {
                    Button("Go to Home") { app.finishOnboarding() }.buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
                } else if page == 2 {
                    Button("Start with TIC 1504460") { guided() }
                        .buttonStyle(PrimaryButton()).disabled(!app.modelReady)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(page == 0 ? "Get started" : "Continue") { page += 1 }
                        .buttonStyle(PrimaryButton()).disabled(page == 1 && !canContinue)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: Self.column).padding(.horizontal, 24).padding(.vertical, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // On a first run the engine and the tools are fetched while the person reads the first page.
        .task { if !app.onboarded { await app.getReady() } }
    }

    /// How wide the guide's one column is.
    private static let column: CGFloat = 720

    /// A model in AstroHunter, or Claude Code holding AstroHunter's tools: either is enough to go on.
    private var canContinue: Bool { app.modelReady || app.searchesFromClaude }

    /// Earlier steps are always open. Someone who has been through the guide can jump ahead, but not past setup until the engine runs.
    private func reachable(_ i: Int) -> Bool {
        i < page || (app.onboarded && (i < 2 || canContinue))
    }

    private var steps: some View {
        HStack(spacing: 10) {
            ForEach(titles.indices, id: \.self) { i in
                Button { if reachable(i) { page = i } } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().fill(i == page ? Theme.primary : i < page ? Theme.green.opacity(0.9) : Theme.raised)
                            if i < page {
                                Image(systemName: "checkmark").font(.system(size: 9 * Theme.scale, weight: .bold)).foregroundStyle(.black)
                            } else {
                                Text("\(i + 1)").font(.system(size: 11 * Theme.scale, weight: .semibold)).foregroundStyle(i == page ? .black : Theme.dim)
                            }
                        }
                        .frame(width: 20, height: 20)
                        Text(titles[i]).font(.system(size: 13.5 * Theme.scale, weight: i == page ? .semibold : .regular))
                            .foregroundStyle(i == page ? Theme.text : Theme.dim)
                    }
                }
                .buttonStyle(.plain).disabled(!reachable(i) && i != page)
                if i < titles.count - 1 { Rectangle().fill(Theme.line).frame(width: 28, height: 1) }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                Text("AstroHunter").font(.system(size: 40 * Theme.scale, weight: .bold))
            }
            Text("Help find what changed in the sky. An AI agent works through public telescope data, saves its prediction before it looks, and checks each find. You decide what it is.")
                .font(.system(size: 18 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                HeroBlink().frame(height: 300)
                Text("WISE 0855−0714, the coldest known brown dwarf, in four NEOWISE seasons from 2014 to 2024. It moves; the stars do not. Drag the handle.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 10) {
                point("sky.transit", "The agent searches", "It fetches TESS light curves and NEOWISE images, and saves what it predicts before opening the later data.")
                point("checklist", "Every find is checked", "The pixels, the quality flags, the catalogues, known asteroids, what is published, and a second model.")
                point("person", "You decide", "Nothing is called new. Every step is kept, so a colleague can check it.")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13.5 * Theme.scale))
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set up").font(.system(size: 32 * Theme.scale, weight: .bold))
            Text("AstroHunter fetches what it runs on. Then you give it a model to think with: the ChatGPT or Claude account you already have.")
                .font(.system(size: 16 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            SetupChecklist()
        }
    }

    /// The last page for a person with Claude alone: the first search is asked for in Claude Code, and shows up here.
    private var firstFromClaude: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your first search, from Claude Code").font(.system(size: 32 * Theme.scale, weight: .bold))
            Text("Claude Code has AstroHunter's tools and its search guide. Ask it for a search, and the project appears here for you to decide.")
                .font(.system(size: 16 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                claudeStep(1, "Open Claude Code", "In Terminal, type claude.")
                claudeStep(2, "Ask for a search", "For a first one: “Use AstroHunter to test TIC 1504460's two dips and report back.”")
                claudeStep(3, "Decide here", "The project shows in AstroHunter's sidebar with its star, waiting for your decision.")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
            Text("The chat inside AstroHunter stays off until you add ChatGPT or an OpenAI key, in Settings.")
                .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func claudeStep(_ number: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.system(size: 12 * Theme.scale, weight: .bold)).foregroundStyle(Theme.tan)
                .frame(width: 22, height: 22).background(Circle().fill(Theme.tan.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15 * Theme.scale, weight: .semibold))
                Text(text).font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var first: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your first search").font(.system(size: 32 * Theme.scale, weight: .bold))
            Text("Start with a star that dipped twice. Its prediction is saved and the later data held back, so you open them yourself and decide.")
                .font(.system(size: 16 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            StartTile(icon: "sky.transit", title: "Your first star",
                      text: "TIC 1504460, a few minutes: reveal the later TESS sectors, run the checks, ask a second model and decide.",
                      strong: true, grow: 1.12) { guided() }
                .disabled(!app.modelReady)
            Text("Or go straight to your own").font(.system(size: 15 * Theme.scale, weight: .semibold)).padding(.top, 8)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)], spacing: 10) {
                StartTile(icon: "sparkle.magnifyingglass", title: "Find something",
                          text: "The agent picks stars with public data and little on record, tests them, and works for as long as you choose.",
                          tint: Theme.clay, grow: 1.12) {
                    app.finishOnboarding()
                    if let flow = ToolGuide.workflows.first(where: { $0.id == "timed-research" }) { app.run(flow) }
                }
                StartTile(icon: "map", title: "Pick a star",
                          text: "Name a star, a catalogue number or a position, or click the sky, and start a project there.", tint: Theme.sky, grow: 1.12) {
                    app.finishOnboarding()
                    app.startProject()
                }
            }
            .disabled(!app.modelReady)
            Text("Home has more: a second star to start with, WISE 0855−0714, and ways to have the agent suggest a target.")
                .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Leave the guide for the first star: TIC 1504460 set up with its prediction saved, opened on its Sky page.
    private func guided() {
        app.finishOnboarding()
        Task { await app.startExample("tic-1504460") }
    }

    private func point(_ icon: String, _ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            IconTile(name: icon, size: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15 * Theme.scale, weight: .semibold))
                Text(text).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 13.5 * Theme.scale)).padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
    }
}

/// What AstroHunter needs, in the order it needs it: the engine, the tools, then a model. Each step says where it stands,
/// and the first one still to do offers the one thing to press.
struct SetupChecklist: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var setup: Setup
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var claude: ClaudeHarness
    @State private var signingIn = false
    @State private var signInProblem: String?
    @State private var claudeCode = ""
    @State private var claudeProblem: String?

    /// A model in AstroHunter, or Claude Code holding AstroHunter's tools.
    private var thinks: Bool { app.modelReady || app.searchesFromClaude }

    /// The first step still to do: 0 a harness (Codex or Claude Code), 1 the tools, 2 a signed-in model, 3 nothing.
    private var hasHarness: Bool { setup.codex != nil || setup.claude != nil }
    private var current: Int { !hasHarness ? 0 : !setup.toolsReady ? 1 : !thinks ? 2 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                step(0, done: hasHarness, busy: setup.engineBusy, "The agent harness",
                     setup.codex != nil && setup.claude != nil ? "Codex \(setup.codexVersion.split(separator: " ").last.map(String.init) ?? setup.codexVersion) and Claude Code"
                     : setup.codex != nil ? "Codex, \(setup.codexVersion.split(separator: " ").last.map(String.init) ?? setup.codexVersion)"
                     : setup.claude != nil ? "Claude Code is ready on this Mac."
                     : setup.engineBusy ? "Downloading Codex from OpenAI's releases on GitHub."
                     : (setup.engineProblem ?? "Codex (OpenAI) or Claude Code (Anthropic) lets a model use AstroHunter's tools.")) {
                    if !hasHarness, !setup.engineBusy {
                        Button(setup.engineProblem == nil ? "Install Codex" : "Try again") { Task { await setup.installEngine(); await app.boot() } }.buttonStyle(PrimaryButton())
                    }
                }
                Hairline()
                step(1, done: setup.toolsReady, busy: setup.toolsBusy, "The astronomy tools",
                     setup.toolsReady ? "\(ToolGuide.toolCount) tools that fetch light curves and images, check finds and keep records."
                     : setup.toolsSource == nil ? "The tools are missing from this copy of AstroHunter."
                     : setup.uv == nil ? "Needs uv, a small program that runs the tools. A downloaded AstroHunter carries it; this copy does not, so install it, then check again."
                     : setup.toolsBusy ? "Preparing \(ToolGuide.toolCount) tools. This takes a few minutes the first time."
                     : (setup.toolsProblem ?? "\(ToolGuide.toolCount) tools that fetch light curves and images, check finds and keep records. Preparing them takes a few minutes the first time."),
                     link: setup.uv == nil ? ("Get uv", "https://docs.astral.sh/uv/getting-started/installation/") : nil) {
                    if !setup.toolsReady, !setup.toolsBusy, setup.uv != nil, setup.toolsSource != nil {
                        Button(setup.toolsProblem == nil ? "Prepare them" : "Try again") { Task { await setup.prepareTools(); await app.boot() } }
                            .buttonStyle(current == 1 ? AnyButtonStyle(PrimaryButton()) : AnyButtonStyle(SecondaryButton()))
                    }
                }
                Hairline()
                step(2, done: thinks, busy: signingIn || claude.signingIn || (current == 2 && app.starting), "A model to think with",
                     !app.modelReady && app.searchesFromClaude ? "Claude, through Claude Code. It runs the search with AstroHunter's tools, and you decide here."
                     : app.modelReady ? "\(claude.loggedIn && engine.account != nil ? "Signed in to Codex and Claude Code. " : claude.loggedIn ? "Signed in to Claude Code (\(claude.account ?? "Claude")). " : engine.account.map { "Signed in as \($0). " } ?? "")\(app.availableModels.count) official models ready."
                     : signingIn || claude.signingIn ? "Finish signing in in your browser. This page moves on by itself."
                     : signInProblem ?? claudeProblem ?? (engine.account != nil ? (engine.problem ?? "Signed in. Reading the models.")
                        : current < 2 ? "ChatGPT (Codex), Claude (Claude Code), or an OpenAI API key, once the first two are ready."
                        : "AstroHunter runs each provider on its own official harness, and your work goes only to that provider. Choose one.")) {
                    if app.modelReady {
                        ModelPicker(title: app.modelName, models: app.availableModels, current: app.model?.id) { app.modelID = $0.id }
                    }
                }
                if current == 2, engine.account == nil, !claude.loggedIn, !signingIn {
                    if engine.running, !claude.signingIn { accounts }
                    claudeChoice
                }
            }
            .panel()

            HStack(spacing: 12) {
                Button("Check again") { Task { await app.boot() } }.buttonStyle(SecondaryButton()).disabled(app.starting)
                if app.starting { TransitIndicator() }
                if app.modelReady {
                    Text("Second opinions need a model that reads images. You can change the model at any time from the chat.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.system(size: 14 * Theme.scale))
    }

    /// Claude as a first-class native harness: signs in via official Claude Code browser login so Claude runs right inside AstroHunter.
    private var claudeChoice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("A Claude account (Claude Code)").font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                    Text(claudeProblem ?? (setup.claude != nil
                         ? "Claude Code is on this Mac. Sign in in your browser to chat and search with Claude right inside AstroHunter."
                         : "Install Claude Code to sign in with your Claude plan and search right inside AstroHunter."))
                        .foregroundStyle(claudeProblem == nil ? Theme.dim : Theme.amber).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if claude.signingIn {
                    HStack(spacing: 8) {
                        TransitIndicator()
                        Button("Cancel") { claude.cancelSignIn(); claudeCode = "" }.buttonStyle(SecondaryButton())
                    }
                } else if let bin = setup.claude {
                    Button("Sign in with Claude") {
                        claudeProblem = nil
                        claudeCode = ""
                        Task {
                            do {
                                try await claude.signIn(claude: bin, pathEnv: setup.path)
                                app.refreshAPIKeys()
                                app.reconcileModels()
                                if !engine.toolsReady { await app.boot() }
                            } catch {
                                claudeProblem = error.localizedDescription
                            }
                        }
                    }
                    .buttonStyle(SecondaryButton())
                    .help("Opens Anthropic's official sign-in page via Claude Code. AstroHunter never sees your password.")
                } else if let url = URL(string: "https://docs.claude.com/en/docs/claude-code/setup") {
                    Button { NSWorkspace.shared.open(url) } label: { Label("Get Claude Code", systemImage: "arrow.up.right") }.buttonStyle(SecondaryButton())
                }
            }
            if claude.signingIn {
                HStack(spacing: 8) {
                    TextField("Paste code from browser if prompted", text: $claudeCode)
                        .textFieldStyle(.plain).font(.system(size: 13 * Theme.scale))
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.ink.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                        .onSubmit { claude.submitSignInCode(claudeCode); claudeCode = "" }
                    Button("Submit") { claude.submitSignInCode(claudeCode); claudeCode = "" }
                        .buttonStyle(PrimaryButton())
                        .disabled(claudeCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let url = claude.signInURL {
                        Button { NSWorkspace.shared.open(url) } label: { Label("Open browser", systemImage: "arrow.up.right") }
                            .buttonStyle(SecondaryButton())
                    }
                }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.04)))
        .padding(.leading, 50).padding(.trailing, 16).padding(.bottom, 16)   // aligns under the step's name
    }

    /// The two accounts the search can run on, side by side.
    private var accounts: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                Text("A ChatGPT account").font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                Text("Uses your ChatGPT plan. You sign in in your browser, and AstroHunter never sees the password.")
                    .foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Sign in with ChatGPT") {
                    signingIn = true
                    signInProblem = nil
                    Task {
                        do { try await engine.signIn(); await app.boot() } catch { signInProblem = error.localizedDescription }
                        signingIn = false
                    }
                }
                .buttonStyle(PrimaryButton())
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.04)))
            VStack(alignment: .leading, spacing: 8) {
                Text("An OpenAI API key").font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                APIKeySignIn(alwaysOpen: true)
            }
            .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.04)))
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 50).padding(.trailing, 16).padding(.bottom, 10)   // aligns under the step's name
    }

    private func step(_ index: Int, done: Bool, busy: Bool, _ title: String, _ detail: String, link: (String, String)? = nil,
                      @ViewBuilder action: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if done {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 18 * Theme.scale)).foregroundStyle(Theme.green)
                } else if busy {
                    TransitIndicator(size: 13)
                } else {
                    Text("\(index + 1)").font(.system(size: 11.5 * Theme.scale, weight: .bold)).foregroundStyle(current == index ? .black : Theme.dim)
                        .frame(width: 20, height: 20).background(Circle().fill(current == index ? Theme.primary : Theme.ink.opacity(0.1)))
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 15 * Theme.scale, weight: .semibold)).foregroundStyle(done || current == index ? Theme.text : Theme.dim)
                Text(detail).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                if let link, let url = URL(string: link.1) { Link(link.0, destination: url).foregroundStyle(Theme.accent) }
            }
            Spacer(minLength: 8)
            action()
        }
        .padding(16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Step \(index + 1), \(title): \(done ? "done" : busy ? "working" : "to do")")
    }
}

/// Either of two button styles in one place, so a button can be the main one only while its step is the next.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

/// Sign the engine in with an OpenAI API key instead of a ChatGPT account. Offered only while nothing is signed in, so it
/// never replaces a person's Codex sign-in.
struct APIKeySignIn: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    /// Shown without the line that unfolds it, where the key is one of two choices side by side.
    var alwaysOpen = false
    @State private var open = false
    @State private var key = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !alwaysOpen {
                Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right").font(.system(size: 9 * Theme.scale, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                        Text("Use an OpenAI API key instead")
                    }
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if open || alwaysOpen {
                Text(problem ?? (alwaysOpen ? "Pay as you go, with no plan limit. The key is checked with OpenAI, then kept in a file only you can read."
                     : "Each request is billed to the key, so there is no plan limit to run into. The key is checked with OpenAI, then kept the way Codex keeps it, in a file only you can read."))
                    .font(.system(size: (alwaysOpen ? 13 : 12) * Theme.scale)).foregroundStyle(problem == nil ? (alwaysOpen ? Theme.dim : Theme.faint) : Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    SecureField("sk-…", text: $key).textFieldStyle(.plain).font(.system(size: 13 * Theme.scale))
                        .padding(.horizontal, 10).frame(height: 30).frame(maxWidth: 260)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                    if busy { TransitIndicator() } else {
                        Button("Sign in") {
                            busy = true
                            problem = nil
                            Task {
                                do { try await engine.signIn(apiKey: key); key = ""; await app.boot() } catch { problem = error.localizedDescription }
                                busy = false
                            }
                        }
                        .buttonStyle(SecondaryButton()).disabled(key.trimmingCharacters(in: .whitespaces).count < 20)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

import SwiftUI

/// ⌘K: jump to any project, chat, page or command by typing a few letters.
struct CommandPalette: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var chat: ChatModel
    @State private var term = ""
    @State private var picked = 0
    /// What the typed words match, worked out when the words change rather than on every redraw.
    @State private var rows: [Item] = []
    @FocusState private var focused: Bool

    struct Item: Identifiable {
        enum Kind: String { case page = "Go to", project = "Project", chat = "Chat", command = "Command" }
        let id: String
        let kind: Kind
        let title: String
        var detail = ""
        var icon: String
        var blocked: String? = nil
        let action: @MainActor () -> Void
    }

    private var pages: [Item] {
        var out: [Item] = [
            Item(id: "home", kind: .page, title: "Home", icon: "house") { app.goHome() },
            Item(id: "newchat", kind: .page, title: "New chat", detail: "⌘N", icon: "square.and.pencil") { app.newChat() },
            Item(id: "newproject", kind: .page, title: "New project", detail: "⇧⌘N", icon: "plus.square") { app.startProject() },
            Item(id: "toolbox", kind: .page, title: "Toolbox", detail: "⌘T", icon: "wrench.and.screwdriver") { app.show(.toolbox) },
            Item(id: "find", kind: .page, title: "Find a chat by its words", detail: "⇧⌘F", icon: "magnifyingglass") { app.findingChat = true },
            Item(id: "tutorial", kind: .page, title: "Start your first project", detail: "TIC 1504460, a star that dipped twice", icon: "sky.transit") { Task { await app.startExample("tic-1504460") } },
        ]
        out += SettingsSection.allCases.map { section in
            Item(id: "settings-" + section.rawValue, kind: .page, title: "Settings: " + section.rawValue, icon: "gearshape") {
                app.settingsSection = section; app.show(.settings)
            }
        }
        if store.current != nil {
            out += WorkTab.allCases.map { tab in
                Item(id: "tab-" + tab.rawValue, kind: .page, title: "\(store.current?.name ?? ""): \(tab.rawValue)", icon: "rectangle.split.2x1") {
                    app.tab = tab; app.route = .chat; if app.layout == .chat { app.layout = .split }
                }
            }
        }
        return out
    }

    private var projects: [Item] {
        store.projects.map { p in Item(id: "p-" + p.path, kind: .project, title: p.name, icon: "folder") { app.open(p) } }
    }

    private var chats: [Item] {
        chat.allChats.map { folder, thread in
            let project = store.projects.first { $0.path == folder }
            return Item(id: "c-" + thread.id, kind: .chat, title: thread.label, detail: project?.name ?? "General chat", icon: "bubble.left") {
                app.openChat(thread, in: project)
            }
        }
    }

    private var commands: [Item] {
        SlashCommands.all.map { c in
            Item(id: "s-" + c.id, kind: .command, title: c.name, detail: c.summary, icon: "chevron.right.2", blocked: app.unavailable(c)) {
                if c.workflow != nil || ["review", "status", "help", "goal"].contains(c.id) { app.route = .chat }
                app.perform(c, argument: "")
            }
        }
    }

    nonisolated private static func hay(_ title: String, _ detail: String, _ kind: Item.Kind) -> String {
        (title + " " + detail + " " + kind.rawValue).lowercased()
    }

    private func match() -> [Item] {
        let words = term.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return Array((pages.prefix(5) + projects.prefix(6) + chats.prefix(6)).prefix(20)) }
        let order: [Item.Kind: Int] = [.project: 0, .page: 2, .chat: 3, .command: 2]
        func score(_ title: String, _ hay: String, _ kind: Item.Kind, blocked: Bool) -> Int? {
            guard words.allSatisfy({ hay.contains($0) }) else { return nil }
            let title = title.lowercased()
            return (title.hasPrefix(words[0]) ? 0 : title.contains(words[0]) ? 1 : 2) * 100 + (blocked ? 50 : 0) + (order[kind] ?? 4)
        }
        // In the order pages, projects, chats, commands, which breaks ties.
        let before = pages + projects, after = chats + commands
        var ranked: [(item: Item, score: Int, n: Int)] = []
        for (n, it) in before.enumerated() {
            if let sc = score(it.title, Self.hay(it.title, it.detail, it.kind), it.kind, blocked: it.blocked != nil) { ranked.append((it, sc, n)) }
        }
        for (n, it) in after.enumerated() {
            if let sc = score(it.title, Self.hay(it.title, it.detail, it.kind), it.kind, blocked: it.blocked != nil) {
                ranked.append((it, sc, before.count + n))
            }
        }
        return ranked.sorted { ($0.score, $0.n) < ($1.score, $1.n) }.prefix(40).map(\.item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.faint)
                TextField("Jump to a project, chat, find, page or command", text: $term)
                    .textFieldStyle(.plain).font(.system(size: 16 * Theme.scale)).focused($focused)
                    .onSubmit { run(rows) }
                    .onKeyPress(.downArrow) { picked = min(picked + 1, max(rows.count - 1, 0)); return .handled }
                    .onKeyPress(.upArrow) { picked = max(picked - 1, 0); return .handled }
                    .onKeyPress(.escape) { close(); return .handled }
            }
            .padding(.horizontal, 16).frame(height: 52)
            Hairline()
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        if rows.isEmpty {
                            EmptyLine(icon: "magnifyingglass", text: "Nothing matches. Try a project name, a find such as C-001, or a command such as look.")
                                .padding(.horizontal, 10)
                        }
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, item in
                            Button { picked = index; run(rows) } label: { row(item, selected: index == picked) }
                                .buttonStyle(.plain).id(index)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: picked) { _, value in proxy.scrollTo(value) }
            }
            Hairline()
            HStack(spacing: 14) {
                Text("↑↓ to move · Return to open · Esc to close").font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                Spacer()
                Button("Close") { close() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .frame(width: min(620, max(420, app.windowSize.width - 40)), height: min(440, max(300, app.windowSize.height - 40)))
        .background(Theme.bg).foregroundStyle(Theme.text)
        .onAppear {
            rows = match()
            // Over the window, the field can take the keyboard only once it is on screen.
            DispatchQueue.main.async { focused = true }
        }
        .onChange(of: term) { _, _ in picked = 0; rows = match() }
    }

    private func row(_ item: Item, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Glyph(name: item.icon, size: 12.5 * Theme.scale).foregroundStyle(Theme.tan).frame(width: 20)
            Text(item.title).font(.system(size: 13.5 * Theme.scale, weight: .medium)).lineLimit(1)
            Text(item.blocked ?? item.detail).font(.system(size: 12 * Theme.scale)).foregroundStyle(item.blocked == nil ? Theme.dim : Theme.amber).lineLimit(1)
            Spacer(minLength: 8)
            Text(item.kind.rawValue).font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Theme.ink.opacity(0.08) : .clear))
        .opacity(item.blocked == nil ? 1 : 0.6)
        .contentShape(Rectangle())
    }

    private func close() { app.jumping = false }

    private func run(_ rows: [Item]) {
        guard rows.indices.contains(picked) else { return }
        let item = rows[picked]
        guard item.blocked == nil else { return }
        close()
        item.action()
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// A conversation with the agent: what it said and did, and the message box.
struct ChatView: View {
    @EnvironmentObject var chat: ChatModel

    var body: some View {
        VStack(spacing: 0) {
            if chat.loading {
                HStack(spacing: 8) {
                    TransitIndicator()
                    Text("Opening the chat").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if chat.items.isEmpty { EmptyChat() } else {
                if let id = chat.active, (chat.goals.contains(id) || chat.timed.model(for: id) != nil) { GoalBar(objective: chat.objectives[id] ?? "") }
                Messages()
            }
            RecoveryBar()
            if let approval = chat.approval {
                VStack(alignment: .leading, spacing: 10) {
                    Text(approval.message).font(.system(size: 13 * Theme.scale))
                    HStack(spacing: 8) {
                        Button("Allow") { chat.answer(true) }.buttonStyle(PrimaryButton())
                        Button("Decline") { chat.answer(false) }.buttonStyle(SecondaryButton())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).panel(padding: 14)
                .frame(maxWidth: 760).padding(.horizontal, 16).padding(.bottom, 8)
            }
            Composer().frame(maxWidth: 760).padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            StatusLine().frame(maxWidth: 760).padding(.horizontal, 24).padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

/// A goal keeps the agent taking turn after turn, so while one runs it stays in view at the top of its chat, with Stop.
private struct GoalBar: View {
    let objective: String
    @EnvironmentObject var chat: ChatModel

    var body: some View {
        let title = ToolGuide.workflow(sentAs: objective)?.title ?? objective
        HStack(spacing: 10) {
            Glyph(name: "sky.transit", size: 14 * Theme.scale).foregroundStyle(Theme.tan)
            VStack(alignment: .leading, spacing: 1) {
                Text("Goal: " + title).font(.system(size: 13 * Theme.scale, weight: .semibold)).lineLimit(1)
                Text(chat.active.flatMap { chat.timed.status(for: $0) } ?? "The agent keeps working, turn after turn, until this is done or it needs you.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            .help(objective)
            Spacer(minLength: 8)
            Button { Task { @MainActor in await chat.stopGoal() } } label: { Label("Stop", systemImage: "stop.fill") }
                .buttonStyle(SecondaryButton()).help("Pause the goal and end the turn running now (⌘.)")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: 760).frame(maxWidth: .infinity)
        .background(Theme.tan.opacity(0.07))
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// When the engine has stopped, or the chat ended on a failure, say in plain words what happened and offer the next step.
private struct RecoveryBar: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var chat: ChatModel

    var body: some View {
        // When the engine stops, the whole page says so and offers a restart, so this bar only covers failures in the chat.
        if let failed = chat.lastProblem {
            let (title, advice) = Self.explain(failed.text)
            bar(title, advice) {
                if chat.items.contains(where: { $0.kind == .user }) {
                    Button { Task { @MainActor in await chat.retry() } } label: { Label("Try again", systemImage: "arrow.clockwise") }
                        .buttonStyle(PrimaryButton())
                }
                Button { app.pickerRequest = .model } label: { Label("Choose another model", systemImage: "cpu") }
                    .buttonStyle(SecondaryButton())
            }
        }
    }

    private func bar(_ title: String, _ advice: String, @ViewBuilder buttons: () -> some View) -> some View {
        let words = HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 15 * Theme.scale)).foregroundStyle(Theme.amber)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                Text(advice).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
        // In a narrow chat the buttons go under the words, so the words are never squeezed into a thin column.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                words.frame(minWidth: 300, alignment: .leading)
                Spacer(minLength: 8)
                buttons()
            }
            VStack(alignment: .leading, spacing: 10) {
                words
                HStack(spacing: 8) { buttons() }.padding(.leading, 24)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 12)
        .frame(maxWidth: 760).padding(.horizontal, 16).padding(.bottom, 6)
    }

    /// A heading and the advice for an error message from the engine or the model's provider.
    static func explain(_ raw: String) -> (String, String) {
        let text = raw.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        if has("not supported when using codex") {
            return ("This model needs a newer Codex engine", "The provider refuses this model to the engine on this Mac. Update Codex, then restart AstroHunter, or choose another model.")
        }
        if has("usage limit", "quota") {
            return ("The usage limit was reached", "Wait until it resets (/status says when), or choose a model that runs through another provider.")
        }
        if has("mcp startup", "mcp server") {
            return ("The astronomy tools did not start", "Restart AstroHunter. If it happens again, open Settings, where the tools show what went wrong.")
        }
        if has("rate limit", "429", "too many requests") {
            return ("The provider limited this request", raw)
        }
        if has("model") && has("not found", "not supported", "does not exist", "unsupported", "unknown model", "no access", "not available") {
            return ("This model could not run the request", "Choose another model. Light curves and blinks need a model that reads images.")
        }
        if has("network", "connection", "timed out", "timeout", "offline", "disconnected", "unreachable", "dns") {
            return ("The connection dropped", "Check that this Mac is online, then try again.")
        }
        if has("context", "too long", "maximum length", "token limit") {
            return ("The chat is too long for this model", "Type /compact to shorten it, start a new chat, or choose a model with more room.")
        }
        if has("unauthorized", "401", "403", "api key", "sign in", "login") {
            return ("The provider refused the request", "Check the model's account or key, or choose another model.")
        }
        return ("That did not work", "The message above says what went wrong. Try again, or choose another model.")
    }
}

/// A quiet line under the message box: how full this chat is and how much of the account's usage is left.
private struct StatusLine: View {
    @EnvironmentObject var chat: ChatModel

    var body: some View {
        HStack(spacing: 10) {
            if let id = chat.active, let use = chat.usage[id], let window = use.window, window > 0 {
                let share = Double(use.used) / Double(window)
                Text("Chat \(Int((share * 100).rounded()))% full")
                    .foregroundStyle(share > 0.8 ? Theme.amber : Theme.faint)
                    .help("How much of the model's memory this chat uses. Near full, /compact shortens it.")
            }
            Spacer()
        }
        .font(.system(size: 11.5 * Theme.scale))
    }
}

// MARK: - Messages

/// One row of the conversation: a single item, or a run of steps folded into one line.
private enum Block: Identifiable {
    case item(ChatItem)
    case steps(String, [ChatItem])

    var id: String {
        switch self {
        case .item(let item): return item.id
        case .steps(let first, _): return "run-" + first
        }
    }

    /// Fold long runs of steps. While the agent is working, its three latest steps stay visible.
    static func group(_ items: [ChatItem], live: Bool) -> [Block] {
        var out: [Block] = []
        var run: [ChatItem] = []
        func flush(tail: Bool) {
            let keep = tail && live ? 3 : 0
            if run.count > keep + 3 {
                out.append(.steps(run[0].id, Array(run.dropLast(keep))))
                out += run.suffix(keep).map(Block.item)
            } else {
                out += run.map(Block.item)
            }
            run = []
        }
        for item in items {
            // Steps with a card (a project made) or a picture stay out of the folded run. A step that failed
            // folds with the rest, and the run's line counts it, so a string of failed searches cannot break the fold apart.
            if item.kind == .step, item.projectPath == nil, !item.showsImage {
                // Waiting on helpers again and again reads as one wait: the latest stands for the ones before it.
                if item.tool == "sub-agent", let last = run.last, last.tool == "sub-agent", last.text == item.text {
                    run[run.count - 1] = item
                } else {
                    run.append(item)
                }
            } else {
                flush(tail: false)
                out.append(.item(item))
            }
        }
        flush(tail: true)
        return out
    }
}

/// Pure scroll-following state machine for the streaming chat view.
/// Auto-scrolls only while pinned near the bottom (within 40 pt); any upward scroll pauses immediately
/// and preserves top-anchored position as new output streams in, showing a "Jump to latest" button.
struct ChatScrollState: Equatable {
    static let bottomThreshold: CGFloat = 40

    var isPaused = false
    var lastTopOffset: CGFloat = 0
    var lastContentHeight: CGFloat = 0
    var lastViewportHeight: CGFloat = 0
    var isProgrammaticScroll = false

    var shouldAutoScroll: Bool { !isPaused }
    var showJumpToLatest: Bool { isPaused }

    /// Update state from the current scroll viewport geometry.
    /// `topOffset` is distance from the top of the document (0 at top, `max(0, contentHeight - viewportHeight)` at bottom).
    mutating func updateViewport(
        topOffset: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat,
        userInitiated: Bool
    ) {
        let maxOffset = max(0, contentHeight - viewportHeight)
        let clampedTop = min(max(0, topOffset), maxOffset)
        let distanceFromBottom = max(0, maxOffset - clampedTop)

        if maxOffset <= 1 {
            isPaused = false
            isProgrammaticScroll = false
            lastTopOffset = 0
            lastContentHeight = contentHeight
            lastViewportHeight = viewportHeight
            return
        }

        let scrolledUp = clampedTop < lastTopOffset - 1.0
        let scrolledDown = clampedTop > lastTopOffset + 1.0
        let contentGrew = contentHeight > lastContentHeight + 0.5

        if isProgrammaticScroll {
            if distanceFromBottom <= Self.bottomThreshold {
                isProgrammaticScroll = false
                isPaused = false
            } else if userInitiated && (scrolledUp || (!contentGrew && !scrolledDown)) {
                // User scrolled up or jumped away from bottom during a programmatic scroll: pause immediately.
                isProgrammaticScroll = false
                isPaused = true
            }
            lastTopOffset = clampedTop
            lastContentHeight = contentHeight
            lastViewportHeight = viewportHeight
            return
        }

        if scrolledUp && distanceFromBottom > 1.0 {
            // Immediate pause on any upward scroll (wheel, trackpad, keyboard, scrollbar drag).
            isPaused = true
        } else if userInitiated && distanceFromBottom > Self.bottomThreshold {
            // User moved viewport away from bottom (e.g. scrollbar thumb drag or keyboard jump).
            isPaused = true
        } else if !contentGrew && distanceFromBottom > Self.bottomThreshold {
            // Viewport sits away from bottom without content growth driving it.
            isPaused = true
        } else if distanceFromBottom <= Self.bottomThreshold {
            if scrolledDown || !isPaused || distanceFromBottom <= 1.0 {
                isPaused = false
            }
        }

        lastTopOffset = clampedTop
        lastContentHeight = contentHeight
        lastViewportHeight = viewportHeight
    }

    /// Called when new streaming text or items arrive. Returns true if the view should scroll to the latest item.
    mutating func onContentStreamed() -> Bool {
        guard shouldAutoScroll else { return false }
        isProgrammaticScroll = true
        return true
    }

    /// Resume auto-scroll and jump to the bottom.
    mutating func jumpToLatest() {
        isPaused = false
        isProgrammaticScroll = true
    }

    /// Reset scroll state when switching to another thread.
    mutating func resetForThread() {
        isPaused = false
        isProgrammaticScroll = true
        lastTopOffset = 0
        lastContentHeight = 0
        lastViewportHeight = 0
    }
}

/// Bridges an enclosing AppKit `NSScrollView` to `ChatScrollState` so wheel, trackpad, keyboard,
/// and scrollbar drags are all tracked accurately without SwiftUI preference feedback loops.
@MainActor
final class ChatScrollController: ObservableObject {
    var state = ChatScrollState()
    @Published private(set) var showJumpToLatest = false
    var isAttached: Bool { scrollView != nil }

    private weak var scrollView: NSScrollView?
    private var observers: [NSObjectProtocol] = []
    private var programmaticDepth = 0

    deinit {
        for token in observers { NotificationCenter.default.removeObserver(token) }
    }

    private func syncPublished() {
        let next = state.showJumpToLatest
        guard next != showJumpToLatest else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.showJumpToLatest = self.state.showJumpToLatest
        }
    }

    func attach(to scrollView: NSScrollView) {
        if self.scrollView === scrollView { return }
        detach()
        self.scrollView = scrollView

        let clipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        scrollView.documentView?.postsFrameChangedNotifications = true

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleBoundsChange() }
        })
        if let doc = scrollView.documentView {
            observers.append(nc.addObserver(forName: NSView.frameDidChangeNotification, object: doc, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.handleDocumentFrameChange() }
            })
        }
        observers.append(nc.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleBoundsChange(forceUser: true) }
        })
        observers.append(nc.addObserver(forName: NSScrollView.didLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleBoundsChange(forceUser: true) }
        })

        if state.isProgrammaticScroll {
            scrollToBottomNow()
            state.isProgrammaticScroll = false
        } else {
            handleBoundsChange(forceUser: false)
        }
    }

    func detach() {
        for token in observers { NotificationCenter.default.removeObserver(token) }
        observers.removeAll()
        scrollView = nil
    }

    /// Current top-anchored offset, content height, and viewport height from the attached `NSScrollView`.
    func metrics() -> (topOffset: CGFloat, contentHeight: CGFloat, viewportHeight: CGFloat, isFlipped: Bool)? {
        guard let scrollView, let docView = scrollView.documentView else { return nil }
        let visible = scrollView.documentVisibleRect
        let contentHeight = docView.bounds.height
        let viewportHeight = visible.height
        let isFlipped = docView.isFlipped
        let topOffset: CGFloat = isFlipped ? visible.minY : max(0, contentHeight - visible.maxY)
        return (topOffset, contentHeight, viewportHeight, isFlipped)
    }

    func handleBoundsChange(forceUser: Bool = false) {
        guard let m = metrics() else { return }
        let userInitiated = forceUser || programmaticDepth == 0
        state.updateViewport(
            topOffset: m.topOffset,
            contentHeight: m.contentHeight,
            viewportHeight: m.viewportHeight,
            userInitiated: userInitiated
        )
        syncPublished()
    }

    func handleDocumentFrameChange() {
        guard let scrollView, let m = metrics() else { return }
        // Keep the top reading position stable in non-flipped coordinates if content grows while paused.
        if state.isPaused && !m.isFlipped && m.contentHeight > state.lastContentHeight + 0.5 {
            let maxOffset = max(0, m.contentHeight - m.viewportHeight)
            let desiredTop = min(state.lastTopOffset, maxOffset)
            let desiredMinY = max(0, m.contentHeight - desiredTop - m.viewportHeight)
            programmaticDepth += 1
            scrollView.contentView.setBoundsOrigin(NSPoint(x: scrollView.documentVisibleRect.minX, y: desiredMinY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            programmaticDepth -= 1
            state.lastContentHeight = m.contentHeight
            state.lastViewportHeight = m.viewportHeight
            return
        }
        state.updateViewport(
            topOffset: m.topOffset,
            contentHeight: m.contentHeight,
            viewportHeight: m.viewportHeight,
            userInitiated: false
        )
        syncPublished()
        // Ensure flipped document views stay pinned to the bottom while following live output.
        if state.shouldAutoScroll && m.contentHeight > m.viewportHeight {
            let maxOffset = max(0, m.contentHeight - m.viewportHeight)
            if maxOffset - m.topOffset > 1 {
                scrollToBottomNow()
            }
        }
    }

    /// Scroll the attached `NSScrollView` synchronously to the bottom.
    func scrollToBottomNow() {
        guard let scrollView, let docView = scrollView.documentView else { return }
        let visible = scrollView.documentVisibleRect
        let docHeight = docView.bounds.height
        let targetY: CGFloat = docView.isFlipped ? max(0, docHeight - visible.height) : 0
        programmaticDepth += 1
        scrollView.contentView.setBoundsOrigin(NSPoint(x: visible.minX, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        handleBoundsChange()
        programmaticDepth -= 1
    }

    func followIfActive(proxy: ScrollViewProxy) {
        guard state.onContentStreamed() else { return }
        scrollToBottom(proxy: proxy)
    }

    func jumpToLatest(proxy: ScrollViewProxy) {
        state.jumpToLatest()
        showJumpToLatest = false
        scrollToBottom(proxy: proxy, allowProxyFallback: true)
    }

    func resetForThread(proxy: ScrollViewProxy) {
        state.resetForThread()
        showJumpToLatest = false
        scrollToBottom(proxy: proxy)
    }

    private func scrollToBottom(proxy: ScrollViewProxy, allowProxyFallback: Bool = false) {
        if scrollView != nil {
            scrollToBottomNow()
            state.isProgrammaticScroll = false
            return
        }
        // Before the AppKit NSScrollView attaches, leave `isProgrammaticScroll = true` so
        // `attach(to:)` scrolls synchronously to the bottom without triggering SwiftUI's
        // multi-frame `ScrollViewProxy.scrollTo` animation that can override an early upward scroll.
        if allowProxyFallback {
            programmaticDepth += 1
            proxy.scrollTo("end", anchor: .bottom)
            programmaticDepth -= 1
        }
    }
}

/// Zero-size AppKit helper placed inside the chat `ScrollView` to locate and observe its `NSScrollView`.
private struct ChatScrollObserver: NSViewRepresentable {
    let controller: ChatScrollController

    func makeNSView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.onAttach = { [weak controller] scrollView in
            MainActor.assumeIsolated { controller?.attach(to: scrollView) }
        }
        return view
    }

    func updateNSView(_ nsView: ObserverView, context: Context) {
        nsView.attachIfPossible()
    }

    final class ObserverView: NSView {
        var onAttach: ((NSScrollView) -> Void)?
        private weak var attached: NSScrollView?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachIfPossible()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            attachIfPossible()
        }

        func attachIfPossible() {
            // Walk up to find an enclosing NSScrollView first.
            var cursor: NSView? = self
            while let current = cursor {
                if let sv = current as? NSScrollView {
                    if attached !== sv {
                        attached = sv
                        onAttach?(sv)
                    }
                    return
                }
                cursor = current.superview
            }
            // Fallback: if placed as a sibling/background of ScrollView, inspect the nearest superview's subtree.
            if let root = superview, let sv = Self.findScrollView(in: root) {
                if attached !== sv {
                    attached = sv
                    onAttach?(sv)
                }
            }
        }

        private static func findScrollView(in view: NSView) -> NSScrollView? {
            if let sv = view as? NSScrollView, sv.documentView != nil { return sv }
            for sub in view.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }
    }
}

private struct Messages: View {
    @EnvironmentObject var chat: ChatModel
    @StateObject private var scroller = ChatScrollController()

    /// Whether a running step or live thinking card is already displaying progress in the list.
    private var hasLiveStep: Bool {
        chat.items.contains { $0.kind == .step && $0.state == .running }
    }

    /// What the agent is on now: the step its plan marks in progress, or Thinking while waiting on the model.
    private var working: String {
        guard let plan = chat.items.last(where: { $0.kind == .plan })?.plan,
              let i = plan.firstIndex(where: { $0.status.lowercased().contains("progress") }) else { return "Thinking…" }
        return "Step \(i + 1) of \(plan.count): \(plan[i].text)"
    }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Block.group(chat.items, live: chat.running)) { block in
                        switch block {
                        case .item(let item): ChatRow(item: item)
                        case .steps(_, let steps): StepGroup(steps: steps)
                        }
                    }
                    if chat.running && !hasLiveStep {
                        HStack(spacing: 8) {
                            TransitIndicator()
                            Text(working).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint).lineLimit(1)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.ink.opacity(0.04)))
                        .padding(.top, 2)
                    }
                    Color.clear.frame(height: 10).id("end")
                }
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, 20).padding(.top, 16)
                .frame(maxWidth: .infinity)
                .background(ChatScrollObserver(controller: scroller))
            }
            .onChange(of: chat.active) { scroller.resetForThread(proxy: scroll) }
            .onChange(of: chat.items.count) {
                if chat.items.last?.kind == .user {
                    scroller.jumpToLatest(proxy: scroll)
                } else {
                    scroller.followIfActive(proxy: scroll)
                }
            }
            .onChange(of: chat.items.last?.text) { scroller.followIfActive(proxy: scroll) }
            .onChange(of: chat.items.last?.result) { scroller.followIfActive(proxy: scroll) }
            .onChange(of: chat.running) { _, isRunning in
                if isRunning { scroller.followIfActive(proxy: scroll) }
            }
            .onAppear { scroller.resetForThread(proxy: scroll) }
            .overlay(alignment: .bottom) {
                Group {
                    if scroller.showJumpToLatest {
                        JumpToLatestButton { scroller.jumpToLatest(proxy: scroll) }
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .animation(Motion.ease(0.14), value: scroller.showJumpToLatest)
            }
        }
    }
}

struct JumpToLatestButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Jump to latest", systemImage: "arrow.down")
        }
        .buttonStyle(SecondaryButton())
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.raised))
        .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
        .padding(.bottom, 12)
        .help("Scroll to the latest output and resume auto-scroll")
        .accessibilityLabel("Jump to latest")
    }
}

private struct ChatRow: View {
    let item: ChatItem
    @EnvironmentObject var chat: ChatModel
    @State private var showInstructions = false
    @State private var hovering = false

    /// The last message the person sent, which can be edited and sent again.
    private var isLastUser: Bool { chat.items.last { $0.kind == .user }?.id == item.id }
    /// The last answer of a turn, where Retry and "Copy chat from here" make sense. Answers read back from the engine
    /// carry their turn; one that does not is treated as ending its turn when no answer follows it before the next message.
    private var endsTurn: Bool {
        guard let i = chat.items.firstIndex(where: { $0.id == item.id }) else { return false }
        for next in chat.items[(i + 1)...] {
            if next.kind == .user { return true }
            if next.kind == .agent { return item.turn != nil && next.turn != item.turn }
        }
        return true
    }

    var body: some View {
        switch item.kind {
        case .user:
            VStack(alignment: .trailing, spacing: 6) {
                if !item.images.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(item.images.prefix(6), id: \.self) { path in
                            if let image = Images.load(path) {
                                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                    .frame(width: 88, height: 88).clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                if !item.files.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(item.files, id: \.self) { name in
                            Label(name, systemImage: Attachment(path: name).icon).font(.system(size: 12 * Theme.scale)).lineLimit(1)
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(Capsule().fill(Theme.ink.opacity(0.06)))
                        }
                    }
                }
                if !item.text.isEmpty {
                    Text(item.text).font(.system(size: 14 * Theme.scale)).lineSpacing(3).textSelection(.enabled)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.raised))
                        .frame(maxWidth: 520, alignment: .trailing)
                }
                if let instructions = item.result {
                    // A workflow: its name above, and the instructions it sent folded away.
                    Button(showInstructions ? "Hide the instructions" : "Show the instructions") { showInstructions.toggle() }
                        .buttonStyle(.plain).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                    if showInstructions {
                        Text(instructions).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).textSelection(.enabled)
                            .padding(12).frame(maxWidth: 520, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
                    }
                }
                actions(user: true)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.vertical, 4)
            .onHover { hovering = $0 }
        case .agent:
            VStack(alignment: .leading, spacing: 4) {
                MarkdownText(text: item.text).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
                // While the agent is still working, its latest message is not yet the end of the turn.
                if endsTurn, !(chat.running && item.id == chat.items.last(where: { $0.kind == .agent })?.id) { actions(user: false) }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
        case .plan:
            PlanCard(item: item)
        case .note:
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.tan).padding(.top, 2)
                MarkdownText(text: item.text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ink.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
        case .step:
            if let path = item.projectPath {
                StepRow(item: item)
                ProjectCard(path: path)
            } else {
                StepRow(item: item)
            }
        }
    }

    /// Copy, edit, retry and copying the chat. Always shown under an answer, as in Codex; under the person's own message,
    /// shown for the last one and while the pointer is over the others.
    private func actions(user: Bool) -> some View {
        let canChange = !chat.running
        return HStack(spacing: 2) {
            action("doc.on.doc", "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.result ?? item.text, forType: .string)
            }
            if user, isLastUser, canChange, item.result == nil {
                action("pencil", "Edit and send again") {
                    Task { @MainActor in
                        if let text = await chat.undo() { chat.draft = text }
                    }
                }
            }
            if !user, canChange, let last = chat.items.last(where: { $0.kind == .agent }), last.id == item.id,
               let question = chat.items.last(where: { $0.kind == .user }) {
                action("arrow.clockwise", "Ask again") {
                    Task { @MainActor in await chat.resend(question.result ?? question.text) }
                }
            }
            if !user, canChange, let turn = item.turn {
                action("arrow.triangle.branch", "Copy the chat up to here, to try something else") {
                    Task { @MainActor in await chat.fork(through: turn) }
                }
            }
        }
        .opacity(!user || hovering || isLastUser ? 1 : 0)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func action(_ icon: String, _ help: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: icon).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                .frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel(help)
    }
}

/// The agent's plan for a run, ticked off as it goes.
private struct PlanCard: View {
    let item: ChatItem

    private var done: Int { item.plan.filter { $0.status == "completed" }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Plan", systemImage: "list.bullet.clipboard").font(.system(size: 12.5 * Theme.scale, weight: .semibold))
                Spacer()
                Text("\(done) of \(item.plan.count) done").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            ForEach(Array(item.plan.enumerated()), id: \.offset) { _, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: step.status == "completed" ? "checkmark.circle.fill"
                          : step.status.lowercased().contains("progress") ? "circle.dotted.circle" : "circle")
                        .font(.system(size: 13 * Theme.scale))
                        .foregroundStyle(step.status == "completed" ? Theme.green
                                         : step.status.lowercased().contains("progress") ? Theme.accent : Theme.faint)
                        .frame(width: 16)
                    Text(step.text).font(.system(size: 13 * Theme.scale))
                        .foregroundStyle(step.status == "completed" ? Theme.dim : Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(padding: 14, radius: 12)
    }
}

/// Shown when the agent creates a project in a general chat.
private struct ProjectCard: View {
    let path: String
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        let project = store.projects.first { $0.path == path }
        let here = store.current?.path == path
        HStack(spacing: 12) {
            IconTile(name: "folder")
            VStack(alignment: .leading, spacing: 2) {
                Text(project?.name ?? URL(fileURLWithPath: path).lastPathComponent).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                Text(here ? "This chat is in this project now."
                     : store.current == nil ? "Project created. Open it and this chat moves in with it, as the project's first record."
                     : "Project created. Open it to work with its Sky page and case record beside the chat.")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if !here {
                Button("Open project") { app.bringChat(into: path) }
                .buttonStyle(PrimaryButton())
            }
        }
        .panel(padding: 12, radius: 12)
    }
}

/// A finished run of steps, folded into one line.
private struct StepGroup: View {
    let steps: [ChatItem]
    @State private var open = false
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { open.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.stack.3d.up").frame(width: 18)
                    Text("\(steps.count) steps")
                    let failed = steps.filter { $0.state == .failed }.count
                    if failed > 0 { Text("· \(failed) did not work").foregroundStyle(Theme.amber) }
                    if !open, let last = steps.last {
                        Text("· " + last.text).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 8.5 * Theme.scale, weight: .bold)).foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                    Spacer(minLength: 0)
                }
                .font(.system(size: 13 * Theme.scale)).foregroundStyle(hover ? Theme.text : Theme.dim)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("Show every step of this run")

            if open {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(steps) { StepRow(item: $0) }
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
            }
        }
    }
}

/// Live, collapsible chain-of-thought reasoning card. Opens automatically while thinking and folds neatly once done.
private struct ThinkingRow: View {
    let item: ChatItem
    @State private var open: Bool
    @State private var hover = false

    init(item: ChatItem) {
        self.item = item
        _open = State(initialValue: item.state == .running)
    }

    private var bodyText: String {
        (item.result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var previewLine: String {
        let first = bodyText.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        return first.count > 90 ? String(first.prefix(89)) + "…" : first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(Motion.ease(0.14)) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Group {
                        if item.state == .running {
                            TransitIndicator(size: 12)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5 * Theme.scale, weight: .medium))
                                .foregroundStyle(Theme.tan)
                        }
                    }
                    .frame(width: 20)
                    Text(item.state == .running ? "Thinking" : "Thought it through")
                        .font(.system(size: 12.5 * Theme.scale, weight: .medium))
                        .foregroundStyle(item.state == .running || hover ? Theme.text : Theme.dim)
                    if !open, !previewLine.isEmpty {
                        Text(previewLine)
                            .font(.system(size: 12 * Theme.scale))
                            .foregroundStyle(Theme.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8.5 * Theme.scale, weight: .bold))
                        .foregroundStyle(Theme.faint)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.ink.opacity(hover || open ? 0.05 : 0.025)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line.opacity(open ? 0.8 : 0.4)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }

            if open, !bodyText.isEmpty {
                ScrollView {
                    Text(bodyText)
                        .font(.system(size: 12.5 * Theme.scale))
                        .foregroundStyle(Theme.dim)
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: item.state == .running ? 200 : 320)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.03)))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1).fill(Theme.tan.opacity(item.state == .running ? 0.8 : 0.35))
                        .frame(width: 2)
                        .padding(.vertical, 8)
                }
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line.opacity(0.6)))
                .padding(.leading, 10)
            }
        }
        .onChange(of: item.state) { _, newState in
            if newState == .done {
                withAnimation(Motion.ease(0.18)) { open = false }
            } else if newState == .running {
                withAnimation(Motion.ease(0.14)) { open = true }
            }
        }
    }
}

/// One thing the agent did. Click it to see the tool, what it was given and what came back.
private struct StepRow: View {
    let item: ChatItem
    @State private var open = false
    @State private var hover = false

    private var expandable: Bool { !item.details.isEmpty || !(item.result ?? "").isEmpty || !item.images.isEmpty }

    /// Convert past-tense step descriptions ("Picked …", "Checked …") into active phrasing while running.
    static func liveTitle(for text: String, running: Bool) -> String {
        guard running else { return text }
        let rewrites: [(String, String)] = [
            ("Picked ", "Picking "),
            ("Checked ", "Checking "),
            ("Fetched ", "Fetching "),
            ("Searched ", "Searching "),
            ("Listed ", "Listing "),
            ("Measured ", "Measuring "),
            ("Saved ", "Saving "),
            ("Revealed ", "Revealing "),
            ("Wrote ", "Writing "),
            ("Read ", "Reading "),
            ("Ran ", "Running "),
            ("Looked ", "Looking "),
            ("Started ", "Starting "),
            ("Opened ", "Opening "),
            ("Built ", "Building "),
            ("Folded ", "Folding "),
            ("Plotted ", "Plotting "),
            ("Computed ", "Computing "),
            ("Screened ", "Screening "),
            ("Estimated ", "Estimating "),
            ("Propagated ", "Propagating "),
            ("Evaluated ", "Evaluating "),
        ]
        for (past, active) in rewrites where text.hasPrefix(past) {
            return active + text.dropFirst(past.count)
        }
        return text
    }

    private var parsedDetails: [(key: String, value: String)] {
        item.details.compactMap { line in
            guard let idx = line.firstIndex(of: ":") else { return nil }
            let k = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let v = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            return k.isEmpty ? nil : (k, v)
        }
    }

    private var inlineSummary: String? {
        guard !open, let first = parsedDetails.first else { return nil }
        let s = "\(first.key): \(first.value)"
        return s.count > 36 ? String(s.prefix(35)) + "…" : s
    }

    var body: some View {
        if item.tool == "thinking" {
            ThinkingRow(item: item)
        } else {
            toolBody
        }
    }

    private var toolBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { if expandable { withAnimation(Motion.ease(0.14)) { open.toggle() } } } label: {
                HStack(spacing: 8) {
                    Group {
                        if item.state == .running {
                            TransitIndicator(size: 12)
                        } else {
                            Glyph(name: item.icon, size: 13 * Theme.scale)
                        }
                    }
                    .frame(width: 20)
                    Text(Self.liveTitle(for: item.text, running: item.state == .running))
                        .font(.system(size: 13 * Theme.scale, weight: item.state == .running ? .medium : .regular))
                        .lineLimit(open ? 3 : 1)
                        .multilineTextAlignment(.leading)
                    if let summary = inlineSummary {
                        Text(summary)
                            .font(.system(size: 11.5 * Theme.scale))
                            .foregroundStyle(Theme.faint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    if item.state == .running {
                        Text("Running")
                            .font(.system(size: 11 * Theme.scale, weight: .medium))
                            .foregroundStyle(Theme.tan)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.tan.opacity(0.14)))
                    } else if item.state == .failed {
                        Text("Failed")
                            .font(.system(size: 11 * Theme.scale, weight: .medium))
                            .foregroundStyle(Theme.amber)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(Capsule().fill(Theme.amber.opacity(0.14)))
                    }
                    if expandable {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5 * Theme.scale, weight: .bold))
                            .foregroundStyle(Theme.faint)
                            .rotationEffect(.degrees(open ? 90 : 0))
                    }
                }
                .foregroundStyle(item.state == .failed ? Theme.amber : (item.state == .running || hover) ? Theme.text : Theme.dim)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.ink.opacity(hover || open || item.state == .running ? 0.045 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }

            if open {
                VStack(alignment: .leading, spacing: 10) {
                    if let tool = item.tool {
                        HStack(spacing: 8) {
                            Text(tool)
                                .font(.system(size: 11.5 * Theme.scale, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.dim)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Capsule().fill(Theme.ink.opacity(0.06)))
                            Spacer(minLength: 0)
                            Text(item.state == .running ? "In progress" : item.state == .failed ? "Failed" : "Completed")
                                .font(.system(size: 11 * Theme.scale))
                                .foregroundStyle(item.state == .failed ? Theme.amber : Theme.faint)
                        }
                    }
                    if !parsedDetails.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(parsedDetails.enumerated()), id: \.offset) { _, pair in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(pair.key)
                                        .font(.system(size: 11.5 * Theme.scale, weight: .medium))
                                        .foregroundStyle(Theme.faint)
                                    Text(pair.value)
                                        .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                                        .foregroundStyle(Theme.text)
                                        .lineLimit(3)
                                }
                            }
                        }
                    } else if !item.details.isEmpty {
                        Text(item.details.joined(separator: "\n"))
                            .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                            .foregroundStyle(Theme.dim)
                            .lineLimit(12)
                    }
                    if let result = item.result, !result.isEmpty {
                        Hairline()
                        ScrollView {
                            Text(String(result.prefix(2400)))
                                .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                                .foregroundStyle(Theme.dim)
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 220)
                    }
                    ForEach(item.images, id: \.self) { path in picture(path, height: 280) }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel(padding: 12, radius: 10)
                .padding(.leading, 10)
            } else if item.showsImage, let path = item.images.first {
                picture(path, height: 150).padding(.leading, 10)
            }
        }
    }

    @ViewBuilder private func picture(_ path: String, height: CGFloat) -> some View {
        if let image = Images.load(path) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                .frame(maxHeight: height).clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }
}

// MARK: - Empty chat

/// What a new chat shows: the workflows that make sense right now, and a few questions to try.
private struct EmptyChat: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    private var flows: [ToolGuide.Workflow] {
        let all = ToolGuide.workflows
        guard store.current != nil else { return all.filter { $0.scope == .general && $0.id != "research" } }
        let ready = all.filter { $0.scope == .project && app.state(of: $0).ready }
        return ready.filter { ["full", "terrain", "screen", "check"].contains($0.id) }
    }

    private var heading: (String, String) {
        if store.current == nil {
            return ("What are you looking for?", "Every chat has the astronomy tools, so the agent can look things up in the public archives as it answers.")
        }
        return ("What next?", "Tell the agent what to do, or run the next part of the search.")
    }

    /// Questions that show what the tools can answer before there is a project.
    private let questions: [(String, String)] = [
        ("sky.transit", "Which TESS sectors observed TIC 1504460, and what do they show?"),
        ("sparkles", "How fast does WISE 0855-0714 move across the sky?"),
        ("books.vertical", "Which public archives hold TESS and NEOWISE data, and what is in each?"),
        ("doc.text", "What has been published about stars that dipped twice in TESS?"),
    ]

    var body: some View {
        if store.current != nil { ProjectOverview() } else { generalStart }
    }

    private var generalStart: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 8) {
                        if store.current == nil { TransitMark(lively: true).frame(width: 50, height: 36).padding(.bottom, 4) }
                        Text(heading.0).font(.system(size: 26 * Theme.scale, weight: .semibold))
                        Text(heading.1).font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.dim).multilineTextAlignment(.center).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 520)
                    }
                    if store.current == nil { general }
                }
                .padding(.horizontal, 24).padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var general: some View {
        // One main action, then four equal choices in two even columns (EASE_LOOP E3): nothing hangs on its own.
        VStack(alignment: .leading, spacing: 16) {
            StartChoices()
            VStack(alignment: .leading, spacing: 4) {
                Text("Or ask a question").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint).padding(.leading, 10)
                VStack(spacing: 0) {
                    ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                        if index > 0 { Hairline().padding(.leading, 40) }   // aligns under an icon
                        Button { app.ask(question.1) } label: {
                            HStack(spacing: 12) {
                                Glyph(name: question.0, size: 13 * Theme.scale)
                                    .foregroundStyle([Theme.tan, Theme.sky, Theme.green, Theme.clay][index % 4]).frame(width: 18)
                                Text(question.1).font(.system(size: 13.5 * Theme.scale)).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Image(systemName: "arrow.right").font(.system(size: 10 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(RowButton())
                    }
                }
                .padding(4).panel(radius: 12)
            }
        }
        .frame(maxWidth: 640)
    }
}

/// A card that starts something: an icon, a title, and one or two lines on what happens.
struct StartTile: View {
    let icon: String, title: String, text: String
    var strong = false
    /// The card's own colour: its icon, a faint wash, and its edge under the pointer.
    var tint: Color = Theme.tan
    /// Larger words, for the welcome guide.
    var grow: CGFloat = 1
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Group {
                if strong {
                    HStack(alignment: .center, spacing: 14) {
                        IconTile(name: icon, size: 42, tint: tint)
                        words
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.right").font(.system(size: 13 * Theme.scale, weight: .semibold)).foregroundStyle(tint)
                            .offset(x: hover ? 3 : 0)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            IconTile(name: icon, size: 30, tint: tint)
                            Spacer()
                            Image(systemName: "arrow.right").font(.system(size: 11 * Theme.scale, weight: .semibold)).foregroundStyle(tint)
                                .opacity(hover ? 1 : 0).offset(x: hover ? 0 : -4)
                        }
                        words
                    }
                }
            }
            .padding(strong ? 18 : 14).frame(maxWidth: .infinity, minHeight: strong ? 0 : 118, maxHeight: strong ? nil : .infinity, alignment: .topLeading)
            // The main card carries a warm wash and its edge. The others keep the page's own surface, with their colour
            // in the icon and, under the pointer, in a faint wash and the edge: four full washes side by side clashed.
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [tint.opacity(strong ? 0.14 : hover ? 0.12 : 0.03), tint.opacity(0.01)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(strong ? (hover ? 0.85 : 0.45) : hover ? 0.6 : 0))
            }
            .surface(hover: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: (strong ? 15.5 : 13.5) * grow * Theme.scale, weight: .semibold))
            Text(text).font(.system(size: 12.5 * grow * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Message box

/// The names of the thinking steps. The steps on offer, what each is for and which is the default come from the model list.
enum Effort {
    static func label(_ id: String) -> String {
        id == "xhigh" ? "Extra high" : id.prefix(1).uppercased() + id.dropFirst()
    }

    /// The model list's own line about a step, with a mark on the model's default.
    static func note(_ id: String, for model: ModelInfo) -> String {
        let note = model.effortNotes[id] ?? ""
        let standard = id == model.defaultEffort ? "The default for \(model.name)." : ""
        return [note.isEmpty || note.hasSuffix(".") ? note : note + ".", standard].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// One pill for the model and how hard it thinks. It opens a slider for effort, with the model list behind the name.
struct ModelControl: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    @EnvironmentObject var claude: ClaudeHarness
    @State private var open = false

    private var onLocal: Bool { ModelInfo.viaLocalAPI(app.model?.id ?? "") }
    private var onClaude: Bool { ModelInfo.viaClaudeHarness(app.model?.id ?? "") }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 6) {
                if onLocal {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 11 * Theme.scale, weight: .medium))
                        .foregroundStyle(Theme.tan)
                }
                Text(app.modelName).foregroundStyle(Theme.text).lineLimit(1).layoutPriority(1)
                if onLocal {
                    Text("Local").foregroundStyle(Theme.tan).lineLimit(1)
                } else {
                    // Show Codex label only when multiple providers are active and the model name does not already say it.
                    let harnessCount = (engine.account != nil ? 1 : 0) + (claude.loggedIn ? 1 : 0) + (app.hasLocalModel ? 1 : 0)
                    if harnessCount > 1, !onClaude {
                        Text(app.activeHarnessName).foregroundStyle(Theme.tan).lineLimit(1)
                    }
                }
                // The effort gives way first when the box is narrow, so the model's name stays whole.
                if let effort = app.activeEffort { Text(Effort.label(effort)).foregroundStyle(Theme.faint).lineLimit(1) }
                Image(systemName: "chevron.down").font(.system(size: 8.5 * Theme.scale, weight: .bold)).foregroundStyle(Theme.dim)
            }
            .font(.system(size: 12.5 * Theme.scale))
            .padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(Theme.ink.opacity(open ? 0.12 : 0.06)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Running on \(app.activeHarnessName). Choose the model and how hard it thinks.")
        .onChange(of: app.pickerRequest) { _, request in
            guard request != nil else { return }
            open = true
            app.pickerRequest = nil
        }
        .popover(isPresented: $open, arrowEdge: .top) {
            // The model list comes first; how hard the chosen model thinks is set at the top of the same panel.
            VStack(spacing: 0) {
                if let model = app.model, let effort = app.activeEffort {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Thinking").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
                            Spacer()
                            Text(Effort.label(effort)).font(.system(size: 13 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.accent)
                        }
                        StepSlider(steps: model.efforts, value: Binding(get: { effort }, set: { app.effort = $0 }), showLabels: false)
                        Text(Effort.note(effort, for: model)).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
                    Hairline()
                }
                ModelList(models: app.availableModels, current: app.model?.id, recent: app.recentModels) { model in
                    app.modelID = model.id
                    open = false
                }
            }
            .frame(width: 300)
            .foregroundStyle(Theme.text)
            .popoverSurface()
        }
    }
}

struct Composer: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var chat: ChatModel
    @EnvironmentObject var claude: ClaudeHarness
    @EnvironmentObject var store: ProjectStore
    @State private var showFlows = false
    @State private var showWhere = false
    @State private var showAttach = false
    @State private var dropping = false
    /// The highlighted row in the command list, and the draft at which Escape closed it.
    @State private var selected = 0
    @State private var dismissed: String?
    @State private var keys: Any?
    /// What "@" can point at in the open project, read when the list opens, and the mentions picked so far.
    @State private var pool: [Mention] = []
    @State private var picked: [Mention] = []
    @State private var dialHover = false
    @FocusState private var focused: Bool

    private var commands: [SlashCommand] { dismissed == chat.draft ? [] : SlashCommands.matches(chat.draft) }
    private var mentions: [Mention] {
        guard dismissed != chat.draft, let q = Mentions.query(chat.draft) else { return [] }
        return Mentions.matches(q, in: pool)
    }
    /// How many rows the open list has, commands or mentions.
    private var listCount: Int { commands.isEmpty ? mentions.count : commands.count }
    /// The mentions picked that are still in the draft, shown as chips.
    private var shownMentions: [Mention] { picked.filter { chat.draft.contains("@" + $0.label) } }
    /// Text typed on Home that reads like a place name: short, no question, not a command.
    private var typedPlace: String? {
        guard app.route == .home else { return nil }
        let text = chat.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = text.split(separator: " ")
        guard (1...5).contains(words.count), text.count >= 3, !text.contains("?"), !text.hasPrefix("/"), !text.hasPrefix("@") else { return nil }
        let asks = ["what", "how", "why", "which", "where", "who", "can", "should", "show", "find", "tell", "help", "is", "are", "do", "list"]
        return asks.contains(words[0].lowercased()) ? nil : text
    }

    private var canSend: Bool {
        !chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !chat.attachments.isEmpty
    }

    private var placeholder: String {
        if chat.running { return "Steer the run" }
        return store.current == nil ? "Ask about a star, a survey, or what to look for" : "Ask the agent to search, check or explain"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !commands.isEmpty { commandList }
            else if !mentions.isEmpty { mentionList }
            else if let place = typedPlace {
                // On Home, a short name or position can be looked up in one press, or opened as a project.
                HStack(spacing: 8) {
                    if app.placeBusy != nil { TransitIndicator(size: 13) } else {
                        Image(systemName: "sparkle").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.tan)
                    }
                    Text(app.placeBusy.map { "Looking up \($0)" } ?? app.placeProblem ?? place)
                        .font(.system(size: 13 * Theme.scale, weight: .medium)).foregroundStyle(app.placeProblem == nil ? Theme.text : Theme.amber)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button { app.whatIs(place) } label: { Label("What is this star?", systemImage: "eye") }.buttonStyle(SecondaryButton())
                        .help("The agent looks \(place) up: what the catalogues call it, which surveys observed it and whether it is already known. No project is made.")
                    Button { chat.draft = ""; app.startProject(at: place) } label: { Label("Start a project", systemImage: "star.circle") }
                        .buttonStyle(PrimaryButton())
                        .help("Opens New project with \(place) looked up, to make its project. Return asks the agent instead.")
                }
                .disabled(app.placeBusy != nil)
                .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.06)))
            }
            if !chat.attachments.isEmpty || !shownMentions.isEmpty { chips }
            if let example = chat.example {
                // A request placed here from a card: say what it is, and that nothing has been sent.
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb").font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.tan)
                    Text("\(example.about). Change it if you like, then press Return to send it.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("Clear") { chat.draft = ""; chat.example = nil }.buttonStyle(SecondaryButton())
                }
                .padding(.leading, 10).padding(.trailing, 4).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.tan.opacity(0.08)))
            }
            TextField(placeholder, text: $chat.draft, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...8).font(.system(size: 14 * Theme.scale))
                .focused($focused).onSubmit { listCount == 0 ? send() : runSelected() }
                .padding(.horizontal, 4)
            ViewThatFits(in: .horizontal) {
                controls(wide: true)
                controls(wide: false)
            }
        }
        .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 10)
        .background(RoundedRectangle(cornerRadius: 24).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(dropping ? Theme.accent : Theme.line, lineWidth: dropping ? 1.5 : 1))
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in chat.attach(url.path) }
                }
            }
            return true
        }
        .onAppear { focused = true }
        .onChange(of: chat.draft) { _, draft in
            if app.placeProblem != nil { app.placeProblem = nil }
            if Mentions.query(draft) != nil, pool.isEmpty { pool = Mentions.pool(store: store) }
            if Mentions.query(draft) == nil, commands.isEmpty { pool = [] }
            // A command typed in full is the one Return runs, even when it can't run yet: it then says why. Otherwise the
            // first command that can run is highlighted.
            let typed = SlashCommands.parse(draft)?.name
            selected = commands.isEmpty ? 0
                : commands.firstIndex { $0.id == typed } ?? commands.firstIndex { app.unavailable($0) == nil } ?? 0
            if dismissed != draft { dismissed = nil }
            if draft.isEmpty { picked = [] }
            if let example = chat.example, draft != example.text { chat.example = nil }
        }
        .onChange(of: listCount == 0) { _, empty in empty ? stopKeys() : startKeys() }
        .onDisappear { stopKeys() }
    }

    // MARK: @ mentions

    private var mentionList: some View {
        let list = mentions
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, m in
                        Button { selected = index; runSelected() } label: {
                            HStack(spacing: 10) {
                                Image(systemName: m.icon).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.tan).frame(width: 16)
                                Text(m.label).font(.system(size: 13 * Theme.scale, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                                Text(m.detail).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(m.kind.rawValue).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                            }
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(index == selected ? Theme.ink.opacity(0.09) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(m.id)
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(list.count) * 31, 280))
            .onChange(of: selected) { _, i in if list.indices.contains(i) { proxy.scrollTo(list[i].id) } }
        }
        .padding(.bottom, 2)
    }

    // MARK: slash commands

    private var commandList: some View {
        let list = commands
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, c in
                        let reason = app.unavailable(c)
                        Button { selected = index; runSelected() } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(c.name).font(.system(size: 13 * Theme.scale, weight: .medium, design: .monospaced))
                                    .foregroundStyle(reason == nil ? Theme.text : Theme.faint)
                                if let arg = c.argument {
                                    Text(arg).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                }
                                Text(c.summary).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(reason == nil ? Theme.dim : Theme.faint).lineLimit(1)
                                Spacer(minLength: 8)
                                if let reason { Text(reason).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).lineLimit(1) }
                            }
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(index == selected ? Theme.ink.opacity(0.09) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(c.id)
                    }
                }
            }
            .frame(maxHeight: min(CGFloat(list.count) * 31, 280))
            .onChange(of: selected) { _, i in if list.indices.contains(i) { proxy.scrollTo(list[i].id) } }
        }
        .padding(.bottom, 2)
    }

    private func runSelected() {
        if commands.isEmpty {
            let list = mentions
            guard list.indices.contains(selected) else { return }
            let m = list[selected]
            chat.draft = Mentions.insert(m, into: chat.draft)
            if !picked.contains(m) { picked.append(m) }
            return
        }
        let list = commands
        guard list.indices.contains(selected), let (_, argument) = SlashCommands.parse(chat.draft) else { return }
        run(list[selected], argument: argument)
    }

    /// Run a command, or say why it can't run, or ask for the text it needs.
    private func run(_ c: SlashCommand, argument: String) {
        if let reason = app.unavailable(c) {
            chat.draft = ""
            app.explainUnavailable(c, reason)
            return
        }
        if c.needsArgument && argument.isEmpty {
            chat.draft = c.name + " "
            dismissed = chat.draft
            return
        }
        chat.draft = ""
        app.perform(c, argument: argument)
    }

    /// While the command list is open, the arrow keys move through it, Tab fills in the name and Escape closes it.
    private func startKeys() {
        guard keys == nil else { return }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard focused, listCount > 0 else { return event }
            switch event.keyCode {
            case 126: selected = max(0, selected - 1); return nil
            case 125: selected = min(listCount - 1, selected + 1); return nil
            case 53: dismissed = chat.draft; return nil
            case 48:
                if commands.indices.contains(selected) { chat.draft = commands[selected].name + " " } else { runSelected() }
                return nil
            case 36, 76: runSelected(); return nil
            default: return event
            }
        }
    }

    private func stopKeys() {
        if let keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shownMentions) { m in
                    HStack(spacing: 6) {
                        Image(systemName: m.icon).font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.tan)
                        Text("@" + m.label).font(.system(size: 12 * Theme.scale)).lineLimit(1).frame(maxWidth: 180, alignment: .leading)
                        Button {
                            chat.draft = chat.draft.replacingOccurrences(of: "@" + m.label, with: m.label)
                            picked.removeAll { $0 == m }
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 9 * Theme.scale, weight: .bold)).foregroundStyle(Theme.dim)
                                .frame(width: 16, height: 16).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Keep the words, drop the link")
                    }
                    .padding(.horizontal, 10).frame(height: 30)
                    .background(Capsule().fill(Theme.tan.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(Theme.tan.opacity(0.3)))
                    .help(m.reference)
                }
                ForEach(chat.attachments) { file in
                    HStack(spacing: 8) {
                        if file.kind == .image, let image = Images.load(file.path) {
                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            Image(systemName: file.icon).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.tan).frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.ink.opacity(0.07)))
                        }
                        Text(file.name).font(.system(size: 12 * Theme.scale)).lineLimit(1).frame(maxWidth: 150, alignment: .leading)
                        Button { chat.attachments.removeAll { $0 == file } } label: {
                            Image(systemName: "xmark").font(.system(size: 9 * Theme.scale, weight: .bold)).foregroundStyle(Theme.dim)
                                .frame(width: 18, height: 18).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Remove")
                    }
                    .padding(.leading, 4).padding(.trailing, 6).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.05)))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
                }
            }
        }
    }

    private func controls(wide: Bool) -> some View {
        HStack(spacing: 2) {
            // With nothing selected in the project there is one thing to attach, so the button goes straight to it.
            Button { if attachChoices.count > 1 { showAttach.toggle() } else { attachFiles() } } label: {
                Image(systemName: "plus").font(.system(size: 15 * Theme.scale, weight: .medium)).foregroundStyle(Theme.dim)
                    .frame(width: 30, height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Attach images, video, audio or any file. You can also drop files here.")
            .accessibilityLabel("Attach")
            .popover(isPresented: $showAttach, arrowEdge: .top) {
                MenuPanel(entries: attachChoices, width: 280) { showAttach = false }.popoverSurface()
            }

            Button { showFlows.toggle() } label: {
                HStack(spacing: 4) {
                    Glyph(name: "sky.transit", size: 12.5 * Theme.scale)
                    if wide { Text("Workflows").font(.system(size: 12.5 * Theme.scale)) }
                }
                .foregroundStyle(Theme.dim).padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Run a workflow")
            .popover(isPresented: $showFlows, arrowEdge: .top) {
                WorkflowMenu { showFlows = false }.withApp(app).popoverSurface()
            }

            // Before the first message, say where the chat will go and let the person move it.
            if chat.active == nil && !chat.running {
                Button { showWhere.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.current == nil ? "bubble.left" : "folder").font(.system(size: 11.5 * Theme.scale))
                        // In a narrow box the icon alone says where; the model's name needs the room.
                        if wide { Text(chipName).font(.system(size: 12.5 * Theme.scale)).lineLimit(1) }
                        Image(systemName: "chevron.down").font(.system(size: 9 * Theme.scale, weight: .semibold))
                    }
                    .foregroundStyle(Theme.dim).padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(store.current == nil ? "This chat belongs to no project. Choose one to start it there."
                                           : "This chat starts in \(store.current!.name). Choose No project for a chat of its own.")
                .accessibilityLabel("Project: \(store.current?.name ?? "No project")")
                .popover(isPresented: $showWhere, arrowEdge: .top) {
                    MenuPanel(entries: whereChoices, width: 340) { showWhere = false }.popoverSurface()
                }
            }

            Spacer(minLength: 4)

            if chat.preparing {
                TransitIndicator().padding(.trailing, 4).help("Reading the attachments")
            }
            let onClaude = ModelInfo.viaClaudeHarness(app.model?.id ?? "")
            let onLocal = ModelInfo.viaLocalAPI(app.model?.id ?? "")
            let activeLeft = onLocal ? nil : (onClaude ? claude.usageLeft : chat.usageLeft)
            if let left = activeLeft {
                // How much of the active harness's plan is left, as a dial in the box rather than a line under it.
                Button { app.settingsSection = .account; app.show(.settings) } label: { UsageDial(left: left).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .onHover { dialHover = $0 }
                    .overlay(alignment: .top) {
                        if dialHover {
                            Text(onClaude ? "\(left)% of your Claude usage window is left\(claude.usageNote.map { " (\($0))" } ?? "")"
                                 : "\(left)% of your ChatGPT plan's usage is left")
                                .font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(Theme.text).fixedSize()
                                .padding(.horizontal, 10).frame(height: 26)
                                .background(Capsule().fill(Theme.pop).shadow(color: .black.opacity(0.35), radius: 8, y: 2))
                                .overlay(Capsule().strokeBorder(Theme.line))
                                .offset(y: -32)   // aligns just above the dial
                                .allowsHitTesting(false).transition(.opacity)
                        }
                    }
                    .animation(Motion.ease(0.12), value: dialHover)
                    .accessibilityHint("Opens your account in Settings")
            } else if onClaude, claude.loggedIn {
                Button { app.settingsSection = .account; app.show(.settings) } label: {
                    Text(claude.plan.map { "Claude \($0.capitalized)" } ?? "Claude Code")
                        .font(.system(size: 11.5 * Theme.scale, weight: .medium)).foregroundStyle(Theme.dim)
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Capsule().fill(Theme.ink.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("Running on Claude Code (\(claude.account ?? "signed in")). Click to manage accounts.")
            }
            ModelControl().layoutPriority(1)
            // A run can always be stopped, even with words in the box; the words then go to the agent with Send.
            if chat.running {
                Button { Task { await chat.stop() } } label: {
                    Image(systemName: "stop.fill").font(.system(size: 11 * Theme.scale)).foregroundStyle(.black)
                        .frame(width: 30, height: 30).background(Circle().fill(Theme.primary))
                }
                .buttonStyle(.plain).help("Stop the run").accessibilityLabel("Stop the run").padding(.leading, 6)
            }
            if !chat.running || canSend {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 13 * Theme.scale, weight: .bold)).foregroundStyle(.black)
                        .frame(width: 30, height: 30).background(Circle().fill(canSend ? Color.white : Theme.ink.opacity(0.25)))
                }
                .buttonStyle(.plain).disabled(!canSend).padding(.leading, 6)
                .help(chat.running ? "Send this to the running agent" : "Send")
            }
        }
    }

    /// The open project's name, short enough to sit beside Workflows.
    private var chipName: String {
        guard let name = store.current?.name else { return "No project" }
        return name.count > 28 ? String(name.prefix(27)) + "…" : name
    }

    /// Where a new chat goes: no project, or one of the projects in the list, the open one ticked.
    private var whereChoices: [MenuEntry] {
        var out: [MenuEntry] = [.header("Start this chat in"),
                                MenuEntry(title: "No project", icon: "bubble.left", checked: store.current == nil) { app.newChat() },
                                MenuEntry(title: "A new project…", icon: "plus") { app.startProject() }]
        out.append(.divider)
        // Your own projects, newest first.
        for project in store.projects.prefix(12) {
            out.append(MenuEntry(title: project.name, icon: "folder", checked: project == store.current) {
                if project != store.current { app.open(project) }
            })
        }
        return out
    }

    private func send() {
        guard canSend else { return }
        // A command typed in full runs on Return even when its list was closed; a word after / that names no command
        // says so, rather than going to the model. A path such as /Users/... is still sent as text.
        if let (name, argument) = SlashCommands.parse(chat.draft), !name.isEmpty, name.allSatisfy({ $0.isLetter || $0 == "-" }) {
            if let c = SlashCommands.all.first(where: { $0.id == name }) { run(c, argument: argument); return }
            chat.draft = ""
            app.route = .chat
            chat.note("There is no /\(name) command. Type / to see them all, or /help for the list with shortcuts.")
            return
        }
        let text = Mentions.expand(chat.draft, with: picked)
        chat.draft = ""
        picked = []
        app.ask(text)
    }

    /// What the + button offers: files from this Mac.
    private var attachChoices: [MenuEntry] {
        [MenuEntry(title: "Files from this Mac…", icon: "paperclip", action: attachFiles)]
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = "Images, video, audio, or any file the agent should read."
        if panel.runModal() == .OK { panel.urls.forEach { chat.attach($0.path) } }
    }
}

/// The workflows that fit the open chat. Picking one starts it.
private struct WorkflowMenu: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    let close: () -> Void

    private var flows: [ToolGuide.Workflow] {
        ToolGuide.workflows.filter { $0.scope == (store.current == nil ? .general : .project) }
    }

    /// Each workflow says what it does on a second line, or why it cannot run; where it stands is on the right.
    private var entries: [MenuEntry] {
        var out: [MenuEntry] = [.header(store.current == nil ? "Workflows" : "Workflows for this project")]
        out += flows.map { flow in
            let state = app.state(of: flow)
            let done = state.note == "Done" || state.note == "All decided"
            return MenuEntry(title: flow.title, icon: flow.icon, detail: flow.summary, note: state.ready && !state.note.isEmpty ? state.note : nil,
                             blocked: state.ready ? nil : done ? "Nothing left to do." : state.note + ".") { app.run(flow) }
        }
        out.append(.divider)
        out.append(MenuEntry(title: "Open the Toolbox", icon: "wrench.and.screwdriver") { app.show(.toolbox) })
        return out
    }

    var body: some View {
        MenuPanel(entries: entries, width: 460, maxHeight: max(300, min(560, app.windowSize.height - 160)), close: close)
    }
}


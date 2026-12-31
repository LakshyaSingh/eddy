import LimitViews
import SwiftUI
import EddyCore

/// Everything about one session, over whatever page it was opened from: your messages on the left, the chosen one on the right.
struct SessionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var whole: SessionSummary?
    @State private var story = SessionStory()
    @State private var days: [Day] = []
    /// The message on the right. Without one it is the whole session.
    @State private var chosen: String?
    /// Why the session cannot be continued, if so.
    @State private var obstacle: String?

    struct Day: Identifiable { let id: Date, turns: [SessionTurn], cost: Double }

    var body: some View {
        let session = app.library.sessions[id], whole = whole ?? SessionSummary(id: id)
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ProjectIcon(project: session?.project ?? "", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session?.title ?? "Untitled session").font(.system(size: 21, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink).lineLimit(1).help(session?.title ?? "")
                    Text("\(session?.project ?? "Unknown project"), \(session?.agent.name ?? "Agent")\(self.whole == nil ? "" : ", \(DateInterval(start: whole.first, end: max(whole.first, whole.last) + 1).days)")").font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                Spacer(minLength: 16)
                Continue(session: session, obstacle: obstacle)
                Button { dismiss() } label: { RoundIcon("xmark") }.buttonStyle(PressStyle()).accessibilityLabel("Close")
            }
            .padding(24)
            Theme.hairline.frame(height: 1)
            HStack(spacing: 0) {
                list(whole).frame(width: 318)
                Theme.hairline.frame(width: 1)
                Group {
                    if let i = story.turns.firstIndex(where: { $0.id == chosen }) {
                        Message(story: story, index: i, agent: session?.agent.name ?? "The agent", total: whole.totals, logged: logged(whole)) { choose($0) }.id(chosen)
                    } else {
                        Overview(session: whole, story: story, agent: session?.agent.name ?? "The agent", logged: logged(whole), obstacle: obstacle)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .frame(width: 880, height: 600)
        .background(Theme.card)
        .escapes()
        .onAppear(perform: read)
        .onChange(of: app.version) { read() }
        .onChange(of: studio.promptsRead) { read() }
        .task { await studio.loadPrompts(app); read() }
    }

    private func logged(_ s: SessionSummary) -> Bool { s.totals.tokens.total > 0 }

    private func read() {
        let entries = app.library.entries.filter { $0.session == id }
        whole = Analytics.sessions(entries).first
        obstacle = app.library.sessions[id].map(\.obstacle) ?? "This session is not on record."
        story = SessionStory(prompts: studio.prompts(in: id), entries: entries, summaries: studio.summaries[id] ?? [])
        days = Dictionary(grouping: story.turns) { Calendar.current.startOfDay(for: $0.prompt.time) }
            .map { Day(id: $0.key, turns: $0.value, cost: $0.value.reduce(0) { $0 + $1.cost }) }.sorted { $0.id < $1.id }
    }

    private func choose(_ turn: String?) { withAnimation(.smooth(duration: 0.18)) { chosen = turn } }

    /// One message up or down. Above the first is the whole session.
    private func step(_ by: Int) {
        let now = story.turns.firstIndex { $0.id == chosen } ?? -1, next = now + by
        guard next >= -1, next < story.turns.count else { return }
        choose(next < 0 ? nil : story.turns[next].id)
    }

    private func list(_ whole: SessionSummary) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ListRow(chosen: chosen == nil, pick: { choose(nil) }) {
                        KindIcon(symbol: "square.stack.fill", color: Theme.quiet)
                        Text("Whole session").fontWeight(.medium)
                        Spacer(minLength: 0)
                    }
                    .id("whole")
                    ForEach(days) { day in
                        HStack {
                            Text(day.id.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            Spacer()
                            if logged(whole) { Text(Format.money(day.cost)).monospacedDigit() }
                        }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.quiet).padding(.horizontal, 10).padding(.top, 16).padding(.bottom, 4)
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                        ForEach(day.turns) { t in
                            ListRow(chosen: chosen == t.id, pick: { choose(t.id) }) {
                                KindIcon(t.kind)
                                Text(t.prompt.text.prefix(120).split(whereSeparator: \.isWhitespace).joined(separator: " ")).lineLimit(1)
                                Spacer(minLength: 4)
                                if logged(whole) { Text(Format.money(t.cost)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet) }
                            }
                            .id(t.id)
                        }
                    }
                    if story.turns.isEmpty {
                        Text(studio.promptsRead ? "What you typed is no longer on record." : "Reading what you typed…").font(.system(size: 13)).foregroundStyle(Theme.quiet).padding(10)
                    }
                }
                .padding(12)
            }
            .onChange(of: chosen) { _, now in scroll.scrollTo(now ?? "whole") }
            .background {
                Group {
                    Button("Previous message") { step(-1) }.keyboardShortcut(.upArrow, modifiers: [])
                    Button("Next message") { step(1) }.keyboardShortcut(.downArrow, modifiers: [])
                }
                .opacity(0).accessibilityHidden(true)
            }
        }
    }
}

private struct ListRow<Content: View>: View {
    let chosen: Bool
    let pick: () -> Void
    @ViewBuilder var content: Content
    @State private var over = false
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 10) { content }
                .font(.system(size: 13)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(Theme.ink.opacity(chosen ? 0.13 : over ? 0.05 : 0), in: .rect(cornerRadius: 11, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }
}

/// What a message was for, as a small round sign.
private struct KindIcon: View {
    let symbol: String, color: Color
    var name = ""
    init(symbol: String, color: Color) { self.symbol = symbol; self.color = color }
    init(_ kind: PromptGroup.Kind) {
        switch kind {
        case .goAhead: symbol = "checkmark"; color = Theme.quiet; name = "Go-ahead"
        case .ship: symbol = "arrow.up"; color = Theme.series[2]; name = "Shipping"
        case .fix: symbol = "wrench.fill"; color = Theme.series[1]; name = "Fix"
        case .review: symbol = "eye.fill"; color = Theme.series[3]; name = "Review"
        case .question: symbol = "questionmark"; color = Theme.series[6]; name = "Question"
        case .build: symbol = "plus"; color = Theme.accent; name = "Building"
        }
    }
    var body: some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            .frame(width: 26, height: 26).background(color.opacity(0.17), in: .circle)
            .help(name).accessibilityLabel(name)
    }
}

private struct RoundIcon: View {
    let symbol: String
    var size: CGFloat = 32
    init(_ symbol: String, size: CGFloat = 32) { self.symbol = symbol; self.size = size }
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold)).foregroundStyle(Theme.quiet)
            .frame(width: size, height: size).background(Theme.ink.opacity(0.08), in: .circle).contentShape(.circle)
    }
}

private struct Stat: View {
    let value: String, label: String
    init(_ value: String, _ label: String) { self.value = value; self.label = label }
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 26, weight: .bold)).tracking(-0.7).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Every request sends the conversation so far, so this is what makes a long session dear.
private struct Carried: View {
    let story: SessionStory, agent: String
    /// The requests of one message, to stand out from the rest.
    var span: Range<Int>?
    var body: some View {
        let sizes = story.carried, part = span.map { sizes[$0] } ?? sizes[...]
        if sizes.count > 5, let least = part.min(), let most = part.max() {
            let bars = min(70, sizes.count), low = Format.count(least), high = Format.count(most)
            // The bar that shows a request, or the next one shown.
            let bar = { (i: Int) in min(bars - 1, (i * bars + sizes.count - 1) / sizes.count) }
            // At least one bar, however short the message was.
            let bright = span.map { s in
                let from = bar(s.lowerBound), to = (s.upperBound * bars + sizes.count - 1) / sizes.count
                return from < to ? from..<to : s.lowerBound * bars / sizes.count..<s.lowerBound * bars / sizes.count + 1
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("How much it carried").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    Spacer()
                    Text(low == high ? "\(low) tokens" : "\(low) to \(high) tokens").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
                MiniBars(values: (0..<bars).map { sizes[$0 * sizes.count / bars] }, bright: bright, marks: Set(story.summarized.map(bar))).frame(height: 72)
                VStack(alignment: .leading, spacing: 5) {
                    Text(span == nil ? "Every request sends the conversation so far, so it costs more the longer it gets." : "The bright part is this message. Every request sends the conversation so far.")
                    if !story.summarized.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Circle().fill(Theme.ink).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 2 }.accessibilityHidden(true)
                            Text("\(agent) replaced the older part with a summary to make room.")
                        }
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct Message: View {
    let story: SessionStory, index: Int, agent: String, total: Totals, logged: Bool
    let choose: (String?) -> Void
    var body: some View {
        let turn = story.turns[index]
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(turn.prompt.time.formatted(.dateTime.weekday(.wide).month(.wide).day().hour().minute()))
                Spacer()
                Text("\(index + 1) of \(story.turns.count)").monospacedDigit()
                arrow("chevron.up", "Previous message", index - 1)
                arrow("chevron.down", "Next message", index + 1)
            }
            .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 10)
            // A long message scrolls on its own, so its numbers stay in sight.
            ViewThatFits(in: .vertical) {
                words(turn.prompt.text)
                // The fade says that there is more.
                ScrollView { words(turn.prompt.text).padding(.bottom, 28) }
                    .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 28) } }
                    .scrollIndicatorsFlash(onAppear: true)
            }
            .layoutPriority(1)
            VStack(alignment: .leading, spacing: 28) {
                if turn.requests > 0 {
                    HStack(alignment: .top, spacing: 0) {
                        if logged { Stat(Format.money(turn.cost), "\(Format.percent(turn.cost / max(total.cost, .leastNonzeroMagnitude))) of the session") }
                        Stat(Format.span(turn.work), "at work")
                        Stat(turn.requests.formatted(), turn.requests == 1 ? "request" : "requests")
                    }
                } else {
                    Text("No answer on record for this one.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                }
                Carried(story: story, agent: agent, span: turn.span)
            }
            .padding(24)
            Spacer(minLength: 0)
        }
    }

    private func words(_ text: String) -> some View {
        let long = text.count > 280
        return Text(text).font(.system(size: long ? 14 : 18, weight: long ? .regular : .medium)).lineSpacing(long ? 4 : 5).foregroundStyle(Theme.ink)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24)
    }

    private func arrow(_ symbol: String, _ name: String, _ to: Int) -> some View {
        Button { choose(story.turns[to].id) } label: { RoundIcon(symbol, size: 26) }
            .buttonStyle(PressStyle()).disabled(!story.turns.indices.contains(to)).opacity(story.turns.indices.contains(to) ? 1 : 0.4)
            .help(name).accessibilityLabel(name)
    }
}

private struct Overview: View {
    @Environment(AppModel.self) private var app
    let session: SessionSummary, story: SessionStory, agent: String, logged: Bool, obstacle: String?
    var body: some View {
        let part = Analytics.totals(app.snapshot.entries.lazy.filter { $0.session == session.id })
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let why = obstacle {
                    Label(why, systemImage: "info.circle").font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.ink.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))
                }
                HStack(alignment: .top, spacing: 0) {
                    Stat(logged ? Format.money(session.totals.cost) : "Not logged", part.cost > 0 && part.cost < session.totals.cost * 0.995 ? "in all, \(Format.money(part.cost)) \(app.periodPhrase)" : "of inference")
                    Stat(session.totals.turns.formatted(), session.totals.turns == 1 ? "turn" : "turns")
                    if story.work > 0 { Stat(Format.span(story.work), "at work") }
                    Stat(Format.count(session.totals.tokens.total), "tokens")
                }
                Carried(story: story, agent: agent)
                if !session.models.isEmpty { models }
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var models: some View {
        let most = max(session.models.values.map(\.cost).max() ?? 0, .leastNonzeroMagnitude)
        let efforts = session.efforts.filter { !$0.key.isEmpty }.sorted { $0.value.requests > $1.value.requests }.map { "\(Effort.name($0.key)) for \(Format.plural($0.value.requests, "request"))" }
        return VStack(alignment: .leading, spacing: 4) {
            Text("What it ran on").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            VStack(spacing: 0) {
                ForEach(session.models.sorted { ($0.value.cost, $1.key) > ($1.value.cost, $0.key) }, id: \.key) { m in
                    RankBar(name: Pricing.displayName(m.key), value: Format.money(m.value.cost), caption: Format.plural(m.value.requests, "request"), model: m.key, fraction: m.value.cost / most, color: app.color(m.key))
                }
            }
            .padding(.horizontal, -12)
            if !efforts.isEmpty { note("Effort: \(efforts.joined(separator: ", ")).") }
            if session.helpers > 0 { note("Subagents were \(Format.percent(session.helpers / max(session.totals.cost, .leastNonzeroMagnitude))) of the cost.") }
            if story.before > 0, !story.turns.isEmpty { note("\(Format.money(story.before)) went before the first message on record.") }
        }
    }

    private func note(_ s: String) -> some View { Text(s).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
}

/// Opens the session again in a terminal, where that is still possible.
private struct Continue: View {
    let session: Session?, obstacle: String?
    @State private var failed = false
    var body: some View {
        HStack(spacing: 8) {
            Button("Continue in Terminal", action: go).buttonStyle(MainButton(compact: true)).disabled(obstacle != nil)
                .help(obstacle ?? "Opens this conversation again, right where you left it")
            if let session {
                Menu {
                    if obstacle == nil, let command = session.resume { Button("Copy Command") { copy(command) } }
                    if let folder = session.folder, FileManager.default.fileExists(atPath: folder) { Button("Show Project in Finder") { NSWorkspace.shared.open(URL(filePath: folder)) } }
                    if FileManager.default.fileExists(atPath: session.log) { Button("Show Log in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: session.log)]) } }
                } label: { RoundIcon("ellipsis") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
        }
        .fixedSize()
        .alert("Terminal could not be opened", isPresented: $failed) { Button("OK") {} } message: { Text("Choose Copy Command under ••• and paste it into your terminal.") }
    }

    private func go() {
        guard let script = session?.script else { return }
        // macOS opens a .command file in your terminal app, without asking for control over it.
        let file = URL.temporaryDirectory.appending(path: "Eddy-\(UUID().uuidString.prefix(8)).command")
        guard FileManager.default.createFile(atPath: file.path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700]), NSWorkspace.shared.open(file) else { failed = true; return }
    }
}

extension Session {
    /// Why it cannot be continued, if so. Agents delete old logs, and without its log a session cannot be opened again.
    fileprivate var obstacle: String? {
        if !FileManager.default.fileExists(atPath: log) { return "\(agent.name) has deleted the log of this session, so it can’t be continued. Its usage still counts here." }
        if resume == nil { return "\(agent.name) has no command to continue this session." }
        if let folder, !FileManager.default.fileExists(atPath: folder) { return "This session can’t be continued because its folder is gone: \(folder)" }
        return nil
    }
}

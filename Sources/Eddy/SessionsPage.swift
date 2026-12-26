import LimitViews
import SwiftUI
import EddyCore

struct SessionID: Identifiable { let id: String }

/// Every session: find one, see what it cost, and pick it up again.
struct SessionsPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @State private var search = ""
    @State private var order = Order.latest
    @State private var shown = 40
    @State private var hits: [String: String] = [:]
    @State private var rows: [SessionSummary] = []

    enum Order: String, CaseIterable { case latest = "Latest", cost = "Cost", turns = "Turns" }

    var body: some View {
        let found = matching
        PageScroll {
            Headline(lead: "\(Format.plural(found.count, "session")).", rest: found.isEmpty ? (search.isEmpty ? "Nothing ran \(phrase)." : "Nothing matches.") : "\(Format.money(found.reduce(0) { $0 + $1.totals.cost })) of inference \(phrase).")
                .reveal()
            HStack(spacing: 12) {
                SearchField("Search titles, projects and what you typed", text: $search)
                Spacer()
                Segments("Order", selection: $order, options: Order.allCases.map { ($0, $0.rawValue) })
            }
            .reveal(1)
            if app.sessionFilter != SessionFilter() { Chips().reveal(1) }
            if !found.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(found.prefix(shown).enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Theme.hairline.frame(height: 1).padding(.horizontal, 12) }
                        SessionRow(row: s, hit: search.isEmpty ? nil : hits[s.id])
                    }
                    if found.count > shown {
                        Button("Show \(min(100, found.count - shown)) more") { shown += 100 }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13)).padding(.top, 14)
                    }
                }
                .card(padding: 14)
                .reveal(2)
            }
        }
        .task(id: Key(built: app.version, filter: app.sessionFilter, everything: !search.isEmpty)) {
            let entries = app.sessionFilter.interval.map { Analytics.within(app.visible, $0) } ?? (search.isEmpty ? app.snapshot.entries : app.visible[...])
            let filter = app.sessionFilter
            // A prompt has no model of its own, so turns are left out where only one model counts.
            rows = Analytics.sessions(filter == SessionFilter() ? entries : entries.filter(filter.takes)[...])
        }
        .task(id: search) {
            shown = 40
            guard !search.isEmpty else { hits = [:]; return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await studio.loadPrompts(app)
            let got = await studio.search(search)
            if !Task.isCancelled { hits = got }
        }
    }

    private struct Key: Equatable { let built: Int, filter: SessionFilter, everything: Bool }

    /// A search goes through everything on record, whatever period is chosen: what you look for is often long ago.
    private var phrase: String {
        if !search.isEmpty, app.sessionFilter.interval == nil { return "in everything so far" }
        return app.sessionFilter.interval.map { "from \($0.days)" } ?? app.periodPhrase
    }

    private var matching: [SessionSummary] {
        let sessions = app.library.sessions
        let found = search.isEmpty ? rows : rows.filter { r in
            hits[r.id] != nil || sessions[r.id].map { $0.title.localizedCaseInsensitiveContains(search) || $0.project.localizedCaseInsensitiveContains(search) } ?? false
        }
        return switch order {
        case .latest: found.sorted { ($0.last, $0.id) > ($1.last, $1.id) }
        case .cost: found.sorted { ($0.totals.cost, $0.last) > ($1.totals.cost, $1.last) }
        case .turns: found.sorted { ($0.totals.turns, $0.last) > ($1.totals.turns, $1.last) }
        }
    }
}

struct SearchField: View {
    let label: String
    @Binding var text: String
    init(_ label: String, text: Binding<String>) { self.label = label; _text = text }
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet)
            TextField(label, text: $text).textFieldStyle(.plain)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.quiet)
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 14).frame(maxWidth: 420).frame(height: 36)
        .background(Theme.ink.opacity(0.07), in: .capsule)
    }
}

/// What the list is narrowed to. Each can go.
private struct Chips: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        @Bindable var app = app
        Flow(spacing: 8) {
            if let p = app.sessionFilter.project { chip(p) { app.sessionFilter.project = nil } }
            if let m = app.sessionFilter.model { chip(Pricing.displayName(m)) { app.sessionFilter.model = nil } }
            if let e = app.sessionFilter.effort { chip(Effort.name(e) + " effort") { app.sessionFilter.effort = nil } }
            if let i = app.sessionFilter.interval { chip(i.days) { app.sessionFilter.interval = nil } }
        }
    }
    private func chip(_ name: String, _ remove: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.settle) { remove() } } label: {
            HStack(spacing: 7) { Text(name); Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.quiet) }
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Theme.ink.opacity(0.12), in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(PressStyle()).accessibilityLabel("Stop showing only \(name)")
    }
}

/// One session, and the way into it.
struct SessionRow: View {
    @Environment(AppModel.self) private var app
    let row: SessionSummary
    var hit: String?

    var body: some View {
        let session = app.library.sessions[row.id]
        Button { app.openSession = row.id } label: {
            HoverRow {
                HStack(spacing: 14) {
                    ProjectIcon(project: session?.project ?? "", size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session?.title ?? "Untitled session").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(hit.map { "\(row.last.formatted(.dateTime.month(.abbreviated).day())), you typed “\($0)”" } ?? "\(session?.project ?? "Unknown project"), \(when)").font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                    Spacer(minLength: 12)
                    if let model = row.models.max(by: { $0.value.requests < $1.value.requests })?.key {
                        HStack(spacing: 6) { Logo(model, size: 13, color: app.color(model)); Text(Pricing.displayName(model)).lineLimit(1) }
                            .font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(width: 130, alignment: .leading)
                    }
                    Text(row.totals.turns > 0 ? Format.plural(row.totals.turns, "turn") : "").font(.system(size: 12)).foregroundStyle(Theme.quiet).frame(width: 66, alignment: .trailing)
                    Text(row.totals.tokens.total == 0 ? "Not logged" : Format.money(row.totals.cost)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).frame(width: 78, alignment: .trailing)
                }
                .monospacedDigit()
            }
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .contextMenu { if let command = session?.resume { Button("Copy Resume Command") { copy(command) } } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private var when: String {
        Calendar.current.isDateInToday(row.last) ? "today at \(row.last.formatted(date: .omitted, time: .shortened))" : row.last.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

/// Everything about one session, over whatever page it was opened from.
struct SessionSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var all = false

    var body: some View {
        let session = app.library.sessions[id]
        let entries = app.library.entries.filter { $0.session == id }
        let whole = Analytics.sessions(entries).first ?? SessionSummary(id: id)
        let part = Analytics.totals(app.snapshot.entries.lazy.filter { $0.session == id })
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 14) {
                ProjectIcon(project: session?.project ?? "", size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(session?.title ?? "Untitled session").font(.system(size: 21, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink).lineLimit(2)
                    Text("\(session?.agent.name ?? "Agent"), \(session?.project ?? "Unknown project"), \(DateInterval(start: whole.first, end: max(whole.first, whole.last) + 1).days)").font(.system(size: 13)).foregroundStyle(Theme.quiet)
                }
                Spacer()
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 20)).foregroundStyle(Theme.quiet)
            }
            .padding(24)
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(alignment: .top, spacing: 0) {
                        stat(whole.totals.tokens.total == 0 ? "Not logged" : Format.money(whole.totals.cost), part.cost > 0 && part.cost < whole.totals.cost * 0.995 ? "in all, \(Format.money(part.cost)) \(app.periodPhrase)" : "of inference")
                        stat(whole.totals.turns.formatted(), whole.totals.turns == 1 ? "turn" : "turns")
                        stat(whole.totals.requests.formatted(), "requests")
                        stat(Format.count(whole.totals.tokens.total), "tokens")
                    }
                    Resume(session: session)
                    if whole.models.count > 1 || whole.helpers > 0 || whole.efforts.keys.contains(where: { !$0.isEmpty }) { split(whole) }
                    context(entries)
                    typed
                }
                .padding(.horizontal, 24).padding(.bottom, 28)
            }
        }
        .frame(width: 680, height: 640)
        .background(Theme.card)
        .escapes()
        .task { await studio.loadPrompts(app) }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 26, weight: .bold)).tracking(-0.7).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func split(_ s: SessionSummary) -> some View {
        let most = max(s.models.values.map(\.cost).max() ?? 0, .leastNonzeroMagnitude)
        let efforts = s.efforts.filter { !$0.key.isEmpty }.sorted { $0.value.requests > $1.value.requests }.map { "\(Effort.name($0.key)) for \(Format.plural($0.value.requests, "request"))" }
        return VStack(alignment: .leading, spacing: 4) {
            title("What it ran on")
            VStack(spacing: 0) {
                ForEach(s.models.sorted { ($0.value.cost, $1.key) > ($1.value.cost, $0.key) }, id: \.key) { m in
                    RankBar(name: Pricing.displayName(m.key), value: Format.money(m.value.cost), caption: Format.plural(m.value.requests, "request"), model: m.key, fraction: m.value.cost / most, color: app.color(m.key))
                }
            }
            .padding(.horizontal, -12)
            if !efforts.isEmpty { note("Effort: \(efforts.joined(separator: ", ")).") }
            if s.helpers > 0 { note("Subagents were \(Format.percent(s.helpers / max(s.totals.cost, .leastNonzeroMagnitude))) of the cost.") }
        }
    }

    /// Every request sends the conversation so far, so this is what makes a long session dear.
    @ViewBuilder private func context(_ entries: [Entry]) -> some View {
        let sizes = entries.filter { !$0.isSubagent && $0.tokens.prompt > 0 }.map { Double($0.tokens.prompt) }
        if sizes.count > 5, let most = sizes.max() {
            let bars = min(90, sizes.count)
            VStack(alignment: .leading, spacing: 10) {
                title("How much it carried")
                MiniBars(values: (0..<bars).map { sizes[$0 * sizes.count / bars] }).frame(height: 54)
                note("The context of each request, first to last. It started at \(Format.count(sizes[0])) tokens and reached \(Format.count(most)).")
            }
        }
    }

    @ViewBuilder private var typed: some View {
        let prompts = studio.prompts(in: id)
        if !prompts.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                title("What you typed")
                ForEach(all ? prompts : Array(prompts.prefix(12))) { p in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(p.time.formatted(.dateTime.month(.abbreviated).day().hour().minute())).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1).frame(width: 136, alignment: .leading)
                        Text(p.text.prefix(600)).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.ink).lineLimit(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if prompts.count > 12 { Button(all ? "Show fewer" : "Show all \(prompts.count)") { all.toggle() }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13)) }
            }
        }
    }

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink) }
    private func note(_ s: String) -> some View { Text(s).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
}

private struct Resume: View {
    let session: Session?
    var body: some View {
        // Agents delete old logs, and without its log a session cannot be opened again.
        let there = session.map { FileManager.default.fileExists(atPath: $0.log) } ?? false
        VStack(alignment: .leading, spacing: 8) {
            Text("Pick it up again").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            if there, let command = session?.resume {
                CommandLineText(command)
                Text("Copy it and run it in Terminal.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            } else {
                Text(there ? "\(session?.agent.name ?? "This agent") has no command to open this one." : "\(session?.agent.name ?? "The agent") has deleted its log, so it can’t be opened again. Its usage still counts here.")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

enum Effort {
    static func name(_ raw: String) -> String {
        switch raw {
        case "": "Not recorded"
        case "xhigh": "Extra high"
        default: raw.capitalized
        }
    }
    /// Least to most.
    static let order = ["none", "minimal", "low", "medium", "high", "xhigh", "max", "ultra", ""]
}

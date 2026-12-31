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

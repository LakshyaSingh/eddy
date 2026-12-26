import SwiftUI
import EddyCore

/// Every project in one list. Choosing one opens it in place of the list.
struct ProjectsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let id = app.selectedProject {
            // A project with nothing in this period still opens, so changing the period never throws you out of it.
            ProjectPage(project: app.snapshot.projects.first { $0.id == id } ?? Ranked(id: id)).id(id)
        } else {
            ProjectListPage()
        }
    }
}

private struct ProjectListPage: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectIcons.self) private var icons

    var body: some View {
        let s = app.snapshot
        PageScroll {
            if let top = s.projects.first {
                Headline(lead: "\(top.id) leads.",
                         rest: "\(Format.money(top.totals.cost)) of inference, out of \(Format.plural(s.projects.count, "project")) \(app.periodPhrase).")
                    .reveal()
                if icons.shouldAsk(app.library) { AskForIcons().reveal(1) }
                if s.projects.count > 4 { TopProjects().reveal(1) }
                ProjectTable().reveal(2)
            } else {
                Headline(lead: "No projects.", rest: "Nothing ran \(app.periodPhrase).").reveal()
            }
        }
    }
}

private struct AskForIcons: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectIcons.self) private var icons
    var body: some View {
        HStack(spacing: 18) {
            Glyph(name: "app.badge.fill", size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text("Show your projects’ own icons").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Eddy looks for them in the project folders. macOS asks you first.").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            Spacer()
            if icons.looking { ProgressView().controlSize(.small) } else {
                LiveButton("Find Icons", "magnifyingglass", .hop) { Task { await icons.allow(app.library) } }.buttonStyle(MainButton(compact: true))
            }
        }
        .card(padding: 18)
    }
}

/// The biggest projects, large enough to recognize.
private struct TopProjects: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = app.snapshot
        HStack(spacing: 14) {
            ForEach(s.projects.prefix(4)) { p in
                Button { app.selectedProject = p.id } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        ProjectIcon(project: p.id, size: 60)
                        Spacer(minLength: 16)
                        Text(p.id).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(Format.money(p.totals.cost)).font(.system(size: 24, weight: .bold)).tracking(-0.6).monospacedDigit().foregroundStyle(Theme.ink)
                        MiniBars(values: (s.projectTrends[p.id] ?? []).map(\.cost)).frame(height: 26).padding(.top, 10)
                    }
                    .padding(18).frame(maxWidth: .infinity, minHeight: 196, alignment: .leading)
                    .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
                    .contentShape(.rect(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(PressStyle(scale: 0.98))
                .contextMenu { IconMenu(project: p.id) }
                .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            }
        }
    }
}

private enum Column {
    static let trend: CGFloat = 150, value: CGFloat = 78, share: CGFloat = 52, change: CGFloat = 82
}

private struct ProjectTable: View {
    @Environment(AppModel.self) private var app
    @State private var metric = Metric.cost
    @State private var search = ""
    @State private var all = false

    var body: some View {
        let s = app.snapshot
        let ranked = s.projects.sorted { metric.value($0.totals) > metric.value($1.totals) }
        let found = search.isEmpty ? ranked : ranked.filter { $0.id.localizedCaseInsensitiveContains(search) }
        let shown = all || !search.isEmpty ? found : Array(found.prefix(15))
        let total = max(metric.value(s.totals), .leastNonzeroMagnitude)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet)
                    TextField("Find a project", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button("Clear", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.quiet)
                    }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12).frame(width: 220, height: 32)
                .background(Theme.ink.opacity(0.07), in: .capsule)
                Spacer()
                Segments("Measure", metric: $metric)
            }
            VStack(spacing: 0) {
                HStack(spacing: 18) {
                    Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Over time").frame(width: Column.trend, alignment: .leading)
                    Text(metric.title).frame(width: Column.value, alignment: .trailing)
                    Text("Share").frame(width: Column.share, alignment: .trailing)
                    if s.previous != nil {
                        Text("Change").frame(width: Column.change, alignment: .trailing).help("Against the \(app.previousPhrase)")
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.horizontal, 12).padding(.bottom, 6)
                ForEach(shown) { p in
                    Theme.hairline.frame(height: 1).padding(.horizontal, 12)
                    Button { app.selectedProject = p.id } label: {
                        HoverRow {
                            HStack(spacing: 18) {
                                ProjectIcon(project: p.id, size: 34).padding(.trailing, -6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.id).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text("\(Format.plural(p.sessions, "session")), last used \(p.last.formatted(.dateTime.month(.abbreviated).day()))")
                                        .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                MiniBars(values: (s.projectTrends[p.id] ?? []).map(metric.value)).frame(width: Column.trend, height: 28)
                                Text(metric.format(metric.value(p.totals))).fontWeight(.medium).foregroundStyle(Theme.ink).frame(width: Column.value, alignment: .trailing)
                                Text(Format.percent(metric.value(p.totals) / total)).foregroundStyle(Theme.quiet).frame(width: Column.share, alignment: .trailing)
                                if s.previous != nil {
                                    Text(app.change(p, metric) ?? "").foregroundStyle(Theme.quiet).frame(width: Column.change, alignment: .trailing)
                                }
                            }
                            .font(.system(size: 14)).monospacedDigit()
                        }
                    }
                    .buttonStyle(PressStyle(scale: 0.99))
                    .contextMenu { IconMenu(project: p.id) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, -12)
            if found.isEmpty { Text("No project matches “\(search)”.").font(.system(size: 13)).foregroundStyle(Theme.quiet) }
            if search.isEmpty, ranked.count > 15 {
                Button(all ? "Show fewer" : "Show all \(ranked.count)") { all.toggle() }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13))
            }
        }
        .card()
    }
}

private struct ProjectPage: View {
    @Environment(AppModel.self) private var app
    let project: Ranked

    var body: some View {
        let entries = app.snapshot.entries.filter { $0.project == project.id }[...]
        let models = Analytics.rank(entries, by: \.model)
        let t = project.totals
        PageScroll {
            VStack(alignment: .leading, spacing: 10) {
                Button { app.selectedProject = nil } label: {
                    Label("All projects", systemImage: "chevron.left").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                HStack(alignment: .top, spacing: 18) {
                ProjectIcon(project: project.id, size: 56).contextMenu { IconMenu(project: project.id) }
                Headline(lead: "\(project.id).", rest: t.messages == 0 ? "Nothing ran \(app.periodPhrase)."
                    : "\(Format.money(t.cost)) of inference over \(Format.plural(project.sessions, "session")) \(app.periodPhrase).")
                }
            }
            .reveal()
            if t.messages > 0 {
                ProjectChart(project: project, entries: entries).reveal(1)
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        CardTitle("Models", "By cost")
                        VStack(spacing: 0) {
                            ForEach(Array(models.prefix(6).enumerated()), id: \.element.id) { i, m in
                                RankBar(name: Pricing.displayName(m.id), value: Format.money(m.totals.cost), caption: Format.plural(m.totals.requests, "request"), model: m.id,
                                        fraction: m.totals.cost / max(models[0].totals.cost, .leastNonzeroMagnitude), color: app.color(m.id), order: i)
                            }
                        }
                        .padding(.horizontal, -12)
                    }
                    .card()
                    .frame(width: 320)
                    SessionList(sessions: Analytics.rank(entries, by: \.session))
                }
                .reveal(2)
            }
        }
    }
}

private struct ProjectChart: View {
    @Environment(AppModel.self) private var app
    let project: Ranked
    let entries: ArraySlice<Entry>
    @State private var metric = Metric.cost

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 8) {
                ForEach(Metric.allCases) { m in
                    let on = metric == m
                    Button { metric = m } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? Theme.accent : Theme.quiet)
                            Text(m.format(m.value(project.totals))).font(.system(size: 24, weight: .bold)).tracking(-0.6).foregroundStyle(Theme.ink)
                            if let change = app.change(project, m) {
                                Roomy((change == "Same" ? "No change" : change, change == "New" || change == "Same" ? "" : "on \(app.previousPhrase)")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(on ? Theme.ink.opacity(0.06) : .clear, in: .rect(cornerRadius: 14, style: .continuous))
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle(scale: 0.98))
                    .help(m.help)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            UsageChart(entries: entries, interval: app.snapshot.interval, metric: metric, height: 220)
        }
        .card(padding: 20)
    }
}

private struct SessionList: View {
    @Environment(AppModel.self) private var app
    let sessions: [Ranked]
    @State private var all = false

    var body: some View {
        let shown = all ? sessions : Array(sessions.prefix(8))
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Sessions", "Most expensive first")
            LazyVStack(spacing: 0) {
                ForEach(shown) { s in
                    Button { app.openSession = s.id } label: { HoverRow { HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.library.sessions[s.id]?.title ?? "Untitled session").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                            Text("\(app.library.sessions[s.id]?.agent.name ?? "Agent"), \(s.last.formatted(.dateTime.month(.abbreviated).day())), \(Format.plural(s.totals.turns, "turn"))")
                                .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                        }
                        Spacer()
                        Text(Format.count(s.totals.tokens.total)).foregroundStyle(Theme.quiet).help("Tokens")
                        Text(s.totals.tokens.total == 0 ? "Not logged" : Format.money(s.totals.cost)).foregroundStyle(Theme.ink).frame(width: 74, alignment: .trailing)
                    }
                    .font(.system(size: 13)).monospacedDigit() } }
                    .buttonStyle(PressStyle(scale: 0.99))
                    if s.id != shown.last?.id { Theme.hairline.frame(height: 1).padding(.horizontal, 12) }
                }
            }
            .padding(.horizontal, -12)
            if sessions.count > 8 {
                Button(all ? "Show fewer" : "Show all \(sessions.count)") { all.toggle() }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13))
            }
        }
        .card()
    }
}

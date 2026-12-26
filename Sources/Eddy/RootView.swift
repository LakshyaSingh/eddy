import LimitViews
import SwiftUI
import EddyCore

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        NavigationSplitView {
            List(selection: Binding(get: { app.page }, set: { if let p = $0 { app.go(to: p) } })) {
                Section {
                    ForEach(app.pages.filter { !Page.library.contains($0) }) { PageRow(page: $0).tag($0) }
                }
                Section("Library") {
                    ForEach(Page.library) { PageRow(page: $0).tag($0) }
                }
                Section("Show") {
                    AgentRow(agent: nil)
                    ForEach(Agent.allCases) { AgentRow(agent: $0) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { UpdateRow(); AppearanceRow() } }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
        } detail: {
            Group {
                if app.loading {
                    VStack(spacing: 14) {
                        ProgressView()
                        Text("Reading your sessions…").font(.system(size: 14)).foregroundStyle(Theme.quiet)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if app.library.entries.isEmpty {
                    ContentUnavailableView("No sessions found", systemImage: "tray",
                        description: Text("Eddy looks in ~/.claude, ~/.codex and ~/.grok. Use one of these agents, then choose View > Refresh."))
                } else {
                    // No crossfade: two pages of text on top of each other are unreadable. The new page rises in on its own.
                    switch app.page {
                    case .overview: OverviewPage()
                    case .sessions: SessionsPage()
                    case .projects: ProjectsPage()
                    case .models: ModelsPage()
                    case .rhythm: RhythmPage()
                    case .insights: InsightsPage()
                    case .compare: ComparePage()
                    case .start: StartPage()
                    case .limits: LimitsPage()
                    case .year: YearPage()
                    case .skills: SkillsPage()
                    case .coach: CoachPage()
                    case .sources: SourcesPage()
                    }
                }
            }
            .background(Theme.canvas)
            .navigationTitle(app.page.title)
            .sheet(item: Binding(get: { app.openSession.map(SessionID.init) }, set: { app.openSession = $0?.id })) { SessionSheet(id: $0.id) }
        }
        .toolbar {
            if let day = app.day {
                ToolbarItem {
                    Button { app.day = nil } label: {
                        Label(day.formatted(.dateTime.month(.abbreviated).day()), systemImage: "xmark").labelStyle(.titleAndIcon)
                    }
                    .help("Go back to \(app.span.short)")
                }
            }
            ToolbarItem {
                PeriodPicker(span: $app.span, spans: app.spans).disabled(Page.undated.contains(app.page))
            }
        }
    }
}

/// The period control. The toolbar already puts it on glass, so its lens is a plain highlight: glass never sits on glass.
/// Widths are fixed because the system control stretches and doubles its labels for a moment when the page changes.
private struct PeriodPicker: View {
    @Environment(\.isEnabled) private var enabled
    @Binding var span: Span
    let spans: [Span]
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(spans) { s in
                Button { withAnimation(.smooth(duration: 0.25)) { span = s } } label: {
                    Text(s.short)
                        .font(.system(size: 12, weight: s == span ? .semibold : .medium))
                        .foregroundStyle(s == span ? Theme.ink : Theme.quiet)
                        .frame(width: 48, height: 26)
                        .background { if s == span { Capsule().fill(Theme.ink.opacity(0.12)).matchedGeometryEffect(id: "lens", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(s == span ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Period")
    }
}

/// One agent, on or off, or the way back to all of them. The whole row is the switch.
private struct AgentRow: View {
    @Environment(AppModel.self) private var app
    let agent: Agent?
    @State private var over = false
    @State private var refused = 0
    @State private var plays = 0

    var body: some View {
        let on = agent.map { !app.hidden.contains($0) } ?? app.hidden.isEmpty
        // Something has to stay on show.
        let last = on && app.hidden.count == Agent.allCases.count - 1
        let cost = agent.map { app.agentCosts[$0] ?? 0 } ?? app.agentCosts.values.reduce(0, +)
        Button {
            plays += 1
            if let agent { if last { refused += 1 } else { app.toggle(agent) } } else { app.showAll() }
        } label: {
            HStack(spacing: 7) {
                HStack(spacing: 7) {
                    Group {
                        if let agent { Logo(agent.name, size: 14, color: LimitLook.color(agent)) } else { LiveIcon("square.grid.2x2.fill", .quarter, plays: plays, size: 11).font(.system(size: 11)).foregroundStyle(.secondary) }
                    }
                    .frame(width: 16)
                    Text(agent?.name ?? "All agents").lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Format.money(cost)).monospacedDigit().foregroundStyle(.secondary).font(.system(size: 11)).lineLimit(1).fixedSize()
                }
                .opacity(on || agent == nil ? 1 : 0.45)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14))
                    .foregroundStyle(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.wiggle, value: refused)
                    .frame(width: 18, height: 18)
            }
            .padding(.leading, 8).padding(.trailing, 5).padding(.vertical, 4)
            .background(over ? Theme.ink.opacity(0.06) : .clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, -8)
        .onHover { over = $0 }
        .accessibilityLabel("\(agent?.name ?? "All agents"), \(Format.money(cost))").accessibilityValue(on ? "On" : "Off")
        .help(agent.map { last ? "At least one agent stays on" : on ? "Leave out \($0.name)" : "Add \($0.name)" } ?? "Show all agents")
    }
}

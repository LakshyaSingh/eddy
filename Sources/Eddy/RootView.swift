import LimitViews
import SwiftUI
import EddyCore

struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("sidebarCollapsed") private var collapsed = false
    @State private var columns = UserDefaults.standard.bool(forKey: "sidebarCollapsed") ? NavigationSplitViewVisibility.detailOnly : .all

    var body: some View {
        @Bindable var app = app
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar().navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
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
            // The tabs bring their own fade.
            .scrollEdgeEffectHidden((app.page.place?.pages.count ?? 0) > 1, for: .top)
            .safeAreaInset(edge: .top, spacing: 0) { if !app.loading, let place = app.page.place, place.pages.count > 1 { PageTabs(place: place).id(place) } }
            .background(Theme.canvas)
            .navigationTitle(app.page.place?.title ?? app.page.title)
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
        .overlay(alignment: .leading) { if columns == .detailOnly, !app.welcoming { SidebarPeek() } }
        .onChange(of: columns) { collapsed = columns == .detailOnly }
    }
}

/// The places and the agents.
struct Sidebar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List(selection: Binding(get: { app.page.place }, set: { if let p = $0 { app.go(to: p) } })) {
            Section { ForEach(app.places) { PlaceRow(place: $0).tag($0) } }
            Section("Show") {
                AgentRow(agent: nil)
                ForEach(Agent.allCases) { AgentRow(agent: $0) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { VStack(spacing: 0) { UpdateRow(); SourcesRow(); AppearanceRow() }.padding(.bottom, 10) }
    }
}

/// The pages of one place, side by side above them.
private struct PageTabs: View {
    @Environment(AppModel.self) private var app
    let place: Place
    @Namespace private var space
    @State private var slots = Slots<Page>()
    @State private var sliding: Page?

    var body: some View {
        HStack(spacing: 2) { ForEach(place.pages) { PageTab(page: $0, on: $0 == sliding ?? app.page, space: space).slot($0, slots) } }
            .slides(place.pages, slots, from: app.page, at: $sliding) { app.go(to: $0) }
            .padding(4)
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .contain).accessibilityLabel(place.title)
            .frame(maxWidth: 1120, alignment: .leading)
            .padding(.horizontal, 32).padding(.top, 10).padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            // The page fades out under the tabs instead of showing beside them.
            .background { LinearGradient(stops: [.init(color: Theme.canvas, location: 0.6), .init(color: Theme.canvas.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).padding(.bottom, -14).ignoresSafeArea(edges: .top).allowsHitTesting(false) }
    }
}

private struct PageTab: View {
    @Environment(AppModel.self) private var app
    let page: Page, on: Bool, space: Namespace.ID
    @State private var plays = 0

    var body: some View {
        Button { withAnimation(.smooth(duration: 0.25)) { app.go(to: page) } } label: {
            HStack(spacing: 7) {
                LiveDrawing(sketch: .page(page), plays: plays, size: 16)
                Text(page.title).font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(on ? Theme.ink : Theme.quiet)
            .padding(.leading, 11).padding(.trailing, 14).frame(height: 30)
            .background { if on { Capsule().fill(Theme.ink.opacity(0.1)).matchedGeometryEffect(id: "lens", in: space) } }
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .onChange(of: app.page) { if app.page == page { plays += 1 } }
    }
}

/// The period control. The toolbar already puts it on glass, so its lens is a plain highlight: glass never sits on glass.
/// Widths are fixed because the system control stretches and doubles its labels for a moment when the page changes.
private struct PeriodPicker: View {
    @Environment(\.isEnabled) private var enabled
    @Binding var span: Span
    let spans: [Span]
    @Namespace private var space
    @State private var slots = Slots<Span>()
    @State private var sliding: Span?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(spans) { s in
                let on = s == sliding ?? span
                Button { withAnimation(.smooth(duration: 0.25)) { span = s } } label: {
                    Text(s.short)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.ink : Theme.quiet)
                        .frame(width: 48, height: 26)
                        .background { if on { Capsule().fill(Theme.ink.opacity(0.12)).matchedGeometryEffect(id: "lens", in: space) } }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .slot(s, slots)
            }
        }
        .slides(spans, slots, from: span, at: $sliding) { span = $0 }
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
            if let agent { if last { refused += 1; Touch.play(.end) } else { app.toggle(agent) } } else { app.showAll() }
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

import LimitViews
import SwiftUI
import EddyCore

/// What stands in the menu bar.
enum MenuBar: String, CaseIterable {
    case spend, limit, off
    static let key = "menuBar"
    static var saved: MenuBar { UserDefaults.standard.string(forKey: key).flatMap(MenuBar.init) ?? .spend }
    var title: String {
        switch self {
        case .spend: "Today’s spend"
        case .limit: "Tightest limit"
        case .off: "Nothing"
        }
    }
}

/// Eddy's round glass as a menu bar icon, with the water as high as `level`.
enum Bowl {
    @MainActor private static var made: [Int: NSImage] = [:]
    @MainActor static func image(_ level: Double) -> NSImage {
        // Steps the eye can tell apart at this size.
        let step = Int((min(1, max(0, level)) * 12).rounded())
        if let done = made[step] { return done }
        let image = NSImage(size: NSSize(width: 17, height: 17), flipped: false) { r in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: r.insetBy(dx: 1.2, dy: 1.2))
            ring.lineWidth = 1.4
            ring.stroke()
            guard step > 0 else { return true }
            let inside = r.insetBy(dx: 3.3, dy: 3.3), y = inside.minY + inside.height * Double(step) / 12, swell = step == 12 ? 0 : 1.5
            NSBezierPath(ovalIn: inside).addClip()
            let water = NSBezierPath()
            water.move(to: NSPoint(x: inside.minX, y: y + swell * 0.6))
            water.curve(to: NSPoint(x: inside.maxX, y: y + swell * 0.6), controlPoint1: NSPoint(x: inside.minX + inside.width * 0.4, y: y - swell * 1.9), controlPoint2: NSPoint(x: inside.minX + inside.width * 0.6, y: y + swell * 1.9))
            water.line(to: NSPoint(x: inside.maxX, y: inside.minY))
            water.line(to: NSPoint(x: inside.minX, y: inside.minY))
            water.close()
            water.fill()
            return true
        }
        image.isTemplate = true
        made[step] = image
        return image
    }
}

/// The number itself, beside Eddy's icon. For a limit, the water stands as high as the part that is used.
struct MenuNumber: View {
    @Environment(AppModel.self) private var app
    @Environment(Meter.self) private var meter
    let shows: MenuBar

    var body: some View {
        switch shows {
        case .limit:
            let top = meter.board.tightest()
            Image(nsImage: Bowl.image(top?.limit.used ?? 0))
            Text(top.map { LimitLook.percent($0.limit.used) } ?? "–")
                .accessibilityLabel(top.map { "\($0.agent.name), \($0.limit.name) limit, \(LimitLook.percent($0.limit.used)) used" } ?? "No limits to show")
        default:
            Image(nsImage: Bowl.image(0.5))
            Text(app.loading ? "–" : Format.money(app.pace.today)).accessibilityLabel("\(Format.money(app.pace.today)) of inference today")
        }
    }
}

/// Opens under the number: today, what is left, the switches worth having at hand, and the way back to recent work.
struct MenuPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(Meter.self) private var meter
    @Environment(Updater.self) private var updater
    @Environment(\.openWindow) private var open
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MenuBar.key) private var shows = MenuBar.spend
    @AppStorage(Appearance.key) private var look = Appearance.system
    @State private var recent: [SessionSummary] = []

    var body: some View {
        let now = Date.now
        VStack(spacing: 10) {
            today
            let limits = meter.board.readings.flatMap { r in r.limits.map { (reading: r, limit: $0.at(now)) } }
            if !limits.isEmpty {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(Array(limits.enumerated()), id: \.offset) { _, l in row(l.reading, l.limit, now) }
                }
                .group()
            }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    PanelSwitch(title: "Reset Alerts", state: meter.notifies ? "On" : "Off", symbol: "bell.fill", move: .ring, on: meter.notifies, help: "A notification when a limit you nearly used up starts over") { meter.setNotifies(!meter.notifies) }
                    PanelSwitch(title: "Background", state: meter.watches ? "On" : "Off", symbol: "clock.arrow.circlepath", move: .spin, on: meter.watches, help: "Keeps checking your limits every 15 minutes while Eddy is closed") { meter.setWatches(!meter.watches) }
                }
                GridRow {
                    PanelSwitch(title: "Menu Bar", state: shows == .limit ? "Limit" : "Spend", symbol: shows == .limit ? "gauge.with.dots.needle.67percent" : "dollarsign", move: shows == .limit ? .hop : .hop, on: nil, help: "What stands in the menu bar: today’s spend or your tightest limit") { shows = shows == .limit ? .spend : .limit }
                    PanelSwitch(title: "Appearance", state: look.title, symbol: look == .system ? "circle.lefthalf.filled" : look == .light ? "sun.max.fill" : "moon.fill", move: .spin, on: nil, help: "Light, dark, or the same as your Mac") {
                        look = look == .system ? .light : look == .light ? .dark : .system
                        look.apply()
                    }
                }
            }
            if let problem = meter.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).group()
            }
            if !recent.isEmpty { sessions }
            footer
        }
        .padding(12)
        .frame(width: 340)
        .task { await app.wake(); if meter.checked.distance(to: .now) > 120 { await meter.refresh() } }
        .task(id: app.version) {
            let entries = Analytics.within(app.visible, DateInterval(start: .now.addingTimeInterval(-14 * 86400), end: .now.addingTimeInterval(60)))
            recent = Array(Analytics.sessions(entries).sorted { ($0.last, $0.id) > ($1.last, $1.id) }.prefix(3))
        }
    }

    private var today: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Format.money(app.pace.today)) today").font(.system(size: 19, weight: .bold)).tracking(-0.4).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
                    Text(app.pace.usual > 0 ? "Usually \(Format.money(app.pace.usual)) by now" : "No earlier days to compare").font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                MiniBars(values: fortnight).frame(width: 66, height: 34).help("The last 14 days")
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                LiveButton("Open Eddy", "macwindow", .hop) { show() }
                LiveButton("Refresh", "arrow.clockwise", .spin) { Task { await app.refresh() }; Task { await meter.refresh() } }
            }
            .buttonStyle(PanelButton())
            if app.pace.monthEnd > 0 {
                VStack(spacing: 6) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(Theme.accent).frame(width: max(5, g.size.width * min(1, app.pace.month / app.pace.monthEnd)))
                        }
                    }
                    .frame(height: 5)
                    HStack {
                        Text("\(Date.now.formatted(.dateTime.month(.wide))) \(Format.money(app.pace.month))")
                        Spacer()
                        Text("On pace for \(Format.money(app.pace.monthEnd))")
                    }
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .group()
    }

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Recent").foregroundStyle(Theme.quiet)
                Spacer()
                Button("Show All") { app.go(to: .sessions); show() }.buttonStyle(.plain).foregroundStyle(Theme.accent)
            }
            .font(.system(size: 12, weight: .semibold)).padding(.bottom, 3)
            ForEach(recent) { s in
                RecentRow(session: s) { app.openSession = s.id; show() }
            }
        }
        .group(bottom: 8)
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let r = updater.release { LiveButton("Update to \(r.version)", "arrow.down.circle.fill", .drop) { show(UpdateView.window) } } else {
                LiveButton("Check for Updates", "arrow.down.circle", .drop) { show(UpdateView.window); Task { await updater.check() } }
            }
            Menu {
                Button("Remove from Menu Bar", action: remove)
                Button("Quit Eddy") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(Theme.ink.opacity(0.08), in: .circle).contentShape(.circle) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .buttonStyle(PanelButton())
    }

    private var fortnight: [Double] {
        let calendar = Calendar.current, today = calendar.startOfDay(for: .now)
        return (0..<14).reversed().map { app.days[calendar.date(byAdding: .day, value: -$0, to: today)!]?.cost ?? 0 }
    }

    private func row(_ r: LimitReading, _ l: Limit, _ now: Date) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Logo(r.agent.name, size: 12, color: LimitLook.color(r.agent))
                Text("\(r.agent.name), \(l.name.prefix(1).lowercased() + l.name.dropFirst())").lineLimit(1)
                Spacer(minLength: 8)
                Text(LimitLook.percent(l.used)).monospacedDigit().fontWeight(.semibold)
            }
            .font(.system(size: 13)).foregroundStyle(Theme.ink)
            LimitBar(limit: l, agent: r.agent, forecast: Forecast(l, asOf: r.asOf, now: now), height: 5)
            Text(LimitLook.outlook(l, asOf: r.asOf, now: now)).font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func show(_ window: String = "main") {
        dismiss()
        NSApp.setActivationPolicy(.regular)
        open(id: window)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func remove() {
        shows = .off
        // Without the number or a window, nothing of Eddy is left to see.
        if !NSApp.windows.contains(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) { NSApp.terminate(nil) }
    }
}

private extension View {
    /// One group of things in the panel. The panel itself is glass, so this is only a tint on it.
    func group(bottom: CGFloat = 14) -> some View {
        padding(.horizontal, 14).padding(.top, 14).padding(.bottom, bottom)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelTint(.rect(cornerRadius: 20, style: .continuous))
    }
    func panelTint(_ shape: some InsettableShape, _ strength: Double = 0.06) -> some View {
        background(Theme.ink.opacity(strength), in: shape).overlay { shape.strokeBorder(Theme.hairline, lineWidth: 1).allowsHitTesting(false) }
    }
}

private struct PanelButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        let configuration: Configuration
        @State private var over = false
        var body: some View {
            configuration.label.font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                .frame(maxWidth: .infinity).frame(height: 34)
                .panelTint(.capsule, over ? 0.13 : 0.08).contentShape(.capsule)
                .scaleEffect(configuration.isPressed ? 0.97 : 1).animation(.smooth(duration: 0.15), value: configuration.isPressed)
                .onHover { over = $0 }
        }
    }
}

/// A switch, or with no `on` a choice that moves along with each press, the way Control Center has them.
private struct PanelSwitch: View {
    @Environment(\.colorScheme) private var scheme
    let title: String, state: String, symbol: String, move: Move, on: Bool?, help: String
    let action: () -> Void
    @State private var plays = 0
    @State private var over = false

    var body: some View {
        let lit = on == true
        Button { plays += 1; withAnimation(.smooth(duration: 0.25)) { action() } } label: {
            HStack(spacing: 9) {
                LiveIcon(symbol, move, plays: plays, size: 15).font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(lit ? (scheme == .dark ? Theme.accent : .white) : Theme.ink)
                    .frame(width: 34, height: 34)
                    .background(lit ? (scheme == .dark ? .white : Theme.accent) : Theme.ink.opacity(0.1), in: .circle)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(state).font(.system(size: 12)).foregroundStyle(Theme.quiet).contentTransition(.opacity)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(7).panelTint(.capsule, over ? 0.1 : 0.06).contentShape(.capsule)
        }
        .buttonStyle(PressStyle()).onHover { over = $0 }.help(help)
        .accessibilityLabel(title).accessibilityValue(state)
    }
}

private struct RecentRow: View {
    @Environment(AppModel.self) private var app
    let session: SessionSummary
    let action: () -> Void
    @State private var over = false
    var body: some View {
        let known = app.library.sessions[session.id]
        Button(action: action) {
            HStack(spacing: 10) {
                ProjectIcon(project: known?.project ?? "", size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(known?.title ?? "Untitled session").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    Text("\(known?.project ?? "Unknown project"), \(session.last.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                .lineLimit(1)
                Spacer(minLength: 6)
                Text(session.totals.tokens.total == 0 ? "" : Format.money(session.totals.cost)).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(Theme.ink.opacity(over ? 0.07 : 0), in: .rect(cornerRadius: 12, style: .continuous)).contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.98)).padding(.horizontal, -8).onHover { over = $0 }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

extension LimitLook {
    /// What the pace so far means for a limit, in one sentence.
    static func outlook(_ limit: Limit, asOf: Date, now: Date) -> String {
        guard let resets = limit.resets else { return "Ready to use" }
        let end = "Resets in \(left(until: resets, from: now))"
        switch Forecast(limit, asOf: asOf, now: now)?.outcome {
        case .out: return "All used. \(end)."
        case .lasts(let share): return "Should last, with about \(percent(max(0, 1 - share))) to spare. \(end)."
        case .runsOut(let date):
            let time = now.distance(to: date) < 600 ? "At this pace it runs out any minute" : "At this pace it runs out in \(left(until: date, from: now))"
            return "\(time). \(end)."
        case .early: return "Too early to tell if it lasts. \(end)."
        case nil: return "\(end)."
        }
    }
}

/// How much is used, with a mark where an even pace would be by now.
struct LimitBar: View {
    let limit: Limit, agent: Agent, forecast: Forecast?
    var height: CGFloat = 8
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if limit.used > 0 { Capsule().fill(limit.used >= 0.9 ? LimitLook.high : LimitLook.color(agent)).frame(width: max(height, g.size.width * limit.used)).grow() }
                if let forecast, limit.used < 1 {
                    Capsule().fill(Theme.ink).frame(width: 2.5, height: height + 6)
                        .overlay { Capsule().stroke(Theme.card, lineWidth: 1) }
                        .offset(x: min(g.size.width - 3, max(0, g.size.width * forecast.even - 1.25)))
                        .help("Where an even pace would be by now: \(LimitLook.percent(forecast.even))")
                }
            }
            .frame(height: height).frame(maxHeight: .infinity)
        }
        .frame(height: height + 6)
        .accessibilityHidden(true)
    }
}

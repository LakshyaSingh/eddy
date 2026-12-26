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

/// The number itself.
struct MenuNumber: View {
    @Environment(AppModel.self) private var app
    @Environment(Meter.self) private var meter
    let shows: MenuBar

    var body: some View {
        switch shows {
        case .limit:
            let top = meter.board.tightest()
            Image(systemName: "gauge.with.dots.needle.67percent")
            Text(top.map { LimitLook.percent($0.limit.used) } ?? "–")
                .accessibilityLabel(top.map { "\($0.agent.name), \($0.limit.name) limit, \(LimitLook.percent($0.limit.used)) used" } ?? "No limits to show")
        default:
            Image(systemName: "chart.bar.fill")
            Text(app.loading ? "–" : Format.money(app.pace.today)).accessibilityLabel("\(Format.money(app.pace.today)) of inference today")
        }
    }
}

/// Opens under the number.
struct MenuPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(Meter.self) private var meter
    @Environment(\.openWindow) private var open
    @Environment(\.dismiss) private var dismiss
    @AppStorage(MenuBar.key) private var shows = MenuBar.spend

    var body: some View {
        let now = Date.now
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Today").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
                    Text(Format.money(app.pace.today)).font(.system(size: 34, weight: .bold)).tracking(-1).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
                    Text(app.pace.usual > 0 ? "Usually \(Format.money(app.pace.usual)) by now" : "No earlier days to compare").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                Spacer(minLength: 16)
                MiniBars(values: week).frame(width: 96, height: 44).help("The last 14 days")
            }
            .accessibilityElement(children: .combine)
            let limits = meter.board.readings.flatMap { r in r.limits.map { (reading: r, limit: $0.at(now)) } }
            if !limits.isEmpty {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(Array(limits.enumerated()), id: \.offset) { _, l in row(l.reading, l.limit, now) }
                }
            }
            Theme.hairline.frame(height: 1)
            HStack(spacing: 14) {
                Button("Open Eddy", action: show).buttonStyle(MainButton(compact: true))
                Spacer()
                Menu {
                    Picker("Show in the menu bar", selection: $shows) { ForEach([MenuBar.spend, .limit], id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline)
                    Divider()
                    Button("Remove from Menu Bar", action: remove)
                    Button("Quit Eddy") { NSApp.terminate(nil) }
                } label: { Image(systemName: "ellipsis.circle").font(.system(size: 17)).foregroundStyle(Theme.quiet) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
            }
        }
        .padding(20)
        .frame(width: 300)
        .task { await app.wake(); if meter.checked.distance(to: .now) > 120 { await meter.refresh() } }
    }

    private var week: [Double] {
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

    private func show() {
        dismiss()
        NSApp.setActivationPolicy(.regular)
        open(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func remove() {
        shows = .off
        // Without the number or a window, nothing of Eddy is left to see.
        if !NSApp.windows.contains(where: { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized) }) { NSApp.terminate(nil) }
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

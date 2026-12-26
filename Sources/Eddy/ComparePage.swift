import SwiftUI
import EddyCore

/// Two periods side by side, and what made the difference.
struct ComparePage: View {
    @Environment(AppModel.self) private var app
    @State private var preset = Preset.week
    @State private var custom: (before: DateInterval, after: DateInterval)?
    @State private var result: Comparison?

    enum Preset: String, CaseIterable { case week = "7 days", month = "30 days", calendar = "This month", custom = "Your dates" }

    var body: some View {
        PageScroll {
            Group {
                if let c = result { headline(c) } else { Headline(lead: "Before & After.", rest: "What changed, and why.") }
            }
            .reveal()
            VStack(alignment: .leading, spacing: 16) {
                Segments("Periods", selection: $preset, options: Preset.allCases.map { ($0, $0.rawValue) })
                if preset == .custom { Dates(ranges: Binding(get: { custom ?? periods(.week) }, set: { custom = $0 }), first: app.visible.first?.time ?? .now) }
            }
            .reveal(1)
            if let c = result {
                Sides(comparison: c).reveal(2)
                if !c.factors.isEmpty { Why(comparison: c).reveal(3) }
                if c.before.totals.cost + c.after.totals.cost > 0 { Movers(comparison: c).reveal(3) }
            }
        }
        .task(id: Key(built: app.version, before: chosen.before, after: chosen.after)) {
            let entries = app.visible, chosen = chosen
            let made = await Task.detached(priority: .userInitiated) { Comparison(entries, before: chosen.before, after: chosen.after) }.value
            if !Task.isCancelled { result = made }
        }
        .onChange(of: preset) { old, new in if new == .custom, custom == nil { custom = periods(old) } }
    }

    private struct Key: Equatable { let built: Int, before: DateInterval, after: DateInterval }
    private var chosen: (before: DateInterval, after: DateInterval) { preset == .custom ? custom ?? periods(.week) : periods(preset) }

    /// Whole days only, because a day that has just begun would always look cheap.
    private func periods(_ p: Preset) -> (before: DateInterval, after: DateInterval) {
        let c = Calendar.current, today = c.startOfDay(for: .now)
        func back(_ n: Int, from d: Date) -> Date { c.date(byAdding: .day, value: -n, to: d)! }
        if p == .calendar {
            let start = c.dateInterval(of: .month, for: today)!.start, last = c.date(byAdding: .month, value: -1, to: start)!
            let days = c.dateComponents([.day], from: start, to: today).day! + 1
            let end = min(start, c.date(byAdding: .day, value: days, to: last)!)
            return (DateInterval(start: last, end: end), DateInterval(start: start, end: back(-1, from: today)))
        }
        let n = p == .month ? 30 : 7, middle = back(n, from: today)
        return (DateInterval(start: back(n, from: middle), end: middle), DateInterval(start: middle, end: today))
    }

    private func headline(_ c: Comparison) -> Headline {
        let x = c.value(c.before, .cost), y = c.value(c.after, .cost), daily = c.perDay ? " a day" : ""
        if x == 0, y == 0 { return Headline(lead: "Nothing to compare.", rest: "Neither period has any usage.") }
        if Format.money(abs(y - x)) == Format.money(0) || max(x, y) > 0 && abs(y - x) / max(x, y) < 0.01 { return Headline(lead: "About the same.", rest: "\(Format.money(y))\(daily) in both periods.") }
        let top = c.factors.max { $0.effect * (y - x) < $1.effect * (y - x) }
        let why = switch top?.kind {
        case .prompts: y > x ? "Mostly because you typed more." : "Mostly because you typed less."
        case .steps: y > x ? "Mostly because each prompt took more work." : "Mostly because each prompt took less work."
        case .context: y > x ? "Mostly because each request carried more." : "Mostly because each request carried less."
        case .price: y > x ? "Mostly because each token cost more." : "Mostly because each token cost less."
        case nil: "From \(Format.money(x)) to \(Format.money(y))."
        }
        return Headline(lead: "\(Format.money(abs(y - x))) \(y > x ? "more" : "less")\(daily).", rest: why)
    }
}

/// Four dates. The second period never starts before the first.
private struct Dates: View {
    @Binding var ranges: (before: DateInterval, after: DateInterval)
    let first: Date
    var body: some View {
        HStack(spacing: 36) {
            range("Before", ranges.before) { ranges.before = $0 }
            range("After", ranges.after) { ranges.after = $0 }
        }
        .font(.system(size: 13)).foregroundStyle(Theme.quiet)
    }

    private func range(_ name: String, _ i: DateInterval, _ set: @escaping (DateInterval) -> Void) -> some View {
        let c = Calendar.current, last = c.date(byAdding: .day, value: -1, to: i.end)!
        func make(_ a: Date, _ b: Date) -> DateInterval {
            let a = c.startOfDay(for: a), b = c.startOfDay(for: b)
            return DateInterval(start: min(a, b), end: c.date(byAdding: .day, value: 1, to: max(a, b))!)
        }
        let limits = min(c.startOfDay(for: first), i.start)...max(Date.now, last)
        return HStack(spacing: 8) {
            Text(name).fontWeight(.semibold).foregroundStyle(Theme.ink)
            DatePicker("\(name) starts", selection: Binding(get: { i.start }, set: { set(make($0, max($0, last))) }), in: limits, displayedComponents: .date).labelsHidden()
            Text("to")
            DatePicker("\(name) ends", selection: Binding(get: { last }, set: { set(make(min($0, i.start), $0)) }), in: limits, displayedComponents: .date).labelsHidden()
        }
    }
}

private struct Sides: View {
    @Environment(AppModel.self) private var app
    let comparison: Comparison

    var body: some View {
        let c = comparison
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 28) {
                side("Before", c.before, Theme.other)
                side("After", c.after, Theme.accent)
            }
            Theme.hairline.frame(height: 1)
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 12) {
                row("Prompts", c.value(c.before, .turns), c.value(c.after, .turns)) { c.perDay && $0 < 100 ? $0.formatted(.number.precision(.fractionLength(1))) : Format.count($0) }
                row("Tokens", c.value(c.before, .tokens), c.value(c.after, .tokens), Format.count)
                row("Days used", Double(c.before.active), Double(c.after.active)) { "\(Int($0))" }
            }
            .font(.system(size: 14)).monospacedDigit()
            if c.perDay { Text("The periods differ in length, so everything is shown per day.").font(.system(size: 13)).foregroundStyle(Theme.quiet) }
        }
        .card()
    }

    private func side(_ name: String, _ s: Comparison.Side, _ color: Color) -> some View {
        let most = max(comparison.value(comparison.before, .cost), comparison.value(comparison.after, .cost), .leastNonzeroMagnitude), v = comparison.value(s, .cost)
        return Button { app.showSessions(SessionFilter(interval: s.interval)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(name), \(s.interval.days)").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
                Text(Format.money(v)).font(.system(size: 40, weight: .bold)).tracking(-1.2).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
                GeometryReader { g in Capsule().fill(color).frame(width: max(6, g.size.width * v / most)).grow() }.frame(height: 8).padding(.top, 4)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.985)).help("See the sessions").frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ name: String, _ x: Double, _ y: Double, _ format: @escaping (Double) -> String) -> some View {
        GridRow {
            Text(name).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading)
            Text(format(x)).foregroundStyle(Theme.ink).gridColumnAlignment(.trailing)
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.quiet).accessibilityLabel("to")
            Text(format(y)).fontWeight(.semibold).foregroundStyle(Theme.ink).gridColumnAlignment(.trailing)
        }
    }
}

func signed(_ v: Double) -> String { Format.money(abs(v)) == "$0" ? "$0" : (v < 0 ? "\u{2212}" : "+") + Format.money(abs(v)) }

/// A bar that grows to the right for more, and to the left for less.
private struct ChangeBar: View {
    let share: Double
    var body: some View {
        GeometryReader { g in
            let half = g.size.width / 2, w = max(2, half * min(1, abs(share)))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(height: 6)
                Capsule().fill(share > 0 ? Theme.accent : Theme.other).frame(width: w, height: 6).offset(x: share > 0 ? half : half - w)
                Rectangle().fill(Theme.quiet).frame(width: 1, height: 14).offset(x: half)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 14).accessibilityHidden(true)
    }
}

private struct Why: View {
    let comparison: Comparison
    var body: some View {
        let most = max(comparison.factors.map { abs($0.effect) }.max() ?? 0, .leastNonzeroMagnitude)
        VStack(alignment: .leading, spacing: 20) {
            CardTitle("Why it changed", "Four things decide what you spend. Together they make up the whole difference.")
            ForEach(comparison.factors) { f in
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(f.kind)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        Text("From \(figure(f.kind, f.before)) to \(figure(f.kind, f.after))").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet)
                    }
                    .frame(width: 230, alignment: .leading)
                    ChangeBar(share: f.effect / most)
                    Text(signed(f.effect)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).frame(width: 84, alignment: .trailing)
                }
                .help(note(f.kind))
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
    private func title(_ k: Comparison.Factor.Kind) -> String {
        switch k {
        case .prompts: comparison.perDay ? "Prompts a day" : "Prompts you typed"
        case .steps: "Requests per prompt"
        case .context: "Tokens per request"
        case .price: "Price per million tokens"
        }
    }
    private func figure(_ k: Comparison.Factor.Kind, _ v: Double) -> String {
        switch k {
        case .prompts, .steps: v < 100 ? v.formatted(.number.precision(.fractionLength(0...1))) : Format.count(v)
        case .context: Format.count(v)
        case .price: Format.money(v * 1e6)
        }
    }
    private func note(_ k: Comparison.Factor.Kind) -> String {
        switch k {
        case .prompts: "How much you asked for."
        case .steps: "How many times the agent went back to the model for each thing you asked, its subagents included."
        case .context: "How much each request carried. Long conversations carry more."
        case .price: "What a token cost on average. Dearer models raise it, and so does reading less from the cache."
        }
    }
}

private struct Movers: View {
    @Environment(AppModel.self) private var app
    let comparison: Comparison
    @State private var kind = Kind.project
    @State private var all = false
    enum Kind: String, CaseIterable { case project = "Projects", model = "Models", effort = "Effort" }

    var body: some View {
        let movers = comparison.movers { e in switch kind { case .project: e.project; case .model: e.model; case .effort: e.effort } }.filter { Format.money(abs($0.change)) != "$0" }
        let most = max(movers.first.map { abs($0.change) } ?? 0, .leastNonzeroMagnitude), shown = all ? movers : Array(movers.prefix(8))
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                CardTitle("Where it changed", "Click one to see its sessions.")
                Spacer()
                Segments("Group by", selection: $kind, options: Kind.allCases.map { ($0, $0.rawValue) })
            }
            VStack(spacing: 0) {
                ForEach(shown) { m in
                    Button { open(m) } label: {
                        HoverRow {
                            HStack(spacing: 24) {
                                HStack(spacing: 10) {
                                    if kind == .project { ProjectIcon(project: m.id, size: 28) } else if kind == .model { Logo(m.id, size: 15, color: app.color(m.id)) }
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(name(m)).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                                        Text(m.before == 0 ? "New" : m.after == 0 ? "Not used any more" : "From \(Format.money(m.before)) to \(Format.money(m.after))").font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet).lineLimit(1)
                                    }
                                }
                                .frame(width: 218, alignment: .leading)
                                ChangeBar(share: m.change / most)
                                Text(signed(m.change)).font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).frame(width: 84, alignment: .trailing)
                            }
                        }
                    }
                    .buttonStyle(PressStyle(scale: 0.99))
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, -12)
            if movers.count > 8 { Button(all ? "Show fewer" : "Show all \(movers.count)") { all.toggle() }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13)) }
        }
        .card()
    }

    private func name(_ m: Comparison.Mover) -> String {
        switch kind { case .project: m.id; case .model: Pricing.displayName(m.id); case .effort: Effort.name(m.id) }
    }
    private func open(_ m: Comparison.Mover) {
        var f = SessionFilter(interval: (m.after == 0 ? comparison.before : comparison.after).interval)
        switch kind { case .project: f.project = m.id; case .model: f.model = m.id; case .effort: f.effort = m.id }
        app.showSessions(f)
    }
}

import LimitViews
import SwiftUI
import EddyCore

struct OverviewPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PageScroll {
            Hero().reveal()
            UsageCard().reveal(1)
            if app.day != nil { DaySessions().reveal(1) }
            HStack(alignment: .top, spacing: 20) {
                FavoriteCard().frame(maxHeight: .infinity)
                TopProjectsCard().frame(maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .reveal(2)
            CalendarCard().reveal()
            InsightPair().reveal()
        }
    }
}

/// The sessions behind a day.
private struct DaySessions: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let rows = Analytics.sessions(app.snapshot.entries).sorted { ($0.totals.cost, $0.id) > ($1.totals.cost, $1.id) }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardTitle("Sessions that day")
                    Spacer()
                    if rows.count > 5 { Button("See all \(rows.count)") { app.showSessions(SessionFilter()) }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.accent) }
                }
                VStack(spacing: 0) { ForEach(rows.prefix(5)) { SessionRow(row: $0) } }.padding(.horizontal, -12)
            }
            .card()
        }
    }
}

/// The one number the page is about, with how today and this month are going beside it.
private struct Hero: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .bottom, spacing: 32) {
                HeroNumber()
                Spacer(minLength: 0)
                PaceView()
            }
            VStack(alignment: .leading, spacing: 20) {
                HeroNumber()
                PaceView()
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }
}

private struct HeroNumber: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let s = app.snapshot
        VStack(alignment: .leading, spacing: 2) {
            Text("Inference \(app.periodPhrase)").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.quiet)
            Ticker(s.totals.cost, .money, countsUp: true)
                .font(.system(size: 96, weight: .bold)).tracking(-4)
                .foregroundStyle(Theme.ink)
                .padding(.top, -8)
                // Closer than this, the comma in $1,234 nearly touches the line below.
                .padding(.bottom, -2)
            Text("\(Format.count(s.totals.tokens.total)) tokens, \(Format.plural(s.sessionCount, "session")), \(Format.plural(s.projects.count, "project"))")
                .font(.system(size: 17)).foregroundStyle(Theme.quiet)
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .help(Metric.cost.help)
    }
}

/// Today against your usual day, and where this month is heading. Neither depends on the period.
private struct PaceView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let p = app.pace
        HStack(alignment: .top, spacing: 36) {
            stat("Today", p.today, p.usual > 0 ? "Usually \(Format.money(p.usual)) by now" : "No earlier days to compare")
                .help("Usually: the average spent by this time of day over the last 30 days, days off included.")
            VStack(alignment: .leading, spacing: 9) {
                stat(Date.now.formatted(.dateTime.month(.wide)), p.month, "On pace for \(Format.money(p.monthEnd))")
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.track)
                        Capsule().fill(Theme.accent).frame(width: max(4, g.size.width * p.month / max(p.monthEnd, .leastNonzeroMagnitude))).grow()
                    }
                }
                .frame(height: 4)
                .accessibilityHidden(true)
            }
            .help("On pace for: this month so far, plus the days left at your average for the last 30 days.")
        }
        .fixedSize()
    }

    private func stat(_ title: String, _ value: Double, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
            Text(Format.money(value)).font(.system(size: 28, weight: .bold)).tracking(-0.8).monospacedDigit().foregroundStyle(Theme.ink)
            Text(note).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Holds the chart's own choices, so changing one redraws this card and nothing else.
private struct UsageCard: View {
    @Environment(AppModel.self) private var app
    @AppStorage("chartStyle") private var style = ChartStyle.bars
    @State private var pointed = Pointed<Int>()

    var body: some View {
        let s = app.snapshot
        VStack(alignment: .leading, spacing: 20) {
            FourNumbers(columns: columns, average: average, pointed: pointed)
            UsageChart(entries: s.entries, previous: s.previousEntries, interval: s.interval, metric: .cost,
                       style: style == .running ? .running : .bars, average: true, height: 280, shared: pointed)
            HStack {
                ChartKey(style: style)
                Spacer()
                Segments("Chart", selection: $style, options: [(.bars, "Over time"), (.running, "Running total")])
            }
        }
        .card(padding: 20)
    }

    /// Everything in each column of the chart, or up to it for a running total.
    private var columns: [Totals] {
        let s = app.snapshot
        return Analytics.columns(s.entries, of: s.interval, unit: Analytics.unit(for: s.interval), running: style == .running)
    }

    /// The days to spread a total over, where the chart has a line for the daily average.
    private var average: Int? {
        let s = app.snapshot, days = Analytics.steps(of: s.interval, unit: .day).count
        return style != .running && days >= 7 && Analytics.unit(for: s.interval) == .day ? days : nil
    }
}

/// Says what each line in the chart is, with the dates it covers.
private struct ChartKey: View {
    @Environment(AppModel.self) private var app
    let style: ChartStyle

    var body: some View {
        let s = app.snapshot, days = Analytics.steps(of: s.interval, unit: .day).count
        HStack(spacing: 18) {
            if style == .running {
                item(false, app.periodName, days > 1 ? s.interval : nil)
                if !s.previousEntries.isEmpty {
                    item(true, app.previousPhrase.prefix(1).uppercased() + app.previousPhrase.dropFirst(), days > 1 ? s.interval.earlier(days: days) : nil)
                } else if app.day != nil || app.span != .all {
                    Text(s.previous == nil ? "Your history doesn’t go back far enough to compare." : "No usage in the \(app.previousPhrase).")
                }
            } else if Analytics.unit(for: s.interval) == .day {
                if days >= 7 { item(true, "Daily average, \(Format.money(s.totals.cost / Double(days)))", nil) }
                Text("Click a day to open it.")
            } else {
                Text("Point at a column for its models.")
            }
        }
        .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
    }

    private func item(_ dashed: Bool, _ name: String, _ dates: DateInterval?) -> some View {
        HStack(spacing: 7) {
            LineSample(dashed: dashed)
            Text(name).fontWeight(.medium).foregroundStyle(Theme.ink)
            if let dates { Text(dates.days) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The period in four numbers. While the pointer is on a column of the chart, they are about that column.
private struct FourNumbers: View {
    @Environment(AppModel.self) private var app
    let columns: [Totals]
    let average: Int?
    let pointed: Pointed<Int>

    var body: some View {
        let whole = app.snapshot.totals, one = pointed.at.flatMap { columns.indices.contains($0) ? columns[$0] : nil }
        HStack(spacing: 16) {
            ForEach(Metric.allCases) { m in
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet)
                    Ticker(m.value(one ?? whole), m).font(.system(size: 28, weight: .bold)).tracking(-0.8).foregroundStyle(Theme.ink).lineLimit(1)
                    Roomy(one.map { note(m, $0, whole) } ?? change(m) ?? (" ", "")).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
                .help(m.help)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    /// What to hold a column's number against.
    private func note(_ m: Metric, _ one: Totals, _ whole: Totals) -> (String, String) {
        if let average { return ("Average \(m.format(m.value(whole) / Double(average)))", "a day") }
        let all = m.value(whole)
        return all > 0 ? (Format.percent(m.value(one) / all), "of the total") : (" ", "")
    }

    private func change(_ metric: Metric) -> (String, String)? {
        guard let previous = app.snapshot.previous else { return nil }
        let was = metric.value(previous), now = metric.value(app.snapshot.totals)
        guard was > 0 else { return nil }
        let ratio = now / was
        if ratio >= 3 { return ("\(ratio.formatted(.number.precision(.fractionLength(ratio < 10 ? 1 : 0))))×", app.previousPhrase) }
        let d = Int(((ratio - 1) * 100).rounded())
        return d == 0 ? ("Same", "as \(app.previousPhrase)") : ("\(d > 0 ? "Up" : "Down") \(abs(d))%", "on \(app.previousPhrase)")
    }
}

/// The favorite, stated plainly, over how the rest compare.
private struct FavoriteCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let s = app.snapshot
        let models = s.models.filter { $0.totals.requests > 0 }.sorted { $0.totals.requests > $1.totals.requests }
        let total = Double(max(1, s.totals.requests))
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                CardTitle("Favorite model")
                Spacer()
                Button("Compare models") { app.go(to: .models) }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13))
            }
            if let top = models.first {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 11) {
                        if Brand(top.id) != nil { Logo(top.id, size: 34) }
                        Text(Pricing.displayName(top.id)).font(.system(size: 40, weight: .bold)).tracking(-1.4).foregroundStyle(Theme.ink)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Text("Answered \(Format.count(top.totals.requests)) of \(Format.count(s.totals.requests)) requests, at \(Format.money(top.totals.cost / Double(top.totals.requests))) each.")
                        .font(.system(size: 14)).foregroundStyle(Theme.quiet)
                }
                VStack(spacing: 0) {
                    ForEach(Array(models.prefix(4).enumerated()), id: \.element.id) { i, m in
                        Button { app.go(to: .models, model: m.id) } label: {
                            RankBar(name: Pricing.displayName(m.id), value: Format.percent(Double(m.totals.requests) / total), model: m.id,
                                    fraction: Double(m.totals.requests) / total, color: app.color(m.id), order: i)
                        }
                        .buttonStyle(PressStyle(scale: 0.985))
                    }
                }
                .padding(.horizontal, -12)
            } else {
                Text("No model requests in this period.").font(.system(size: 14)).foregroundStyle(Theme.quiet)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

private struct TopProjectsCard: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let top = app.snapshot.projects.prefix(6), most = max(top.map(\.totals.cost).max() ?? 0, .leastNonzeroMagnitude)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardTitle("Top projects")
                Spacer()
                Button("See all") { app.go(to: .projects) }.buttonStyle(.plain).foregroundStyle(Theme.accent).font(.system(size: 13))
            }
            VStack(spacing: 0) {
                ForEach(Array(top.enumerated()), id: \.element.id) { i, p in
                    Button { app.go(to: .projects, project: p.id) } label: {
                        HoverRow {
                            HStack(spacing: 13) {
                                ProjectIcon(project: p.id, size: 36)
                                VStack(spacing: 7) {
                                    HStack(spacing: 12) {
                                        Text(p.id).foregroundStyle(Theme.ink).lineLimit(1)
                                        Spacer(minLength: 0)
                                        Text(Format.money(p.totals.cost)).monospacedDigit().foregroundStyle(Theme.ink)
                                    }
                                    .font(.system(size: 14, weight: .medium))
                                    GeometryReader { g in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Theme.track)
                                            Capsule().fill(Theme.accent).frame(width: max(6, g.size.width * p.totals.cost / most)).grow(i)
                                        }
                                    }
                                    .frame(height: 6)
                                    .accessibilityHidden(true)
                                }
                            }
                        }
                    }
                    .buttonStyle(PressStyle(scale: 0.985))
                }
            }
            .padding(.horizontal, -12)
            if top.isEmpty { Text("Nothing in this period.").font(.system(size: 14)).foregroundStyle(Theme.quiet) }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

private struct InsightPair: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let found = app.insights
        if found.count >= 2 {
            HStack(alignment: .top, spacing: 20) {
                ForEach(found.prefix(2)) { InsightCard(insight: $0, tint: Theme.accent).frame(maxHeight: .infinity) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

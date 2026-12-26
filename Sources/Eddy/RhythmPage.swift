import SwiftUI
import EddyCore

struct RhythmPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let streak = Analytics.streaks(app.days), grid = Analytics.rhythm(app.snapshot.entries)
        PageScroll {
            Headline(lead: streak.current > 1 ? "\(streak.current) days in a row." : "\(Format.plural(app.snapshot.totals.turns, "turn")).",
                     rest: streak.current > 1 && streak.current == streak.longest ? "Your longest streak yet."
                        : "Your longest streak is \(Format.plural(streak.longest, "day")).")
                .reveal()
            HStack(alignment: .top, spacing: 20) {
                ClockCard(grid: grid).frame(maxHeight: .infinity)
                WeekdayCard(streak: streak, grid: grid).frame(maxHeight: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
            .reveal(1)
            CalendarCard().reveal(2)
            WeekCard(grid: grid).reveal()
        }
    }
}

private struct ClockCard: View {
    @Environment(AppModel.self) private var app
    let grid: [[Totals]]
    var body: some View {
        let hours = (0..<24).map { h in Double((0..<7).reduce(0) { $0 + grid[$1][h].turns }) }
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Your day", "Prompts by hour \(app.periodPhrase).")
            DayClock(values: hours, caption: { (hourName($0), Format.plural(Int(hours[$0]), "prompt")) }, color: Theme.accent)
                .frame(maxWidth: .infinity).frame(height: 320)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

private struct WeekdayCard: View {
    @Environment(AppModel.self) private var app
    let streak: (current: Int, longest: Int)
    let grid: [[Totals]]

    var body: some View {
        let calendar = Calendar.current
        let days = grid.map { $0.reduce(0) { $0 + $1.turns } }, most = Double(max(1, days.max() ?? 1))
        let all = max(1, days.reduce(0, +))
        let night = (0..<7).reduce(0) { sum, d in sum + [22, 23, 0, 1, 2, 3, 4].reduce(0) { $0 + grid[d][$1].turns } }
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Your week", "Prompts by weekday.")
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(Array((0..<7).map { ($0 + calendar.firstWeekday - 1) % 7 }.enumerated()), id: \.element) { i, d in
                    let top = Double(days[d]) == most
                    VStack(spacing: 7) {
                        Text(Format.count(days[d])).font(.system(size: 12, weight: top ? .semibold : .regular)).monospacedDigit().foregroundStyle(top ? Theme.ink : Theme.quiet)
                        Capsule().fill(Theme.accent.opacity(top ? 1 : 0.5))
                            .frame(height: max(14, 180 * Double(days[d]) / most))
                            .emerge(y: 0.1, .bottom, delay: Double(i) * 0.04, bounce: 0.25)
                        Text(calendar.shortWeekdaySymbols[d]).font(.system(size: 12, weight: top ? .semibold : .regular)).foregroundStyle(top ? Theme.ink : Theme.quiet)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(height: 226, alignment: .bottom)
            Spacer(minLength: 8)
            HStack(alignment: .top) {
                stat(Double(streak.current), .count, "day streak")
                stat(Double(streak.longest), .count, "longest streak")
                stat(Double(night) / Double(all), .percent, "from 10 PM to 5 AM")
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }

    private func stat(_ v: Double, _ style: Ticker.Style, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Ticker(v, style).font(.system(size: 28, weight: .bold)).tracking(-0.8).foregroundStyle(Theme.ink)
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private let hourNames = (0..<24).map { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: .now)!.formatted(.dateTime.hour()) }
func hourName(_ h: Int) -> String { hourNames[h] }

/// A year of days, one square each. Independent of the selected period; click a day to open it.
struct CalendarCard: View {
    @Environment(AppModel.self) private var app
    @State private var metric = Metric.cost
    @State private var pointed = Pointed<HeatGrid.Cell>()

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)!.start
        let weeks = (0..<53).reversed().map { back in
            let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek)!
            return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
        }
        let totals = app.days
        let level = Theme.heatLevels(totals.values.map { metric.value($0) })
        let busiest = totals.filter { $0.key >= weeks[0][0] && $0.key <= today && metric.value($0.value) > 0 }.max { (metric.value($0.value), $1.key) < (metric.value($1.value), $0.key) }?.key
        let peak = busiest.flatMap { day in weeks.firstIndex { $0.contains(day) }.map { HeatGrid.Cell(column: $0, row: weeks[$0].firstIndex(of: day)!) } }
        let active = totals.filter { $0.key >= weeks[0][0] && $0.value.turns > 0 }.count

        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                CardTitle("The past year", "\(Format.plural(active, "active day")). Click one to open it.")
                Spacer()
                Segments("Shade by", metric: $metric)
            }
            VStack(spacing: 6) {
                Canvas { ctx, size in
                    let step = (size.width + 3) / 53
                    for i in 0..<51 {
                        let first = weeks[i][0]
                        guard i == 0 ? calendar.component(.day, from: first) <= 14 : calendar.component(.month, from: first) != calendar.component(.month, from: weeks[i - 1][0]) else { continue }
                        ctx.draw(Text(first.formatted(.dateTime.month(.abbreviated))).font(.system(size: 11)).foregroundStyle(Theme.quiet), at: CGPoint(x: CGFloat(i) * step, y: 7), anchor: .leading)
                    }
                }
                .frame(height: 14)
                HeatGrid(levels: weeks.map { $0.map { d in d > today ? nil : level(totals[d].map { metric.value($0) } ?? 0) } }, gap: 3, pointed: pointed, peak: peak, part: { calendar.component(.month, from: weeks[$0][0]) }, tip: { cell in
                    let d = weeks[cell.column][cell.row]
                    return HeatTip(title: d.formatted(.dateTime.weekday(.wide).month(.wide).day()), totals: totals[d], metric: metric)
                }) { cell in
                    let d = weeks[cell.column][cell.row]
                    if totals[d] != nil { app.go(to: .overview); app.day = d }
                }
                .aspectRatio(53 / 7, contentMode: .fit)
            }
            .accessibilityElement()
            .accessibilityLabel("Calendar of the past year, \(active) active days")
            HeatLegend()
        }
        .card()
    }
}

private struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 5) {
            Text("Less")
            ForEach(0..<5, id: \.self) { RoundedRectangle(cornerRadius: 3).fill(Theme.heat($0)).frame(width: 12, height: 12) }
            Text("More")
        }
        .font(.system(size: 11)).foregroundStyle(Theme.quiet)
    }
}

/// Weekday by hour, for the selected period.
private struct WeekCard: View {
    @Environment(AppModel.self) private var app
    let grid: [[Totals]]
    @State private var metric = Metric.turns
    @State private var pointed = Pointed<HeatGrid.Cell>()

    var body: some View {
        let calendar = Calendar.current
        let level = Theme.heatLevels(grid.flatMap { $0.map { metric.value($0) } })
        let order = (0..<7).map { ($0 + calendar.firstWeekday - 1) % 7 }
        let row: CGFloat = 30, gap: CGFloat = 4
        let peak = Touch.peak((0..<24).flatMap { h in order.map { metric.value(grid[$0][h]) } }).map { HeatGrid.Cell(column: $0 / 7, row: $0 % 7) }

        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                CardTitle("Hour by hour", "Your week \(app.periodPhrase), in local time.")
                Spacer()
                Segments("Shade by", metric: $metric)
            }
            HStack(alignment: .top, spacing: gap) {
                VStack(alignment: .leading, spacing: gap) {
                    ForEach(order, id: \.self) { d in
                        Text(calendar.shortWeekdaySymbols[d]).font(.system(size: 11)).foregroundStyle(Theme.quiet).frame(width: 34, height: row, alignment: .leading)
                            .accessibilityLabel(calendar.weekdaySymbols[d])
                            .accessibilityValue(metric.format(grid[d].reduce(0) { $0 + metric.value($1) }))
                    }
                }
                VStack(spacing: gap) {
                    HeatGrid(levels: (0..<24).map { h in order.map { level(metric.value(grid[$0][h])) } }, gap: gap, cellHeight: row, corner: 0.2, pointed: pointed, peak: peak, part: { $0 / 6 }) { cell in
                        let d = order[cell.row], h = cell.column, t = grid[d][h]
                        return HeatTip(title: "\(calendar.weekdaySymbols[d]), \(hourName(h)) to \(hourName((h + 1) % 24))", totals: Metric.allCases.contains { $0.value(t) > 0 } ? t : nil, metric: metric)
                    }
                        .frame(height: 7 * row + 6 * gap)
                    Canvas { ctx, size in
                        for h in stride(from: 0, to: 24, by: 3) {
                            ctx.draw(Text(hourName(h)).font(.system(size: 11)).foregroundStyle(Theme.quiet), at: CGPoint(x: CGFloat(h) * (size.width + gap) / 24, y: 7), anchor: .leading)
                        }
                    }
                    .frame(height: 14)
                    .accessibilityHidden(true)
                }
            }
            HeatLegend()
        }
        .card()
    }
}

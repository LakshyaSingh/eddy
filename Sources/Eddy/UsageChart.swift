import LimitViews
import SwiftUI
import EddyCore

enum ChartStyle: String, CaseIterable { case bars, share, running }

/// Usage over time in one color. Hover, or focus it and use the arrow keys, for the breakdown by model.
/// Click a day, or press Return, to open it.
struct UsageChart: View {
    @Environment(AppModel.self) private var app
    let entries: ArraySlice<Entry>
    var previous: ArraySlice<Entry> = []
    let interval: DateInterval
    let metric: Metric
    var style = ChartStyle.bars
    /// The color of a chart that is not split.
    var tint = Theme.accent
    /// Stacks the models in their own shades, with a legend.
    var split = false
    /// Marks the daily average with a dashed line. Whoever turns it on says what the line is.
    var average = false
    var height: CGFloat = 280

    private static let prompts = "Your prompts and unlisted replies"
    /// Set by whoever shows more about the column under the pointer.
    var shared: Pointed<Int>?
    @State private var own = Pointed<Int>()
    private var pointed: Pointed<Int> { shared ?? own }

    var body: some View {
        let unit = Analytics.unit(for: interval)
        let data = table(unit)
        let colors = data.keys.map(color)
        VStack(alignment: .leading, spacing: 14) {
            // A new period, measure or style grows in. New usage in the same chart just appears.
            ZStack {
                Plot(data: data, colors: split ? colors : [tint], split: split, unit: unit, money: metric == .cost, pointed: pointed)
                    .id("\(interval.start.timeIntervalSince1970) \(metric) \(style) \(split) \(data.series)")
                    .transition(.opacity)
            }
            .overlay { Readout(data: data, colors: split ? colors : [], unit: unit, metric: metric, pointed: pointed) { app.day = $0 } }
            .frame(height: height)
            .overlay {
                if data.top == 0 { Text("Nothing in this period").font(.system(size: 14)).foregroundStyle(Theme.quiet) }
            }
            if split, data.keys.count > 1 {
                Flow(spacing: 16) {
                    ForEach(Array(data.keys.enumerated()), id: \.element) { i, name in
                        HStack(spacing: 6) {
                            Logo(name, size: 13, color: colors[i])
                            Text(name).font(.system(size: 12)).foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
        }
    }

    private func color(_ name: String) -> Color {
        app.snapshot.models.first { app.chartName($0.id) == name || Pricing.displayName($0.id) == name }.map { app.color($0.id) } ?? Theme.other
    }

    private func table(_ unit: Calendar.Component) -> ChartData {
        // Turns belong to prompts, which have no model, so those break down by agent.
        let byAgent = metric == .turns
        var data = ChartData(style: style, dates: Analytics.steps(of: interval, unit: unit))
        let slices = Analytics.buckets(entries, unit: unit) { byAgent ? $0.agent.name : $0.model }
        // A lone leftover keeps its own name instead of "Other".
        let folded = split && !byAgent ? Dictionary(grouping: Set(slices.map(\.key)).filter { !$0.isEmpty }, by: app.chartName) : [:]
        var names: [String: String] = [:]
        func name(_ key: String) -> String {
            if let known = names[key] { return known }
            let n = byAgent ? key : key.isEmpty ? Self.prompts : (folded[app.chartName(key)]?.count ?? 0) > 1 ? app.chartName(key) : Pricing.displayName(key)
            names[key] = n
            return n
        }
        var sums: [String: Double] = [:]
        // Each company's models sit together, the company used most first, so its shades read as one block.
        var maker: [String: Pricing.Maker] = [:], share: [Pricing.Maker: Double] = [:]
        for s in slices {
            let value = metric.value(s.totals), m = byAgent ? .other : Pricing.maker(s.key)
            sums[name(s.key), default: 0] += value
            maker[name(s.key)] = m
            share[m, default: 0] += value
        }
        func order(_ n: String) -> (Double, Double, Double, String) {
            let m = maker[n] ?? .other
            return (n == Self.prompts ? 1 : 0, -(share[m] ?? 0), n.hasPrefix("Other") ? 1 : -sums[n]!, n)
        }
        data.keys = sums.filter { $0.value > 0 }.keys.sorted { order($0) < order($1) }
        data.values = Array(repeating: Array(repeating: 0, count: data.keys.count), count: data.dates.count)
        let column = Dictionary(uniqueKeysWithValues: data.dates.enumerated().map { ($1, $0) })
        let row = Dictionary(uniqueKeysWithValues: data.keys.enumerated().map { ($1, $0) })
        for s in slices { if let i = column[s.bucket], let k = row[name(s.key)] { data.values[i][k] += metric.value(s.totals) } }
        data.sums = data.values.map { $0.reduce(0, +) }

        switch style {
        case .share:
            data.heights = zip(data.values, data.sums).map { row, sum in sum > 0 ? row.map { $0 / sum } : row }
            data.top = data.sums.contains { $0 > 0 } ? 1 : 0
            data.step = 0.25
            return data
        case .running:
            var sum = 0.0
            data.sums = data.sums.map { sum += $0; return sum }
            if !previous.isEmpty {
                // Lines up day one of each period.
                let calendar = Calendar.current, days = Analytics.steps(of: interval, unit: .day).count
                var each = Array(repeating: 0.0, count: data.dates.count)
                for s in Analytics.buckets(previous, unit: unit == .hour ? .hour : .day, key: { _ in "" }) {
                    let at = calendar.date(byAdding: .day, value: days, to: s.bucket)!
                    if let i = data.dates.lastIndex(where: { $0 <= at }) { each[i] += metric.value(s.totals) }
                }
                data.through = data.dates.map { DateInterval(start: interval.start, end: min(calendar.date(byAdding: unit, value: 1, to: $0)!, interval.end)) }
                data.throughBefore = data.through.map { $0.earlier(days: days) }
                data.before = each.reduce(into: []) { $0.append(($0.last ?? 0) + $1) }
            }
        case .bars:
            // An average means little for a handful of columns, or when the hours or months are uneven.
            if average, unit == .day, data.dates.count >= 7 { data.average = data.sums.reduce(0, +) / Double(data.dates.count) }
        }
        let most = max(data.sums.max() ?? 0, data.before.last ?? 0)
        guard most > 0 else { return data }
        // Round grid steps: 1, 2, 2.5 or 5 times a power of ten, three to five of them.
        let raw = most / 4, power = pow(10, floor(log10(raw)))
        data.step = [1, 2, 2.5, 5, 10].map { $0 * power }.first { $0 >= raw } ?? raw
        data.top = (most / data.step).rounded(.up) * data.step
        data.heights = split ? data.values.map { $0.map { $0 / data.top } } : data.sums.map { [$0 / data.top] }
        return data
    }
}

struct ChartData: Equatable {
    var style = ChartStyle.bars
    var dates: [Date] = []
    var keys: [String] = []
    /// [column][key], real values
    var values: [[Double]] = []
    /// The whole of each column, or the total so far for `running`.
    var sums: [Double] = []
    /// The previous period's running total per column.
    var before: [Double] = []
    /// The time each column's running total covers, and the matching time in the previous period.
    var through: [DateInterval] = []
    var throughBefore: [DateInterval] = []
    var average: Double?
    /// What is drawn, as fractions of the plot height.
    var heights: [[Double]] = []
    var top = 0.0
    var step = 1.0
    /// Changes when the chart is about something else, such as another project.
    var series: String { keys.count > 8 ? "" : keys.joined() }
}

private enum Frame { static let right: CGFloat = 48, foot: CGFloat = 24, head: CGFloat = 8 }

/// Lets every bar but the one pointed at step back.
private struct Spotlight: ViewModifier {
    let pointed: Pointed<Int>, column: CGFloat
    func body(content: Content) -> some View {
        content.mask {
            ZStack(alignment: .leading) {
                Rectangle().opacity(pointed.at == nil ? 1 : 0.3)
                    .animation(.easeOut(duration: 0.15), value: pointed.at == nil)
                if let i = pointed.at { Rectangle().frame(width: max(1.5, column)).offset(x: CGFloat(i) * column).transition(.identity) }
            }
            // Bars rise a little past their height before they settle.
            .padding(.top, -60)
        }
    }
}

/// Draws once. The columns then rise in groups, left to right, by stretching finished layers, so nothing is redrawn as they move.
private struct Plot: View {
    let data: ChartData
    let colors: [Color]
    let split: Bool
    let unit: Calendar.Component
    let money: Bool
    let pointed: Pointed<Int>
    @State private var grown = false
    @Environment(\.revealed) private var revealed
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { g in
            let width = max(1, g.size.width - Frame.right), high = max(1, g.size.height - Frame.head - Frame.foot)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in axes(&ctx, size) }
                Group {
                    if data.heights.isEmpty { EmptyView() } else if data.style == .running {
                        Canvas { ctx, size in line(&ctx, size) }.modifier(Rise(grown: grown, delay: 0))
                    } else {
                        let count = data.dates.count, group = max(1, Int((Double(count) / 10).rounded(.up))), column = width / CGFloat(count)
                        HStack(spacing: 0) {
                            ForEach(Array(stride(from: 0, to: count, by: group)), id: \.self) { from in
                                let to = min(from + group, count)
                                Canvas { ctx, size in bars(&ctx, size, from..<to, column) }
                                    .frame(width: column * CGFloat(to - from))
                                    .modifier(Rise(grown: grown, delay: Double(from) / Double(count) * 0.3))
                            }
                        }
                        .modifier(Spotlight(pointed: pointed, column: column))
                    }
                }
                .frame(width: width, height: high)
                .offset(y: Frame.head)
            }
        }
        .onChange(of: revealed, initial: true) { if revealed { grown = true } }
        .accessibilityHidden(true)
    }

    private struct Rise: ViewModifier {
        let grown: Bool, delay: Double
        @Environment(\.accessibilityReduceMotion) private var still
        func body(content: Content) -> some View {
            content.scaleEffect(y: grown || still ? 1 : 0.001, anchor: .bottom)
                .animation(.spring(duration: 0.55 / Motion.speed, bounce: 0.22).delay(delay / Motion.speed), value: grown)
        }
    }

    private func axes(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let width = size.width - Frame.right, bottom = size.height - Frame.foot, high = bottom - Frame.head
        let line = ctx.resolve(.color(Theme.hairline))
        for i in 0...(data.top > 0 ? Int((data.top / data.step).rounded()) : 0) {
            let y = Double(i) * data.step, at = bottom - (data.top > 0 ? high * y / data.top : 0)
            ctx.fill(Path(CGRect(x: 0, y: at, width: width, height: 1)), with: line)
            ctx.draw(Text(axis(y)).font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.quiet), at: CGPoint(x: size.width, y: at), anchor: .trailing)
        }
        guard !data.dates.isEmpty else { return }
        let column = width / CGFloat(data.dates.count), every = max(1, Int((Double(data.dates.count) / 7).rounded(.up)))
        for i in stride(from: 0, to: data.dates.count, by: every) where data.dates.count - i > every / 3 {
            ctx.draw(Text(tick(data.dates[i])).font(.system(size: 11)).foregroundStyle(Theme.quiet),
                     at: CGPoint(x: min(max((CGFloat(i) + 0.5) * column, 18), width - 18), y: size.height), anchor: .bottom)
        }
        if let average = data.average, data.top > 0 {
            let at = bottom - high * average / data.top
            ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: at)); $0.addLine(to: CGPoint(x: width, y: at)) },
                       with: .color(Theme.quiet.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
    }

    private func bars(_ ctx: inout GraphicsContext, _ size: CGSize, _ range: Range<Int>, _ column: CGFloat) {
        let w = min(max(1.5, column * 0.66), 40), r = min(w * 0.3, 6)
        for i in range {
            let total = data.heights[i].reduce(0, +) * size.height
            guard total > 0.3 else { continue }
            let x = (CGFloat(i - range.lowerBound) + 0.5) * column - w / 2
            let shape = Path(roundedRect: CGRect(x: x, y: size.height - total, width: w, height: total),
                             cornerRadii: .init(topLeading: min(r, total), bottomLeading: 0, bottomTrailing: 0, topTrailing: min(r, total)), style: .continuous)
            if data.heights[i].count == 1 { ctx.fill(shape, with: .color(colors.first ?? Theme.accent)); continue }
            var c = ctx, base = size.height
            c.clip(to: shape)
            for (k, v) in data.heights[i].enumerated() where v > 0 {
                let h = v * size.height
                c.fill(Path(CGRect(x: x, y: base - h, width: w, height: max(0.5, h - (h > 4 ? 1.5 : 0)))), with: .color(k < colors.count ? colors[k] : Theme.other))
                base -= h
            }
        }
    }

    private func line(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let column = size.width / CGFloat(data.dates.count)
        func path(_ ys: some Sequence<Double>) -> Path {
            Path { p in
                for (i, v) in ys.enumerated() {
                    let at = CGPoint(x: (CGFloat(i) + 0.5) * column, y: size.height * (1 - v))
                    if i == 0 { p.move(to: at) } else { p.addLine(to: at) }
                }
            }
        }
        if !data.before.isEmpty {
            ctx.stroke(path(data.before.map { $0 / data.top }), with: .color(Theme.quiet.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 4]))
        }
        // The current period may not be over: stop at now.
        let last = data.dates.lastIndex { $0 <= .now } ?? data.dates.count - 1
        let main = path(data.heights.prefix(last + 1).map { $0[0] })
        var area = main
        area.addLine(to: CGPoint(x: (CGFloat(last) + 0.5) * column, y: size.height))
        area.addLine(to: CGPoint(x: column / 2, y: size.height))
        area.closeSubpath()
        ctx.fill(area, with: .color(Theme.accent.opacity(0.12)))
        ctx.stroke(main, with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    private func axis(_ y: Double) -> String {
        if data.style == .share { return Format.percent(y) }
        if y == 0 { return money ? "$0" : "0" }
        if data.step < 1 || data.step != data.step.rounded() {
            return (money ? "$" : "") + y.formatted(.number.precision(.fractionLength(money ? 2 : 1)))
        }
        let (scale, unit) = data.top >= 1e9 ? (1e9, "B") : data.top >= 1e6 ? (1e6, "M") : data.top >= 1e4 ? (1e3, "K") : (1, "")
        return (money ? "$" : "") + (y / scale).formatted(.number.precision(.fractionLength(0...2))) + unit
    }

    private func tick(_ d: Date) -> String {
        switch unit {
        case .hour: d.formatted(.dateTime.hour())
        case .month: d.formatted(.dateTime.month(.abbreviated).year())
        default: d.formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

/// Everything that follows the pointer or the arrow keys. Kept apart from the plot, so pointing at a day never redraws the chart.
private struct Readout: View {
    let data: ChartData
    /// Empty when the chart is a single color.
    let colors: [Color]
    let unit: Calendar.Component
    let metric: Metric
    let pointed: Pointed<Int>
    let open: (Date) -> Void
    @FocusState private var focused: Bool
    private var picked: Int? {
        get { pointed.at }
        nonmutating set { pointed.at = newValue }
    }

    var body: some View {
        GeometryReader { g in
            let column = (g.size.width - Frame.right) / CGFloat(max(1, data.dates.count))
            // Only bars have a highest one: a running total always ends there, and shares all reach the top.
            let peak = data.style == .bars ? Touch.peak(data.sums) : nil
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(.rect)
                    .onContinuousHover { phase in
                        var hit: Int?
                        if case .active(let p) = phase, p.x < g.size.width - Frame.right { hit = Int(p.x / column) }
                        hit = hit.flatMap { data.dates.indices.contains($0) ? $0 : nil }
                        Touch.point(from: picked, to: hit, peak: peak)
                        if hit != picked { picked = hit }
                    }
                    .onTapGesture { p in choose(Int(p.x / column)) }
                    // Press and slide to feel your way along.
                    .gesture(DragGesture(minimumDistance: 4)
                        .onChanged { v in
                            guard !data.dates.isEmpty else { return }
                            let hit = min(max(Int(v.location.x / column), 0), data.dates.count - 1)
                            Touch.slide(from: pointed.slid ?? picked, to: hit, of: data.dates.count, peak: peak, part: part)
                            pointed.slid = hit
                            if hit != picked { picked = hit }
                        }
                        .onEnded { v in
                            pointed.slid = nil
                            if !CGRect(origin: .zero, size: g.size).contains(v.location) { picked = nil }
                        })
                if let picked, data.dates.indices.contains(picked) {
                    let x = (CGFloat(picked) + 0.5) * column
                    if data.style == .running {
                        let high = g.size.height - Frame.head - Frame.foot
                        if data.before.indices.contains(picked), data.top > 0 {
                            Circle().fill(Theme.card).stroke(Theme.quiet, lineWidth: 2).frame(width: 9, height: 9)
                                .offset(x: x - 4.5, y: Frame.head + high * (1 - data.before[picked] / data.top) - 4.5).allowsHitTesting(false)
                        }
                        // The line stops at now.
                        if data.dates[picked] <= .now {
                            Circle().fill(Theme.accent).stroke(Theme.card, lineWidth: 3).frame(width: 12, height: 12)
                                .offset(x: x - 6, y: Frame.head + high * (1 - (data.heights.isEmpty ? 0 : data.heights[picked][0])) - 6).allowsHitTesting(false)
                        }
                    }
                    tooltip(picked).modifier(BesidePoint(x: x, width: g.size.width))
                }
            }
        }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(-1) }
        .onKeyPress(.rightArrow) { move(1) }
        .onKeyPress(.return) { picked.map(choose); return .handled }
        .onKeyPress(.escape) { picked = nil; return .handled }
        .onChange(of: focused) { if !focused { picked = nil } }
        .onChange(of: data.dates) { picked = nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(metric.title) over time")
        .accessibilityChildren {
            ForEach(data.dates.indices, id: \.self) { i in
                Rectangle().accessibilityLabel(label(data.dates[i])).accessibilityValue(metric.format(data.sums[i]))
            }
        }
    }

    /// The stretch of time a column belongs to: a quarter of the day, a week, or a month. A few columns each stand alone.
    private func part(_ i: Int) -> Date {
        let calendar = Calendar.current, d = data.dates[i], few = data.dates.count <= 12
        return switch unit {
        case .hour: calendar.date(bySettingHour: calendar.component(.hour, from: d) / 6 * 6, minute: 0, second: 0, of: d) ?? d
        case .day where !few: calendar.dateInterval(of: data.dates.count > 100 ? .month : .weekOfYear, for: d)?.start ?? d
        case .month where !few: calendar.dateInterval(of: .year, for: d)?.start ?? d
        default: d
        }
    }
    private func choose(_ i: Int) {
        guard unit == .day, data.dates.indices.contains(i), data.values[i].contains(where: { $0 > 0 }) else { return }
        open(data.dates[i])
    }

    private func move(_ by: Int) -> KeyPress.Result {
        guard !data.dates.isEmpty else { return .ignored }
        picked = min(max((picked ?? (by > 0 ? -1 : data.dates.count)) + by, 0), data.dates.count - 1)
        return .handled
    }

    private func label(_ d: Date) -> String {
        switch unit {
        case .hour: d.formatted(.dateTime.weekday(.abbreviated).hour())
        case .weekOfYear: "Week of " + d.formatted(.dateTime.month(.abbreviated).day())
        case .month: d.formatted(.dateTime.month(.wide).year())
        default: d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }
    }

    @ViewBuilder private func tooltip(_ i: Int) -> some View {
        if data.before.indices.contains(i) { comparison(i) } else { breakdown(i) }
    }

    /// Both lines at the same point in their periods, with the dates each one covers.
    private func comparison(_ i: Int) -> some View {
        let now = data.through[i], days = Analytics.steps(of: now, unit: .day).count
        let title = unit == .hour ? "By \(now.end.formatted(.dateTime.hour()))" : i == data.dates.count - 1 ? "All \(days) days" : days == 1 ? "First day" : "First \(days) days"
        return VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                if data.dates[i] <= .now { line(false, now, data.sums[i]) }
                line(true, data.throughBefore[i], data.before[i])
            }
        }
        .fixedSize()
        .glassBubble()
    }

    private func line(_ dashed: Bool, _ dates: DateInterval, _ value: Double) -> some View {
        GridRow {
            LineSample(dashed: dashed)
            Text(unit == .hour ? label(day: dates.start) : dates.days).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Text(metric.format(value)).font(.system(size: 15, weight: .bold)).monospacedDigit()
                .foregroundStyle(dashed ? .secondary : .primary).padding(.leading, 10).gridColumnAlignment(.trailing)
        }
    }

    private func label(day: Date) -> String { day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    private func breakdown(_ i: Int) -> some View {
        let row = data.values[i], running = data.style == .running
        let parts = running ? [] : row.indices.filter { row[$0] > 0 }.sorted { row[$0] > row[$1] }
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text((running ? "Through " : "") + label(data.dates[i])).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                Text(metric.format(data.sums[i])).font(.system(size: 19, weight: .bold)).tracking(-0.3).monospacedDigit()
            }
            if !parts.isEmpty {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                    ForEach(parts.prefix(6), id: \.self) { k in
                        GridRow {
                            HStack(spacing: 6) {
                                if colors.indices.contains(k) { Logo(data.keys[k], size: 12, color: colors[k]) } else if Brand(data.keys[k]) != nil { Logo(data.keys[k], size: 12, color: .secondary) }
                                Text(data.keys[k]).foregroundStyle(.secondary)
                            }
                            Text(data.style == .share ? Format.percent(row[k] / data.sums[i]) : metric.format(row[k])).monospacedDigit().gridColumnAlignment(.trailing)
                        }
                    }
                }
                .font(.system(size: 12, weight: .medium))
            }
        }
        .fixedSize()
        .glassBubble()
    }
}

/// A short piece of a chart's line, to say which one is meant.
struct LineSample: View {
    let dashed: Bool
    var body: some View {
        Path { $0.move(to: CGPoint(x: 1, y: 2)); $0.addLine(to: CGPoint(x: 17, y: 2)) }
            .stroke(dashed ? Theme.quiet : Theme.accent, style: StrokeStyle(lineWidth: dashed ? 1.5 : 2.5, lineCap: dashed ? .butt : .round, dash: dashed ? [3, 3] : []))
            .frame(width: 18, height: 4)
            .accessibilityLabel(dashed ? "Dashed line" : "Solid line")
    }
}

extension DateInterval {
    /// The days covered, such as "Dec 12 – 18".
    var days: String {
        let last = end.addingTimeInterval(-1)
        return Calendar.current.isDate(start, inSameDayAs: last) ? start.formatted(.dateTime.month(.abbreviated).day()) : (start..<last).formatted(.interval.month(.abbreviated).day())
    }
    func earlier(days: Int) -> DateInterval {
        let c = Calendar.current
        return DateInterval(start: c.date(byAdding: .day, value: -days, to: start)!, end: c.date(byAdding: .day, value: -days, to: end)!)
    }
}

/// Puts a tooltip to the right of a point, or to the left where it would run off the edge.
struct BesidePoint: ViewModifier {
    let x: CGFloat
    let width: CGFloat
    @State private var own: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { own = $0 }
            .offset(x: x + 18 + own > width ? max(0, x - own - 18) : x + 18, y: 8)
    }
}

/// A tiny bar per step of the period, for table rows. Drawn once.
struct MiniBars: View {
    let values: [Double]
    /// The bars to stand out from the rest. Without it all do.
    var bright: Range<Int>?
    /// The bars with a dot above them.
    var marks: Set<Int> = []
    var body: some View {
        Canvas { ctx, size in
            guard let top = values.max(), top > 0 else { return }
            let step = size.width / CGFloat(values.count), w = max(1, step * 0.66)
            var bars = Path(), faint = Path(), empty = Path(), dots = Path()
            for (i, v) in values.enumerated() {
                let h = v > 0 ? max(2, size.height * v / top) : 1
                let r = CGRect(x: CGFloat(i) * step + (step - w) / 2, y: size.height - h, width: w, height: h)
                if marks.contains(i) { dots.addEllipse(in: CGRect(x: r.midX - 2.5, y: max(0, r.minY - 9), width: 5, height: 5)) }
                let corner = CGSize(width: min(1.5, w / 3), height: min(1.5, w / 3))
                if v <= 0 { empty.addRect(r) } else if bright?.contains(i) ?? true { bars.addRoundedRect(in: r, cornerSize: corner) } else { faint.addRoundedRect(in: r, cornerSize: corner) }
            }
            ctx.fill(faint, with: .color(Theme.accent.opacity(0.35)))
            ctx.fill(empty, with: .color(Theme.track))
            ctx.fill(bars, with: .color(Theme.accent))
            ctx.fill(dots, with: .color(Theme.ink))
        }
        .accessibilityHidden(true)
    }
}

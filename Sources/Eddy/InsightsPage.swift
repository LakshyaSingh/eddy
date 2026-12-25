import SwiftUI
import EddyCore

struct InsightsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let insights = app.insights
        PageScroll {
            Headline(lead: insights.isEmpty ? "Not enough to go on." : "What your sessions say.",
                     rest: insights.isEmpty ? "Choose a longer period to see patterns." : "Patterns \(app.periodPhrase).")
                .reveal()
            if let first = insights.first { InsightCard(insight: first, wide: true).reveal(1) }
            let others = Array(insights.dropFirst())
            let pairs = stride(from: 0, to: others.count, by: 2).map { Array(others[$0..<min($0 + 2, others.count)]) }
            ForEach(Array(pairs.enumerated()), id: \.element.first!.id) { i, pair in
                HStack(alignment: .top, spacing: 20) {
                    ForEach(pair) { InsightCard(insight: $0, wide: pair.count == 1).frame(maxHeight: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .reveal(i < 2 ? i + 2 : 0)
            }
        }
    }
}

struct InsightCard: View {
    let insight: Insight
    /// Puts the picture beside the text instead of above it.
    var wide = false
    /// Overrides the insight's own color.
    var tint: Color?

    var body: some View {
        Group {
            if wide {
                HStack(spacing: 40) {
                    text
                    InsightPicture(insight: insight, tint: tint).frame(width: 380, height: 180)
                }
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    InsightPicture(insight: insight, tint: tint).frame(height: 120)
                    text
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(insight.figure).font(.system(size: wide ? 72 : 46, weight: .bold)).tracking(wide ? -2.8 : -1.5).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(insight.title).font(.system(size: wide ? 21 : 17, weight: .semibold)).tracking(-0.3).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(insight.detail).font(.system(size: 14)).lineSpacing(2).foregroundStyle(Theme.quiet).padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
            if let tip = insight.tip {
                Label(tip, systemImage: "lightbulb.fill").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.accent).padding(.top, 12)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Draws an insight from its own numbers.
private struct InsightPicture: View {
    let insight: Insight
    var tint: Color?

    private var color: Color { tint ?? own }
    private var own: Color {
        switch insight.kind {
        case .cache, .upgrade: Theme.series[2]
        case .context, .idle: Theme.series[1]
        case .prompt, .subagents: Theme.series[6]
        case .hours, .weekend: Theme.series[0]
        case .day, .session: Theme.series[4]
        case .focus, .output: Theme.series[3]
        }
    }

    var body: some View {
        switch insight.visual {
        case .share(let v): share(v)
        case .compare(let items): compare(items)
        case .burst(let n): burst(n)
        case .bars(let values, let i): bars(values, i)
        case .parts(let items): parts(items)
        }
    }

    /// A field of 100 dots, filled one by one. Easier to feel than a number.
    private func share(_ v: Double) -> some View {
        GeometryReader { g in
            let across = g.size.width / g.size.height > 2.6 ? 25 : 20, down = 100 / across
            let step = min(g.size.width / CGFloat(across), g.size.height / CGFloat(down))
            HStack(spacing: 0) {
                ForEach(0..<5, id: \.self) { block in
                    Canvas { ctx, _ in
                        for i in (block * 20)..<(block * 20 + 20) {
                            let at = CGPoint(x: (CGFloat(i / down - block * 20 / down) + 0.5) * step, y: (CGFloat(i % down) + 0.5) * step)
                            dot(&ctx, at, step * 0.36, Theme.track)
                            // The last dot fills only as far as the share reaches.
                            let fill = min(1, max(0, v * 100 - Double(i)))
                            if fill > 0 { dot(&ctx, at, step * 0.36 * fill.squareRoot(), color) }
                        }
                    }
                    .frame(width: step * CGFloat(across) / 5, height: step * CGFloat(down))
                    .emerge(x: 0.7, y: 0.7, delay: Double(block) * 0.07, bounce: 0.3)
                }
            }
            .frame(height: g.size.height)
        }
    }

    private func dot(_ ctx: inout GraphicsContext, _ at: CGPoint, _ r: CGFloat, _ color: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: r * 2, height: r * 2)), with: .color(color))
    }

    private func compare(_ items: [(label: String, value: Double)]) -> some View {
        let most = max(items.map(\.value).max() ?? 0, .leastNonzeroMagnitude)
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(item.label).foregroundStyle(Theme.quiet)
                        Spacer()
                        Text(Format.money(item.value)).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.ink)
                    }
                    .font(.system(size: 12))
                    GeometryReader { g in
                        Capsule().fill(i == 0 ? color : Theme.ink.opacity(0.18))
                            .frame(width: max(20, g.size.width * item.value / most))
                            .emerge(x: 0.05, .leading, delay: 0.1 + Double(i) * 0.12, bounce: 0)
                    }
                    .frame(height: 20)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// One dot on the left sends out a line for every reply.
    private func burst(_ n: Int) -> some View {
        GeometryReader { g in
            let rows = 8, shown = min(n, 160), left = g.size.width * 0.34
            ZStack(alignment: .leading) {
                Canvas { ctx, size in
                    let from = CGPoint(x: 14, y: size.height / 2)
                    for row in 0..<rows {
                        let to = CGPoint(x: size.width, y: 6 + CGFloat(row) * (size.height - 12) / CGFloat(rows - 1))
                        ctx.stroke(Path { $0.move(to: from); $0.addCurve(to: to, control1: CGPoint(x: size.width * 0.55, y: from.y), control2: CGPoint(x: size.width * 0.5, y: to.y)) },
                                   with: .color(color.opacity(0.35)), lineWidth: 1.5)
                    }
                    dot(&ctx, from, 10, color)
                }
                .frame(width: left)
                .emerge(x: 0.2, y: 0.6, .leading, bounce: 0)
                Canvas { ctx, size in
                    let gapX = (size.width - 13) / CGFloat(max(1, (shown - 1) / rows))
                    for i in 0..<shown {
                        dot(&ctx, CGPoint(x: 5 + CGFloat(i / rows) * min(gapX, 20), y: 6 + CGFloat(i % rows) * (size.height - 12) / CGFloat(rows - 1)), 4.2, color.opacity(0.9))
                    }
                }
                .frame(width: g.size.width - left + 5)
                .emerge(x: 0.1, .leading, delay: 0.2)
                .offset(x: left - 5)
            }
        }
    }

    private func bars(_ values: [Double], _ highlight: Int) -> some View {
        Canvas { ctx, size in
            let most = max(values.max() ?? 0, .leastNonzeroMagnitude), width = size.width / CGFloat(max(1, values.count)), w = min(26, width * 0.7)
            for (i, v) in values.enumerated() {
                let h = max(3, (size.height - 6) * v / most)
                ctx.fill(Path(roundedRect: CGRect(x: (CGFloat(i) + 0.5) * width - w / 2, y: size.height - h, width: w, height: h), cornerRadius: min(6, w * 0.35), style: .continuous),
                         with: .color(i == highlight ? color : Theme.ink.opacity(0.14)))
            }
        }
        .emerge(y: 0, .bottom, delay: 0.1, bounce: 0.25)
    }

    private func parts(_ items: [(label: String, value: Double)]) -> some View {
        let colors = [color, color.opacity(0.7), color.opacity(0.45), Theme.ink.opacity(0.14)]
        let total = max(items.reduce(0) { $0 + $1.value }, .leastNonzeroMagnitude)
        return GeometryReader { g in
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                    let w = max(4, (g.size.width - CGFloat(items.count - 1) * 4) * item.value / total)
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(colors[min(i, 3)])
                        .overlay(alignment: .bottomLeading) {
                            if w > 64 {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(item.label).lineLimit(1)
                                    Text(Format.percent(item.value / total)).opacity(0.75)
                                }
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink).padding(10)
                            }
                        }
                        .frame(width: w)
                        .emerge(y: 0.05, .bottom, delay: Double(i) * 0.08, bounce: 0.2)
                        .help("\(item.label): \(Format.percent(item.value / total))")
                }
            }
        }
    }
}

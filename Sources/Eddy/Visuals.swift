import SwiftUI
import EddyCore

/// What the pointer is on. Views that show it read it here, so pointing at something redraws the readout and not the picture.
@Observable final class Pointed<Value: Equatable> {
    var at: Value?
    /// Where a slide was last, to know when it reaches the next step.
    @ObservationIgnored var slid: Value?
    func move(to value: Value?) { if value != at { at = value } }
}

/// A grid of shaded cells, drawn as a few pictures that arrive in a wave from the left.
struct HeatGrid: View {
    /// [column][row], a step of `Theme.heat`, or nil for a cell that is not there.
    let levels: [[Int?]]
    let gap: CGFloat
    /// Nil for square cells.
    var cellHeight: CGFloat?
    var corner = 0.24
    let pointed: Pointed<Cell>
    /// The busiest cell, and which columns belong together, for what a trackpad lets you feel.
    let peak: Cell?
    let part: (Int) -> Int
    /// What to say beside the cell the pointer is on.
    let tip: (Cell) -> HeatTip
    var tap: (Cell) -> Void = { _ in }

    struct Cell: Equatable { let column, row: Int }

    var body: some View {
        GeometryReader { g in
            let step = (g.size.width + gap) / CGFloat(max(1, levels.count)), down = (cellHeight ?? step - gap) + gap
            let group = max(1, Int((Double(levels.count) / 9).rounded(.up)))
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(stride(from: 0, to: levels.count, by: group)), id: \.self) { from in
                        let to = min(from + group, levels.count)
                        Canvas { ctx, _ in
                            var paths = Array(repeating: Path(), count: 5)
                            for c in from..<to {
                                for (r, level) in levels[c].enumerated() {
                                    guard let level else { continue }
                                    paths[level].addPath(shape(CGRect(x: CGFloat(c - from) * step, y: CGFloat(r) * down, width: step - gap, height: down - gap)))
                                }
                            }
                            for (i, p) in paths.enumerated() where !p.isEmpty { ctx.fill(p, with: .color(Theme.heat(i))) }
                        }
                        .frame(width: step * CGFloat(to - from))
                        .emerge(x: 0.9, y: 0.9, delay: Double(from) / Double(levels.count) * 0.3)
                    }
                }
                Outline(pointed: pointed) { shape(CGRect(x: CGFloat($0.column) * step, y: CGFloat($0.row) * down, width: step - gap, height: down - gap).insetBy(dx: 0.75, dy: 0.75)) }
                Tip(pointed: pointed, tip: tip) { size, at in
                    let middle = (CGFloat(at.column) + 0.5) * step - gap / 2
                    return CGSize(width: min(max(middle - size.width / 2, 0), max(0, g.size.width - size.width)), height: CGFloat(at.row) * down - size.height - 8)
                }
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                var hit: Cell?
                if case .active(let p) = phase { hit = cell(p, step, down) }
                Touch.point(from: pointed.at.map(place), to: hit.map(place), peak: peak.map(place), exact: true)
                pointed.move(to: hit)
            }
            .onTapGesture { p in if let hit = cell(p, step, down) { tap(hit) } }
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    guard let hit = cell(v.location, step, down), hit != pointed.slid ?? pointed.at else { return }
                    let old = pointed.slid ?? pointed.at
                    if hit == peak { Touch.play(.peak) } else { Touch.slide(from: old?.column, to: hit.column, of: levels.count, peak: nil, part: part) }
                    pointed.slid = hit
                    pointed.move(to: hit)
                }
                .onEnded { v in
                    pointed.slid = nil
                    if cell(v.location, step, down) == nil { pointed.move(to: nil) }
                })
        }
    }

    private func place(_ c: Cell) -> Int { c.column * 7 + c.row }
    private func shape(_ r: CGRect) -> Path { Path(roundedRect: r, cornerRadius: min(r.width, r.height) * corner, style: .continuous) }

    private func cell(_ p: CGPoint, _ step: CGFloat, _ down: CGFloat) -> Cell? {
        guard p.x >= 0, p.y >= 0 else { return nil }
        let c = Int(p.x / step), r = Int(p.y / down)
        return levels.indices.contains(c) && levels[c].indices.contains(r) && levels[c][r] != nil ? Cell(column: c, row: r) : nil
    }

    private struct Outline: View {
        let pointed: Pointed<Cell>
        let shape: (Cell) -> Path
        var body: some View {
            if let at = pointed.at { shape(at).stroke(Theme.ink, lineWidth: 1.5).allowsHitTesting(false) }
        }
    }

    /// Sits right above the cell, so the eye never has to leave it.
    private struct Tip: View {
        let pointed: Pointed<Cell>
        let tip: (Cell) -> HeatTip
        let place: (CGSize, Cell) -> CGSize
        @State private var size = CGSize.zero
        var body: some View {
            if let at = pointed.at {
                tip(at).fixedSize().glassBubble()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .offset(place(size, at))
                    .opacity(size == .zero ? 0 : 1)
            }
        }
    }
}

/// What happened in one cell: the measure the grid is shaded by, large, over the others.
struct HeatTip: View {
    let title: String
    let totals: Totals?
    let metric: Metric
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                if let totals {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(metric.format(metric.value(totals))).font(.system(size: 19, weight: .bold)).tracking(-0.3).monospacedDigit()
                        Text(metric.title.lowercased()).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("No usage").font(.system(size: 15, weight: .semibold))
                }
            }
            if let totals {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 4) {
                    ForEach(Metric.allCases.filter { $0 != metric }) { m in
                        GridRow {
                            Text(m.title).foregroundStyle(.secondary)
                            Text(m.format(m.value(totals))).monospacedDigit().gridColumnAlignment(.trailing)
                        }
                    }
                }
                .font(.system(size: 12, weight: .medium))
            }
        }
    }
}

/// Two bars split the same way, joined by ribbons, to show how shares shift from one measure to the other.
struct Ribbons: View {
    let top: [Double]
    let bottom: [Double]
    let colors: [Color]
    private let bar = 30.0

    var body: some View {
        VStack(spacing: 3) {
            split(top).emerge(x: 0, .leading, bounce: 0)
            Canvas { ctx, size in
                let a = spans(top, size.width), b = spans(bottom, size.width), mid = size.height / 2
                for i in colors.indices {
                    let path = Path { p in
                        p.move(to: CGPoint(x: a[i].0, y: 0))
                        p.addCurve(to: CGPoint(x: b[i].0, y: size.height), control1: CGPoint(x: a[i].0, y: mid), control2: CGPoint(x: b[i].0, y: mid))
                        p.addLine(to: CGPoint(x: b[i].1, y: size.height))
                        p.addCurve(to: CGPoint(x: a[i].1, y: 0), control1: CGPoint(x: b[i].1, y: mid), control2: CGPoint(x: a[i].1, y: mid))
                        p.closeSubpath()
                    }
                    ctx.fill(path, with: .linearGradient(Gradient(colors: [colors[i].opacity(0.5), colors[i].opacity(0.22)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                }
            }
            .emerge(y: 0, .top, delay: 0.2, bounce: 0)
            split(bottom).emerge(x: 0, .leading, delay: 0.4, bounce: 0)
        }
        .accessibilityHidden(true)
    }

    private func split(_ values: [Double]) -> some View {
        Canvas { ctx, size in
            ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 9, style: .continuous))
            for (i, s) in spans(values, size.width).enumerated() {
                ctx.fill(Path(CGRect(x: s.0, y: 0, width: max(1.5, s.1 - s.0 - 1.5), height: size.height)), with: .color(colors[i]))
            }
        }
        .frame(height: bar)
    }

    private func spans(_ v: [Double], _ width: Double) -> [(Double, Double)] {
        let total = max(v.reduce(0, +), .leastNonzeroMagnitude)
        var x = 0.0
        return v.map { let from = x; x += $0 / total * width; return (from, x) }
    }
}

/// The hours of the day around a clock face, midnight at the top. Longer rays are busier hours.
struct DayClock: View {
    /// 24 values
    let values: [Double]
    let caption: (Int) -> (String, String)
    let color: Color
    @State private var pointed = Pointed<Int>()

    var body: some View {
        let busiest = Touch.peak(values), peak = busiest ?? 0
        GeometryReader { g in
            let face = Face(side: min(g.size.width, g.size.height), size: g.size)
            ZStack {
                Canvas { ctx, _ in
                    for h in 0..<24 { face.ray(&ctx, h, 1, Theme.track.opacity(0.7)) }
                    for (h, name) in [(0, "12 AM"), (6, "6 AM"), (12, "12 PM"), (18, "6 PM")] {
                        var at = face.point(h, face.side / 2 - 6)
                        if h == 6 { at.x += 8 } else if h == 18 { at.x -= 8 }
                        ctx.draw(Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.quiet), at: at)
                    }
                }
                Rays(values: values, face: face, color: color, peak: peak, pointed: pointed).emerge(x: 0.6, y: 0.6, bounce: 0.3)
                Center(caption: caption, peak: peak, pointed: pointed)
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                var hit: Int?
                if case .active(let p) = phase { hit = face.hour(at: p) }
                Touch.point(from: pointed.at, to: hit, peak: busiest, exact: true)
                pointed.move(to: hit)
            }
            // Turns like a dial: the quarters of the day, the busiest hour, and midnight, where it starts over.
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    guard let hour = face.hour(at: v.location, anywhere: true), hour != pointed.slid ?? pointed.at else { return }
                    if hour == 0 { Touch.play(.end) } else if hour == busiest { Touch.play(.peak) } else if hour % 6 == 0 { Touch.play(.step) }
                    pointed.slid = hour
                    pointed.move(to: hour)
                }
                .onEnded { v in
                    pointed.slid = nil
                    pointed.move(to: face.hour(at: v.location))
                })
        }
        .accessibilityElement()
        .accessibilityLabel("Activity by hour. Busiest: \(caption(peak).0), \(caption(peak).1)")
    }

    private struct Face {
        let side: CGFloat, size: CGSize
        var inner: CGFloat { side * 0.25 }
        var outer: CGFloat { side / 2 - 22 }
        /// - Parameter anywhere: once you hold the dial, any distance from its middle will do.
        func hour(at p: CGPoint, anywhere: Bool = false) -> Int? {
            let x = p.x - size.width / 2, y = p.y - size.height / 2, away = hypot(x, y)
            guard anywhere ? away > 12 : away > inner * 0.8 && away < side / 2 else { return nil }
            let turn = (atan2(y, x) + .pi / 2) / (2 * .pi)
            return Int(((turn < 0 ? turn + 1 : turn) * 24).rounded()) % 24
        }
        func point(_ hour: Int, _ r: CGFloat) -> CGPoint {
            let a = Double(hour) / 24 * 2 * .pi - .pi / 2
            return CGPoint(x: size.width / 2 + cos(a) * r, y: size.height / 2 + sin(a) * r)
        }
        func ray(_ ctx: inout GraphicsContext, _ hour: Int, _ fraction: Double, _ color: Color) {
            let path = Path { $0.move(to: point(hour, inner)); $0.addLine(to: point(hour, inner + max(1, (outer - inner) * fraction))) }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: inner * 2 * .pi / 24 * 0.68, lineCap: .round))
        }
    }

    private struct Rays: View {
        let values: [Double], face: Face, color: Color, peak: Int
        let pointed: Pointed<Int>
        var body: some View {
            let shown = pointed.at ?? peak, most = max(values.max() ?? 0, .leastNonzeroMagnitude)
            Canvas { ctx, _ in
                for h in 0..<24 where values[h] > 0 { face.ray(&ctx, h, values[h] / most, color.opacity(h == shown ? 1 : 0.55)) }
            }
        }
    }

    private struct Center: View {
        let caption: (Int) -> (String, String)
        let peak: Int
        let pointed: Pointed<Int>
        var body: some View {
            let shown = caption(pointed.at ?? peak)
            VStack(spacing: 0) {
                Text(shown.0).font(.system(size: 22, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
                Text(shown.1).font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
        }
    }
}

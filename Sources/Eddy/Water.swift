import SwiftUI

/// Water in a round glass that can be stirred, splashed and filled. The surface is a row of springs, so a push in one place
/// runs along as a wave.
@MainActor
final class Water {
    struct Drop { var at: CGPoint, speed: CGVector, size: Double }
    struct Bubble { var at: CGPoint, speed = CGVector.zero, home: CGPoint, size: Double, shown = 0.0, popped = -1.0 }

    /// Where the glass is and where it is going.
    private(set) var center = CGPoint.zero, radius = 0.0, alpha = 0.0
    private var centerSpeed = CGVector.zero, radiusSpeed = 0.0
    var target = (center: CGPoint.zero, radius: 0.0, alpha: 1.0)
    /// How full it is, from 0 to 1.
    private(set) var level = 0.0
    var fill = 0.0
    var pours = false
    private(set) var drops: [Drop] = []
    var bubbles: [Bubble] = []
    private(set) var time = 0.0
    private var last: Date?
    private var heights = [Double](repeating: 0, count: 72), speeds = [Double](repeating: 0, count: 72)
    private var pointer: CGPoint?
    private var dice = Dice(seed: 7)

    // MARK: Moving

    func step(_ now: Date, still: Bool) {
        let gap = min(0.05, max(0, last.map { now.timeIntervalSince($0) } ?? 0))
        last = now
        if radius == 0 || still { center = target.center; radius = target.radius }
        if still {
            level = fill
            alpha = target.alpha
            for i in bubbles.indices { bubbles[i].at = bubbles[i].home; bubbles[i].shown = bubbles[i].popped < 0 ? 1 : 0 }
            return
        }
        for _ in 0..<4 { move(gap / 4) }
    }

    private func move(_ dt: Double) {
        guard dt > 0 else { return }
        time += dt
        // The glass glides to its place without swinging past it, and its water leans the other way.
        let pull = 42.0, brake = 2 * pull.squareRoot(), before = centerSpeed.dx
        centerSpeed.dx += ((target.center.x - center.x) * pull - centerSpeed.dx * brake) * dt
        centerSpeed.dy += ((target.center.y - center.y) * pull - centerSpeed.dy * brake) * dt
        radiusSpeed += ((target.radius - radius) * pull - radiusSpeed * brake) * dt
        center.x += centerSpeed.dx * dt
        center.y += centerSpeed.dy * dt
        radius += radiusSpeed * dt
        alpha += (target.alpha - alpha) * min(1, dt * 5)
        level += (fill - level) * min(1, dt * 0.9)
        let push = (centerSpeed.dx - before) * 0.35, n = heights.count
        for i in 0..<n { speeds[i] += push * (Double(i) / Double(n - 1) - 0.5) }

        let old = heights, was = speeds
        for i in 0..<n {
            let l = old[max(0, i - 1)], r = old[min(n - 1, i + 1)]
            speeds[i] += ((l + r - 2 * old[i]) * 1500 - old[i] * 16 - speeds[i] * 1.5 + (was[max(0, i - 1)] + was[min(n - 1, i + 1)] - 2 * was[i]) * 60) * dt
        }
        for i in 0..<n { heights[i] = min(radius * 0.5, max(-radius * 0.5, heights[i] + speeds[i] * dt)) }

        if pours {
            for _ in 0..<1 where dice.next() < 0.8 {
                drops.append(Drop(at: CGPoint(x: center.x + (dice.next() - 0.5) * radius * 0.1, y: -20 - dice.next() * 20), speed: CGVector(dx: 0, dy: 520), size: radius * (0.045 + 0.035 * dice.next())))
            }
        }
        for i in drops.indices {
            drops[i].speed.dy += 1500 * dt
            drops[i].at.x += drops[i].speed.dx * dt
            drops[i].at.y += drops[i].speed.dy * dt
        }
        drops.removeAll { d in
            let across = d.at.x - center.x, inside = abs(across) < radius * 0.86
            let floor = inside ? min(surface(across), center.y + (pow(radius * 0.9, 2) - across * across).squareRoot()) : .infinity
            guard d.at.y > floor, d.speed.dy > 0 else { return d.at.y > center.y + radius * 6 }
            splash(across, d.size * 9)
            return true
        }

        for i in bubbles.indices {
            if bubbles[i].popped >= 0 {
                bubbles[i].popped += dt
                // Back out of the water a moment later.
                if bubbles[i].popped > 1.6 { bubbles[i].popped = -1; bubbles[i].shown = 0; bubbles[i].at = CGPoint(x: center.x, y: surface(0)); splash(0, 60) }
                continue
            }
            let sway = CGPoint(x: bubbles[i].home.x + sin(time * 0.7 + Double(i) * 2.1) * 9, y: bubbles[i].home.y + cos(time * 0.9 + Double(i) * 1.4) * 11)
            var force = CGVector(dx: (sway.x - bubbles[i].at.x) * 9, dy: (sway.y - bubbles[i].at.y) * 9)
            if let p = pointer {
                let dx = bubbles[i].at.x - p.x, dy = bubbles[i].at.y - p.y, d = max(1, hypot(dx, dy)), reach = bubbles[i].size * 0.95
                // Shies away a little, never so far that it cannot be caught.
                if d < reach { force.dx += dx / d * (reach - d) * 5; force.dy += dy / d * (reach - d) * 5 }
            }
            bubbles[i].speed.dx += (force.dx - bubbles[i].speed.dx * 4.6) * dt
            bubbles[i].speed.dy += (force.dy - bubbles[i].speed.dy * 4.6) * dt
            bubbles[i].at.x += bubbles[i].speed.dx * dt
            bubbles[i].at.y += bubbles[i].speed.dy * dt
            bubbles[i].shown += (1 - bubbles[i].shown) * min(1, dt * 3.4)
        }
    }

    /// How high the water stands, `across` points from the middle of the glass.
    func surface(_ across: Double) -> Double {
        let inner = radius * 0.9, place = min(1, max(0, (across / inner + 1) / 2)) * Double(heights.count - 1), i = Int(place), part = place - Double(i)
        let h = heights[i] * (1 - part) + heights[min(heights.count - 1, i + 1)] * part
        let swell = sin(across / radius * 3.1 + time * 1.7) * radius * 0.028 + sin(across / radius * 5.3 - time * 2.3) * radius * 0.012
        return center.y + inner - 2 * inner * level - h + swell * min(1, level * 6)
    }

    // MARK: Touching

    func splash(_ across: Double, _ force: Double) {
        let n = heights.count, middle = (across / (radius * 0.9) + 1) / 2 * Double(n - 1)
        for i in 0..<n { let d = (Double(i) - middle) / 6; speeds[i] -= force * exp(-d * d) }
    }

    /// The pointer went from its last place to this one. Through the water it drags the water along.
    func stir(to p: CGPoint?) {
        defer { pointer = p }
        guard let p, let from = pointer else { return }
        let dx = p.x - from.x, dy = p.y - from.y, across = p.x - center.x
        guard hypot(across, p.y - center.y) < radius * 1.05, p.y > surface(across) - radius * 0.25 else { return }
        let push = min(60, max(-60, dx)) * 5.5, n = heights.count
        for i in 0..<n { let d = (Double(i) / Double(n - 1) * 2 - 1) * radius * 0.9 - across; speeds[i] += push * d / radius * 2.2 * exp(-pow(d / (radius * 0.5), 2)) + dy * -2.5 * exp(-pow(d / (radius * 0.2), 2)) }
        if abs(dx) > 26, drops.count < 90 { spray(CGPoint(x: p.x, y: surface(across)), 2, CGVector(dx: dx * 5, dy: -360), radius * 0.05) }
    }

    func spray(_ at: CGPoint, _ count: Int, _ speed: CGVector, _ size: Double) {
        for _ in 0..<count {
            drops.append(Drop(at: at, speed: CGVector(dx: speed.dx * (0.4 + dice.next()) + (dice.next() - 0.5) * 220, dy: speed.dy * (0.5 + 0.7 * dice.next())), size: size * (0.4 + 0.8 * dice.next())))
        }
    }

    func pop(_ i: Int) {
        guard bubbles.indices.contains(i), bubbles[i].popped < 0 else { return }
        bubbles[i].popped = 0
        // What was in it falls back into the glass.
        let b = bubbles[i], flight = 0.75, dx = (center.x - b.at.x) / flight
        for _ in 0..<22 {
            let a = dice.next() * 2 * .pi, from = CGPoint(x: b.at.x + cos(a) * b.size * 0.42, y: b.at.y + sin(a) * b.size * 0.42)
            drops.append(Drop(at: from, speed: CGVector(dx: dx * (0.75 + 0.4 * dice.next()) + cos(a) * 90, dy: -190 + sin(a) * 140), size: 2.5 + 5 * dice.next()))
        }
    }

    // MARK: Drawing

    private static let deep = [Color(red: 0.55, green: 0.85, blue: 1), Color(red: 0.24, green: 0.58, blue: 1), Color(red: 0.1, green: 0.32, blue: 0.86), Color(red: 0.05, green: 0.16, blue: 0.5)]

    func draw(_ ctx: GraphicsContext) {
        guard alpha > 0.01, radius > 1 else { return }
        var c = ctx
        c.opacity = alpha
        let inner = radius * 0.9, glass = Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        let hollow = Path(ellipseIn: CGRect(x: center.x - inner, y: center.y - inner, width: inner * 2, height: inner * 2))
        let halo = radius * 2.3
        c.fill(Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo, width: halo * 2, height: halo * 2)),
               with: .radialGradient(Gradient(colors: [Color(red: 0.2, green: 0.5, blue: 1).opacity(0.1 + 0.34 * level), .clear]), center: center, startRadius: radius * 0.5, endRadius: halo))
        c.fill(glass, with: .linearGradient(Gradient(colors: [.white.opacity(0.13), .white.opacity(0.03)]), startPoint: CGPoint(x: center.x, y: center.y - radius), endPoint: CGPoint(x: center.x, y: center.y + radius)))

        var w = c
        w.clip(to: hollow)
        if level > 0.004 {
            let front = body(lift: 0, shift: 0), back = body(lift: radius * 0.05, shift: 1.9)
            w.fill(back, with: .linearGradient(Gradient(colors: [Color(red: 0.72, green: 0.92, blue: 1).opacity(0.75), Color(red: 0.3, green: 0.62, blue: 1).opacity(0.5)]), startPoint: CGPoint(x: 0, y: surface(0)), endPoint: CGPoint(x: 0, y: center.y + inner)))
            w.fill(front, with: .linearGradient(Gradient(colors: Self.deep), startPoint: CGPoint(x: center.x, y: surface(0) - radius * 0.1), endPoint: CGPoint(x: center.x, y: center.y + inner)))
            // Light from above, and air on its way up.
            w.drawLayer { l in
                l.clip(to: front)
                l.addFilter(.blur(radius: radius * 0.09))
                for k in 0..<3 {
                    let x = center.x + sin(time * 0.5 + Double(k) * 2.2) * inner * 0.6, wide = inner * 0.12
                    l.fill(Path { p in p.addLines([CGPoint(x: x, y: surface(0)), CGPoint(x: x + wide, y: surface(0)), CGPoint(x: x + wide * 3.2, y: center.y + inner), CGPoint(x: x - wide, y: center.y + inner)]); p.closeSubpath() }, with: .color(.white.opacity(0.13)))
                }
            }
            for k in 0..<9 {
                let life = (time * (0.16 + 0.03 * Double(k % 4)) + Double(k) * 0.37).truncatingRemainder(dividingBy: 1), x = (Double((k * 37) % 17) / 17 - 0.5) * inner * 1.3 + sin(time * 2 + Double(k)) * 3
                let y = center.y + inner * 0.92 - (center.y + inner * 0.92 - surface(x)) * life, r = radius * (0.012 + 0.006 * Double(k % 3))
                w.stroke(Path(ellipseIn: CGRect(x: center.x + x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.5 * sin(.pi * life))), lineWidth: 1)
            }
            w.stroke(Path { $0.addLines(line(lift: 0, shift: 0)) }, with: .color(.white.opacity(0.75)), lineWidth: max(1, radius * 0.012))
        }

        // The glass itself.
        c.stroke(hollow, with: .color(.black.opacity(0.18)), lineWidth: radius * 0.02)
        c.stroke(glass, with: .linearGradient(Gradient(colors: [.white.opacity(0.85), .white.opacity(0.18), .white.opacity(0.4)]), startPoint: CGPoint(x: center.x - radius, y: center.y - radius), endPoint: CGPoint(x: center.x + radius, y: center.y + radius)), lineWidth: max(1, radius * 0.018))
        var shine = c
        shine.addFilter(.blur(radius: radius * 0.02))
        shine.stroke(Path { $0.addArc(center: center, radius: radius * 0.8, startAngle: .degrees(196), endAngle: .degrees(246), clockwise: false) }, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: radius * 0.055, lineCap: .round))
        shine.stroke(Path { $0.addArc(center: center, radius: radius * 0.8, startAngle: .degrees(28), endAngle: .degrees(52), clockwise: false) }, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: radius * 0.035, lineCap: .round))
    }

    /// Drops that are close melt into each other.
    func drawDrops(_ ctx: GraphicsContext) {
        guard !drops.isEmpty else { return }
        var c = ctx
        c.addFilter(.alphaThreshold(min: 0.45, color: Color(red: 0.42, green: 0.74, blue: 1)))
        c.addFilter(.blur(radius: 3.5))
        c.drawLayer { l in
            for d in drops {
                let long = min(2.2, 1 + hypot(d.speed.dx, d.speed.dy) / 900)
                l.fill(Path(ellipseIn: CGRect(x: -d.size, y: -d.size * long, width: d.size * 2, height: d.size * 2 * long)).applying(CGAffineTransform(translationX: d.at.x, y: d.at.y).rotated(by: atan2(d.speed.dy, d.speed.dx) - .pi / 2)), with: .color(.white))
            }
        }
    }

    private func line(lift: Double, shift: Double) -> [CGPoint] {
        let inner = radius * 0.9
        return (0...60).map { k in
            let across = (Double(k) / 30 - 1) * inner
            return CGPoint(x: center.x + across, y: surface(across) - lift * min(1, level * 5) * (1 + sin(across / radius * 4 + time * 1.3 + shift)))
        }
    }
    private func body(lift: Double, shift: Double) -> Path {
        Path { p in
            p.addLines(line(lift: lift, shift: shift))
            p.addLine(to: CGPoint(x: center.x + radius, y: center.y + radius))
            p.addLine(to: CGPoint(x: center.x - radius, y: center.y + radius))
            p.closeSubpath()
        }
    }
}

/// The same numbers every time, so a picture never comes out differently.
struct Dice {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 }
    /// From 0 up to 1.
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

/// An eddy seen from above: threads of light that turn around one point, faster the closer they are.
struct Whirl: View {
    var center = UnitPoint(x: 0.72, y: 0.3)
    /// Degrees turned at the rim.
    let turned: Double
    private static let threads: [(r: Double, from: Double, long: Double, light: Double, wide: Double)] = {
        var dice = Dice(seed: 21)
        return (0..<150).map { _ in
            let r = 0.04 + 0.96 * pow(dice.next(), 0.8)
            return (r, dice.next() * 360, 26 + 90 * dice.next(), 0.08 + 0.5 * pow(dice.next(), 3), 0.5 + 1.1 * dice.next())
        }
    }()
    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width * center.x, y: size.height * center.y), reach = hypot(size.width, size.height) * 0.72
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - reach, y: c.y - reach, width: 2 * reach, height: 2 * reach)), with: .radialGradient(Gradient(colors: [Color(red: 0.35, green: 0.75, blue: 1).opacity(0.5), .clear]), center: c, startRadius: 0, endRadius: reach * 0.55))
            for t in Self.threads {
                let start = t.from + turned / (0.25 + t.r)
                let path = Path { p in
                    for k in 0...48 {
                        let part = Double(k) / 48, a = (start + t.long * part) * .pi / 180, r = t.r * reach * (1 - 0.26 * part)
                        let at = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r * 0.86)
                        if k == 0 { p.move(to: at) } else { p.addLine(to: at) }
                    }
                }
                ctx.stroke(path, with: .color(Color(red: 0.7, green: 0.9, blue: 1).opacity(t.light)), style: StrokeStyle(lineWidth: t.wide, lineCap: .round))
            }
        }
    }
}

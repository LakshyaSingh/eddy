import SwiftUI

/// What there is an icon for: every page, and the places that hold several.
enum Sketch: Hashable { case page(Page), breakdown, improve }

extension Place {
    var sketch: Sketch {
        switch self {
        case .breakdown: .breakdown
        case .improve: .improve
        default: .page(pages[0])
        }
    }
}

/// An icon from its parts, so that the parts can move: bars fill, a sheet leaves its folder, a runner runs.
/// `time` goes from 0 to 1 once per click. Both ends are the resting icon, so nothing jumps when it starts or stops.
struct Drawing: View {
    let sketch: Sketch, time: Double
    var size: CGFloat = 18

    var body: some View {
        // Room around the icon for what leaves it for a moment.
        Canvas { ctx, area in
            ctx.scaleBy(x: area.width / 28, y: area.height / 28)
            ctx.translateBy(x: 4, y: 4)
            Pen(ctx: ctx, t: time >= 1 ? 0 : time).draw(sketch)
        }
        .frame(width: size * 1.4, height: size * 1.4)
        .padding(-size * 0.2)
    }
}

extension Sketch {
    /// How long it plays, in seconds.
    var playing: Double {
        guard case .page(let page) = self else { return 1.1 }
        return switch page {
        case .compare: 0.8
        case .overview, .models, .rhythm, .year, .sources: 1
        case .projects, .limits, .skills, .insights: 1.1
        case .sessions, .start: 1.4
        case .coach: 1.9
        }
    }
}

/// Plays an icon each time `plays` goes up. With Reduce Motion on in macOS it stays still.
struct LiveDrawing: View {
    let sketch: Sketch, plays: Int
    var size: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        KeyframeAnimator(initialValue: 0.0, trigger: still ? 0 : plays) { t in Drawing(sketch: sketch, time: t, size: size) } keyframes: { _ in
            KeyframeTrack(\.self) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: sketch.playing / Motion.speed)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Draws in a square of 20 by 20 points.
private struct Pen {
    let ctx: GraphicsContext
    /// 0 is the resting icon.
    let t: Double

    // MARK: Timing

    /// How far along a part is that moves between two moments, from 0 to 1, slowing down at the end.
    private func out(_ from: Double, _ to: Double) -> Double { 1 - pow(1 - raw(from, to), 3) }
    /// The same, slow at both ends.
    private func ease(_ from: Double, _ to: Double) -> Double { let x = raw(from, to); return x * x * (3 - 2 * x) }
    private func raw(_ from: Double, _ to: Double) -> Double { min(1, max(0, (t - from) / (to - from))) }
    /// 1 at rest, gone between two moments, and back.
    private func gone(_ leaves: (Double, Double), _ returns: (Double, Double)) -> Double { t == 0 ? 1 : max(1 - ease(leaves.0, leaves.1), out(returns.0, returns.1)) }

    // MARK: Drawing

    private func line(_ p: Path, _ width: Double = 1.35, _ opacity: Double = 1, in c: GraphicsContext? = nil) {
        guard opacity > 0 else { return }
        var c = c ?? ctx
        c.opacity *= opacity
        c.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
    }
    private func fill(_ p: Path, _ opacity: Double = 1, in c: GraphicsContext? = nil) {
        guard opacity > 0 else { return }
        var c = c ?? ctx
        c.opacity *= opacity
        c.fill(p, with: .foreground)
    }
    private func path(_ points: (Double, Double)...) -> Path { Path { $0.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) } }
    private func dot(_ x: Double, _ y: Double, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    private func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double) -> Path { Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r, style: .continuous) }
    private func turned(_ p: Path, _ degrees: Double, around x: Double, _ y: Double) -> Path {
        p.applying(CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180).translatedBy(x: -x, y: -y))
    }

    func draw(_ sketch: Sketch) {
        guard case .page(let page) = sketch else { return sketch == .breakdown ? breakdown() : improve() }
        switch page {
        case .overview: overview()
        case .sessions: sessions()
        case .projects: projects()
        case .models: models()
        case .rhythm: rhythm()
        case .insights: insights()
        case .compare: compare()
        case .start: start()
        case .limits: limits()
        case .year: year()
        case .skills: skills()
        case .coach: coach()
        case .sources: sources()
        }
    }

    /// The bars run empty and fill up again, one after the other.
    private func overview() {
        for (i, h) in [9.0, 13, 10, 6].enumerated() {
            let x = 2.4 + Double(i) * 4, bar = box(x, 15.4 - h, 3.2, h, 0.9)
            let full = gone((0, 0.16), (0.18 + 0.12 * Double(i), 0.62 + 0.12 * Double(i))), top = 15.4 - h * full
            var filled = ctx, empty = ctx
            filled.clip(to: Path(CGRect(x: x - 1, y: top, width: 6, height: 20)))
            fill(bar, in: filled)
            if full < 1 {
                empty.clip(to: Path(CGRect(x: x - 1, y: -4, width: 6, height: top + 4)))
                fill(bar, 0.25, in: empty)
            }
        }
        line(path((1.8, 17.8), (18.2, 17.8)), 1.3)
    }

    /// Someone types, then the message is there.
    private func sessions() {
        let back = bubble(CGRect(x: 0.8, y: 2, width: 12.4, height: 9), tail: 3, 1), front = bubble(CGRect(x: 6.6, y: 7, width: 12.6, height: 9.2), tail: 15.2, 1.6)
        var behind = ctx
        behind.clip(to: front.strokedPath(StrokeStyle(lineWidth: 3.6)).union(front), options: .inverse)
        line(back, in: behind)
        line(front)
        for (i, y) in [10.2, 13].enumerated() {
            let long = i == 0 ? 6.6 : 4.2, shown = t == 0 ? 1 : max(1 - ease(0, 0.1), ease(0.66 + 0.15 * Double(i), 0.82 + 0.15 * Double(i)))
            if shown > 0.02 { line(path((9.6, y), (9.6 + long * shown, y)), 1.25) }
        }
        let typing = ease(0.1, 0.18) * (1 - ease(0.58, 0.66))
        for i in 0..<3 {
            let beat = max(0, sin((t - 0.14) * 2 * .pi * 4.2 - Double(i) * 0.9))
            fill(dot(10.2 + 2.7 * Double(i), 11.9 - 1.3 * beat, 0.95), typing * (0.45 + 0.55 * beat))
        }
    }
    private func bubble(_ r: CGRect, tail x: Double, _ wide: Double) -> Path {
        Path(roundedRect: r, cornerRadius: 3, style: .continuous).union(Path { $0.addLines([CGPoint(x: x - wide, y: r.maxY - 1), CGPoint(x: x, y: r.maxY + 2.5), CGPoint(x: x + wide, y: r.maxY - 1)]); $0.closeSubpath() })
    }

    /// A sheet comes out of the folder and goes back in.
    private func projects() {
        let up = t == 0 ? 0 : out(0.05, 0.42) * (1 - ease(0.62, 0.95)), edge = 8.2 + 1.2 * up
        let folder = Path { p in
            p.move(to: CGPoint(x: 1.8, y: 14.4)); p.addLine(to: CGPoint(x: 1.8, y: 5.4))
            p.addQuadCurve(to: CGPoint(x: 3.8, y: 3.4), control: CGPoint(x: 1.8, y: 3.4))
            p.addLine(to: CGPoint(x: 6.8, y: 3.4)); p.addQuadCurve(to: CGPoint(x: 8.3, y: 4.1), control: CGPoint(x: 7.7, y: 3.4))
            p.addQuadCurve(to: CGPoint(x: 9.9, y: 4.9), control: CGPoint(x: 9, y: 4.9))
            p.addLine(to: CGPoint(x: 16.2, y: 4.9)); p.addQuadCurve(to: CGPoint(x: 18.2, y: 6.9), control: CGPoint(x: 18.2, y: 4.9))
            p.addLine(to: CGPoint(x: 18.2, y: 14.4)); p.addQuadCurve(to: CGPoint(x: 16.2, y: 16.4), control: CGPoint(x: 18.2, y: 16.4))
            p.addLine(to: CGPoint(x: 3.8, y: 16.4)); p.addQuadCurve(to: CGPoint(x: 1.8, y: 14.4), control: CGPoint(x: 1.8, y: 16.4)); p.closeSubpath()
        }
        var body = ctx
        if up > 0 {
            // The sheet stands before the back of the folder and behind its front.
            let sheet = box(5, 8.6 - 8.6 * up, 10, 12, 1.4), above = Path(CGRect(x: -4, y: -4, width: 28, height: edge + 4))
            body.clip(to: sheet.intersection(above), options: .inverse)
            var paper = ctx
            paper.clip(to: above)
            line(sheet, 1.3, in: paper)
            line(path((7.6, 11.8 - 8.6 * up), (12.4, 11.8 - 8.6 * up)), 1.1, in: paper)
            line(path((7.6, 14.2 - 8.6 * up), (10.6, 14.2 - 8.6 * up)), 1.1, in: paper)
        }
        line(folder, in: body)
        line(path((2, edge), (18, edge)), 1.3)
    }

    /// A signal runs around the pins, and the core answers.
    private func models() {
        line(box(4.6, 4.6, 10.8, 10.8, 2.4))
        for i in 0..<12 {
            let side = i / 3, along = 7.1 + Double(i % 3) * 2.9, turn = Double(i) / 12 * 0.6
            let dip = t == 0 ? 0 : sin(.pi * raw(turn, turn + 0.3)), long = 2.1 * (1 - 0.95 * dip)
            let pin = path((along, 4.2), (along, 4.2 - long))
            if long > 0.2 { line(turned(pin, Double(side) * 90, around: 10, 10), 1.35) }
        }
        let beat = t == 0 ? 0 : sin(.pi * raw(0.5, 0.72)) - 0.45 * sin(.pi * raw(0.72, 0.96)), half = 2.2 - 1.3 * beat
        line(box(10 - half, 10 - half, 2 * half, 2 * half, 0.9 * half / 2.2), 1.35)
    }

    /// The days fill in one by one.
    private func rhythm() {
        line(box(2.2, 3.2, 15.6, 14, 3))
        line(path((2.6, 7.4), (17.4, 7.4)), 1.3)
        for x in [6.4, 13.6] { line(path((x, 1.7), (x, 4.4)), 1.45) }
        for i in 0..<8 {
            let back = 0.14 + 0.085 * Double(i), pop = raw(back, back + 0.2)
            let r = t == 0 ? 1 : max(1 - ease(0, 0.12), pop + 0.55 * sin(.pi * pop) * (1 - pop * 0.3))
            if r > 0.02 { fill(dot(5.7 + 2.87 * Double(i % 4), 10.6 + 3.2 * Double(i / 4), 0.98 * r)) }
        }
    }

    /// The bulb flickers, lights up and goes out softly.
    private func insights() {
        let bulb = Path { p in
            p.move(to: CGPoint(x: 7.7, y: 14.2))
            p.addCurve(to: CGPoint(x: 4.9, y: 7.6), control1: CGPoint(x: 7.7, y: 11.8), control2: CGPoint(x: 4.9, y: 10.8))
            p.addArc(center: CGPoint(x: 10, y: 7.6), radius: 5.1, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
            p.addCurve(to: CGPoint(x: 12.3, y: 14.2), control1: CGPoint(x: 15.1, y: 10.8), control2: CGPoint(x: 12.3, y: 11.8))
            p.closeSubpath()
        }
        let flicker = t < 0.1 ? raw(0.03, 0.1) : t < 0.17 ? 0.15 : t < 0.24 ? raw(0.17, 0.24) : 1 - ease(0.66, 0.98), on = t == 0 ? 0 : flicker
        fill(bulb, 0.38 * on)
        line(bulb)
        line(path((8, 16.4), (12, 16.4)), 1.35)
        line(path((9, 18.6), (11, 18.6)), 1.35)
        let reach = out(0.18, 0.5), light = t < 0.18 ? 0 : 1 - ease(0.62, 0.92)
        for a in [180.0, 225, 270, 315, 360] {
            let c = cos(a * .pi / 180), s = sin(a * .pi / 180), from = 7.2 + 0.9 * reach, to = 7.4 + 3 * reach
            line(path((10 + c * from, 7.6 + s * from), (10 + c * to, 7.6 + s * to)), 1.3, light)
        }
    }

    /// Each arrow leaves on its own side and comes in again on the other.
    private func compare() {
        let gone = 21 * (t == 0 ? 0 : ease(0, 0.95))
        var c = ctx
        c.clip(to: Path(CGRect(x: 0.4, y: -4, width: 19.2, height: 28)))
        for x in [-gone, 21 - gone] {
            line(path((2 + x, 6), (18 + x, 6)), in: c); line(path((5.6 + x, 2.4), (2 + x, 6), (5.6 + x, 9.6)), in: c)
            line(path((2 - x, 14), (18 - x, 14)), in: c); line(path((14.4 - x, 10.4), (18 - x, 14), (14.4 - x, 17.6)), in: c)
        }
    }

    /// The weight drops its ballast, floats, and sinks back slowly.
    private func start() {
        let away = out(0.02, 0.36)
        for side in [-1.0, 1] where t > 0 {
            fill(box(10 + side * (4 + 7 * away) - 1.2, 14.4 + 3 * away * away, 2.4, 2.4, 0.6), 1 - ease(0.16, 0.36))
        }
        let up = t == 0 ? 0 : ease(0.12, 0.46) * (1 - ease(0.52, 1)), sway = 6 * sin(t * 2 * .pi * 1.5) * up
        let weight = Path { p in
            p.move(to: CGPoint(x: 6.9, y: 7.4)); p.addLine(to: CGPoint(x: 13.1, y: 7.4))
            p.addQuadCurve(to: CGPoint(x: 14.8, y: 8.8), control: CGPoint(x: 14.5, y: 7.4)); p.addLine(to: CGPoint(x: 16.8, y: 15.8))
            p.addQuadCurve(to: CGPoint(x: 15.2, y: 17.8), control: CGPoint(x: 17.2, y: 17.8)); p.addLine(to: CGPoint(x: 4.8, y: 17.8))
            p.addQuadCurve(to: CGPoint(x: 3.2, y: 15.8), control: CGPoint(x: 2.8, y: 17.8)); p.addLine(to: CGPoint(x: 5.2, y: 8.8))
            p.addQuadCurve(to: CGPoint(x: 6.9, y: 7.4), control: CGPoint(x: 5.5, y: 7.4)); p.closeSubpath()
        }
        let lift = CGAffineTransform(translationX: 0, y: -4 * up)
        line(turned(weight, sway, around: 10, 4.6).applying(lift))
        line(turned(dot(10, 4.6, 2.1), sway, around: 10, 4.6).applying(lift))
        line(path((10 - 5 * (1 - 0.35 * up), 19.6), (10 + 5 * (1 - 0.35 * up), 19.6)), 1, 0.35 * min(1, up * 3))
    }

    /// The needle drops to zero, races to the end and settles where it was.
    private func limits() {
        line(dot(10, 10, 8.1))
        let rest = 0.68, value: Double
        if t == 0 { value = rest } else if t < 0.26 { value = rest * (1 - ease(0, 0.26)) } else if t < 0.6 { value = ease(0.26, 0.6) } else {
            let x = raw(0.6, 1)
            value = rest + (1 - rest) * exp(-5 * x) * cos(x * 9) * (1 - x)
        }
        func at(_ v: Double, _ r: Double) -> CGPoint { let a = (135 + 270 * v) * .pi / 180; return CGPoint(x: 10 + r * cos(a), y: 10 + r * sin(a)) }
        for i in 0..<7 { let p = at(Double(i) / 6, 5.6); fill(dot(p.x, p.y, 0.72)) }
        let tip = at(value, 4.6)
        line(path((10, 10), (tip.x, tip.y)), 1.5)
        fill(dot(10, 10, 1.45))
    }

    /// The stars go out and light up again in turn.
    private func year() {
        for (i, s) in [(11.8, 12.0, 6.8), (4.6, 6.2, 3.2), (10.6, 2.6, 2.3)].enumerated() {
            let from = 0.26 * Double(i), x = t == 0 ? 0 : raw(from, from + 0.46), small = 1 - sin(.pi * x)
            fill(star(s.0, s.1, s.2 * max(0.05, small), turned: 90 * x * x * (3 - 2 * x)))
        }
    }
    private func star(_ x: Double, _ y: Double, _ r: Double, turned degrees: Double = 0) -> Path {
        turned(Path { p in
            for k in 0..<4 {
                let a = Double(k) * .pi / 2, b = a + .pi / 2, from = CGPoint(x: x + r * sin(a), y: y - r * cos(a)), to = CGPoint(x: x + r * sin(b), y: y - r * cos(b))
                if k == 0 { p.move(to: from) }
                p.addCurve(to: to, control1: CGPoint(x: x + 0.22 * r * sin(a), y: y - 0.22 * r * cos(a)), control2: CGPoint(x: x + 0.22 * r * sin(b), y: y - 0.22 * r * cos(b)))
            }
            p.closeSubpath()
        }, degrees, around: x, y)
    }

    /// The wand swings, and the sparks fly from its tip.
    private func skills() {
        let swing = t == 0 ? 0 : -20 * ease(0, 0.2) + 34 * ease(0.2, 0.36) - 14 * ease(0.36, 0.62)
        let wand = turned(path((3, 17), (11.2, 8.8)), swing, around: 3, 17)
        line(wand, 2.1)
        for (i, s) in [(15.2, 4.8, 3.6), (8.2, 3.6, 2.2), (16.6, 12.2, 2.2)].enumerated() {
            let from = 0.3 + 0.09 * Double(i), fly = out(from, from + 0.42), before = 1 - ease(0, 0.14)
            if t == 0 || t < 0.2 { fill(star(s.0, s.1, s.2 * (t == 0 ? 1 : max(0.01, before)))) } else if fly > 0 {
                let grow = fly + 0.35 * sin(.pi * raw(from, from + 0.42))
                fill(star(11.8 + (s.0 - 11.8) * fly, 8.2 + (s.1 - 8.2) * fly, s.2 * grow, turned: 90 * fly))
            }
        }
    }

    /// Three full strides on the spot, with the ground passing by.
    private func coach() {
        // Speeds up, runs, and slows down into the stride it started from.
        let ramp = 0.22, whole = 1 - ramp
        let gone = t < ramp ? t * t / (2 * ramp) : t < 1 - ramp ? t - ramp / 2 : whole - (1 - t) * (1 - t) / (2 * ramp)
        let stride = 0.25 + 3 * gone / whole, turn = 2 * Double.pi
        func limb(_ from: CGPoint, _ degrees: Double, _ long: Double) -> CGPoint { CGPoint(x: from.x + long * sin(degrees * .pi / 180), y: from.y + long * cos(degrees * .pi / 180)) }
        // Both feet leave the ground twice in a stride.
        let bob = -0.9 * (0.5 - 0.5 * cos(2 * turn * stride))
        let hip = CGPoint(x: 9.2, y: 11.2 + bob), neck = CGPoint(x: 10.9, y: 6.3 + bob)
        fill(dot(12.5, 2.7 + bob, 1.95))
        line(path((hip.x, hip.y), (neck.x, neck.y)), 2.5)
        for (k, shade) in [(0.5, 0.6), (0.0, 1.0)] {
            let s = stride + k, thigh = 12 + 40 * sin(turn * s), bend = 12 + 78 * pow(0.5 + 0.5 * cos(turn * (s + 0.06)), 1.3)
            let knee = limb(hip, thigh, 4), foot = limb(knee, thigh - bend, 4.3)
            line(path((hip.x, hip.y), (knee.x, knee.y), (foot.x, foot.y)), 1.9, shade)
            let upper = -8 - 48 * sin(turn * s), elbow = limb(neck, upper, 3), hand = limb(elbow, upper + 88, 2.9)
            line(path((neck.x, neck.y), (elbow.x, elbow.y), (hand.x, hand.y)), 1.6, shade)
        }
        let fast = ease(0.06, 0.22) * (1 - ease(0.74, 0.94))
        for (i, y) in [5.0, 9.4, 13.8].enumerated() where fast > 0 {
            let x = (t * 5 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            line(path((4.4 - 6 * x, y), (1.9 - 6 * x, y)), 1.1, 0.6 * fast * sin(.pi * x))
        }
    }

    /// The tag turns over once, to show its back.
    private func sources() {
        let x = t == 0 ? 0 : ease(0, 0.95), face = cos(2 * .pi * x), flat = abs(face) < 0.04 ? 0.04 : face
        let tag = Path { p in
            p.move(to: CGPoint(x: -6.4, y: -4.6)); p.addLine(to: CGPoint(x: 2.4, y: -4.6))
            p.addQuadCurve(to: CGPoint(x: 4.6, y: -3.7), control: CGPoint(x: 3.8, y: -4.6)); p.addLine(to: CGPoint(x: 7.7, y: -0.9))
            p.addQuadCurve(to: CGPoint(x: 7.7, y: 0.9), control: CGPoint(x: 8.6, y: 0)); p.addLine(to: CGPoint(x: 4.6, y: 3.7))
            p.addQuadCurve(to: CGPoint(x: 2.4, y: 4.6), control: CGPoint(x: 3.8, y: 4.6)); p.addLine(to: CGPoint(x: -6.4, y: 4.6))
            p.addQuadCurve(to: CGPoint(x: -8, y: 3), control: CGPoint(x: -8, y: 4.6)); p.addLine(to: CGPoint(x: -8, y: -3))
            p.addQuadCurve(to: CGPoint(x: -6.4, y: -4.6), control: CGPoint(x: -8, y: -4.6)); p.closeSubpath()
        }
        let place = CGAffineTransform(translationX: 9.8, y: 10.2).rotated(by: -.pi / 4).scaledBy(x: 1, y: flat)
        line(tag.applying(place))
        fill(Path(ellipseIn: CGRect(x: 3, y: -1.15, width: 2.3, height: 2.3)).applying(place))
        // The price stands on the front only.
        if face > 0 { line(path((-4.8, 0), (-0.4, 0)).applying(place), 1.3, min(1, face * 2)) }
    }

    /// The slices part, turn once and close again.
    private func breakdown() {
        let apart = t == 0 ? 0 : ease(0, 0.3) * (1 - ease(0.62, 1)), turn = t == 0 ? 0 : 360 * ease(0.05, 0.95)
        for (from, to) in [(-90.0, 45.0), (45, 165), (165, 270)] {
            let middle = (from + to) / 2 * .pi / 180, gap = 9.0
            let slice = Path { p in
                p.addArc(center: CGPoint(x: 10, y: 10), radius: 7.9, startAngle: .degrees(from + gap), endAngle: .degrees(to - gap), clockwise: false)
                p.addArc(center: CGPoint(x: 10, y: 10), radius: 4, startAngle: .degrees(to - gap * 1.8), endAngle: .degrees(from + gap * 1.8), clockwise: true)
                p.closeSubpath()
            }.applying(CGAffineTransform(translationX: 1.9 * apart * cos(middle), y: 1.9 * apart * sin(middle)))
            line(turned(slice, turn, around: 10, 10), 1.3)
        }
    }

    /// The line climbs again from the left, its arrow in front.
    private func improve() {
        let points = [(1.8, 15.2), (7.2, 9.6), (11, 13.2), (18.2, 5.4)], lengths = zip(points, points.dropFirst()).map { hypot($1.0 - $0.0, $1.1 - $0.1) }
        let there = t == 0 ? 1 : max(1 - ease(0, 0.14), ease(0.18, 0.86))
        if t > 0, t < 0.16 { return trend(points, 1 - ease(0, 0.14)) }
        let long = lengths.reduce(0, +), gone = long * there
        func at(_ d: Double) -> (Double, Double) {
            var left = min(long, max(0, d))
            for (i, l) in lengths.enumerated() {
                if left <= l || i == lengths.count - 1 { let part = left / l, a = points[i], b = points[i + 1]; return (a.0 + (b.0 - a.0) * part, a.1 + (b.1 - a.1) * part) }
                left -= l
            }
            return points[0]
        }
        var walked = [points[0]], passed = 0.0
        for (i, l) in lengths.enumerated() { passed += l; if passed < gone { walked.append(points[i + 1]) } }
        walked.append(at(gone))
        // Looks a little back and ahead, so the arrow leans into a corner instead of flipping.
        let back = at(max(0, gone - 1.8)), ahead = at(min(long, gone + 1.8)), heading = atan2(ahead.1 - back.1, ahead.0 - back.0) * 180 / .pi
        if t > 0, there < 1, there > 0 {
            line(Path { $0.addLines(walked.map { CGPoint(x: $0.0, y: $0.1) }) })
            let tip = walked.last!, open = 0.3 + 0.7 * min(1, gone / 5)
            line(turned(path((tip.0 - 3.6 * open, tip.1 - 3.4 * open), tip, (tip.0 - 3.6 * open, tip.1 + 3.4 * open)), heading, around: tip.0, tip.1))
        } else if there >= 1 { trend(points, 1) }
    }
    private func trend(_ points: [(Double, Double)], _ opacity: Double) {
        let tip = points.last!, heading = atan2(tip.1 - points[2].1, tip.0 - points[2].0) * 180 / .pi
        line(Path { $0.addLines(points.map { CGPoint(x: $0.0, y: $0.1) }) }, 1.35, opacity)
        line(turned(path((tip.0 - 3.6, tip.1 - 3.4), tip, (tip.0 - 3.6, tip.1 + 3.4)), heading, around: tip.0, tip.1), 1.35, opacity)
    }
}

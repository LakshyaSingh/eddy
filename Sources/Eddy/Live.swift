import SwiftUI

/// How an icon stands at one moment of its animation.
struct Pose: VectorArithmetic, Animatable {
    private var v = SIMD8<Double>(0, 0, 0, 1, 1, 0, 0, 0)
    /// Degrees, clockwise.
    var angle: Double { get { v[0] } set { v[0] = newValue } }
    /// Parts of the icon's own size.
    var x: Double { get { v[1] } set { v[1] = newValue } }
    var y: Double { get { v[2] } set { v[2] = newValue } }
    var wide: Double { get { v[3] } set { v[3] = newValue } }
    var tall: Double { get { v[4] } set { v[4] = newValue } }
    /// Degrees around the upright and the level axis.
    var turn: Double { get { v[5] } set { v[5] = newValue } }
    var tip: Double { get { v[6] } set { v[6] = newValue } }
    /// Which of the move's own symbols shows.
    var frame: Double { get { v[7] } set { v[7] = newValue } }

    init(angle: Double = 0, x: Double = 0, y: Double = 0, wide: Double = 1, tall: Double = 1, turn: Double = 0, tip: Double = 0, frame: Double = 0) {
        v = SIMD8(angle, x, y, wide, tall, turn, tip, frame)
    }
    static let zero = Pose(wide: 0, tall: 0)
    static func + (a: Pose, b: Pose) -> Pose { var p = a; p.v += b.v; return p }
    static func - (a: Pose, b: Pose) -> Pose { var p = a; p.v -= b.v; return p }
    mutating func scale(by k: Double) { v *= k }
    var magnitudeSquared: Double { (v * v).sum() }
}

/// What an icon does when it is clicked. Each does what the thing it shows would do, once, in about half a second.
struct Move {
    var anchor = UnitPoint.center
    /// Other symbols to pass through, such as a needle on its way round.
    var symbols: [String] = []
    /// The symbol's own layers hop one after the other.
    var layers = false
    var steps: [(pose: Pose, time: Double)] = []

    static let spin = Move(steps: [(Pose(angle: 400), 0.5), (Pose(angle: 352), 0.14), (Pose(angle: 360), 0.12)])
    static let quarter = Move(steps: [(Pose(angle: 110, wide: 0.9, tall: 0.9), 0.24), (Pose(angle: 90), 0.18)])
    static let hop = Move(anchor: .bottom, steps: [(Pose(wide: 1.12, tall: 0.8), 0.1), (Pose(y: -0.26, wide: 0.94, tall: 1.1), 0.16), (Pose(wide: 1.08, tall: 0.9), 0.14), (Pose(), 0.14)])
    static let drop = Move(steps: [(Pose(y: -0.16), 0.12), (Pose(y: 0.24), 0.14), (Pose(y: -0.05), 0.14), (Pose(), 0.12)])
    static let ring = Move(anchor: .top, steps: [(Pose(angle: 20), 0.09), (Pose(angle: -17), 0.12), (Pose(angle: 12), 0.11), (Pose(angle: -7), 0.1), (Pose(angle: 3), 0.09), (Pose(), 0.09)])
    static let layered = Move(layers: true)

    /// Bars that shoot up from their base line.
    static let grow = Move(anchor: .bottom, layers: true, steps: [(Pose(wide: 1.08, tall: 0.2), 0.13), (Pose(wide: 0.94, tall: 1.28), 0.2), (Pose(tall: 0.92), 0.13), (Pose(), 0.12)])
    /// A folder whose lid falls open and shut.
    static let open = Move(anchor: .bottom, symbols: ["folder", "folder.fill"], steps: [(Pose(wide: 1.06, tall: 0.9, tip: -42, frame: 1), 0.2), (Pose(tall: 1.06, tip: 14, frame: 1), 0.18), (Pose(), 0.18)])
    /// A chip that hums.
    static let hum = Move(symbols: ["cpu", "cpu.fill"], steps: [(Pose(wide: 0.82, tall: 0.82, frame: 1), 0.1), (Pose(angle: 90, wide: 1.16, tall: 1.16, frame: 1), 0.26), (Pose(angle: 90), 0.18)])
    /// A page torn off the calendar.
    static let page = Move(anchor: .top, steps: [(Pose(tip: 88), 0.18), (Pose(tip: -34), 0.18), (Pose(tip: 14), 0.12), (Pose(), 0.12)])
    /// A bulb that lights up.
    static let light = Move(anchor: .bottom, symbols: ["lightbulb", "lightbulb.max.fill"], steps: [(Pose(angle: -10, wide: 0.9, tall: 0.9), 0.1), (Pose(angle: 8, wide: 1.2, tall: 1.2, frame: 1), 0.16), (Pose(wide: 1.08, tall: 1.08, frame: 1), 0.22), (Pose(), 0.16)])
    static let swap = Move(steps: [(Pose(wide: 0.92, tall: 0.92, turn: 385), 0.42), (Pose(turn: 360), 0.2)])
    /// A weight set down hard.
    static let weigh = Move(anchor: .bottom, steps: [(Pose(angle: -6, y: -0.38), 0.18), (Pose(wide: 1.22, tall: 0.72), 0.12), (Pose(wide: 0.95, tall: 1.06), 0.13), (Pose(), 0.12)])
    /// A needle that swings all the way round and comes back.
    static let sweep = Move(symbols: ["gauge.with.dots.needle.67percent", "gauge.with.dots.needle.33percent", "gauge.with.dots.needle.0percent", "gauge.with.dots.needle.33percent",
                                      "gauge.with.dots.needle.50percent", "gauge.with.dots.needle.67percent", "gauge.with.dots.needle.100percent", "gauge.with.dots.needle.67percent"],
                            steps: [(Pose(frame: 2), 0.16), (Pose(wide: 1.1, tall: 1.1, frame: 6), 0.32), (Pose(frame: 6.4), 0.1), (Pose(frame: 7), 0.12)])
    static let twinkle = Move(layers: true, steps: [(Pose(angle: -24, wide: 0.6, tall: 0.6), 0.14), (Pose(angle: 18, wide: 1.24, tall: 1.24), 0.2), (Pose(), 0.18)])
    static let wave = Move(anchor: .bottomLeading, layers: true, steps: [(Pose(angle: -26), 0.14), (Pose(angle: 22), 0.16), (Pose(angle: -8), 0.12), (Pose(), 0.12)])
    /// Out on one side, back in on the other.
    static let run = Move(steps: [(Pose(angle: -8, x: -0.14), 0.1), (Pose(angle: 12, x: 0.8), 0.2), (Pose(angle: 12, x: -0.8), 0.001), (Pose(angle: 6, x: 0.14), 0.24), (Pose(), 0.12)])
    /// A tag that swings from its hole.
    static let dangle = Move(anchor: .topLeading, steps: [(Pose(angle: 32), 0.13), (Pose(angle: -22), 0.16), (Pose(angle: 12), 0.13), (Pose(angle: -5), 0.11), (Pose(), 0.1)])
}

/// An icon that plays its move each time `plays` goes up. With Reduce Motion on in macOS it stays still.
struct LiveIcon: View {
    let symbol: String, move: Move, plays: Int
    var size: CGFloat = 15
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ symbol: String, _ move: Move, plays: Int, size: CGFloat = 15) {
        self.symbol = symbol
        self.move = move
        self.plays = plays
        self.size = size
    }

    var body: some View {
        // The resting icon keeps the space, so a taller symbol on the way never moves the rows around it.
        Image(systemName: symbol).hidden().overlay {
            KeyframeAnimator(initialValue: Pose(), trigger: still ? 0 : plays) { p in
                Image(systemName: move.symbols.isEmpty ? symbol : move.symbols[min(move.symbols.count - 1, max(0, Int(p.frame.rounded())))])
                    .symbolEffect(.bounce.up.byLayer, options: .speed(1.3), value: move.layers && !still ? plays : 0)
                    .scaleEffect(x: p.wide, y: p.tall, anchor: move.anchor)
                    .rotationEffect(.degrees(p.angle), anchor: move.anchor)
                    .rotation3DEffect(.degrees(p.turn), axis: (0, 1, 0))
                    .rotation3DEffect(.degrees(p.tip), axis: (1, 0, 0), anchor: move.anchor, perspective: 0.6)
                    .offset(x: p.x * size, y: p.y * size)
                    // Gone before it reaches the words beside it.
                    .opacity(1 - min(1, max(0, (abs(p.x) - 0.25) / 0.45)))
                    .fixedSize()
            } keyframes: { _ in
                KeyframeTrack(\.self) {
                    // Every play starts from rest, also after a move that ended turned round.
                    MoveKeyframe(Pose())
                    for s in move.steps { CubicKeyframe(s.pose, duration: s.time / Motion.speed) }
                    MoveKeyframe(Pose())
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// A button whose icon plays when it is pressed.
struct LiveButton: View {
    let title: String, symbol: String, move: Move
    var size: CGFloat = 13
    let action: () -> Void
    @State private var plays = 0

    init(_ title: String, _ symbol: String, _ move: Move, size: CGFloat = 13, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.move = move
        self.size = size
        self.action = action
    }

    var body: some View {
        Button { plays += 1; action() } label: { Label { Text(title) } icon: { LiveIcon(symbol, move, plays: plays, size: size) } }
    }
}

extension Page {
    var move: Move {
        switch self {
        case .overview: .grow
        case .sessions: .layered
        case .projects: .open
        case .models: .hum
        case .rhythm: .page
        case .insights: .light
        case .compare: .swap
        case .start: .weigh
        case .limits: .sweep
        case .year: .twinkle
        case .skills: .wave
        case .coach: .run
        case .sources: .dangle
        }
    }
}

/// A page in the sidebar. Its icon plays when the page opens, however that came about.
struct PageRow: View {
    @Environment(AppModel.self) private var app
    let page: Page
    @State private var plays = 0
    var body: some View {
        Label { Text(page.title) } icon: { LiveIcon(page.symbol, page.move, plays: plays) }
            .onChange(of: app.page) { if app.page == page { plays += 1 } }
    }
}

import SwiftUI
import EddyCore

enum Motion {
    /// The house spring: settles without overshoot.
    static let settle = Animation.smooth(duration: 0.45)
    /// Slows the entrances of charts and pictures, to inspect them: `-motionSpeed 0.1`.
    static let speed: Double = {
        let v = UserDefaults.standard.double(forKey: "motionSpeed")
        return v > 0 ? v : 1
    }()
}

extension EnvironmentValues {
    /// False until the enclosing `reveal` has scrolled into view. Charts and numbers start from zero when it turns true.
    @Entry var revealed = true
}

private struct Reveal: ViewModifier {
    let delay: Double
    @State private var seen = false
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .environment(\.revealed, seen)
            .opacity(seen ? 1 : 0)
            .offset(y: seen || still ? 0 : 16)
            .onScrollVisibilityChange(threshold: 0.04) { visible in
                if visible, !seen { withAnimation(.smooth(duration: 0.4).delay(delay)) { seen = true } }
            }
    }
}

extension View {
    /// Rises into place the first time it scrolls into view.
    func reveal(_ order: Int = 0) -> some View { modifier(Reveal(delay: Double(order) * 0.05)) }
}

/// Grows a finished picture into place. The picture is drawn once and only its layer moves, which costs a fraction of
/// drawing it again for every frame.
private struct Emerge: ViewModifier {
    let from: CGSize
    let anchor: UnitPoint
    let delay: Double
    let bounce: Double
    @Environment(\.revealed) private var revealed
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content
            .scaleEffect(revealed || still ? CGSize(width: 1, height: 1) : from, anchor: anchor)
            .opacity(revealed ? 1 : 0)
            .animation(.spring(duration: 0.5 / Motion.speed, bounce: bounce).delay(still ? 0 : delay / Motion.speed), value: revealed)
    }
}

extension View {
    func emerge(x: Double = 1, y: Double = 1, _ anchor: UnitPoint = .center, delay: Double = 0, bounce: Double = 0.15) -> some View {
        modifier(Emerge(from: CGSize(width: max(x, 0.001), height: max(y, 0.001)), anchor: anchor, delay: delay, bounce: bounce))
    }
}

/// A number that rolls to a new value when the person changes something.
struct Ticker: View {
    enum Style { case money, count, percent }
    let value: Double
    var style = Style.count
    /// Counts up from zero when it appears. Every step lays text out again, so this is for the one number a page is about.
    var countsUp = false
    @State private var shown = 0.0
    @Environment(\.revealed) private var revealed
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ value: Double, _ style: Style = .count, countsUp: Bool = false) {
        self.value = value
        self.style = style
        self.countsUp = countsUp
    }
    init(_ value: Double, _ metric: Metric) { self.init(value, metric == .cost ? .money : .count) }

    var body: some View {
        if countsUp {
            // The final text holds the space, so nothing around the number moves while it counts.
            Text(text(value)).contentTransition(.identity).hidden()
                .overlay(alignment: .leading) { Rolling(value: shown, text: text).fixedSize() }
                .accessibilityElement()
                .accessibilityLabel(text(value))
                .onChange(of: revealed, initial: true) { if revealed { roll() } }
                // A few cents of new usage are not worth an animation.
                .onChange(of: value) { if revealed { abs(value - shown) > shown * 0.02 ? roll() : (shown = value) } }
        } else {
            Text(text(value)).contentTransition(.numericText())
        }
    }

    private func roll() {
        withAnimation(still ? nil : .smooth(duration: 0.7 / Motion.speed)) { shown = value }
    }

    /// Formats with the unit and precision of the final value, so "B" does not flicker through "K" and "M".
    private func text(_ v: Double) -> String {
        let v = max(0, v)
        switch style {
        case .percent: return value > 0 && value < 0.01 ? "<1%" : v.formatted(.percent.precision(.fractionLength(0)))
        case .money:
            if v == value || value < 0.01 { return Format.money(value) }
            return v.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(value < 100 ? 2 : 0)))
        case .count:
            if v == value { return Format.count(value) }
            let (scale, unit) = value >= 999.5e6 ? (1e9, "B") : value >= 999.5e3 ? (1e6, "M") : value >= 1e4 ? (1e3, "K") : (1, "")
            if unit.isEmpty { return Int(v.rounded()).formatted() }
            let n = value / scale
            return (v / scale).formatted(.number.precision(.fractionLength(n < 9.995 ? 2 : n < 99.95 ? 1 : 0))) + unit
        }
    }

    private struct Rolling: View, Animatable {
        var value: Double
        let text: (Double) -> String
        var animatableData: Double {
            get { value }
            set { value = newValue }
        }
        var body: some View { Text(text(value)).contentTransition(.identity) }
    }
}

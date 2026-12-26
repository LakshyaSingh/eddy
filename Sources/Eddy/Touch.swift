import SwiftUI

/// Taps from the trackpad. Each kind means one thing everywhere in Eddy, and most steps are passed in silence, so a tap is
/// news and never a rattle. Clicking and the keyboard never tap: a click is already felt.
@MainActor
enum Touch {
    enum Kind {
        /// Something settled into place: a choice, a card, the sidebar, a new week or month.
        case step
        /// The highest point of what you are looking at.
        case peak
        /// No further, or not allowed.
        case end
    }

    static let key = "haptics"
    private static var last = 0.0, crossed = 0.0, moved = 0.0
    private static var latest: [Kind: Double] = [:]
    private static var spot = NSPoint.zero
    private static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Holding and sliding along a row of `count`: its ends, its highest point, and where a new `part` begins.
    static func slide<Part: Equatable>(from old: Int?, to new: Int, of count: Int, peak: Int?, part: (Int) -> Part) {
        guard old != new else { return }
        if new == 0 || new == count - 1 { play(.end) } else if passes(peak, old, new) { play(.peak) } else if let old, part(old) != part(new) { play(.step) }
    }

    /// Pointing without holding: only the highest point is felt. Call it each time the pointer moves. Silent on the way in, when
    /// the page scrolls by under a resting pointer, and when you only sweep across.
    /// - Parameter exact: only on the highest point itself, where the steps do not lie in one row.
    static func point(from old: Int?, to new: Int?, peak: Int?, exact: Bool = false) {
        let here = NSEvent.mouseLocation, now = CACurrentMediaTime()
        if here != spot { spot = here; moved = now }
        guard old != new else { return }
        let quick = now - crossed < 0.04
        crossed = now
        if let old, let new, now - moved < 0.1, !quick, exact ? new == peak : passes(peak, old, new) { play(.peak) }
    }

    static func play(_ kind: Kind) {
        let now = CACurrentMediaTime()
        // Never two at once, and the same one not again right away.
        guard on, now - last > (kind == .step ? 0.09 : 0.05), now - (latest[kind] ?? 0) > (kind == .step ? 0.09 : 0.4) else { return }
        last = now
        latest[kind] = now
        let pattern: NSHapticFeedbackManager.FeedbackPattern = switch kind { case .step: .alignment; case .peak: .generic; case .end: .levelChange }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    /// Where the largest value is, if there is any.
    static func peak(_ values: [Double]) -> Int? { values.max().flatMap { $0 > 0 ? values.firstIndex(of: $0) : nil } }

    /// Narrow columns are skipped over, so landing on it is not asked for. Moving off it does not count.
    private static func passes(_ peak: Int?, _ old: Int?, _ new: Int) -> Bool {
        guard let peak, let old, old != peak else { return peak == new }
        return (min(old, new)...max(old, new)).contains(peak)
    }
}

/// Where each option of a control sits. Not observed, so measuring never redraws anything.
final class Slots<Value: Hashable> {
    fileprivate var frames: [Value: CGRect] = [:]
    fileprivate func nearest(_ x: CGFloat, _ options: [Value]) -> Value? {
        options.min { abs((frames[$0]?.midX ?? .infinity) - x) < abs((frames[$1]?.midX ?? .infinity) - x) }
    }
}

extension View {
    /// One option of a control that `slides`.
    func slot<Value: Hashable>(_ value: Value, _ slots: Slots<Value>) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named("slots")) } action: { slots.frames[value] = $0 }
    }
    /// Press and slide: the lens follows the finger from option to option, and the one it is on when you let go is chosen.
    /// Leaving the control far above or below lets go of it without choosing.
    func slides<Value: Hashable>(_ options: [Value], _ slots: Slots<Value>, from chosen: Value?, at: Binding<Value?>, choose: @escaping (Value) -> Void) -> some View {
        modifier(Slides(options: options, slots: slots, chosen: chosen, at: at, choose: choose))
    }
}

private struct Slides<Value: Hashable>: ViewModifier {
    let options: [Value], slots: Slots<Value>, chosen: Value?
    @Binding var at: Value?
    let choose: (Value) -> Void
    @GestureState private var held = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var still

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("slots"))
                .updating($held) { _, held, _ in held = true }
                .onChanged { v in move(to: abs(v.location.y - v.startLocation.y) < 60 ? slots.nearest(v.location.x, options) : nil) }
                .onEnded { _ in
                    guard let at else { return }
                    withAnimation(spring) { self.at = nil; if at != chosen { choose(at) } }
                }, isEnabled: enabled)
            .coordinateSpace(.named("slots"))
            // Also when the slide is interrupted.
            .onChange(of: held) { if !held, at != nil { withAnimation(spring) { at = nil } } }
    }

    private var spring: Animation? { still ? nil : .smooth(duration: 0.25) }

    private func move(to new: Value?) {
        guard new != at else { return }
        if let new, new != at ?? chosen { Touch.play(.step) }
        withAnimation(spring) { at = new }
    }
}

/// Two fingers sideways turn a card. The card gives a little before it goes.
struct Swipe: NSViewRepresentable {
    /// How far the fingers have moved, back to zero when they let go.
    let pull: (CGFloat) -> Void
    /// -1 or 1, once for each swipe.
    let turn: (Int) -> Void

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ v: Catcher, context: Context) { v.pull = pull; v.turn = turn }
    static func dismantleNSView(_ v: Catcher, coordinator: ()) { v.stop() }

    final class Catcher: NSView {
        var pull: (CGFloat) -> Void = { _ in }, turn: (Int) -> Void = { _ in }
        private var monitor: Any?
        // Infinite until a swipe begins on this view.
        private var x: CGFloat = 0, y = CGFloat.infinity, sideways = false, turned = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                MainActor.assumeIsolated { self?.take(e) ?? false } ? nil : e
            }
        }
        func stop() { monitor.map(NSEvent.removeMonitor); monitor = nil }

        private func take(_ e: NSEvent) -> Bool {
            guard e.window === window, e.hasPreciseScrollingDeltas else { return false }
            if e.phase.contains(.began) {
                (x, y, sideways, turned) = (0, 0, false, false)
                guard bounds.contains(convert(e.locationInWindow, from: nil)) else { y = .infinity; return false }
            }
            // What the swipe leaves behind after the fingers let go.
            if !e.momentumPhase.isEmpty { return sideways }
            guard y.isFinite else { return false }
            x += e.scrollingDeltaX
            y += e.scrollingDeltaY
            if !sideways, abs(x) > 6, abs(x) > abs(y) * 1.5 { sideways = true }
            guard sideways else { return false }
            if e.phase.contains(.ended) || e.phase.contains(.cancelled) { pull(0); return true }
            if !turned {
                if abs(x) > 60 { turned = true; pull(0); turn(x < 0 ? 1 : -1) } else { pull(x) }
            }
            return true
        }
    }
}

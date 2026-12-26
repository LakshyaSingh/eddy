import SwiftUI

/// While the sidebar is collapsed, resting the pointer at the window's left edge slides it in over the page. It goes again when
/// the pointer leaves. The page underneath stays as it is.
struct SidebarPeek: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var out = false
    static let width: CGFloat = 220, margin: CGFloat = 8

    var body: some View {
        ZStack(alignment: .leading) {
            if out {
                Sidebar()
                    .listStyle(.sidebar).scrollContentBackground(.hidden)
                    .frame(width: Self.width)
                    .clipShape(.rect(cornerRadius: 18, style: .continuous))
                    .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 24, x: 6)
                    .padding(Self.margin)
                    .transition(still ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
            Edge(out: $out).frame(width: 14).frame(maxHeight: .infinity)
        }
        .animation(still ? .easeOut(duration: 0.15) : .smooth(duration: 0.28), value: out)
    }

    /// Feels for the pointer. Clicks go through it to the page.
    private struct Edge: NSViewRepresentable {
        @Binding var out: Bool
        func makeNSView(context: Context) -> Feeler { Feeler() }
        func updateNSView(_ view: Feeler, context: Context) {
            view.out = out
            view.change = { out = $0 }
        }
        static func dismantleNSView(_ view: Feeler, coordinator: ()) { view.stop() }
    }

    final class Feeler: NSView {
        var out = false
        var change: (Bool) -> Void = { _ in }
        private var watch: Task<Void, Never>?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        // SwiftUI does not reliably ask for these itself, so they follow the size.
        override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); updateTrackingAreas() }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { if watch == nil { watch = Task { [weak self] in await self?.follow() } } }
        func stop() { watch?.cancel(); watch = nil }

        /// Asks where the pointer is only from the moment it reaches the edge until the sidebar is gone again.
        private func follow() async {
            defer { watch = nil }
            // Just passing through is not asking for it, nor is dragging something along the edge.
            try? await Task.sleep(for: .milliseconds(110))
            guard !Task.isCancelled, !out, near(14), NSEvent.pressedMouseButtons == 0, window?.attachedSheet == nil else { return }
            Touch.play(.step)
            change(true)
            var away = 0
            while !Task.isCancelled, away < 4 {
                try? await Task.sleep(for: .milliseconds(80))
                // A held button keeps it, so a click that slips off the side does not lose it.
                away = near(SidebarPeek.width + SidebarPeek.margin * 2 + 12) || (NSEvent.pressedMouseButtons != 0 && NSApp.isActive) ? 0 : away + 1
            }
            if !Task.isCancelled { change(false) }
        }

        /// Whether the pointer is within so many points of the edge. A little past the window's side still counts.
        private func near(_ width: CGFloat) -> Bool {
            guard let window, NSApp.isActive, window.isVisible else { return false }
            let p = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            return p.x >= -6 && p.x <= width && p.y >= -6 && p.y <= bounds.height + 6
        }
    }
}

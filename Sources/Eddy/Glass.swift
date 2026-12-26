import SwiftUI
import EddyCore

/// A segmented control for use inside cards. It is part of the content, so it is flat: Liquid Glass is kept for what floats
/// above the content, which also spares the system from blending every control on every frame.
struct Segments<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(value: Value, title: String)]
    @Namespace private var space
    @State private var slots = Slots<Value>()
    @State private var sliding: Value?
    @Environment(\.accessibilityReduceMotion) private var still

    init(_ label: String, selection: Binding<Value>, options: [(Value, String)]) {
        self.label = label
        _selection = selection
        self.options = options.map { (value: $0.0, title: $0.1) }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let on = option.value == sliding ?? selection
                Button { withAnimation(still ? nil : .smooth(duration: 0.25)) { selection = option.value } } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: on ? .semibold : .medium))
                        .foregroundStyle(on ? Theme.ink : Theme.quiet)
                        .padding(.horizontal, 13)
                        .frame(height: 26)
                        .background {
                            if on {
                                Capsule().fill(Theme.raised)
                                    .matchedGeometryEffect(id: "lens", in: space)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .slot(option.value, slots)
            }
        }
        .slides(options.map(\.value), slots, from: selection, at: $sliding) { selection = $0 }
        .padding(3)
        .background(Theme.ink.opacity(0.07), in: .capsule)
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

extension Segments where Value == Metric {
    init(_ label: String, metric: Binding<Metric>, _ metrics: [Metric] = Metric.allCases) {
        self.init(label, selection: metric, options: metrics.map { ($0, $0.title) })
    }
}

extension View {
    /// A floating readout: tooltips and the like, always above content.
    func glassBubble() -> some View {
        self.padding(.horizontal, 14).padding(.vertical, 11)
            .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 16, y: 6)
            .allowsHitTesting(false)
    }
}

/// Presses in the moment the mouse goes down.
struct PressStyle: ButtonStyle {
    var scale = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.smooth(duration: configuration.isPressed ? 0.1 : 0.3), value: configuration.isPressed)
    }
}

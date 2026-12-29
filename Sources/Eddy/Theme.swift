import LimitViews
import SwiftUI
import EddyCore

enum Theme {
    /// Colorblind-safe in this order, with separate steps for dark mode.
    static let series: [Color] = [
        dynamic(0x257DE0, 0x338CED), dynamic(0xF47230, 0xE76624), dynamic(0x00B894, 0x00A888), dynamic(0xF2A600, 0xD28E05),
        dynamic(0xEE7FAC, 0xE24D8B), dynamic(0x008A17, 0x0AAC23), dynamic(0x6A4CE2, 0x9887EF),
    ]
    static let other = dynamic(0xB4B4B9, 0x6E6E73)
    static let accent = series[0]
    static let canvas = dynamic(0xF5F5F7, 0x111112)
    static let card = dynamic(0xFFFFFF, 0x1C1C1E)
    /// The chosen part of a control.
    static let raised = dynamic(0xFFFFFF, 0x48484B)
    /// Models of one family sit close together in color: near enough to read as one, far enough to tell apart. The most
    /// used model gets the first shade. Every Claude model is a clay, whatever its family. xAI and Cursor are black and white
    /// like OpenAI, so theirs is a slate gray.
    static func shades(_ family: String) -> [Color] { families[family] ?? [other] }
    private static let families: [String: [Color]] = [
        "Opus": [dynamic(0xD97757, 0xD97757), dynamic(0xC36548, 0xC36548), dynamic(0xE58E6F, 0xE58E6F), dynamic(0xAD573E, 0xAD573E), dynamic(0xEAA58B, 0xEAA58B)],
        "Sonnet": [dynamic(0xCB7949, 0xCB7949), dynamic(0xB66A3C, 0xB66A3C)],
        "Haiku": [dynamic(0xD68A56, 0xD68A56), dynamic(0xC07948, 0xC07948)],
        "Fable": [dynamic(0xBF6055, 0xD06F63), dynamic(0xD06F63, 0xBF6055)],
        "Mythos": [dynamic(0xB05A50, 0xC9685D)],
        "Claude": [dynamic(0xD97757, 0xD97757)],
        "OpenAI": [dynamic(0x1D1D1F, 0xF5F5F7), dynamic(0x47474C, 0xC9C9CF), dynamic(0x717177, 0x9D9DA4)],
        "Gemini": [dynamic(0x4285F4, 0x4285F4), dynamic(0x2C69D2, 0x6EA3FB), dynamic(0x6EA3FB, 0x2F6BD3)],
        "Grok": [dynamic(0x6E829B, 0x8CA0BB), dynamic(0x8CA0BB, 0x6E829B), dynamic(0x586A83, 0xA5B9D4), dynamic(0xA5B9D4, 0x586A83)],
    ]
    /// What a skill is for. Also apart for colorblind eyes, which is why some are darker than others.
    static func color(_ kind: SkillLook.Kind) -> Color {
        switch kind {
        case .design: dynamic(0xE25C93, 0xE8608F)
        case .code: dynamic(0x257DE0, 0x7DBBFA)
        case .checks: dynamic(0x0B6B52, 0x1E9E8A)
        case .media: dynamic(0xC98500, 0xF0A63A)
        case .writing: dynamic(0x00A3C4, 0x35B6D0)
        case .agents: dynamic(0x4A2AAE, 0x8568EE)
        case .other: quiet
        }
    }
    /// One hue, for parts of a whole that are not models.
    static let blues = [accent, dynamic(0x9CC5F5, 0xA9CFF9), dynamic(0x0F4A96, 0x1F5FAE)]
    static let ink = dynamic(0x1D1D1F, 0xF5F5F7)
    static let quiet = dynamic(0x5F5F65, 0xA6A6AC)
    static let track = Color.primary.opacity(0.08)
    /// An agent's color in a bar or a dot. Codex takes the ink: on glass, macOS draws a shape in the primary color as dim gray.
    static func agent(_ agent: Agent) -> Color { agent == .codex ? ink : LimitLook.color(agent) }
    static let hairline = Color.primary.opacity(0.09)

    /// One hue, light to dark (dark to light in dark mode). Level 0 is "nothing".
    static func heat(_ level: Int) -> Color { ramp[level] }
    private static let ramp = [
        Color.primary.opacity(0.07), dynamic(0xB6D5F8, 0x0E3D7E), dynamic(0x6AABF1, 0x1B64BE), dynamic(0x257DE0, 0x338CED), dynamic(0x0F4A96, 0x9DC8F7),
    ]

    /// Splits values into four steps by quantile, so one huge day does not flatten the rest.
    static func heatLevels(_ values: [Double]) -> (Double) -> Int {
        let sorted = values.filter { $0 > 0 }.sorted()
        guard !sorted.isEmpty else { return { _ in 0 } }
        let cuts = [0.25, 0.5, 0.8].map { sorted[min(sorted.count - 1, Int(Double(sorted.count) * $0))] }
        return { v in v <= 0 ? 0 : 1 + cuts.filter { v > $0 }.count }
    }

    private static func dynamic(_ light: Int, _ dark: Int) -> Color {
        func color(_ hex: Int) -> NSColor {
            NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        }
        return Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? color(dark) : color(light) })
    }
}

/// Cards are content, so they are plain, solid surfaces. Apple keeps Liquid Glass for the controls above them, and a solid
/// surface with no shadow costs nothing to scroll.
private struct Card: ViewModifier {
    let padding: CGFloat
    func body(content: Content) -> some View {
        content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 24) -> some View { modifier(Card(padding: padding)) }
}

extension Metric {
    var title: String {
        switch self {
        case .cost: "Inference"
        case .tokens: "Tokens"
        case .turns: "Turns"
        case .messages: "Messages"
        }
    }
    func format(_ v: Double) -> String { self == .cost ? Format.money(v) : Format.count(v) }
    var help: String {
        switch self {
        case .cost: "What this usage would cost at each provider's current API list prices. It is not what you were billed."
        case .tokens: "Everything sent and received, including context read from cache."
        case .turns: "Prompts you sent. Each one starts a turn, however many steps the agent takes."
        case .messages: "Your prompts plus every reply from a model, including the steps in between."
        }
    }
}

/// The two-tone statement that opens each page.
struct Headline: View {
    let lead: String
    let rest: String

    var body: some View {
        Text("\(Text(lead).foregroundStyle(Theme.ink)) \(Text(rest).foregroundStyle(Theme.quiet))")
            .font(.system(size: 44, weight: .bold))
            .tracking(-1.1)
            .lineSpacing(1)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 860, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct CardTitle: View {
    let title: String
    var detail: String?
    var model: String?
    init(_ title: String, _ detail: String? = nil, model: String? = nil) { self.title = title; self.detail = detail; self.model = model }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                if let model, Brand(model) != nil { Logo(model, size: 16) }
                Text(title).font(.system(size: 17, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.ink)
            }
            if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

struct PageScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            // Lazy, so a page only builds the cards that are on screen.
            LazyVStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: 1120, alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.top, 24)
                .padding(.bottom, 44)
                .frame(maxWidth: .infinity)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background(Theme.canvas)
    }
}

/// A labeled bar whose length is its share of the largest value in the list.
struct RankBar: View {
    let name: String
    let value: String
    var caption: String?
    /// Set when the row is about a model, to show its maker's logo.
    var model: String?
    let fraction: Double
    var color = Theme.accent
    var selected = false
    /// Later rows start a moment after earlier ones.
    var order = 0
    @State private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let model { Logo(model, size: 15, color: color) }
                Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 12)
                Text(value).font(.system(size: 14, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(color).frame(width: max(6, g.size.width * fraction)).grow(order)
                }
            }
            .frame(height: 6)
            if let caption { Text(caption).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1) }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(selected ? Theme.accent.opacity(0.14) : hover ? Theme.ink.opacity(0.05) : .clear, in: .rect(cornerRadius: 16, style: .continuous))
        .contentShape(.rect)
        .onHover { hover = $0 }
    }
}

/// A row that lights up under the pointer. The state lives here, so pointing at one row never redraws the others.
struct HoverRow<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var over = false
    var body: some View {
        content
            .padding(.vertical, 9).padding(.horizontal, 12)
            .background(over ? Theme.ink.opacity(0.05) : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
            .onHover { over = $0 }
    }
}

/// A short fact that adds what it is compared with where there is room.
struct Roomy: View {
    let text: (short: String, rest: String)
    init(_ text: (String, String)) { self.text = text }
    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(text.rest.isEmpty ? text.short : text.short + " " + text.rest).lineLimit(1)
            Text(text.short).lineLimit(1)
        }
    }
}

private struct Grow: ViewModifier {
    let order: Int
    @Environment(\.revealed) private var revealed
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.scaleEffect(x: revealed || still ? 1 : 0.01, anchor: .leading)
            .animation(.smooth(duration: 0.6).delay(Double(min(order, 10)) * 0.04), value: revealed)
    }
}

extension View {
    /// Stretches a finished bar out from its left end, which needs no new layout on the way.
    func grow(_ order: Int = 0) -> some View { modifier(Grow(order: order)) }
}

/// Wraps its children onto new lines, for legends of unknown length.
struct Flow: Layout {
    var spacing: CGFloat = 16
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, width: proposal.width ?? .infinity).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, place(subviews, width: bounds.width).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func place(_ subviews: Subviews, width: CGFloat) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x = 0.0, y = 0.0, row = 0.0, widest = 0.0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += row + 6; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            row = max(row, s.height)
            widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + row))
    }
}

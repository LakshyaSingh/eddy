import SwiftUI
import EddyCore

/// Picks a picture for a piece of text, so a page of findings can be scanned by eye.
func symbol(for title: String, _ detail: String = "", or fallback: String) -> String {
    let (words, more) = (Set(title.lowercased().split { !$0.isLetter }.map(String.init)), Set(detail.lowercased().split { !$0.isLetter }.map(String.init)))
    let known: [(String, [String])] = [
        ("paperplane.fill", ["publish", "ship", "push", "deploy", "release", "launch", "install", "commit", "merge"]),
        ("paintbrush.fill", ["design", "interface", "ui", "style", "color", "colors", "layout", "polish", "beautiful", "visual", "redesign", "apple"]),
        ("wand.and.rays", ["animation", "animations", "motion", "animate"]),
        ("ladybug.fill", ["bug", "bugs", "fix", "fixes", "broken", "debug", "error", "errors", "crash"]),
        ("checkmark.seal.fill", ["review", "test", "tests", "verify", "check", "audit", "quality"]),
        ("scissors", ["dead", "unused", "clean", "cleanup", "remove", "simplify", "refactor", "trim"]),
        ("gauge.with.needle.fill", ["performance", "speed", "fast", "faster", "slow", "optimize", "memory"]),
        ("magnifyingglass", ["research", "search", "explore", "find", "compare", "similar", "look"]),
        ("briefcase.fill", ["job", "jobs", "resume", "application", "applications", "career"]),
        ("globe", ["website", "web", "site", "landing", "page", "portfolio"]),
        ("iphone", ["ios", "iphone", "mobile", "android"]),
        ("play.rectangle.fill", ["video", "videos", "film", "remotion"]),
        ("text.alignleft", ["copy", "write", "writing", "wording", "docs", "readme", "document"]),
        ("cylinder.split.1x2.fill", ["data", "database", "sql", "supabase", "schema"]),
        ("lock.fill", ["security", "password", "auth", "login", "secret"]),
        ("macwindow", ["app", "mac", "macos", "window", "screen"]),
    ]
    return (known.first { !words.isDisjoint(with: $0.1) } ?? known.first { !more.isDisjoint(with: $0.1) })?.0 ?? fallback
}

extension Skill {
    var look: SkillLook { lessons != nil ? SkillLook(kind: .agents, symbol: "questionmark.bubble.fill") : SkillLook(name: title + " " + name, about: about) }
}

/// The one button a page is about. It stays blue when the window is not in front, so it never looks switched off.
struct MainButton: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: compact ? 13 : 15, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, compact ? 16 : 44).frame(height: compact ? 32 : 44)
            .background(Theme.accent.gradient, in: .capsule).opacity(on ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.96 : 1).animation(.smooth(duration: 0.15), value: configuration.isPressed)
            .contentShape(.capsule)
    }
}

extension View {
    /// Closes the sheet with the Escape key, wherever the keyboard focus is.
    func escapes() -> some View { modifier(Escapes()) }
}
private struct Escapes: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.background { Button("Close") { dismiss() }.keyboardShortcut(.cancelAction).opacity(0).accessibilityHidden(true) }
    }
}

/// The rounded square every tile starts with.
struct Glyph: View {
    let name: String
    var size: CGFloat = 42
    var on = true
    var body: some View {
        Image(systemName: name).font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(on ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.quiet))
            .frame(width: size, height: size)
            .background(on ? AnyShapeStyle(Theme.accent.gradient) : AnyShapeStyle(Theme.ink.opacity(0.07)), in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A skill's picture in the soft color of its kind.
struct SkillGlyph: View {
    let look: SkillLook
    var size: CGFloat = 44
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let color = Theme.color(look.kind)
        Image(systemName: look.symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(scheme == .dark ? 0.2 : 0.12), in: .rect(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// One finding as a picture and a few words. The rest waits behind a click.
struct Tile<Icon: View>: View {
    let title: String
    var caption = ""
    var badge = ""
    let action: () -> Void
    @ViewBuilder var icon: Icon
    @State private var over = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    icon
                    Spacer()
                    if !badge.isEmpty {
                        Text(badge).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.accent)
                            .padding(.horizontal, 9).padding(.vertical, 4).background(Theme.accent.opacity(0.13), in: .capsule)
                    }
                }
                Spacer(minLength: 16)
                Text(title).font(.system(size: 16, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.ink).lineLimit(2).multilineTextAlignment(.leading)
                if !caption.isEmpty { Text(caption).font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, 4) }
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 150, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.accent.opacity(over ? 0.5 : 0), lineWidth: 1.5) }
            .contentShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { over = $0 }
        .animation(.smooth(duration: 0.15), value: over)
    }
}

/// A heading with tiles under it.
struct TileSection<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.system(size: 21, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                accessory
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) { content }
        }
        .padding(.top, 10)
    }
}
extension TileSection where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) { self.init(title: title, accessory: { EmptyView() }, content: content) }
}

/// Everything behind a tile.
struct Detail: Identifiable {
    struct Block: Hashable { var title: String?; let text: String; var strong = true }
    let id = UUID()
    let symbol: String
    let title: String
    var text = ""
    var tip = ""
    var blocks: [Block] = []
    var evidence: [Evidence] = []
}

struct DetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let detail: Detail
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Glyph(name: detail.symbol, size: 54)
            Text(detail.title).font(.system(size: 26, weight: .bold)).tracking(-0.6).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            if !detail.text.isEmpty { Text(detail.text).font(.system(size: 15)).lineSpacing(3).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
            if !detail.tip.isEmpty {
                Label { Text(detail.tip).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "lightbulb.fill") }
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.accent)
            }
            if !detail.blocks.isEmpty {
                ViewThatFits(in: .vertical) { blocks; ScrollView { blocks } }.frame(maxHeight: 340)
            }
            HStack(alignment: .bottom) {
                EvidenceLine(items: detail.evidence) { dismiss() }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 520, alignment: .leading)
        .escapes()
    }
    private var blocks: some View {
        VStack(alignment: .leading, spacing: 14) { ForEach(detail.blocks, id: \.self) { TextBlock(text: $0.text, title: $0.title, strong: $0.strong) } }
    }
}

/// The sessions a finding came from. Each opens its project.
struct EvidenceLine: View {
    @Environment(AppModel.self) private var app
    let items: [Evidence]
    let leave: () -> Void
    var body: some View {
        if !items.isEmpty {
            Flow(spacing: 14) {
                ForEach(items, id: \.self) { e in
                    Button { leave(); app.go(to: .projects, project: e.project) } label: {
                        Text("\(e.project), \(e.date.formatted(.dateTime.month(.abbreviated).day()))").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain).help(e.title)
                }
            }
        }
    }
}

/// Shares of a whole as a ring, in steps of one hue.
struct Donut<Center: View>: View {
    let values: [Double]
    let colors: [Color]
    var width: CGFloat = 26
    @ViewBuilder var center: Center
    var body: some View {
        let total = max(values.reduce(0, +), .leastNonzeroMagnitude)
        ZStack {
            Canvas { ctx, size in
                let r = min(size.width, size.height) / 2 - width / 2, c = CGPoint(x: size.width / 2, y: size.height / 2)
                var from = -Double.pi / 2
                let gap = values.filter { $0 > 0 }.count > 1 ? 2.5 / r : 0
                for (i, v) in values.enumerated() where v > 0 {
                    let to = from + v / total * 2 * .pi
                    ctx.stroke(Path { $0.addArc(center: c, radius: r, startAngle: .radians(from + gap / 2), endAngle: .radians(max(from + gap / 2 + 0.01, to - gap / 2)), clockwise: false) },
                               with: .color(colors[i % colors.count]), lineWidth: width)
                    from = to
                }
            }
            .emerge(x: 0.7, y: 0.7, bounce: 0.2)
            center
        }
        .accessibilityHidden(true)
    }
}


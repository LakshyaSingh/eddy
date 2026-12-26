import SwiftUI

/// Light, dark, or whatever the Mac uses.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "appearance"
    static var saved: Appearance { UserDefaults.standard.string(forKey: key).flatMap(Appearance.init) ?? .system }

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Set on the whole app, so sheets, menus and alerts follow too.
    @MainActor func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

struct AppearanceView: View {
    static let window = "appearance"
    @AppStorage(Appearance.key) private var chosen = Appearance.system
    @AppStorage(MenuBar.key) private var menuBar = MenuBar.spend

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) { ForEach(Appearance.allCases) { option($0) } }
            Text("System follows your Mac.").font(.system(size: 13)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity)
            Theme.hairline.frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text("In the menu bar").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Segments("In the menu bar", selection: $menuBar, options: MenuBar.allCases.map { ($0, $0.title) })
                Text(menuBar == .off ? "Eddy quits when you close its window." : "Stays while Eddy runs, also after you close its window.")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
        }
        .padding(28)
        .fixedSize()
        .background(Theme.canvas)
        .onChange(of: chosen) { chosen.apply() }
        .navigationTitle("Appearance")
    }

    private func option(_ a: Appearance) -> some View {
        let on = a == chosen
        return Button { chosen = a } label: {
            VStack(spacing: 10) {
                Group {
                    switch a {
                    case .light: Miniature(dark: false)
                    case .dark: Miniature(dark: true)
                    case .system: Miniature(dark: false).overlay { Miniature(dark: true).mask { HStack(spacing: 0) { Color.clear; Color.black } } }
                    }
                }
                .frame(width: 132, height: 84)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.hairline, lineWidth: 1) }
                .padding(4)
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 3) }
                Text(a.title).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.ink : Theme.quiet)
            }
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(a.title).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Eddy's window, very small.
private struct Miniature: View {
    let dark: Bool
    var body: some View {
        let ink = dark ? Color.white : .black
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(0..<4) { i in Capsule().fill(i == 0 ? Theme.accent : ink.opacity(0.18)).frame(width: 20, height: 4) }
                Spacer(minLength: 0)
            }
            .padding(8).frame(maxHeight: .infinity).background(ink.opacity(0.06))
            VStack(alignment: .leading, spacing: 7) {
                Capsule().fill(ink.opacity(0.75)).frame(width: 46, height: 6)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach([0.45, 0.8, 0.6, 1], id: \.self) { h in RoundedRectangle(cornerRadius: 2).fill(Theme.accent.opacity(h == 1 ? 1 : 0.45)).frame(height: 34 * h) }
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(7).background(dark ? Color(white: 0.17) : .white, in: .rect(cornerRadius: 6, style: .continuous))
            }
            .padding(9)
        }
        .background(dark ? Color(white: 0.07) : Color(white: 0.95))
    }
}

/// The way in from the sidebar. The menu and Command-comma open the same window.
struct AppearanceRow: View {
    @Environment(\.openWindow) private var open
    @State private var over = false
    @State private var plays = 0
    var body: some View {
        Button { plays += 1; open(id: AppearanceView.window) } label: {
            Label { Text("Appearance") } icon: { LiveIcon("circle.lefthalf.filled", .spin, plays: plays) }.font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(over ? Theme.ink.opacity(0.06) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .onHover { over = $0 }
        .padding(.horizontal, 10).padding(.bottom, 10)
    }
}

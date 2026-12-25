import SwiftUI
import EddyCore

/// Loads prompts for whatever is on show, and shows progress the first time.
struct LibraryPage<Content: View>: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @ViewBuilder var content: Content

    private struct Key: Hashable { let interval: DateInterval; let hidden: Set<Agent>; let scanned: Date }

    var body: some View {
        Group {
            if studio.ready { PageScroll { content } } else {
                VStack(spacing: 14) {
                    ProgressView()
                    Text("Reading your prompts…").font(.system(size: 14)).foregroundStyle(Theme.quiet)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: Key(interval: app.snapshot.interval, hidden: app.hidden, scanned: app.library.scanned)) { await studio.load(app) }
        .task { if studio.statuses.isEmpty { await studio.check() } }
    }
}

/// Text of any length, selectable and searchable. SwiftUI's own text view is too slow for this much.
struct LongText: NSViewRepresentable {
    let text: String
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isEditable = false
        view.usesFindBar = true
        view.font = .monospacedSystemFont(ofSize: 11.5, weight: .regular)
        view.textColor = .labelColor
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.setAccessibilityLabel("The text that will be sent")
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let view = scroll.documentView as! NSTextView
        if view.string != text { view.string = text }
    }
}

struct Notice: View {
    let text: String
    let close: (() -> Void)?
    init(_ text: String, close: (() -> Void)? = nil) { self.text = text; self.close = close }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.series[1])
            Text(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            Spacer(minLength: 0)
            if let close { Button("Dismiss", systemImage: "xmark", action: close).labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Theme.quiet) }
        }
        .font(.system(size: 13)).foregroundStyle(Theme.ink)
        .padding(14)
        .background(Theme.series[1].opacity(0.14), in: .rect(cornerRadius: 16, style: .continuous))
    }
}

struct CodeChip: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.ink).textSelection(.enabled)
            CopyButton(text: text)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Theme.ink.opacity(0.07), in: .rect(cornerRadius: 9, style: .continuous))
    }
}

/// Copies, and says so.
struct CopyButton: View {
    let text: String
    var title = ""
    @State private var done = false
    var body: some View {
        Button {
            copy(text)
            done = true
            Task { try? await Task.sleep(for: .seconds(1.4)); done = false }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: done ? "checkmark" : "square.on.square").contentTransition(.symbolEffect(.replace))
                if !title.isEmpty { Text(done ? "Copied" : title) }
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.accent).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .help("Copy")
        .accessibilityLabel(done ? "Copied" : title.isEmpty ? "Copy" : title)
    }
}

/// A block of text to take away, such as a prompt or a rule.
struct TextBlock: View {
    let text: String
    var title: String?
    var strong = true
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet) }
            HStack(alignment: .top, spacing: 12) {
                Text(text).font(.system(size: 13)).lineSpacing(2).foregroundStyle(strong ? Theme.ink : Theme.quiet)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if strong { CopyButton(text: text) }
            }
            .padding(12)
            .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
        }
    }
}

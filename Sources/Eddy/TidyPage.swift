import SwiftUI
import EddyCore

/// What the agents load, what Eddy has switched off, and the way back.
@MainActor @Observable final class TidyModel {
    var items: [Loadable] = []
    var changes: [SwitchedOff] = []
    /// Unused connectors and skills that Eddy has no switch for.
    var outside: [StartPart] = []
    var busy = false

    func load(_ library: Library) async {
        (items, changes, outside) = await Task.detached(priority: .userInitiated) { (Tidy().all(library), Tidy().changes(), Tidy().outside(library)) }.value
    }

    /// Returns what went wrong, if anything.
    func off(_ chosen: [Loadable], _ library: Library) async -> [String] {
        busy = true
        defer { busy = false }
        let wrong = await Task.detached(priority: .userInitiated) { Tidy().switchOff(chosen) }.value
        await load(library)
        return wrong
    }

    func on(_ chosen: [SwitchedOff], _ library: Library) async -> [String] {
        busy = true
        defer { busy = false }
        let wrong = await Task.detached(priority: .userInitiated) { Tidy().switchOn(chosen) }.value
        await load(library)
        return wrong
    }
}

extension Loadable.Kind {
    var word: String { switch self { case .plugin: "Plugin"; case .skill: "Skill"; case .server: "Tool server" } }
    var symbol: String { switch self { case .plugin: "puzzlepiece.extension.fill"; case .skill: "wand.and.sparkles"; case .server: "server.rack" } }
}

extension Loadable {
    /// What changes for the person when it is off.
    var loss: String {
        switch (agent, kind) {
        case (.claude, .skill): "Claude won’t use it on its own, but typing /\(key) still works."
        case (.claude, .plugin): "its skills, commands and tools are gone from Claude Code, and from Grok Build if it uses the same plugin."
        case (.claude, .server): "Claude can’t use its tools."
        case (.grok, .skill): "Grok Build can’t use it, not even when you type its name."
        case (_, .plugin): "its skills and tools are gone from \(agent.name)."
        case (_, .skill): "\(agent.name) can’t use it."
        case (_, .server): "\(agent.name) can’t use its tools."
        }
    }
    var use: String {
        if let lastUsed { return "Last used \(lastUsed.formatted(.dateTime.month(.abbreviated).day().year()))" }
        if agent != .claude { return "No use on record" }
        return isNew ? "Added recently" : tokens == nil ? "Not in your latest session" : isIdle ? "Never used on record" : "Eddy can’t tell if you use it"
    }
}

/// The offer on the Lighter Start page, and what came of it.
struct TidyCard: View {
    @Environment(AppModel.self) private var app
    @State private var tidy = TidyModel()
    @State private var choosing = false
    @State private var listing = false

    var body: some View {
        let items = tidy.items.filter { !app.hidden.contains($0.agent) }, idle = items.filter(\.isIdle), sum = idle.reduce(0) { $0 + ($1.tokens ?? 0) }
        VStack(alignment: .leading, spacing: 20) {
            if !items.isEmpty {
                HStack(alignment: .center, spacing: 20) {
                    CardTitle("What could go", idle.isEmpty
                        ? "Nothing stands out as unused. You can still look through what your agents load and switch things off."
                        : "\(Format.plural(idle.count, "thing")) you haven’t used in 60 days \(idle.count == 1 ? "takes" : "take") up about \(Format.count(sum)) tokens of every start. Look through the list and pick what to switch off.")
                    Spacer(minLength: 0)
                    Button("Review the List") { choosing = true }.buttonStyle(MainButton(compact: true)).fixedSize()
                }
            }
            if !tidy.changes.isEmpty {
                if !items.isEmpty { Theme.hairline.frame(height: 1) }
                Outcome(changes: tidy.changes) { listing = true }
            }
        }
        .card()
        .opacity(items.isEmpty && tidy.changes.isEmpty ? 0 : 1)
        .frame(height: items.isEmpty && tidy.changes.isEmpty ? 0 : nil)
        .task(id: app.version) { await tidy.load(app.library) }
        .sheet(isPresented: $choosing) { TidyWindow(tidy: tidy, items: items) }
        .sheet(isPresented: $listing) { OffWindow(tidy: tidy) }
    }
}

/// Whether sessions really start smaller since things were switched off.
private struct Outcome: View {
    @Environment(AppModel.self) private var app
    let changes: [SwitchedOff]
    let show: () -> Void

    var body: some View {
        let from = changes.map(\.time).min() ?? .now, claude = changes.contains { $0.agent == .claude }
        let starts = app.library.starts.filter { $0.agent == .claude }
        let before = starts.filter { $0.time < from && $0.time > from.addingTimeInterval(-30 * 86400) }, after = starts.filter { $0.time > (changes.filter { $0.agent == .claude }.map(\.time).max() ?? from) }
        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(Format.plural(changes.count, "thing")) switched off").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                Group {
                    if !claude { Text("In use from the next session. Codex and Grok Build don’t log what this saves.") }
                    else if before.isEmpty || after.isEmpty { Text("Your next Claude Code session shows whether it starts smaller.") }
                    else { Text("Claude Code sessions usually started with \(Format.count(StartPage.middle(before))) tokens. Since then it’s \(Format.count(StartPage.middle(after))), over \(Format.plural(after.count, "session")).") }
                }
                .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Show or Undo", action: show).buttonStyle(.glass).fixedSize()
        }
    }
}

/// Everything that can be switched off, each with what it is and what goes with it. Nothing changes before the button is pressed.
struct TidyWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let tidy: TidyModel
    let items: [Loadable]
    @State private var picked: Set<String> = []
    @State private var agent = Agent.claude
    @State private var done: Int?
    @State private var wrong: [String] = []

    var body: some View {
        let agents = Agent.allCases.filter { a in items.contains { $0.agent == a } }
        let chosen = items.filter { picked.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            if let done { finished(done) } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Choose what to switch off").font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
                    Text("Nothing is deleted. Eddy keeps a copy of your settings and can switch everything back on.").font(.system(size: 14)).foregroundStyle(Theme.quiet)
                    if agents.count > 1 { Segments("Agent", selection: $agent, options: agents.map { a in (a, title(a)) }).padding(.top, 10) }
                }
                .padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 16)
                Theme.hairline.frame(height: 1)
                list
                Theme.hairline.frame(height: 1)
                if !wrong.isEmpty { Text(wrong.joined(separator: "\n")).font(.system(size: 13)).foregroundStyle(.red).padding(.horizontal, 28).padding(.top, 14).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 14) {
                    summary(chosen)
                    Spacer(minLength: 0)
                    Button("Cancel") { dismiss() }.buttonStyle(.glass)
                    Button(chosen.isEmpty ? "Switch Off" : "Switch Off \(chosen.count)") { apply(chosen) }.buttonStyle(MainButton(compact: true)).disabled(chosen.isEmpty || tidy.busy)
                }
                .padding(.horizontal, 28).padding(.vertical, 18)
            }
        }
        .frame(width: 700, height: 680)
        .background(Theme.canvas)
        .escapes()
        .onAppear {
            picked = Set(items.filter(\.isIdle).map(\.id))
            agent = agents.first ?? .claude
        }
    }

    private func title(_ a: Agent) -> String {
        let n = items.filter { $0.agent == a && picked.contains($0.id) }.count
        return n == 0 ? a.name : "\(a.name) (\(n))"
    }

    private func summary(_ chosen: [Loadable]) -> some View {
        let sum = chosen.reduce(0) { $0 + ($1.tokens ?? 0) }
        return Text(chosen.isEmpty ? "Nothing selected" : sum == 0 ? "\(chosen.count) selected" : "\(chosen.count) selected, about \(Format.count(sum)) tokens of each Claude Code start")
            .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet).contentTransition(.numericText()).animation(Motion.settle, value: chosen.count)
    }

    private var list: some View {
        let mine = items.filter { $0.agent == agent }, outside = agent == .claude ? tidy.outside : []
        let order: (Loadable, Loadable) -> Bool = { ($0.tokens ?? -1, $1.name) > ($1.tokens ?? -1, $0.name) }
        let groups: [(name: String, about: String, items: [Loadable])] = agent == .claude ? [
            ("Not used in 60 days", "Selected for you. Clear the box of anything you want to keep.", mine.filter(\.isIdle).sorted(by: order)),
            ("Everything else", "Used lately, added lately, or working in the background. Eddy leaves these alone unless you select them.", mine.filter { !$0.isIdle }.sorted(by: order)),
        ] : Loadable.Kind.allCases.map { k in
            (["Plugins", "Skills", "Tool servers"][Loadable.Kind.allCases.firstIndex(of: k)!], "", mine.filter { $0.kind == k })
        }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                if agent != .claude {
                    Text("\(agent.name) doesn’t log how much each thing loads, and rarely when it was used. So nothing is selected for you here.").font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).padding(.bottom, 10)
                }
                ForEach(groups.filter { !$0.items.isEmpty }, id: \.name) { g in
                    HStack(alignment: .firstTextBaseline) {
                        CardTitle("\(g.name) (\(g.items.count))", g.about.isEmpty ? nil : g.about)
                        Spacer(minLength: 12)
                        let all = g.items.allSatisfy { picked.contains($0.id) }
                        Button(all ? "Select None" : "Select All") { if all { picked.subtract(g.items.map(\.id)) } else { picked.formUnion(g.items.map(\.id)) } }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.accent).fixedSize()
                    }
                    .padding(.bottom, 6).padding(.top, g.name == groups.first { !$0.items.isEmpty }?.name ? 0 : 18)
                    ForEach(g.items) { i in
                        TidyRow(item: i, on: picked.contains(i.id)) { if picked.remove(i.id) == nil { picked.insert(i.id) } }
                    }
                }
                if !outside.isEmpty {
                    CardTitle("Only you can switch these off", "Unused too, but they come from your Claude account or the Claude app. Look in the app’s settings, or type /mcp in Claude Code. A few belong to the app and stay.").padding(.top, 18).padding(.bottom, 6)
                    ForEach(outside) { p in
                        HStack {
                            Text(p.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: 12)
                            Text("About \(Format.count(p.tokens)) tokens").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.quiet)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
            .padding(.horizontal, 28).padding(.vertical, 20)
        }
        .id(agent)
    }

    private func finished(_ n: Int) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text("\(Format.plural(n, "thing")) switched off").font(.system(size: 26, weight: .bold)).tracking(-0.6).foregroundStyle(Theme.ink)
            Text("New sessions use this right away. If Codex or Grok Build is open, restart it first. Lighter Start shows what it changed, and how to undo it.")
                .font(.system(size: 14)).foregroundStyle(Theme.quiet).multilineTextAlignment(.center).frame(maxWidth: 400)
            if !wrong.isEmpty { Text(wrong.joined(separator: "\n")).font(.system(size: 13)).foregroundStyle(.red).multilineTextAlignment(.center).frame(maxWidth: 440) }
            Button("Done") { dismiss() }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).padding(.top, 14)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func apply(_ chosen: [Loadable]) {
        Task {
            let before = tidy.changes.count
            wrong = await tidy.off(chosen, app.library)
            let n = tidy.changes.count - before
            if n > 0 { withAnimation(Motion.settle) { done = n } } else if wrong.isEmpty { dismiss() }
        }
    }
}

private struct TidyRow: View {
    let item: Loadable
    let on: Bool
    let flip: () -> Void

    var body: some View {
        Button(action: flip) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 19)).foregroundStyle(on ? Theme.accent : Theme.quiet.opacity(0.6)).contentTransition(.symbolEffect(.replace)).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                        Text(item.kind.word).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                        Spacer(minLength: 8)
                        if let t = item.tokens { Text("About \(Format.count(t)) tokens").font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink) }
                    }
                    if !item.about.isEmpty { Text(item.about).font(.system(size: 13)).foregroundStyle(Theme.ink.opacity(0.8)).lineLimit(2) }
                    Text("\(item.use). When it’s off, \(item.loss)").font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle(scale: 0.99)).help(item.about)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What Eddy switched off, each with its own way back.
private struct OffWindow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let tidy: TidyModel
    @State private var wrong: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Switched off").font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
                Text("Everything is still on your Mac. Switch it back on whenever you miss it.").font(.system(size: 14)).foregroundStyle(Theme.quiet)
            }
            .padding(28).padding(.bottom, -8)
            Theme.hairline.frame(height: 1)
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(tidy.changes) { c in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text("\(c.kind.word) in \(c.agent.name), \(c.time.formatted(.dateTime.month(.abbreviated).day()))").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                            }
                            Spacer(minLength: 12)
                            Button("Switch On") { back([c]) }.buttonStyle(.glass)
                        }
                        .padding(12).background(Theme.card, in: .rect(cornerRadius: 14, style: .continuous))
                    }
                }
                .padding(.horizontal, 28).padding(.vertical, 20)
            }
            Theme.hairline.frame(height: 1)
            if !wrong.isEmpty { Text(wrong.joined(separator: "\n")).font(.system(size: 13)).foregroundStyle(.red).padding(.horizontal, 28).padding(.top, 14) }
            HStack {
                Button("Switch All Back On") { back(tidy.changes) }.buttonStyle(.glass)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
            .disabled(tidy.busy).padding(.horizontal, 28).padding(.vertical, 18)
        }
        .frame(width: 560, height: 560)
        .background(Theme.canvas)
        .escapes()
    }

    private func back(_ c: [SwitchedOff]) {
        Task {
            wrong = await tidy.on(c, app.library)
            if tidy.changes.isEmpty { dismiss() }
        }
    }
}

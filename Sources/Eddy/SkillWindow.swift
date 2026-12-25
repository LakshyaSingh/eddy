import SwiftUI
import EddyCore

/// A skill to read like a page, with what it is for beside it. Editing is one switch away.
struct SkillWindow: View {
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @State var skill: Skill
    @State private var editing: Bool
    @State private var problem: String?
    @State private var deleting = false

    init(skill: Skill) {
        _skill = State(initialValue: skill)
        _editing = State(initialValue: skill.body.isEmpty)
    }

    private var stored: Skill? { studio.shelf.skills.first { $0.id == skill.id } }
    private var on: Bool { stored.map { !$0.written.isEmpty } ?? false }
    private var changed: Bool { stored.map { ($0.name, $0.about, $0.body) != (skill.name, skill.about, skill.body) } ?? true }

    var body: some View {
        VStack(spacing: 0) {
            WindowHead(symbol: skill.symbol, title: skill.title.isEmpty ? "Skill" : skill.title, name: skill.name) {
                if let stored, !editing { InstallButton(skill: stored) }
            }
            Theme.hairline.frame(height: 1)
            if editing { editor } else {
                HStack(spacing: 0) {
                    side.frame(width: 250)
                    Theme.hairline.frame(width: 1)
                    ProseView(text: skill.body, title: skill.title)
                }
                .frame(maxHeight: .infinity)
            }
            if let problem { Notice(problem) { self.problem = nil }.padding(.horizontal, 24).padding(.bottom, 12) }
            Theme.hairline.frame(height: 1)
            foot.padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(width: 860, height: 660)
        .escapes()
        .confirmationDialog("Delete “\(skill.title)”?", isPresented: $deleting) {
            Button("Delete", role: .destructive, action: delete)
        } message: { Text(on ? "Your agents stop using it. The installed files go to the Trash, and the skill is deleted from Eddy." : "The skill is deleted from Eddy.") }
    }

    private var side: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let steps = skill.steps, !steps.isEmpty {
                    part("What it adds") { VStack(alignment: .leading, spacing: 9) { ForEach(steps, id: \.self) { StepLine(text: $0, lines: 2) } } }
                }
                if !skill.replaces.isEmpty {
                    part("Instead of typing") {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(skill.replaces.prefix(4), id: \.self) { said in
                                Text("“\(said.split(whereSeparator: \.isWhitespace).joined(separator: " "))”").font(.system(size: 13)).foregroundStyle(Theme.ink).lineLimit(3)
                                    .padding(.horizontal, 11).padding(.vertical, 7).background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                }
                if !skill.why.isEmpty { part("Why you have it") { small(skill.why) } }
                if !skill.about.isEmpty, skill.about != skill.why { part("When it is used") { small(skill.about) } }
                if let stored, let e = studio.effect(of: stored) {
                    part("Is it helping?") {
                        small("You typed these \(e.before.formatted(.number.precision(.fractionLength(0...1)))) times a week before, and \(e.after.formatted(.number.precision(.fractionLength(0...1)))) times a week in the \(Format.plural(e.days, "day")) since.")
                    }
                }
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func part(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }
    private func small(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.quiet).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow {
                    Text("Name").foregroundStyle(Theme.quiet)
                    TextField("commit-and-push", text: $skill.name).textFieldStyle(.roundedBorder).disabled(on)
                        .help(on ? "Uninstall the skill to rename it" : "Lowercase letters, numbers and hyphens")
                }
                GridRow(alignment: .top) {
                    Text("When to use").foregroundStyle(Theme.quiet).padding(.top, 5)
                    TextField("What it does, and the words that should trigger it", text: $skill.about, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(2...4)
                }
            }
            .font(.system(size: 13))
            EditorBox(label: "Instructions", text: $skill.body, mono: true).frame(maxHeight: .infinity)
        }
        .padding(24)
    }

    private var foot: some View {
        HStack(spacing: 10) {
            if editing {
                Button("Cancel") { if let stored { skill = stored; problem = nil; editing = false } else { dismiss() } }.buttonStyle(.glass)
                Spacer()
                Button(on ? "Save and Update" : "Save") { if save() { withAnimation(Motion.settle) { editing = false } } }.buttonStyle(.glassProminent).keyboardShortcut("s").disabled(!changed)
            } else {
                Button("Edit") { editing = true }.buttonStyle(.glass)
                CopyButton(text: skill.file, title: "Copy").padding(.horizontal, 6)
                Button("Delete") { deleting = true }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }
    }

    /// Saves the skill, and updates the copies that are in use.
    private func save() -> Bool {
        if let p = skill.problem { problem = p; return false }
        if changed { skill.edited = true }
        if skill.title.isEmpty || skill.title == "New skill" { skill.title = skill.name.split(separator: "-").joined(separator: " ").capitalized }
        if let stored { skill.written = stored.written; skill.added = stored.added }
        problem = studio.update(skill)
        if let stored { skill = stored }
        return problem == nil
    }

    private func delete() {
        for spot in stored?.spots ?? [] {
            guard let now = stored else { break }
            if let wrong = studio.set(now, in: spot, on: false) { problem = wrong; return }
        }
        studio.change { $0.skills.removeAll { $0.id == skill.id } }
        dismiss()
    }
}

/// A skill Eddy did not make, to read.
struct InstalledWindow: View {
    @Environment(\.dismiss) private var dismiss
    let skill: InstalledSkill
    let uses: Int
    @State private var text = ""
    var body: some View {
        VStack(spacing: 0) {
            WindowHead(symbol: symbol(for: skill.name, or: "wand.and.sparkles"), title: skill.name.split(separator: "-").joined(separator: " ").capitalized, name: skill.name) {
                HStack(spacing: 14) {
                    ForEach(skill.agents) { a in HStack(spacing: 6) { AgentMark(agent: a, size: 15); Text(a.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink) } }
                }
            }
            Theme.hairline.frame(height: 1)
            ProseView(text: text, title: skill.name.replacingOccurrences(of: "-", with: " "), lead: skill.about)
            Theme.hairline.frame(height: 1)
            HStack(spacing: 10) {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([skill.folder]) }.buttonStyle(.glass)
                CopyButton(text: text, title: "Copy").padding(.horizontal, 6)
                if uses > 0 { Text("Claude Code used it \(Format.plural(uses, "time"))").font(.system(size: 12)).foregroundStyle(Theme.quiet) }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 24).padding(.vertical, 14)
        }
        .frame(width: 860, height: 660)
        .escapes()
        .task { text = (try? String(contentsOf: skill.folder.appending(path: "SKILL.md"), encoding: .utf8)) ?? "" }
    }
}

private struct WindowHead<Accessory: View>: View {
    let symbol: String, title: String, name: String
    @ViewBuilder var accessory: Accessory
    var body: some View {
        HStack(spacing: 16) {
            Glyph(name: symbol, size: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink).lineLimit(1).accessibilityAddTraits(.isHeader)
                if !name.isEmpty { Text("/\(name)").font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.quiet).textSelection(.enabled) }
            }
            Spacer(minLength: 16)
            accessory
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
    }
}

/// Instructions laid out as a page: headings, steps, lists and code.
struct ProseView: View {
    /// A first heading that says the same as the title is left out.
    let blocks: [Prose.Block]
    var lead: String
    init(text: String, title: String = "", lead: String = "") {
        var all = Prose(text).blocks
        if case .heading(1, let first)? = all.first, first.lowercased() == title.lowercased() { all.removeFirst() }
        blocks = all
        self.lead = lead
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if !lead.isEmpty { Text(lead).font(.system(size: 15)).lineSpacing(3).foregroundStyle(Theme.quiet).textSelection(.enabled).padding(.bottom, 10) }
                ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in row(b).padding(.top, i == 0 ? 0 : gap(b, after: blocks[i - 1])) }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 30).padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
    }

    private func gap(_ b: Prose.Block, after a: Prose.Block) -> CGFloat {
        if case .heading = b { return 26 }
        if case .heading = a { return 9 }
        if case .item = b, case .item = a { return 8 }
        return 12
    }

    @ViewBuilder private func row(_ b: Prose.Block) -> some View {
        switch b {
        case .heading(let level, let t):
            Text(Self.inline(t)).font(.system(size: level == 1 ? 22 : level == 2 ? 18 : 15, weight: .bold)).tracking(-0.3).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
        case .text(let t): words(t)
        case .item(let depth, let number, let done, let t):
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                Group {
                    if let number {
                        Text(number).font(.system(size: 12, weight: .bold)).monospacedDigit().foregroundStyle(Theme.accent)
                            .frame(width: 24, height: 24).background(Theme.accent.opacity(0.13), in: .circle)
                    } else if let done { Image(systemName: done ? "checkmark.square.fill" : "square").font(.system(size: 13)).foregroundStyle(Theme.accent) } else {
                        Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(y: -4)
                    }
                }
                .frame(width: 24)
                words(t)
            }
            .padding(.leading, CGFloat(depth) * 24)
        case .code(let t):
            HStack(alignment: .top) {
                Text(t).font(.system(size: 12.5, design: .monospaced)).lineSpacing(3).foregroundStyle(Theme.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                CopyButton(text: t)
            }
            .padding(14).background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
        case .quote(let t):
            HStack(spacing: 14) { Capsule().fill(Theme.accent).frame(width: 3); words(t) }.fixedSize(horizontal: false, vertical: true)
        case .rule: Theme.hairline.frame(height: 1)
        }
    }
    private func words(_ t: String) -> some View {
        Text(Self.inline(t)).font(.system(size: 14.5)).lineSpacing(4).foregroundStyle(Theme.ink).tint(Theme.accent).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
    private static func inline(_ t: String) -> AttributedString {
        (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t)
    }
}

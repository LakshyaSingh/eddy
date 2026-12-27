import SwiftUI
import EddyCore

/// What you keep typing, the skills made out of it, and the skills you already have.
struct SkillsPage: View {
    @Environment(Studio.self) private var studio
    @State private var open: Skill?
    @State private var all = false

    var body: some View {
        LibraryPage {
            let saved = studio.shelf.skills, skills = saved.filter { !$0.isRough } + saved.filter(\.isRough), on = skills.filter { !$0.written.isEmpty }.count, waiting = skills.filter { $0.written.isEmpty && !$0.isRough }.count
            if skills.isEmpty { Headline(lead: "Teach it once.", rest: "Your agents remember.").reveal() } else {
                Headline(lead: waiting > 0 ? "\(Format.plural(waiting, "skill")) ready for you." : on > 0 ? "All your skills are in." : "Ideas worth building.", rest: on > 0 ? "\(on) installed." : "Made from what you keep typing.").reveal()
            }
            AnalyzeBar().reveal(1)
            if !skills.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .bottom) {
                        CardHeading("Made for you", "Click one to read it. Install it for all projects or a single one.")
                        Spacer()
                        LiveButton("New Skill", "plus", .quarter) { open = Skill(name: "", title: "New skill", about: "", body: "") }.buttonStyle(.glass)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
                        ForEach(all ? skills : Array(skills.prefix(6))) { s in SkillCard(skill: s) { open = s } }
                    }
                    if skills.count > 6 { Button(all ? "Show Fewer" : "Show All \(skills.count)") { withAnimation(Motion.settle) { all.toggle() } }.buttonStyle(.glass) }
                }
                .padding(.top, 10)
                .reveal(2)
            }
            RepeatCard { open = $0 }.reveal(3)
            if !studio.installed.isEmpty { InstalledCard().reveal() }
        }
        .sheet(item: $open) { SkillWindow(skill: $0) }
    }
}

struct CardHeading: View {
    let title: String, detail: String
    init(_ title: String, _ detail: String) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 21, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
    }
}

struct StepLine: View {
    let text: String
    var lines = 1
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(lines)
        }
    }
}

/// What you type today on top, what the skill does instead below.
private struct SkillCard: View {
    @Environment(Studio.self) private var studio
    let skill: Skill
    let open: () -> Void
    @State private var over = false

    var body: some View {
        let times = studio.reach[skill.id] ?? 0
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                SkillGlyph(look: skill.look)
                VStack(alignment: .leading, spacing: 2) {
                    Text(skill.title.isEmpty ? skill.name : skill.title).font(.system(size: 16, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(times > 1 ? "You typed this \(times.formatted()) times" : skill.isRough ? "A short idea, not a full skill yet" : skill.lessons != nil ? "From your lessons" : skill.edited == true ? "Yours" : "From your habits").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
            }
            if let said = skill.replaces.first {
                Text("“\(said.split(whereSeparator: \.isWhitespace).joined(separator: " "))”").font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(1)
                    .padding(.horizontal, 11).padding(.vertical, 7).background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
            }
            if let steps = skill.steps, !steps.isEmpty {
                VStack(alignment: .leading, spacing: 7) { ForEach(steps.prefix(4), id: \.self) { StepLine(text: $0) } }
            } else {
                Text(skill.why.isEmpty ? skill.about : skill.why).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.ink).lineLimit(3)
            }
            Spacer(minLength: 0)
            InstallButton(skill: skill)
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 232, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.accent.opacity(over ? 0.5 : 0), lineWidth: 1.5) }
        .contentShape(.rect(cornerRadius: 22, style: .continuous))
        .onTapGesture(perform: open)
        .help("Read the whole skill")
        .onHover { over = $0 }
        .animation(.smooth(duration: 0.15), value: over)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open", open)
    }
}

/// The prompts you send most, when you last sent them, and the skill that takes each one over.
private struct RepeatCard: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    let open: (Skill) -> Void
    @State private var all = false
    @State private var reading: PromptGroup?
    /// Opens once the prompt's own sheet is gone.
    @State private var next: Skill?

    var body: some View {
        let groups = studio.habits.groups.filter { $0.count > 1 && $0.kind != .goAhead && !$0.text.lowercased().hasPrefix("yes") }.prefix(6)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                CardTitle("What you keep typing", groups.isEmpty ? "Nothing repeated \(app.periodPhrase)." : "Your most repeated prompts \(app.periodPhrase), and the skills that handle them.")
                Spacer()
                Button("All Prompts") { all = true }.buttonStyle(.glass)
            }
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Theme.hairline.frame(height: 1) }
                    row(g)
                }
            }
        }
        .card()
        .sheet(isPresented: $all) { AllPrompts() }
        .sheet(item: $reading) { if let next { open(next) }; next = nil } content: { g in
            PromptWindow(group: g, last: day(last(g)), skill: skill(for: g)) { next = $0; reading = nil }
        }
    }

    private func skill(for g: PromptGroup) -> Skill? {
        let fits = studio.shelf.skills.filter { s in s.replaces.contains { Habits.alike($0, g.text) } }
        return fits.first { !$0.written.isEmpty } ?? fits.first
    }
    private func last(_ g: PromptGroup) -> Date { g.prompts.map(\.time).max() ?? g.last }

    private func row(_ g: PromptGroup) -> some View {
        let skill = skill(for: g)
        return HStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(g.count.formatted()).font(.system(size: 30, weight: .bold)).tracking(-0.8).monospacedDigit().foregroundStyle(Theme.ink)
                Text("×").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.quiet)
            }
            .frame(width: 72, alignment: .leading)
            .accessibilityElement().accessibilityLabel("Typed \(g.count) times")
            Button { reading = g } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(g.text.prefix(400).split(whereSeparator: \.isWhitespace).joined(separator: " ")).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                        .lineLimit(2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text("Last typed \(day(last(g)))").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle(scale: 0.99))
            .help("Read the whole prompt")
            Image(systemName: "arrow.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
            SkillLink(skill: skill) { open(skill ?? .from(g.text)) }
            .frame(width: 230, height: 48, alignment: .leading)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .contain)
    }

    private func day(_ date: Date) -> String {
        let c = Calendar.current, days = c.dateComponents([.day], from: c.startOfDay(for: date), to: c.startOfDay(for: .now)).day ?? 0
        return switch days {
        case ...0: "today"
        case 1: "yesterday"
        case ..<14: "\(days) days ago"
        case ..<60: "\(days / 7) weeks ago"
        default: date.formatted(.dateTime.month(.wide).year())
        }
    }
}

private extension Skill {
    /// A start for a skill of your own: the prompt is there, the name and when to use it are yours to add.
    static func from(_ prompt: String) -> Skill { Skill(name: "", title: "New skill", about: "", body: prompt, replaces: [prompt]) }
}

/// A repeated prompt in full, and what to do with it.
private struct PromptWindow: View {
    let group: PromptGroup, last: String, skill: Skill?
    let open: (Skill) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 3) {
                Text("You typed this \(group.count.formatted()) times").font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                Text("Last typed \(last)").font(.system(size: 13)).foregroundStyle(Theme.quiet)
            }
            ScrollView {
                Text(group.text).font(.system(size: 15)).lineSpacing(4).foregroundStyle(Theme.ink).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(18)
            }
            .frame(maxHeight: 320).fixedSize(horizontal: false, vertical: true)
            .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
            HStack(spacing: 14) {
                SkillLink(skill: skill) { open(skill ?? .from(group.text)) }.frame(width: 230).padding(.leading, -8)
                Spacer()
                CopyButton(text: group.text, title: "Copy")
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 620)
        .escapes()
    }
}

/// A skill in a list: what it is and whether your agents have it. Opens it. Without one, it offers to make it.
private struct SkillLink: View {
    let skill: Skill?
    let open: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: 11) {
                if let skill {
                    let on = !skill.written.isEmpty, ready = skill.problem == nil
                    SkillGlyph(look: skill.look, size: 32)
                    words(skill.title.isEmpty ? skill.name : skill.title, on ? "Installed" : ready ? "Ready to install" : "Not finished", lit: !on && ready)
                } else {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.quiet).frame(width: 32, height: 32)
                        .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.quiet.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [3.5, 3])) }
                        .accessibilityHidden(true)
                    words("Make a skill", "Starts from this prompt", lit: false)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(Theme.ink.opacity(over ? 0.06 : 0), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onHover { over = $0 }
        .help(skill == nil ? "Turn this prompt into a skill" : "Read or install this skill")
    }

    private func words(_ title: String, _ detail: String, lit: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
            Text(detail).font(.system(size: 12, weight: lit ? .medium : .regular)).foregroundStyle(lit ? Theme.accent : Theme.quiet).lineLimit(1)
        }
    }
}

/// Every prompt sent more than once, and a search through the rest.
private struct AllPrompts: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @State private var kind: PromptGroup.Kind?
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let repeated = studio.habits.groups.filter { $0.count > 1 && $0.kind != .goAhead }
        let kinds = PromptGroup.Kind.allCases.filter { k in repeated.contains { $0.kind == k } }
        // A search looks through everything you typed, not only repeats.
        let found = (search.isEmpty ? repeated : studio.habits.groups.filter { $0.text.localizedCaseInsensitiveContains(search) }).filter { kind == nil || $0.kind == kind }
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Text("All prompts").font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
                Spacer()
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet)
                    TextField("Search", text: $search).textFieldStyle(.plain)
                }
                .font(.system(size: 13)).padding(.horizontal, 12).frame(width: 200, height: 32)
                .background(Theme.ink.opacity(0.07), in: .capsule)
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.cancelAction)
            }
            if kinds.count > 1 { Segments("Kind", selection: $kind, options: [(nil, "All")] + kinds.map { ($0, $0.name) }) }
            if found.isEmpty { Text(search.isEmpty ? "Nothing repeated \(app.periodPhrase)." : "No prompt matches “\(search)”.").font(.system(size: 13)).foregroundStyle(Theme.quiet) }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found.prefix(300)) { g in
                        Theme.hairline.frame(height: 1).padding(.horizontal, 12)
                        row(g)
                    }
                }
            }
            .padding(.horizontal, -12)
        }
        .padding(28)
        .frame(width: 760, height: 620, alignment: .top)
    }

    private func row(_ g: PromptGroup) -> some View {
        let projects = Dictionary(grouping: g.prompts, by: app.project).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
        return HoverRow {
            HStack(spacing: 18) {
                Text(g.count.formatted()).font(.system(size: 20, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).frame(width: 40, alignment: .trailing)
                    .accessibilityLabel(Format.plural(g.count, "time"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.text.prefix(400).split(whereSeparator: \.isNewline).joined(separator: " ")).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(2)
                    Text("\(projects.prefix(2).joined(separator: ", "))\(projects.count > 2 ? " and \(projects.count - 2) more" : ""), last on \(g.last.formatted(.dateTime.month(.abbreviated).day()))")
                        .font(.system(size: 12)).foregroundStyle(Theme.quiet).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CopyButton(text: g.text, title: "Copy")
            }
        }
    }
}

struct EditorBox: View {
    let label: String
    @Binding var text: String
    var mono = false
    var body: some View {
        TextEditor(text: $text)
            .font(.system(size: 13, design: mono ? .monospaced : .default)).lineSpacing(2)
            .scrollContentBackground(.hidden)
            .padding(10)
            .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
            .accessibilityLabel(label)
    }
}

/// Every personal skill on this Mac, laid out like apps, the most used first. The color says what a skill is for.
private struct InstalledCard: View {
    @Environment(Studio.self) private var studio
    @State private var all = false
    @State private var kind: SkillLook.Kind?
    @State private var open: InstalledSkill?

    var body: some View {
        let ranked = studio.installed.sorted { (count($0), $1.name) > (count($1), $0.name) }
        let sizes = Dictionary(grouping: ranked, by: \.look.kind).mapValues(\.count), kinds = SkillLook.Kind.allCases.filter { sizes[$0] != nil }
        // The last skill of a kind can go while that kind is chosen.
        let chosen = kind.flatMap { sizes[$0] == nil ? nil : $0 }
        let fits = ranked.filter { chosen == nil || $0.look.kind == chosen }, shown = fits.prefix(all || chosen != nil ? 300 : 14)
        VStack(alignment: .leading, spacing: 20) {
            CardTitle("Already installed", "\(Format.plural(ranked.count, "skill")). Numbers show uses in Claude Code, the only one that records them.")
            if kinds.count > 1 {
                Flow(spacing: 8) {
                    KindButton(kind: nil, count: ranked.count, on: chosen == nil) { kind = nil }
                    ForEach(kinds, id: \.self) { k in KindButton(kind: k, count: sizes[k] ?? 0, on: chosen == k) { kind = chosen == k ? nil : k } }
                }
            }
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 12)], spacing: 18) {
                    ForEach(shown) { s in
                        let n = count(s)
                        Button { open = s } label: {
                            VStack(spacing: 8) {
                                SkillGlyph(look: s.look, size: 56)
                                    .overlay(alignment: .topTrailing) {
                                        if n > 0 {
                                            Text(n.formatted()).font(.system(size: 11, weight: .bold)).monospacedDigit().foregroundStyle(Theme.card)
                                                .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20).background(Theme.ink, in: .capsule).offset(x: 7, y: -7)
                                        }
                                    }
                                Text(s.name.replacingOccurrences(of: "-", with: " ")).font(.system(size: 11, weight: .medium)).foregroundStyle(n > 0 ? Theme.ink : Theme.quiet)
                                    .lineLimit(2).multilineTextAlignment(.center).frame(height: 28, alignment: .top)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(s.name), \(s.look.kind.name), \(n == 0 ? "no recorded use" : Format.plural(n, "use"))").accessibilityAddTraits(.isButton)
                    }
                }
                if chosen == nil, ranked.count > 14 { Button(all ? "Show Fewer" : "Show All \(ranked.count)") { withAnimation(Motion.settle) { all.toggle() } }.buttonStyle(.glass) }
            }
            // A kind with few skills does not make the page jump.
            .frame(minHeight: ranked.count > 14 ? 250 : 0, alignment: .top)
        }
        .card()
        .sheet(item: $open) { InstalledWindow(skill: $0, uses: count($0)) }
    }

    private func count(_ s: InstalledSkill) -> Int { studio.uses[s.name]?.count ?? 0 }
}

/// Shows only one kind of skill, or all of them. Says what the colors mean on the way.
private struct KindButton: View {
    let kind: SkillLook.Kind?, count: Int, on: Bool
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let kind { Image(systemName: kind.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.color(kind)).accessibilityHidden(true) }
                Text(kind?.name ?? "All").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                Text(count.formatted()).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.quiet)
            }
            .padding(.horizontal, 13).frame(height: 32)
            .background(Theme.ink.opacity(on ? 0.15 : over ? 0.09 : 0.05), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle())
        .onHover { over = $0 }
        .animation(.smooth(duration: 0.15), value: on)
        .accessibilityLabel("\(kind?.name ?? "All"), \(Format.plural(count, "skill"))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

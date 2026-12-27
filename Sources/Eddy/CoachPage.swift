import SwiftUI
import EddyCore

/// One question: how to get it right the first time. The counts are worked out on this Mac; the advice comes from the analysis.
struct CoachPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @State private var open: Detail?

    var body: some View {
        let h = studio.habits, report = studio.report
        LibraryPage {
            if h.prompts == 0 { Headline(lead: "No prompts.", rest: "You typed nothing \(app.periodPhrase).").reveal() } else {
                Headline(lead: "\(Format.percent(1 - Double(h.fixes) / Double(h.prompts))) right the first time.", rest: h.fixes == 0 ? "Nothing needed a fix." : "\(Format.plural(h.fixes, "prompt")) asked for a fix.").reveal()
            }
            HStack(alignment: .top, spacing: 20) {
                if studio.fixTrend.count > 2 { TrendCard(points: studio.fixTrend).frame(maxHeight: .infinity) }
                if !studio.fixRates.isEmpty { FixCard().frame(maxHeight: .infinity) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .reveal(1)
            AnalyzeBar().reveal(2)
            if let report { advice(report) }
            if h.prompts > 0 { KindCard().reveal() }
        }
        .sheet(item: $open) { DetailSheet(detail: $0) }
    }

    @ViewBuilder private func advice(_ report: Report) -> some View {
        let c = report.content
        let from = { (e: [String]) -> [Evidence] in e.compactMap { report.sources[$0] } }
        if !c.habit.isEmpty {
            HStack(spacing: 20) {
                Image(systemName: "lightbulb.fill").font(.system(size: 30)).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Try this next").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                    Text(c.habit).font(.system(size: 19, weight: .semibold)).tracking(-0.3).lineSpacing(2).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(24).background(Theme.accent.opacity(0.12), in: .rect(cornerRadius: 22, style: .continuous))
            .reveal()
        }
        if !c.lessons.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                CardHeading("Ask it better", "Easy to see afterwards. Here is what to say up front next time.")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(c.lessons, id: \.self) { l in
                        LessonCard(lesson: l) {
                            open = Detail(symbol: "text.quote", title: l.lesson, tip: l.next ?? "", blocks: [.init(title: "You wrote", text: l.before, strong: false), .init(title: "Could have been", text: l.after)], evidence: from(l.evidence))
                        }
                    }
                }
            }
            .padding(.top, 10)
            .reveal()
        }
        AskFirstCard().reveal()
        if !c.repeats.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .bottom) {
                    CardHeading("Say it once", "Things you keep telling your agents. Put them in CLAUDE.md or AGENTS.md and stop repeating them.")
                    Spacer()
                    CopyButton(text: rules(c), title: "Copy All")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 14)], spacing: 14) {
                    ForEach(c.repeats, id: \.self) { r in
                        let icon = symbol(for: r.title, r.detail, or: "repeat")
                        Tile(title: r.title, caption: r.project == "Everywhere" ? "Every project" : "Only for \(r.project)") {
                            open = Detail(symbol: icon, title: r.title, text: r.detail, blocks: [.init(title: "Add to CLAUDE.md or AGENTS.md", text: r.instruction)], evidence: from(r.evidence))
                        } icon: { if r.project == "Everywhere" { Glyph(name: icon) } else { ProjectIcon(project: r.project, size: 42) } }
                    }
                }
            }
            .padding(.top, 10)
            .reveal()
        }
    }

    private func rules(_ c: Report.Content) -> String {
        Dictionary(grouping: c.repeats, by: \.project).sorted { $0.key < $1.key }
            .map { "## \($0.key)\n\n" + $0.value.map { "- \($0.instruction)" }.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}

/// You cannot always know what to say up front, so your agents ask. One button makes the skill that does it.
private struct AskFirstCard: View {
    @Environment(Studio.self) private var studio
    @State private var reading: Skill?
    @State private var replacing = false
    @State private var problem: String?

    var body: some View {
        if let fresh = AskFirst.skill(from: studio.shelf.reports) {
            let mine = studio.askFirst, new = mine != nil && mine?.lessons != fresh.lessons
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 20) {
                    SkillGlyph(look: fresh.look, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Let your agents ask").font(.system(size: 19, weight: .semibold)).tracking(-0.3).foregroundStyle(Theme.ink)
                        Text(new ? "There are new lessons to learn from." : mine == nil ? "A skill that asks for what is missing before the work starts." : "It asks for what is missing before the work starts.")
                            .font(.system(size: 14)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 12)
                    if let mine {
                        Button("Read") { reading = mine }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                        if new { LiveButton("Update", "arrow.triangle.2.circlepath", .spin) { if mine.body == mine.lessons { update(mine, fresh) } else { replacing = true } }.buttonStyle(MainButton(compact: true)) }
                        else { InstallButton(skill: mine) }
                    } else {
                        LiveButton("Make the Skill", "wand.and.sparkles", .wave) {
                            studio.save(fresh)
                            reading = studio.askFirst
                        }
                        .buttonStyle(MainButton(compact: true))
                    }
                }
                if let problem { Notice(problem) { self.problem = nil } }
            }
            .card(padding: 24)
            .sheet(item: $reading) { SkillWindow(skill: $0) }
            .confirmationDialog("Replace your changes?", isPresented: $replacing) {
                Button("Update") { if let mine { update(mine, fresh) } }
            } message: { Text("You changed this skill. Updating writes it again from your lessons.") }
        }
    }

    private func update(_ mine: Skill, _ fresh: Skill) {
        var s = mine
        s.body = fresh.body
        s.lessons = fresh.lessons
        s.edited = nil
        problem = studio.update(s)
    }
}

/// Your words, then better ones.
private struct LessonCard: View {
    let lesson: Report.Lesson
    let open: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 12) {
                Text(lesson.lesson).font(.system(size: 16, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.ink).lineLimit(1)
                Text(lesson.before).font(.system(size: 13)).foregroundStyle(Theme.quiet).lineLimit(2)
                HStack(alignment: .top, spacing: 10) {
                    Capsule().fill(Theme.accent).frame(width: 3)
                    Text(lesson.after).font(.system(size: 13, weight: .medium)).lineSpacing(2).foregroundStyle(Theme.ink).lineLimit(4)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let next = lesson.next, !next.isEmpty {
                    Label { Text(next).lineLimit(2) } icon: { Image(systemName: "lightbulb.fill") }.font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(18).frame(maxWidth: .infinity, minHeight: 172, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.card, in: .rect(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.accent.opacity(over ? 0.5 : 0), lineWidth: 1.5) }
            .contentShape(.rect(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .onHover { over = $0 }
        .animation(.smooth(duration: 0.15), value: over)
    }
}

/// How often you had to ask for a fix, over the period.
private struct TrendCard: View {
    let points: [Studio.FixPoint]
    @State private var at: Date?
    @State private var slid: Int?
    @State private var width = 0.0
    var body: some View {
        let most = max(points.map(\.share).max() ?? 0, 0.01), shown = points.first { $0.id == at } ?? points.last!
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                CardTitle("Asking for a fix", "Shorter is better")
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Format.percent(shown.share)).font(.system(size: 24, weight: .bold)).tracking(-0.6).monospacedDigit().foregroundStyle(Theme.ink)
                    Text("\(day(shown.start)) to \(day(shown.end))").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                }
            }
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(Array(points.enumerated()), id: \.element.id) { i, p in
                    GeometryReader { g in
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent.opacity(p.id == shown.id ? 1 : 0.4))
                            .frame(height: max(5, g.size.height * p.share / most)).frame(maxHeight: .infinity, alignment: .bottom)
                            .emerge(y: 0, .bottom, delay: Double(i) * 0.03, bounce: 0.2)
                    }
                    .contentShape(.rect)
                    .accessibilityElement().accessibilityLabel("\(day(p.start)) to \(day(p.end)): \(Format.percent(p.share)) of \(Format.plural(p.prompts, "prompt"))")
                }
            }
            .frame(minHeight: 170)
            .contentShape(.rect)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onContinuousHover { phase in
                var hit: Date?
                if case .active(let p) = phase, !points.isEmpty { hit = points[bar(p.x)].id }
                Touch.point(from: points.firstIndex { $0.id == at }, to: points.firstIndex { $0.id == hit }, peak: Touch.peak(points.map(\.share)))
                if hit != at { at = hit }
            }
            .gesture(DragGesture(minimumDistance: 4)
                .onChanged { v in
                    let hit = bar(v.location.x)
                    Touch.slide(from: slid ?? points.firstIndex { $0.id == at }, to: hit, of: points.count, peak: Touch.peak(points.map(\.share))) { $0 }
                    slid = hit
                    at = points[hit].id
                }
                .onEnded { _ in slid = nil })
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
    private func bar(_ x: Double) -> Int { min(max(Int(x / max(width / Double(points.count), 1)), 0), points.count - 1) }
    private func day(_ d: Date) -> String { d.formatted(.dateTime.month(.abbreviated).day()) }
}

/// Counted on this Mac, so it is here before any analysis.
private struct FixCard: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    var body: some View {
        let rates = studio.fixRates.sorted { $0.share < $1.share }.prefix(5), most = max(rates.map(\.share).max() ?? 0, 0.01)
        VStack(alignment: .leading, spacing: 8) {
            CardTitle("Fewest do-overs", "How often you asked each model for a fix")
            VStack(spacing: 0) {
                ForEach(Array(rates.enumerated()), id: \.element.id) { i, r in
                    RankBar(name: Pricing.displayName(r.model), value: Format.percent(r.share), model: r.model, fraction: r.share / most, color: app.color(r.model), order: i)
                        .help("\(r.fixes) of \(Format.plural(r.asked, "prompt"))")
                }
            }
            .padding(.horizontal, -12)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

/// What your prompts are for.
private struct KindCard: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        let h = studio.habits
        let counts = PromptGroup.Kind.allCases.map { k in (kind: k, count: h.groups.reduce(0) { $0 + ($1.kind == k ? $1.count : 0) }) }.filter { $0.count > 0 }.sorted { $0.count > $1.count }
        let colors = counts.indices.map { Theme.accent.opacity(1 - Double($0) * 0.155) }
        VStack(alignment: .leading, spacing: 18) {
            CardTitle("What you ask for")
            VStack(spacing: 20) {
                Donut(values: counts.map { Double($0.count) }, colors: colors) {
                    VStack(spacing: -2) {
                        Text(h.medianWords.formatted()).font(.system(size: 34, weight: .bold)).tracking(-1).foregroundStyle(Theme.ink).contentTransition(.numericText())
                        Text("words, usually").font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    }
                }
                .frame(width: 176, height: 176)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 125), spacing: 18)], spacing: 9) {
                    ForEach(Array(counts.enumerated()), id: \.element.kind) { i, c in
                        HStack(spacing: 7) {
                            Circle().fill(colors[i]).frame(width: 9, height: 9)
                            Text(c.kind.name).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Format.percent(Double(c.count) / Double(max(1, h.prompts)))).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
                        }
                        .font(.system(size: 13, weight: .medium))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }
}

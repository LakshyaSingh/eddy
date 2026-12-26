import SwiftUI
import EddyCore

/// What an agent loads before anything is typed, and what of it could go.
struct StartPage: View {
    @Environment(AppModel.self) private var app
    @State private var chosen: Agent?
    @State private var carried = 0.0

    var body: some View {
        let all = app.library.starts.filter { !app.hidden.contains($0.agent) }.sorted { $0.time < $1.time }
        let agents = Agent.allCases.filter { a in all.contains { $0.agent == a } }
        let agent = chosen.flatMap { agents.contains($0) ? $0 : nil } ?? agents.first ?? .claude
        let mine = all.filter { $0.agent == agent }, period = app.snapshot.interval
        let now = mine.filter { $0.time >= period.start && $0.time < period.end }
        PageScroll {
            Group {
                if now.isEmpty { Headline(lead: "No fresh starts.", rest: mine.isEmpty ? "No session on record began from nothing." : "Nothing started from scratch \(app.periodPhrase).") }
                else { Headline(lead: "\(Format.count(Self.middle(now))) tokens", rest: "before \(agent.name) reads a word you typed.") }
            }
            .reveal()
            if agents.count > 1 { Segments("Agent", selection: Binding(get: { agent }, set: { chosen = $0 }), options: agents.map { ($0, $0.name) }).reveal(1) }
            if !mine.isEmpty {
                HStack(alignment: .top, spacing: 20) {
                    Growth(starts: mine).frame(maxHeight: .infinity)
                    Carried(cost: carried, starts: now.count).frame(maxHeight: .infinity)
                }
                .fixedSize(horizontal: false, vertical: true).reveal(2)
            }
            TidyCard().reveal(3)
            if let latest = (now.isEmpty ? mine : now).last(where: { !$0.parts.isEmpty }) {
                Contents(start: latest).reveal(3)
            } else if !mine.isEmpty {
                Text("\(agent.name) records how much it loads, but not what.").font(.system(size: 14)).foregroundStyle(Theme.quiet).reveal(3)
            }
            Text("Based on the first request of sessions that began from nothing. Grok Build’s logs don’t show how a session starts, so it has no numbers here.")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true).reveal(3)
        }
        .task(id: Key(built: app.version, agent: agent)) {
            let starts = Dictionary(mine.map { ($0.session, $0.loaded) }, uniquingKeysWith: { a, _ in a }), entries = app.snapshot.entries, pricing = app.library.pricing
            carried = await Task.detached(priority: .userInitiated) {
                var sum = 0.0, seen = Set<String>()
                for e in entries where !e.isSubagent && e.tokens.prompt > 0 {
                    guard let start = starts[e.session], let rate = pricing.rates[e.model] else { continue }
                    let n = min(start, e.tokens.prompt)
                    // Written to the cache once, then read from it with every request.
                    sum += rate.cost(seen.insert(e.session).inserted ? Tokens(cacheWrite: n) : Tokens(cacheRead: n))
                }
                return sum
            }.value
        }
    }

    private struct Key: Equatable { let built: Int, agent: Agent }

    static func middle(_ s: [SessionStart]) -> Int { let x = s.map(\.loaded).sorted(); return x.isEmpty ? 0 : x[x.count / 2] }
}

private struct Growth: View {
    let starts: [SessionStart]
    var body: some View {
        let c = Calendar.current
        let months = Dictionary(grouping: starts) { c.dateInterval(of: .month, for: $0.time)!.start }.map { (month: $0.key, tokens: StartPage.middle($0.value)) }.sorted { $0.month < $1.month }.suffix(8)
        let most = max(1, months.map(\.tokens).max() ?? 1)
        VStack(alignment: .leading, spacing: 18) {
            CardTitle("Month by month", "The usual size of a fresh start.")
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(Array(months), id: \.month) { m in
                    VStack(spacing: 6) {
                        Text(Format.count(m.tokens)).font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink)
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(m.month == months.last?.month ? Theme.accent : Theme.other).frame(maxWidth: 44).frame(height: max(4, 120 * CGFloat(m.tokens) / CGFloat(most)))
                        Text(m.month.formatted(.dateTime.month(.abbreviated))).font(.system(size: 12)).foregroundStyle(Theme.quiet)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(height: 166, alignment: .bottom)
        }
        .frame(maxHeight: .infinity, alignment: .top).card()
    }
}

private struct Carried: View {
    @Environment(AppModel.self) private var app
    let cost: Double, starts: Int
    var body: some View {
        let share = app.snapshot.totals.cost > 0 ? cost / app.snapshot.totals.cost : 0
        VStack(alignment: .leading, spacing: 18) {
            CardTitle("What carrying it costs", "It goes along with every request, not only the first.")
            VStack(alignment: .leading, spacing: 2) {
                Text("About \(Format.money(cost))").font(.system(size: 40, weight: .bold)).tracking(-1.2).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
                Text("\(app.periodPhrase), \(Format.percent(share)) of your inference").font(.system(size: 14)).foregroundStyle(Theme.quiet)
            }
            Text("Assumes it was read from the cache each time, which is the cheapest it can be. \(Format.plural(starts, "session")) started from nothing.").font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxHeight: .infinity, alignment: .top).card()
    }
}

private struct PartRow: View {
    let part: StartPart
    var body: some View {
        HStack(spacing: 12) {
            Text(part.name).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            if part.kind == .skill || part.kind == .connector {
                Text(part.lastUsed.map { "Last used \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? "Never used in your logs").foregroundStyle(Theme.quiet)
            }
            Text(Format.count(part.tokens)).foregroundStyle(Theme.ink).frame(width: 60, alignment: .trailing)
        }
        .font(.system(size: 13)).monospacedDigit().padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}

private struct Contents: View {
    let start: SessionStart
    @State private var open: StartPart.Kind?

    var body: some View {
        let groups = Dictionary(grouping: start.parts, by: \.kind).map { (kind: $0.key, parts: $0.value.sorted { $0.tokens > $1.tokens }, tokens: $0.value.reduce(0) { $0 + $1.tokens }) }.sorted { $0.tokens > $1.tokens }
        let most = Double(max(1, groups.first?.tokens ?? 1))
        VStack(alignment: .leading, spacing: 10) {
            CardTitle("What is in it", "\(start.project), \(start.time.formatted(.dateTime.month(.abbreviated).day())). \(Format.count(start.tokens)) tokens in all. The parts are worked out from the length of their text.")
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.kind) { i, g in
                    let (name, about) = Self.words(g.kind), many = g.parts.count > 1
                    Button { if many { open = open == g.kind ? nil : g.kind } } label: {
                        RankBar(name: many ? "\(name) (\(g.parts.count))" : name, value: Format.count(g.tokens), caption: about, fraction: Double(g.tokens) / most, selected: open == g.kind, order: i)
                    }
                    .buttonStyle(PressStyle(scale: many ? 0.985 : 1))
                    if open == g.kind { VStack(spacing: 0) { ForEach(g.parts) { PartRow(part: $0) } }.padding(.horizontal, 12).padding(.bottom, 10) }
                }
            }
            .padding(.horizontal, -12)
        }
        .card()
    }

    private static func words(_ k: StartPart.Kind) -> (String, String) {
        switch k {
        case .system: ("The agent’s own instructions", "Always there.")
        case .tool: ("Built-in tools", "Reading, editing, running commands and so on.")
        case .connector: ("Connectors", "Their tools and instructions.")
        case .skill: ("Skills", "Only names and descriptions. The rest loads when one is used.")
        case .agents: ("Subagents", "Descriptions of the ones it can call on.")
        case .instructions: ("Your instructions", "CLAUDE.md and memory.")
        case .typed: ("Your first prompt", "What you typed or attached.")
        case .rest: ("Everything else", "What the log doesn’t explain.")
        }
    }
}

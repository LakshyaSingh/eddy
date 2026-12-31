import Foundation

public struct Insight: Identifiable, Sendable {
    public enum Kind: Sendable { case cache, context, idle, prompt, hours, day, focus, session, subagents, upgrade, output, weekend }
    public let kind: Kind
    /// A small picture of the finding, drawn from the same numbers.
    public enum Visual: Sendable {
        /// A share of a whole, 0 to 1.
        case share(Double)
        /// Amounts side by side. The first is the one the card is about.
        case compare([(label: String, value: Double)])
        /// One prompt fanning out into this many replies.
        case burst(Int)
        /// A run of values with one picked out.
        case bars([Double], highlight: Int)
        /// Parts of a whole, largest first, with the remainder last.
        case parts([(label: String, value: Double)])
    }
    /// The number the card leads with.
    public let figure: String
    public let title: String
    public let detail: String
    /// Something to change, for the insights that point to one.
    public var tip: String?
    public var visual: Visual
    public var id: Kind { kind }
}

public enum Format {
    public static func money(_ v: Double) -> String {
        if v == 0 { return "$0" }
        if v < 0.01 { return "<$0.01" }
        return v.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")).precision(.fractionLength(v < 100 ? 2 : 0)))
    }
    public static func count(_ v: Double) -> String {
        let (n, suffix) = v >= 999.5e6 ? (v / 1e9, "B") : v >= 999.5e3 ? (v / 1e6, "M") : v >= 1e4 ? (v / 1e3, "K") : (v, "")
        if suffix.isEmpty { return Int(v.rounded()).formatted() }
        return n.formatted(.number.precision(.fractionLength(n < 9.995 ? 2 : n < 99.95 ? 1 : 0))) + suffix
    }
    public static func count(_ v: Int) -> String { count(Double(v)) }
    /// "51 min" under an hour, "2h 13m" above.
    public static func span(_ v: TimeInterval) -> String {
        let minutes = Int((v / 60).rounded())
        return minutes < 1 ? "<1 min" : minutes < 60 ? "\(minutes) min" : "\(minutes / 60)h \(minutes % 60)m"
    }
    public static func percent(_ v: Double) -> String {
        v > 0 && v < 0.01 ? "<1%" : v.formatted(.percent.precision(.fractionLength(0)))
    }
    public static func plural(_ n: Int, _ word: String) -> String { "\(n.formatted()) \(word)\(n == 1 ? "" : "s")" }
}

public enum Insights {
    /// Observations about a period, most useful first. Each has a threshold so that thin data stays silent.
    public static func find(_ entries: ArraySlice<Entry>, sessions: [String: Session], pricing: Pricing = Pricing(), calendar: Calendar = .current) -> [Insight] {
        let t = Analytics.totals(entries)
        guard t.requests >= 20, t.cost > 0 else { return [] }
        let metered = entries.filter { $0.tokens.total > 0 }
        let threads = Dictionary(grouping: entries.filter { !$0.isSubagent }, by: \.session)
        func title(_ session: String) -> String { sessions[session].map { "“\($0.title)”" } ?? "a session" }
        func day(_ d: Date) -> String { d.formatted(.dateTime.weekday(.wide).month(.wide).day()) }
        var out: [Insight] = []

        // Large contexts. Every request re-sends the whole conversation, so cost grows with its length.
        let limit = 200_000
        let heavy = metered.filter { $0.tokens.prompt > limit }
        let heavyCost = heavy.reduce(0) { $0 + $1.cost }
        let requestShare = Double(heavy.count) / Double(metered.count), costShare = heavyCost / t.cost
        if heavy.count >= 10, costShare > 0.15 {
            out.append(Insight(kind: .context, figure: Format.percent(costShare),
                title: "of your spend came from long conversations",
                detail: "Requests carrying over 200K tokens of context were \(Format.percent(requestShare)) of requests and cost \(Format.money(heavyCost)).",
                tip: "Start a new session when the task changes.", visual: .share(costShare)))
        }

        // Returning to a session after its cache has expired means writing the context again.
        var rebuilds = 0, rebuildCost = 0.0
        for thread in threads.values {
            var last: Date?
            for e in thread where e.tokens.total > 0 {
                let written = e.tokens.cacheWrite + e.tokens.cacheWriteLong
                if let last, e.time.timeIntervalSince(last) > 3600, written > 50_000, written > e.tokens.cacheRead {
                    let share = Double(written) / Double(max(1, e.tokens.prompt))
                    rebuilds += 1
                    rebuildCost += e.cost * share
                }
                last = e.time
            }
        }
        if rebuilds >= 3, rebuildCost > 1 {
            out.append(Insight(kind: .idle, figure: Format.money(rebuildCost),
                title: "went on picking up where you left off",
                detail: "\(rebuilds) times you came back to a session after more than an hour, and its context had to be cached again from scratch.",
                tip: "For a quick follow-up the next day, a fresh session is cheaper.", visual: .share(rebuildCost / t.cost)))
        }

        let saved = t.uncachedCost - t.cost
        if saved > 1 {
            let hit = Double(t.tokens.cacheRead) / Double(max(1, t.tokens.prompt))
            out.append(Insight(kind: .cache, figure: Format.money(saved),
                title: "saved by prompt caching",
                detail: "\(Format.percent(hit)) of everything you sent was read from cache. At full input prices this would have cost \(Format.money(t.uncachedCost)).",
                visual: .compare([("With caching", t.cost), ("Without", t.uncachedCost)])))
        }

        // The longest run of replies set off by one prompt.
        var best: (replies: Int, cost: Double, session: String, time: Date)?
        for (session, thread) in threads {
            var replies = 0, cost = 0.0, start: Date?
            func close() {
                if let start, replies > (best?.replies ?? 0) { best = (replies, cost, session, start) }
            }
            for e in thread {
                if e.turns > 0 { close(); replies = 0; cost = 0; start = e.time } else { replies += e.messages; cost += e.cost }
            }
            close()
        }
        if let best, best.replies >= 20 {
            out.append(Insight(kind: .prompt, figure: "1 → \(best.replies.formatted())",
                title: "Your hardest-working prompt",
                detail: "On \(day(best.time)), one message in \(title(best.session)) set off \(best.replies.formatted()) replies, worth \(Format.money(best.cost)). Your average is \(Int((Double(t.messages - t.turns) / Double(max(1, t.turns))).rounded())).", visual: .burst(best.replies)))
        }

        // Opus 5.5 and 5.6 share one price, which is lower than Opus 5's.
        let newer = Analytics.rank(metered, by: \.model).filter { ["claude-opus-5-6", "claude-opus-5-5"].contains($0.id) }
        if let old = pricing.rates["claude-opus-5"], !newer.isEmpty {
            let paid = newer.reduce(0) { $0 + $1.totals.cost }
            let before = newer.reduce(0) { $0 + old.cost($1.totals.tokens) }
            if before - paid > 5, paid / t.cost > 0.2 {
                out.append(Insight(kind: .upgrade, figure: Format.money(before - paid),
                    title: "less than Opus 5 would have cost",
                    detail: "Your \(newer.map { Pricing.displayName($0.id) }.sorted().formatted(.list(type: .and))) use came to \(Format.money(paid)). The same tokens at Opus 5 prices are \(Format.money(before)).",
                    visual: .compare([("What you used", paid), ("At Opus 5 prices", before)])))
            }
        }

        let sessionsByCost = Analytics.rank(entries, by: \.session)
        if let top = sessionsByCost.first, sessionsByCost.count >= 5 {
            let project = sessions[top.id].map { " in \($0.project)" } ?? ""
            out.append(Insight(kind: .session, figure: Format.money(top.totals.cost),
                title: "Your most expensive session",
                detail: "\(title(top.id))\(project) ran to \(Format.plural(top.totals.turns, "turn")) and \(Format.count(top.totals.tokens.total)) tokens.",
                visual: .bars(sessionsByCost.prefix(16).map(\.totals.cost), highlight: 0)))
        }

        let prompts = entries.filter { $0.turns > 0 }
        if prompts.count >= 30 {
            var hours = Array(repeating: 0, count: 24)
            for p in prompts { hours[calendar.component(.hour, from: p.time)] += 1 }
            func label(_ h: Int) -> String {
                calendar.date(bySettingHour: h, minute: 0, second: 0, of: .now)!.formatted(.dateTime.hour())
            }
            let peak = hours.indices.max { hours[$0] < hours[$1] }!
            let night = Double([22, 23, 0, 1, 2, 3, 4].reduce(0) { $0 + hours[$1] }) / Double(prompts.count)
            out.append(Insight(kind: .hours, figure: label(peak),
                title: "is when you prompt the most",
                detail: night >= 0.25
                    ? "\(Format.percent(night)) of your prompts go out between 10 PM and 5 AM."
                    : "\(Format.percent(Double(hours[peak]) / Double(prompts.count))) of your prompts go out in that hour.",
                visual: .bars(hours.map(Double.init), highlight: peak)))

            let weekend = Double(prompts.filter { calendar.isDateInWeekend($0.time) }.count) / Double(prompts.count)
            if let first = entries.first?.time, let last = entries.last?.time, last.timeIntervalSince(first) > 14 * 86400,
               weekend > 0.36 || weekend < 0.2 {
                out.append(Insight(kind: .weekend, figure: Format.percent(weekend),
                    title: "of your prompts are on weekends",
                    detail: weekend > 0.36 ? "An even week would put 29% there, so Saturdays and Sundays are when you build."
                        : "An even week would put 29% there, so you mostly keep weekends free.", visual: .share(weekend)))
            }
        }

        let days = Analytics.daily(entries, calendar: calendar)
        if days.count >= 5, let top = days.max(by: { $0.value.cost < $1.value.cost }) {
            let that = entries.filter { calendar.isDate($0.time, inSameDayAs: top.key) }
            let project = Analytics.rank(that, by: \.project).first
            let average = t.cost / Double(days.count)
            let order = days.keys.sorted()
            out.append(Insight(kind: .day, figure: Format.money(top.value.cost),
                title: "Your biggest day was \(day(top.key))",
                detail: "\((top.value.cost / average).formatted(.number.precision(.fractionLength(1)))) times an average active day\(project.map { ", mostly on \($0.id)" } ?? "").",
                visual: .bars(order.map { days[$0]!.cost }, highlight: order.firstIndex(of: top.key)!)))
        }

        let projects = Analytics.rank(entries, by: \.project)
        if projects.count >= 4 {
            let share = projects.prefix(3).reduce(0) { $0 + $1.totals.cost } / t.cost
            out.append(Insight(kind: .focus, figure: Format.percent(share),
                title: "of your spend went to three projects",
                detail: "\(projects.prefix(3).map(\.id).formatted(.list(type: .and))) lead the \(projects.count) you worked on.",
                visual: .parts(projects.prefix(3).map { ($0.id, $0.totals.cost) } + [("Everything else", t.cost * (1 - share))])))
        }

        let sub = metered.filter(\.isSubagent).reduce(0) { $0 + $1.cost }
        if sub / t.cost > 0.03 {
            out.append(Insight(kind: .subagents, figure: Format.percent(sub / t.cost),
                title: "of your spend was subagents", detail: "Agents your agents started cost \(Format.money(sub)).", visual: .share(sub / t.cost)))
        }

        let outShare = Double(t.tokens.output) / Double(max(1, t.tokens.total))
        out.append(Insight(kind: .output, figure: outShare.formatted(.percent.precision(.fractionLength(outShare < 0.1 ? 1 : 0))),
            title: "of your tokens are actual output",
            detail: "The model wrote \(Format.count(t.tokens.output)) tokens. The rest is context being read again with every request.", visual: .share(outShare)))
        return out
    }
}

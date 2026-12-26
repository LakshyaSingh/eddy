import Foundation

/// Two periods side by side, and what made the second cost more or less than the first.
public struct Comparison: Sendable {
    public struct Side: Sendable {
        public let interval: DateInterval
        public let days: Int
        public let totals: Totals
        /// Days with any usage.
        public let active: Int
    }

    /// One reason the cost moved.
    public struct Factor: Identifiable, Sendable {
        public enum Kind: String, Sendable { case prompts, steps, context, price }
        public let kind: Kind
        public let before: Double
        public let after: Double
        /// Its part of the change, in dollars. All of them together are the whole change.
        public let effect: Double
        public var id: Kind { kind }
    }

    /// One project, model or other group, and how much it moved.
    public struct Mover: Identifiable, Sendable {
        public let id: String
        public let before: Double
        public let after: Double
        public var change: Double { after - before }
    }

    public let before: Side
    public let after: Side
    /// Periods of different lengths are compared per day.
    public let perDay: Bool
    /// Empty when one of the sides has too little to explain it.
    public let factors: [Factor]
    private let a: [Entry]
    private let b: [Entry]

    public init(_ entries: [Entry], before: DateInterval, after: DateInterval, calendar: Calendar = .current) {
        func side(_ i: DateInterval, _ e: ArraySlice<Entry>) -> Side {
            Side(interval: i, days: max(1, calendar.dateComponents([.day], from: i.start, to: i.end).day ?? 1), totals: Analytics.totals(e),
                 active: Set(e.map { calendar.startOfDay(for: $0.time) }).count)
        }
        let x = Analytics.within(entries, before), y = Analytics.within(entries, after)
        self.before = side(before, x)
        self.after = side(after, y)
        perDay = self.before.days != self.after.days
        (a, b) = (Array(x), Array(y))
        factors = Self.explain(self.before.totals, self.after.totals, self.before.days, self.after.days, perDay)
    }

    /// The figure to compare: a total, or its daily average when the periods differ in length.
    public func value(_ side: Side, _ metric: Metric) -> Double { metric.value(side.totals) / (perDay ? Double(side.days) : 1) }

    /// Biggest change first.
    public func movers(by key: (Entry) -> String) -> [Mover] {
        func sums(_ e: [Entry], _ days: Int) -> [String: Double] {
            var out: [String: Double] = [:]
            for x in e where x.cost != 0 { out[key(x), default: 0] += x.cost / (perDay ? Double(days) : 1) }
            return out
        }
        let x = sums(a, before.days), y = sums(b, after.days)
        return Set(x.keys).union(y.keys).map { Mover(id: $0, before: x[$0] ?? 0, after: y[$0] ?? 0) }
            .sorted { (abs($0.change), $1.id) > (abs($1.change), $0.id) }
    }

    /// Cost is prompts × requests per prompt × tokens per request × price per token. Each part gets its share of the change
    /// by the logarithm of how much it moved, which leaves nothing over, unlike changing one of them at a time.
    private static func explain(_ x: Totals, _ y: Totals, _ daysBefore: Int, _ daysAfter: Int, _ perDay: Bool) -> [Factor] {
        func parts(_ t: Totals, _ days: Int) -> [Double]? {
            guard t.cost > 0, t.turns > 0, t.requests > 0, t.tokens.total > 0 else { return nil }
            let turns = Double(t.turns), requests = Double(t.requests), tokens = Double(t.tokens.total)
            return [turns / (perDay ? Double(days) : 1), requests / turns, tokens / requests, t.cost / tokens]
        }
        guard let p = parts(x, daysBefore), let q = parts(y, daysAfter) else { return [] }
        let from = p.reduce(1, *), to = q.reduce(1, *)
        let scale = abs(to - from) < 1e-9 ? to : (to - from) / log(to / from)
        return zip([Factor.Kind.prompts, .steps, .context, .price], zip(p, q)).map { Factor(kind: $0, before: $1.0, after: $1.1, effect: scale * log($1.1 / $1.0)) }
    }
}

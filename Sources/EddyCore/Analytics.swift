import Foundation

public struct Totals: Sendable {
    public var tokens = Tokens()
    public var cost = 0.0
    public var uncachedCost = 0.0
    public var turns = 0
    public var messages = 0
    /// Metered model requests.
    public var requests = 0
    public init() {}

    public mutating func add(_ e: Entry) {
        tokens += e.tokens
        cost += e.cost
        uncachedCost += e.uncachedCost
        turns += e.turns
        messages += e.messages
        if !e.model.isEmpty { requests += 1 }
    }
    public mutating func add(_ t: Totals) {
        tokens += t.tokens
        cost += t.cost
        uncachedCost += t.uncachedCost
        turns += t.turns
        messages += t.messages
        requests += t.requests
    }
}

public enum Metric: String, CaseIterable, Identifiable, Sendable {
    case cost, tokens, turns, messages
    public var id: String { rawValue }
    public func value(_ t: Totals) -> Double {
        switch self {
        case .cost: t.cost
        case .tokens: Double(t.tokens.total)
        case .turns: Double(t.turns)
        case .messages: Double(t.messages)
        }
    }
}

public enum Span: String, CaseIterable, Identifiable, Sendable {
    case today, week, month, quarter, year, all
    public var id: String { rawValue }

    var days: Int? {
        switch self {
        case .today: 1
        case .week: 7
        case .month: 30
        case .quarter: 90
        case .year: 365
        case .all: nil
        }
    }

    public func interval(earliest: Date?, now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today)!
        if let days { return DateInterval(start: calendar.date(byAdding: .day, value: 1 - days, to: today)!, end: end) }
        return DateInterval(start: calendar.startOfDay(for: min(earliest ?? today, today)), end: end)
    }
}

public struct Ranked: Identifiable, Sendable {
    public let id: String
    public var totals: Totals
    public var sessions: Int
    public var last: Date

    public init(id: String, totals: Totals = Totals(), sessions: Int = 0, last: Date = .distantPast) {
        self.id = id
        self.totals = totals
        self.sessions = sessions
        self.last = last
    }
}

public struct Slice: Identifiable, Sendable {
    public let bucket: Date
    public let key: String
    public var totals: Totals
    public var id: String { "\(bucket.timeIntervalSince1970)|\(key)" }

    public init(bucket: Date, key: String, totals: Totals) {
        self.bucket = bucket
        self.key = key
        self.totals = totals
    }
}

/// One session, or the part of it that falls in a selection.
public struct SessionSummary: Identifiable, Sendable {
    public let id: String
    public var totals = Totals()
    public var first = Date.distantFuture
    public var last = Date.distantPast
    /// Cost per model and per effort.
    public var models: [String: Totals] = [:]
    public var efforts: [String: Totals] = [:]
    /// The part of the cost that subagents ran up.
    public var helpers = 0.0
    public init(id: String) { self.id = id }
}

public enum Analytics {
    public static func sessions(_ entries: some Sequence<Entry>) -> [SessionSummary] {
        var out: [String: SessionSummary] = [:]
        for e in entries {
            var s = out.removeValue(forKey: e.session) ?? SessionSummary(id: e.session)
            s.totals.add(e)
            s.first = min(s.first, e.time)
            s.last = max(s.last, e.time)
            if !e.model.isEmpty {
                s.models[e.model, default: Totals()].add(e)
                s.efforts[e.effort, default: Totals()].add(e)
            }
            if e.isSubagent { s.helpers += e.cost }
            out[e.session] = s
        }
        return Array(out.values)
    }

    public static func totals(_ entries: some Sequence<Entry>) -> Totals {
        var t = Totals()
        for e in entries { t.add(e) }
        return t
    }

    /// Entries are sorted by time, so an interval is a contiguous run.
    public static func within(_ entries: [Entry], _ interval: DateInterval) -> ArraySlice<Entry> {
        func first(_ date: Date) -> Int {
            var lo = 0, hi = entries.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if entries[mid].time < date { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }
        return entries[first(interval.start)..<first(interval.end)]
    }

    public static func rank(_ entries: some Sequence<Entry>, by key: (Entry) -> String) -> [Ranked] {
        var groups: [String: (Totals, Set<String>, Date)] = [:]
        for e in entries {
            let k = key(e)
            if k.isEmpty { continue }
            var g = groups[k] ?? (Totals(), [], .distantPast)
            groups[k] = nil
            g.0.add(e)
            g.1.insert(e.session)
            g.2 = max(g.2, e.time)
            groups[k] = g
        }
        return groups.map { Ranked(id: $0.key, totals: $0.value.0, sessions: $0.value.1.count, last: $0.value.2) }
            .sorted { ($0.totals.cost, $0.totals.messages, $1.id) > ($1.totals.cost, $1.totals.messages, $0.id) }
    }

    public static func unit(for interval: DateInterval) -> Calendar.Component {
        let days = interval.duration / 86400
        if days <= 2 { return .hour }
        if days <= 125 { return .day }
        return days <= 800 ? .weekOfYear : .month
    }

    /// The start of every hour, day, week or month in an interval.
    public static func steps(of interval: DateInterval, unit: Calendar.Component, calendar: Calendar = .current) -> [Date] {
        var out: [Date] = [], d = calendar.dateInterval(of: unit, for: interval.start)?.start ?? interval.start
        while d < interval.end { out.append(d); d = calendar.date(byAdding: unit, value: 1, to: d)! }
        return out
    }

    public static func buckets(_ entries: some Sequence<Entry>, unit: Calendar.Component, calendar: Calendar = .current,
                               key: (Entry) -> String) -> [Slice] {
        var out: [Date: [String: Totals]] = [:]
        var current: DateInterval?
        for e in entries {
            if current == nil || !(current!.start..<current!.end).contains(e.time) { current = calendar.dateInterval(of: unit, for: e.time) }
            out[current!.start, default: [:]][key(e), default: Totals()].add(e)
        }
        return out.flatMap { date, keys in keys.map { Slice(bucket: date, key: $0.key, totals: $0.value) } }
            .sorted { ($0.bucket, $0.key) < ($1.bucket, $1.key) }
    }

    /// Everything in each step of a period, or everything up to and including it when `running`.
    public static func columns(_ entries: some Sequence<Entry>, of interval: DateInterval, unit: Calendar.Component, running: Bool = false,
                               calendar: Calendar = .current) -> [Totals] {
        let found = Dictionary(uniqueKeysWithValues: buckets(entries, unit: unit, calendar: calendar) { _ in "" }.map { ($0.bucket, $0.totals) })
        var sum = Totals()
        return steps(of: interval, unit: unit, calendar: calendar).map {
            let one = found[$0] ?? Totals()
            sum.add(one)
            return running ? sum : one
        }
    }

    /// [weekday 0–6, Sunday first][hour 0–23]
    public static func rhythm(_ entries: some Sequence<Entry>, calendar: Calendar = .current) -> [[Totals]] {
        var grid = Array(repeating: Array(repeating: Totals(), count: 24), count: 7)
        for e in entries {
            let c = calendar.dateComponents([.weekday, .hour], from: e.time)
            grid[c.weekday! - 1][c.hour!].add(e)
        }
        return grid
    }

    public static func daily(_ entries: some Sequence<Entry>, calendar: Calendar = .current) -> [Date: Totals] {
        var out: [Date: Totals] = [:]
        for s in buckets(entries, unit: .day, calendar: calendar, key: { _ in "all" }) { out[s.bucket] = s.totals }
        return out
    }

    /// How this moment compares with your own habits, whatever period is on screen.
    public struct Pace: Sendable {
        public var today = 0.0
        /// The average spent by this time of day over the last 30 days.
        public var usual = 0.0
        public var month = 0.0
        /// Where the month ends up if the rest of it costs the same per day as the last 30 days.
        public var monthEnd = 0.0
        public init() {}
    }

    public static func pace(_ entries: [Entry], now: Date = .now, calendar: Calendar = .current) -> Pace {
        var p = Pace()
        let today = calendar.startOfDay(for: now), clock = now.timeIntervalSince(today)
        func cost(_ from: Date, _ to: Date) -> Double {
            from < to ? within(entries, DateInterval(start: from, end: to)).reduce(0) { $0 + $1.cost } : 0
        }
        p.today = cost(today, now)
        guard let first = entries.first.map({ calendar.startOfDay(for: $0.time) }) else { return p }
        // With less than 30 days on record, average over the days there are.
        let count = min(30, calendar.dateComponents([.day], from: first, to: today).day ?? 0)
        let month = calendar.dateInterval(of: .month, for: now)!
        p.month = cost(month.start, now)
        p.monthEnd = p.month
        guard count > 0 else { return p }
        for back in 1...count {
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            p.usual += cost(day, day.addingTimeInterval(clock)) / Double(count)
        }
        let daily = cost(calendar.date(byAdding: .day, value: -count, to: today)!, today) / Double(count)
        let left = calendar.dateComponents([.day], from: today, to: month.end).day ?? 1
        // Today counts for what is left of it.
        p.monthEnd += max(0, daily - p.today) + daily * Double(left - 1)
        return p
    }

    /// Runs of consecutive days with at least one prompt.
    public static func streaks(_ days: [Date: Totals], now: Date = .now, calendar: Calendar = .current) -> (current: Int, longest: Int) {
        let active = Set(days.filter { $0.value.turns > 0 }.keys)
        func length(endingAt day: Date) -> Int {
            var n = 0, d = day
            while active.contains(d) { n += 1; d = calendar.date(byAdding: .day, value: -1, to: d)! }
            return n
        }
        let today = calendar.startOfDay(for: now), yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let longest = active.filter { !active.contains(calendar.date(byAdding: .day, value: 1, to: $0)!) }.map(length).max() ?? 0
        return (max(length(endingAt: today), length(endingAt: yesterday)), longest)
    }
}

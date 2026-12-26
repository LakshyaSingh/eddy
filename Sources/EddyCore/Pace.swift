import Foundation

/// When to ask which agent for its limits, so they are current without asking for nothing: soon after an agent was used, right
/// after a reset, and now and then for what was used elsewhere. Works on the clock on the wall, so time asleep counts.
public struct Pace: Sendable {
    /// Lets a reply finish and be counted.
    static let settle = 10.0
    /// Never more often than this for one agent, however busy it is.
    static let least = 60.0
    /// Agents tell the new period a moment after it begins.
    static let late = 20.0

    /// How often to look for use that leaves no trace on this Mac, such as on a phone.
    public var round = 900.0
    private var changed: [Agent: Date] = [:], asked: [Agent: Date] = [:], again: [Agent: Date] = [:], resets: [Agent: [Date]] = [:]
    /// Agents that gave limits, or will once they are used. For the others a change means nothing.
    private var useful: Set<Agent> = []
    private var lastRound = Date.distantPast

    public init(_ board: LimitBoard = LimitBoard()) { learn(board) }

    /// An agent's files changed.
    public mutating func used(_ agent: Agent, now: Date = .now) { if useful.contains(agent), changed[agent] == nil { changed[agent] = now } }

    /// Who to ask now, and from then on they count as asked.
    public mutating func take(now: Date = .now) -> Set<Agent> {
        // The clock was set back.
        if lastRound > now { lastRound = .distantPast }
        for (a, t) in asked where t > now { asked[a] = nil }
        var who = Set(Agent.allCases.filter { a in time(a).map { $0 <= now } ?? false })
        if lastRound + round <= now { who = Set(Agent.allCases); lastRound = now }
        for a in who { changed[a] = nil; again[a] = nil; asked[a] = now }
        return who
    }

    /// What came of it. An agent that did not answer, as right after waking up without a network, is asked once more.
    public mutating func learn(_ board: LimitBoard, asked who: Set<Agent> = [], retry: Bool = true) {
        useful = Set(board.readings.filter { $0.state == .ok || $0.state == .never }.map(\.agent))
        for r in board.readings {
            resets[r.agent] = r.limits.compactMap(\.resets)
            if retry, who.contains(r.agent), r.state == .ok, let t = asked[r.agent], r.asOf < t { again[r.agent] = t + Self.least }
        }
    }

    public func next(now: Date = .now) -> Date { max(now, min(Agent.allCases.compactMap(time).min() ?? .distantFuture, lastRound + round, now + round)) }

    private func time(_ a: Agent) -> Date? {
        let last = asked[a] ?? .distantPast
        let reset = (resets[a] ?? []).map { $0 + Self.late }.filter { $0 > last }.min()
        return [changed[a].map { max($0 + Self.settle, last + Self.least) }, again[a], reset].compactMap { $0 }.min()
    }
}

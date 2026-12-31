import Foundation

/// One thing you typed in a session, and what the agent did until you typed the next.
public struct SessionTurn: Identifiable, Sendable {
    public let prompt: Prompt
    public let kind: PromptGroup.Kind
    public var cost = 0.0
    public var requests = 0
    /// How long the agent was at it. See `SessionStory.pause`.
    public var work: TimeInterval = 0
    /// Its place among the sizes in `SessionStory.carried`.
    public var span = 0..<0
    public var id: String { prompt.id }
}

/// A session, message by message.
public struct SessionStory: Sendable {
    public private(set) var turns: [SessionTurn] = []
    /// What ran before the first message on record, such as a slash command.
    public private(set) var before = 0.0
    /// The context of each request, first to last. Subagents have their own and are left out.
    public private(set) var carried: [Double] = []
    /// The places in `carried` of the first request after the agent put a summary in place of the older part.
    public private(set) var summarized: [Int] = []
    public var work: TimeInterval { turns.reduce(0) { $0 + $1.work } }

    /// The logs do not say when an agent waits for you, so a longer silence than this does not count as work.
    static let pause: TimeInterval = 900

    public init() {}

    /// - Parameters: all sorted by time, and from this session only.
    public init(prompts: [Prompt], entries: [Entry], summaries: [Date] = []) {
        turns = prompts.map { SessionTurn(prompt: $0, kind: Habits.kind(of: $0.text)) }
        var waiting = summaries[...]
        var at = -1, last = Date.distantPast
        func begin(until time: Date) {
            while at + 1 < turns.count, turns[at + 1].prompt.time <= time {
                at += 1
                turns[at].span = carried.count..<carried.count
                last = turns[at].prompt.time
            }
        }
        for e in entries where !e.model.isEmpty {
            begin(until: e.time)
            let counts = !e.isSubagent && e.tokens.prompt > 0
            if counts {
                let done = waiting.prefix { $0 <= e.time }.count
                waiting = waiting.dropFirst(done)
                if done > 0, !carried.isEmpty { summarized.append(carried.count) }
                carried.append(Double(e.tokens.prompt))
            }
            guard at >= 0 else { before += e.cost; continue }
            turns[at].cost += e.cost
            turns[at].requests += 1
            if counts { turns[at].span = turns[at].span.lowerBound..<carried.count }
            let gap = last.distance(to: e.time)
            if gap <= Self.pause { turns[at].work += gap }
            last = e.time
        }
        begin(until: .distantFuture)
    }
}

extension Session {
    /// A small script that opens this session again in a terminal, and leaves the terminal open afterwards.
    public var script: String? {
        guard let resume else { return nil }
        // Through your own shell with your own settings, because that is where the agents' commands are found.
        let quoted = resume.replacingOccurrences(of: "'", with: "'\\''")
        return """
        #!/bin/zsh
        rm -f -- "$0"
        clear
        shell="${SHELL:-/bin/zsh}"
        "$shell" -ilc '\(quoted)'
        exec "$shell" -il

        """
    }
}

import Foundation

/// One allowance of a plan, such as Claude's 5 hours.
public struct Limit: Codable, Hashable, Identifiable, Sendable {
    public var name: String
    /// 0 to 1.
    public var used: Double
    public var resets: Date?
    /// How long the allowance has to last, where the agent says so.
    public var minutes: Double?
    public var id: String { name }
    public init(name: String, used: Double, resets: Date?, minutes: Double? = nil) { self.name = name; self.used = min(1, max(0, used)); self.resets = resets; self.minutes = minutes }

    /// Past its reset the allowance is full again, until the agent reports otherwise.
    public func at(_ now: Date) -> Limit {
        guard let resets, resets <= now else { return self }
        return Limit(name: name, used: 0, resets: nil)
    }

    static func name(minutes: Double) -> String {
        switch minutes {
        case 300: "5-hour"
        case 1440: "Daily"
        case 10080: "Weekly"
        case 40320...44640: "Monthly"
        case ..<1440: "\(Int((minutes / 60).rounded(.up)))-hour"
        default: "\(Int((minutes / 1440).rounded()))-day"
        }
    }
}

/// What one agent last said about its plan.
public struct LimitReading: Codable, Hashable, Identifiable, Sendable {
    public enum State: String, Codable, Sendable { case ok, missing, signedOut, never, unavailable }
    public var agent: Agent
    public var state: State
    public var plan: String?
    public var limits: [Limit]
    /// When the agent said so.
    public var asOf: Date
    /// Free resets the agent has given you and you have not used, and when the first of them runs out.
    public var gifts: Int?
    public var giftEnds: Date?
    public var id: Agent { agent }
    public init(agent: Agent, state: State, plan: String? = nil, limits: [Limit] = [], asOf: Date = .now) {
        self.agent = agent; self.state = state; self.plan = plan; self.limits = limits; self.asOf = asOf
    }
}

/// The limits of every agent, kept in one file that the app, the background check and the widget share.
public struct LimitBoard: Codable, Hashable, Sendable {
    public var readings: [LimitReading] = []
    public init(readings: [LimitReading] = []) { self.readings = readings }

    /// The limit with the least room left.
    public func tightest(at now: Date = .now) -> (agent: Agent, limit: Limit)? {
        readings.flatMap { r in r.limits.map { (agent: r.agent, limit: $0.at(now)) } }.max { $0.limit.used < $1.limit.used }
    }

    /// Limits that were nearly used up and are still to reset: the ones worth hearing about.
    public func waiting(from share: Double = 0.9, now: Date = .now) -> [(agent: Agent, limit: Limit)] {
        readings.flatMap { r in r.limits.filter { $0.used >= share && ($0.resets ?? now) > now }.map { (agent: r.agent, limit: $0) } }
    }

    /// The home folder is passed in because the widget runs in a sandbox with a home of its own.
    public static func file(home: String = NSHomeDirectory()) -> URL {
        URL(filePath: home).appending(path: "Library/Application Support/Eddy/limits.json")
    }
    public static func load(home: String = NSHomeDirectory()) -> LimitBoard {
        (try? JSONDecoder().decode(LimitBoard.self, from: Data(contentsOf: file(home: home)))) ?? LimitBoard()
    }
    public func save(home: String = NSHomeDirectory()) throws {
        let url = Self.file(home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }

    /// Agents you left out of the widget and the menu bar. In a file of its own, so a check that saves the limits cannot undo it.
    private static func hiddenFile(_ home: String) -> URL { file(home: home).deletingLastPathComponent().appending(path: "hidden-agents.json") }
    public static func hidden(home: String = NSHomeDirectory()) -> Set<Agent> {
        let names = (try? JSONDecoder().decode([String].self, from: Data(contentsOf: hiddenFile(home)))) ?? []
        let all = Set(names.compactMap(Agent.init(rawValue:)))
        // With nothing left to show, the choice makes no sense.
        return all.count < Agent.allCases.count ? all : []
    }
    public static func hide(_ agents: Set<Agent>, home: String = NSHomeDirectory()) throws {
        let url = hiddenFile(home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(agents.map(\.rawValue).sorted()).write(to: url, options: .atomic)
    }
    public func without(_ agents: Set<Agent>) -> LimitBoard { LimitBoard(readings: readings.filter { !agents.contains($0.agent) }) }

    /// Whether a widget would look the same. Agents give reset times that differ by moments, and when they said so is not shown.
    public func looks(like other: LimitBoard) -> Bool {
        readings.count == other.readings.count && zip(readings, other.readings).allSatisfy { a, b in
            a.agent == b.agent && a.state == b.state && a.limits.count == b.limits.count && zip(a.limits, b.limits).allSatisfy { x, y in
                x.name == y.name && Int((x.used * 100).rounded()) == Int((y.used * 100).rounded())
                    && ((x.resets == nil && y.resets == nil) || abs((x.resets ?? .distantPast).timeIntervalSince(y.resets ?? .distantFuture)) < 60)
            }
        }
    }

    /// Asks every agent, or only some and keeps what the others said before. None of this sends a prompt or uses up any of the plan.
    /// Claude is not asked: its limits belong to Claude plans, and Eddy uses Claude through API billing only.
    public static func read(home: String = NSHomeDirectory(), only: Set<Agent> = Set(Agent.allCases), previous: LimitBoard = LimitBoard()) async -> LimitBoard {
        async let codex = only.contains(.codex) ? LimitReader.codex(home: home) : LimitReading(agent: .codex, state: .unavailable)
        async let grok = only.contains(.grok) ? LimitReader.grok(home: home) : LimitReading(agent: .grok, state: .unavailable)
        return LimitBoard(readings: [LimitReading(agent: .claude, state: .unavailable)] + (await [codex, grok]).map { new in
            if !only.contains(new.agent), let old = previous.readings.first(where: { $0.agent == new.agent }) { return old }
            // A failed check says nothing new, so the last answer stands with its own date.
            if new.state == .unavailable, let old = previous.readings.first(where: { $0.agent == new.agent && $0.state == .ok }) { return old }
            return new
        })
    }
}

enum LimitReader {
    // MARK: Codex

    /// Codex's own app asks this way, so the answer includes what you used elsewhere, such as in ChatGPT. No prompt is sent.
    static func codex(home: String) async -> LimitReading {
        let ask = [#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"eddy","title":"Eddy","version":"1"}}}"#, #"{"method":"initialized"}"#, #"{"id":2,"method":"account/rateLimits/read"}"#]
        if let path = Assistant.codex.find(home: home),
           let r = try? await Command.run(path, ["app-server"], input: ask.joined(separator: "\n") + "\n", until: "\"id\":2", home: home, limit: 20),
           let found = codexLive(r.out) { return found }
        return await codexLogs(home: home)
    }

    static func codexLive(_ out: String) -> LimitReading? {
        for line in out.split(separator: "\n") {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], number(d["id"]) == 2,
                  let result = d["result"] as? [String: Any], let rates = result["rateLimits"] as? [String: Any] else { continue }
            let limits = ["primary", "secondary"].compactMap { key -> Limit? in
                guard let w = rates[key] as? [String: Any], let used = number(w["usedPercent"]), let minutes = number(w["windowDurationMins"]) else { return nil }
                return Limit(name: Limit.name(minutes: minutes), used: used / 100, resets: date(w["resetsAt"]), minutes: minutes)
            }
            guard !limits.isEmpty else { return nil }
            var r = LimitReading(agent: .codex, state: .ok, plan: (rates["planType"] as? String)?.capitalized, limits: limits)
            if let free = result["rateLimitResetCredits"] as? [String: Any], let n = number(free["availableCount"]), n > 0 {
                r.gifts = Int(n)
                r.giftEnds = (free["credits"] as? [[String: Any]] ?? []).filter { $0["status"] as? String == "available" }.compactMap { date($0["expiresAt"]) }.min()
            }
            return r
        }
        return nil
    }

    /// Without an answer from Codex itself: it writes its limits into the session file after every reply.
    static func codexLogs(home: String) async -> LimitReading {
        let root = URL(filePath: home).appending(path: ".codex/sessions")
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return LimitReading(agent: .codex, state: .missing)
        }
        let files = walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        // The newest answer is near the end of one of the last files.
        let found = files.prefix(8).compactMap { url, _ -> LimitReading? in
            guard let handle = try? FileHandle(forReadingFrom: url), let end = try? handle.seekToEnd() else { return nil }
            defer { try? handle.close() }
            try? handle.seek(toOffset: end > 1 << 20 ? end - 1 << 20 : 0)
            guard let data = try? handle.readToEnd() else { return nil }
            return codex(String(decoding: data, as: UTF8.self))
        }
        return found.max { $0.asOf < $1.asOf } ?? LimitReading(agent: .codex, state: .never)
    }

    static func codex(_ log: String) -> LimitReading? {
        for line in log.split(separator: "\n").reversed() where line.contains("\"rate_limits\"") {
            guard let d = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let time = parseTime(d["timestamp"] as? String),
                  let payload = d["payload"] as? [String: Any], let rates = payload["rate_limits"] as? [String: Any] else { continue }
            let limits = ["primary", "secondary"].compactMap { key -> Limit? in
                guard let w = rates[key] as? [String: Any], let used = number(w["used_percent"]), let minutes = number(w["window_minutes"]) else { return nil }
                return Limit(name: Limit.name(minutes: minutes), used: used / 100, resets: date(w["resets_at"]), minutes: minutes)
            }
            if limits.isEmpty { continue }
            return LimitReading(agent: .codex, state: .ok, plan: (rates["plan_type"] as? String)?.capitalized, limits: limits, asOf: Date(timeIntervalSince1970: time))
        }
        return nil
    }

    // MARK: Grok Build

    static func grok(home: String) async -> LimitReading {
        guard let path = Assistant.grok.find(home: home) else { return LimitReading(agent: .grok, state: .missing) }
        guard let r = try? await Command.run(path, ["usage", "--json"], home: home, limit: 30) else { return LimitReading(agent: .grok, state: .unavailable) }
        if let found = grok(r.out) { return found }
        let said = (r.out + r.error).lowercased()
        return LimitReading(agent: .grok, state: ["not logged in", "not authenticated", "sign in", "log in", "login"].contains(where: said.contains) ? .signedOut : .unavailable)
    }

    static func grok(_ out: String) -> LimitReading? {
        guard let json = PromptText.json(in: out), let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              d["status"] as? String == "ok", let used = number(d["usedPercent"]) else { return nil }
        return LimitReading(agent: .grok, state: .ok, plan: d["plan"] as? String,
                            limits: [Limit(name: (d["period"] as? String ?? "plan").capitalized, used: used / 100, resets: date(d["resetsAt"]))])
    }

    // MARK: Values

    private static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
    private static func date(_ v: Any?) -> Date? {
        if let s = v as? String { return parseTime(s).map { Date(timeIntervalSince1970: $0) } }
        return number(v).map { Date(timeIntervalSince1970: $0) }
    }
}

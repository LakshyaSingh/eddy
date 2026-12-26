import Foundation

public enum Agent: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, codex, grok
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .grok: "Grok Build"
        }
    }
}

public struct Tokens: Codable, Hashable, Sendable {
    /// Input that was neither read from nor written to the prompt cache.
    public var input = 0
    /// Includes reasoning tokens.
    public var output = 0
    public var cacheRead = 0
    /// Short-lived cache writes (5 minutes on Claude, 30 minutes on OpenAI).
    public var cacheWrite = 0
    /// Long-lived cache writes (1 hour on Claude).
    public var cacheWriteLong = 0

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0, cacheWriteLong: Int = 0) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.cacheWriteLong = cacheWriteLong
    }

    public var prompt: Int { input + cacheRead + cacheWrite + cacheWriteLong }
    public var total: Int { prompt + output }

    public static func += (a: inout Tokens, b: Tokens) {
        a.input += b.input
        a.output += b.output
        a.cacheRead += b.cacheRead
        a.cacheWrite += b.cacheWrite
        a.cacheWriteLong += b.cacheWriteLong
    }

    /// Streaming can log one response several times with growing counts, so the largest wins.
    mutating func formMax(_ b: Tokens) {
        input = max(input, b.input)
        output = max(output, b.output)
        cacheRead = max(cacheRead, b.cacheRead)
        cacheWrite = max(cacheWrite, b.cacheWrite)
        cacheWriteLong = max(cacheWriteLong, b.cacheWriteLong)
    }
}

/// One thing that happened in a log: a prompt you sent, a reply, or a metered model request.
struct RawEntry: Codable {
    enum Kind: UInt8, Codable { case prompt, reply, request, meteredReply }
    var id: String
    var time: Double
    var kind: Kind
    var model = ""
    var tokens = Tokens()
    var searches = 0
    /// Fast mode or data-residency surcharge on the list price.
    var multiplier = 1.0
    var cwd: String?
    /// Set only when a file covers several sessions (Grok's daemon log).
    var session: String?
    /// How hard the model was told to think. Nil when the log does not say.
    var effort: String?
}

/// Everything read from one log file. Cached so that unchanged files are never re-read.
struct FileRecord: Codable {
    var agent: Agent
    var path: String
    var size = 0
    var modified = 0.0
    var created = 0.0
    /// Bytes consumed so far. Logs are append-only, so reading resumes here.
    var offset = 0
    var session = ""
    var title: String?
    var firstPrompt: String?
    var cwd: String?
    var isSubagent = false
    var isImport = false
    var entries: [RawEntry] = []

    // Added later, so optional: records of logs an agent has since deleted lack them and must stay readable.
    /// The version of the readers that made this record. A log still on disk is read again when they learn something new.
    var reader: Int?
    static let currentReader = 6
    /// Several files can describe one Grok session. The highest rank that has token counts speaks for it.
    var rank: Int?
    /// The session this one was forked from, and when. What came before is a copy.
    var forkOf: String?
    var forkedAt: Double?
    var start: StartLoad?
    /// When each skill ("skill:name") and connector ("server:name") was last used here.
    var lastUse: [String: Double]?
}

/// What an agent loaded before the first reply of a session.
struct StartLoad: Codable {
    /// The request that carried it. Empty until there is one, and when the session did not start fresh.
    var id = ""
    var time = 0.0
    /// Tokens, as metered.
    var total = 0
    var parts: [Part] = []
    var typed = 0
    var closed = false
    /// What connectors that go by an id are called.
    var names: [String: String]?
    /// The exact request is on record, not only what went into it.
    var shaped: Bool?

    struct Part: Codable, Hashable {
        enum Kind: String, Codable { case system, tool, connector, skill, agents, instructions }
        var kind: Kind
        var name: String
        var chars: Int
    }
}

/// One thing an agent loads at the start of every session.
public struct StartPart: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case system, tool, connector, skill, agents, instructions, typed, rest }
    public let kind: Kind
    public let name: String
    /// Worked out from the length of the text, so close but not exact.
    public let tokens: Int
    /// Nil when it was never used in the logs on record.
    public let lastUsed: Date?
    public var id: String { kind.rawValue + name }
}

/// The first request of a session that started fresh.
public struct SessionStart: Identifiable, Sendable {
    public let id: String
    public let time: Date
    public let agent: Agent
    public let session: String
    public let project: String
    public let model: String
    /// Tokens in the first request, as metered.
    public let tokens: Int
    /// Empty when the log does not say.
    public let parts: [StartPart]
    /// Without what you typed, as far as the log tells it apart.
    public var loaded: Int { tokens - (parts.first { $0.kind == .typed }?.tokens ?? 0) }
}

public struct Session: Identifiable, Hashable, Sendable {
    public let id: String
    public let agent: Agent
    public let title: String
    public let project: String
    /// Where it runs, to go back to it.
    public var folder: String?
    /// Its log. Agents delete old ones.
    public var log = ""

    init(id: String, agent: Agent, title: String, project: String, folder: String? = nil, log: String = "") {
        self.id = id; self.agent = agent; self.title = title; self.project = project; self.folder = folder; self.log = log
    }

    /// The command that opens this session again, or nil when its agent has none.
    public var resume: String? {
        let own = String(id.dropFirst(agent.rawValue.count))
        guard !own.isEmpty, own.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }) else { return nil }
        let command: String
        switch agent {
        case .claude: command = "claude --resume \(own)"
        case .codex:
            if log.contains("/archived_sessions/") { return nil }
            command = "codex resume \(own)"
        case .grok:
            // Sessions of the older background service cannot be opened from the command line.
            if log.contains("/agent-host-daemon/") { return nil }
            command = "grok --resume \(own)"
        }
        guard let folder else { return command }
        return "cd '\(folder.replacingOccurrences(of: "'", with: "'\\''"))' && \(command)"
    }
}

/// A log entry resolved to a project and priced.
public struct Entry: Sendable {
    public let time: Date
    public let agent: Agent
    public let session: String
    public let project: String
    /// Empty for prompts.
    public let model: String
    public let tokens: Tokens
    public let cost: Double
    /// What this request would have cost with no prompt cache.
    public let uncachedCost: Double
    public let turns: Int
    public let messages: Int
    public let isSubagent: Bool
    /// How hard the model was told to think: "high", "medium" and so on. Empty when the log does not say.
    public var effort = ""
}

public struct SourceStatus: Identifiable, Sendable {
    public let agent: Agent
    public let folder: String
    public let files: Int
    public let sessions: Int
    public let skippedImports: Int
    public let earliest: Date?
    public let latest: Date?
    public let note: String?
    public var id: Agent { agent }
}

public struct Library: Sendable {
    public var entries: [Entry] = []
    public var sessions: [String: Session] = [:]
    public var sources: [SourceStatus] = []
    /// Where each project lives, the folder used most first.
    public var folders: [String: [String]] = [:]
    /// Models that appear in the logs but have no known price. Their cost counts as zero.
    public var unpriced: [String] = []
    /// The prices the entries were costed with.
    public var pricing = Pricing()
    public var scanned = Date.distantPast
    /// What sessions loaded before the first reply, oldest first.
    public var starts: [SessionStart] = []
    /// When each agent last used a skill ("claude skill:name") or a tool server ("codex server:name"), as far as its logs tell.
    public var lastUse: [String: Date] = [:]
    public init() {}
}

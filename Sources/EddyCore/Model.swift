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
}

public struct Session: Identifiable, Hashable, Sendable {
    public let id: String
    public let agent: Agent
    public let title: String
    public let project: String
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
    public init() {}
}

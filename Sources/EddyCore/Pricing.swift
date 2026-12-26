import Foundation

/// USD per million tokens.
public struct Rate: Codable, Hashable, Sendable {
    public struct Tier: Codable, Hashable, Sendable {
        public var input, output, cacheRead, cacheWrite, cacheWriteLong: Double

        public init(input: Double, output: Double, cacheRead: Double, cacheWrite: Double, cacheWriteLong: Double) {
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
            self.cacheWriteLong = cacheWriteLong
        }

        var all: [Double] { [input, output, cacheRead, cacheWrite, cacheWriteLong] }
    }
    public var base: Tier
    /// Prices for a whole request whose prompt is at or over `longFrom` tokens.
    public var long: Tier?
    public var longFrom: Int?

    public init(base: Tier) { self.base = base }

    func isClose(to other: Rate) -> Bool {
        func same(_ a: Tier?, _ b: Tier?) -> Bool {
            guard let a, let b else { return a == nil && b == nil }
            return zip(a.all, b.all).allSatisfy { abs($0 - $1) < 1e-6 }
        }
        return same(base, other.base) && same(long, other.long)
    }

    init(_ input: Double, _ output: Double, read: Double, write: Double? = nil, writeLong: Double? = nil,
         long: Tier? = nil, from: Int? = nil) {
        base = Tier(input: input, output: output, cacheRead: read, cacheWrite: write ?? input, cacheWriteLong: writeLong ?? write ?? input)
        self.long = long
        longFrom = from
    }

    static func claude(_ input: Double, _ output: Double, read: Double) -> Rate {
        Rate(input, output, read: read, write: input * 1.25, writeLong: input * 2)
    }

    /// OpenAI doubles input prices and charges 1.5x for output on prompts over 272K tokens.
    static func openAI(_ input: Double, _ output: Double, read: Double, writes: Bool = true) -> Rate {
        let write = writes ? input * 1.25 : input, writeLong = writes ? input * 2.5 : input
        return Rate(input, output, read: read, write: write, writeLong: writeLong,
                    long: Tier(input: input * 2, output: output * 1.5, cacheRead: read * 2, cacheWrite: write * 2, cacheWriteLong: writeLong * 2),
                    from: 272_001)
    }

    static func xAI(_ input: Double, _ output: Double, read: Double, longFactor: Double = 2) -> Rate {
        Rate(input, output, read: read,
             long: Tier(input: input * longFactor, output: output * longFactor, cacheRead: read * longFactor,
                        cacheWrite: input * longFactor, cacheWriteLong: input * longFactor), from: 200_000)
    }

    public func cost(_ t: Tokens) -> Double {
        let r = tier(t)
        return (Double(t.input) * r.input + Double(t.output) * r.output + Double(t.cacheRead) * r.cacheRead
            + Double(t.cacheWrite) * r.cacheWrite + Double(t.cacheWriteLong) * r.cacheWriteLong) / 1_000_000
    }

    public func uncachedCost(_ t: Tokens) -> Double {
        let r = tier(t)
        return (Double(t.prompt) * r.input + Double(t.output) * r.output) / 1_000_000
    }

    private func tier(_ t: Tokens) -> Tier {
        if let long, let longFrom, t.prompt >= longFrom { return long }
        return base
    }
}

public struct Pricing: Sendable {
    /// The day the bundled prices were read from each provider's pricing page.
    public static let checked = "December 25, 2026"
    public static let pages: [(name: String, url: String)] = [
        ("Anthropic", "https://platform.claude.com/docs/en/about-claude/pricing"),
        ("OpenAI", "https://developers.openai.com/api/docs/pricing"),
        ("xAI", "https://docs.x.ai/developers/pricing"),
        ("Google", "https://ai.google.dev/gemini-api/docs/pricing"),
    ]
    static let webSearch = 0.01

    public static let bundled: [String: Rate] = [
        "claude-fable-5-2": .claude(8, 40, read: 0.20),
        "claude-fable-5-1": .claude(10, 50, read: 0.25),
        "claude-fable-5": .claude(10, 50, read: 1),
        "claude-opus-5-6": .claude(4, 20, read: 0.20),
        "claude-opus-5-5": .claude(4, 20, read: 0.20),
        "claude-opus-5": .claude(5, 25, read: 0.50),
        "claude-opus-4-8": .claude(5, 25, read: 0.50),
        "claude-opus-4-7": .claude(5, 25, read: 0.50),
        "claude-opus-4-6": .claude(5, 25, read: 0.50),
        "claude-opus-4-5": .claude(5, 25, read: 0.50),
        "claude-opus-4-1": .claude(15, 75, read: 1.50),
        "claude-opus-4": .claude(15, 75, read: 1.50),
        "claude-sonnet-5-6": .claude(2, 10, read: 0.10),
        "claude-sonnet-5-5": .claude(2, 10, read: 0.10),
        "claude-sonnet-5": .claude(2, 10, read: 0.20),
        "claude-sonnet-4-6": .claude(3, 15, read: 0.30),
        "claude-sonnet-4-5": .claude(3, 15, read: 0.30),
        "claude-sonnet-4": .claude(3, 15, read: 0.30),
        "claude-haiku-5-5": Rate(0.10, 0.50, read: 0.01, write: 0.125, writeLong: 0.20,
                                 long: .init(input: 0.50, output: 2.50, cacheRead: 0.05, cacheWrite: 0.625, cacheWriteLong: 1), from: 100_001),
        "claude-haiku-4-5": .claude(1, 5, read: 0.10),

        "gpt-6.3-astra": .openAI(8, 40, read: 0.40),
        "gpt-6.2-astra": .openAI(8, 40, read: 0.40),
        "gpt-6-astra": .openAI(10, 50, read: 1),
        "gpt-6.2-sol": .openAI(2, 10, read: 0.10),
        "gpt-6.1-sol": .openAI(2, 10, read: 0.10),
        "gpt-6-sol": .openAI(2, 10, read: 0.20),
        "gpt-6.1-terra": .openAI(1, 5, read: 0.05),
        "gpt-6-luna": .openAI(0.10, 0.50, read: 0.01),
        "gpt-5.6-sol": .openAI(5, 30, read: 0.50),
        "gpt-5.6-terra": .openAI(2, 12, read: 0.20),
        "gpt-5.6-luna": .openAI(0.20, 1.20, read: 0.02),
        "gpt-5.5": .openAI(5, 30, read: 0.50, writes: false),
        "gpt-5.4": .openAI(2.5, 15, read: 0.25, writes: false),
        "gpt-5.4-mini": Rate(0.75, 4.5, read: 0.075),
        "gpt-5.4-nano": Rate(0.20, 1.25, read: 0.02),

        "grok-4.7": .xAI(2, 6, read: 0.50),
        "grok-4.7-fast": .xAI(4, 12, read: 1, longFactor: 1.5),
        "grok-4.6": .xAI(2, 6, read: 0.50),
        "grok-4.5": .xAI(2, 6, read: 0.30),
        "grok-4.3": .xAI(1.25, 2.5, read: 0.20),
        "composer-2.5": Rate(0.5, 2.5, read: 0.20),
        "composer-2.5-fast": Rate(3, 15, read: 0.50),

        "gemini-4-carbon": Rate(4, 20, read: 0.20),
        "gemini-4-neon": Rate(3, 15, read: 0.15),
        "gemini-4-hydrogen": Rate(1.5, 7.5, read: 0.075),
    ]

    /// Where a model's price came from.
    public enum Origin: Sendable { case builtIn, list, yours }

    public private(set) var rates = bundled
    public private(set) var listed: Set<String> = []
    public private(set) var yours: Set<String> = []
    /// When the downloaded list was fetched, if there is one.
    public private(set) var fetched: Date?

    public init() {}

    /// Built-in prices, then the downloaded list, then any the user has set. Later ones win.
    public init(folder: URL?) {
        guard let folder else { return }
        if let feed = PriceFeed.load(from: folder) { apply(feed) }
        for (model, value) in Self.overrides(in: folder) {
            guard let v = value as? [String: Any], let input = number(v["input"]), let output = number(v["output"]) else { continue }
            rates[model] = Rate(input, output, read: number(v["cacheRead"]) ?? input, write: number(v["cacheWrite"]),
                                writeLong: number(v["cacheWriteLong"]))
            yours.insert(model)
        }
    }

    public mutating func apply(_ feed: PriceFeed) {
        rates.merge(feed.rates) { $1 }
        listed = Set(feed.rates.keys)
        fetched = feed.fetched
    }

    public func origin(_ model: String) -> Origin { yours.contains(model) ? .yours : listed.contains(model) ? .list : .builtIn }

    static func overridesFile(in folder: URL) -> URL { folder.appending(path: "prices.json") }

    private static func overrides(in folder: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: overridesFile(in: folder)) else { return [:] }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Sets the user's own price for a model, or removes it when `tier` is nil. Other entries in the file are kept.
    public static func setOverride(_ model: String, _ tier: Rate.Tier?, in folder: URL) throws {
        let file = overridesFile(in: folder)
        // Never write over a file that exists but cannot be read, such as one with a typo in it.
        if FileManager.default.fileExists(atPath: file.path),
           (try? JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]) == nil {
            throw CocoaError(.fileReadCorruptFile)
        }
        var all = overrides(in: folder)
        all[model] = tier.map {
            ["input": $0.input, "output": $0.output, "cacheRead": $0.cacheRead, "cacheWrite": $0.cacheWrite, "cacheWriteLong": $0.cacheWriteLong]
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]).write(to: file, options: .atomic)
    }

    /// Reduces the names agents log to the ones providers price:
    /// `claude-opus-5-5-medium`, `claude-haiku-4-5-20251001` and `gpt-6.3-astra-high` lose their suffixes.
    public static func canonical(_ raw: String) -> String {
        var s = raw.lowercased()
        if let slash = s.lastIndex(of: "/") { s = String(s[s.index(after: slash)...]) }
        if let bracket = s.firstIndex(of: "[") { s = String(s[..<bracket]) }
        let fast = s.hasSuffix("-fast")
        if fast { s.removeLast(5) }
        var changed = true
        while changed {
            changed = false
            for suffix in ["-xhigh", "-high", "-medium", "-low", "-max", "-none", "-thinking", "-latest"] where s.hasSuffix(suffix) {
                s.removeLast(suffix.count)
                changed = true
            }
            if let r = s.range(of: #"-20\d{6}$"#, options: .regularExpression) { s.removeSubrange(r); changed = true }
        }
        return fast ? s + "-fast" : s
    }

    /// How hard a model was told to think, where its logged name says so, as in `gpt-6.3-astra-high`.
    static func effort(in raw: String) -> String? {
        let name = raw.lowercased()
        let bare = name.hasSuffix("-fast") ? String(name.dropLast(5)) : name
        return ["xhigh", "high", "medium", "low", "max"].first { bare.hasSuffix("-" + $0) }
    }

    /// What a faster or slower queue costs against the list price. OpenAI's own rates, as listed on models.dev.
    static func speed(_ tier: String?, _ model: String) -> Double {
        switch tier {
        case "fast", "priority": model.hasPrefix("gpt-5.5") ? 2.5 : 2
        case "ultrafast": 6
        case "flex": 0.5
        default: 1
        }
    }

    /// The company behind a model.
    public enum Maker: String, CaseIterable, Sendable { case anthropic = "Claude", openAI = "OpenAI", google = "Gemini", xAI = "Grok", cursor = "Composer", other = "" }

    public static func maker(_ model: String) -> Maker {
        switch model.prefix(while: { $0.isLetter }) {
        case "claude": .anthropic
        case "gpt", "o", "codex", "chatgpt": .openAI
        case "gemini", "gemma": .google
        case "grok": .xAI
        case "composer", "cursor": .cursor
        default: .other
        }
    }

    /// Models that belong together and share a color: Opus, Sonnet and so on for Claude, the whole company for the others.
    /// Cursor is part of Grok Build now, so its models count as Grok.
    public static func family(_ model: String) -> String {
        switch maker(model) {
        case .anthropic: ["Opus", "Sonnet", "Haiku", "Fable", "Mythos"].first { model.contains($0.lowercased()) } ?? "Claude"
        case .cursor: Maker.xAI.rawValue
        case let other: other.rawValue
        }
    }

    /// `claude-opus-5-5` becomes `Opus 5.5`.
    public static func displayName(_ model: String) -> String {
        var parts = model.split(separator: "-").map(String.init)
        guard let family = parts.first else { return "Unknown" }
        if family == "claude" {
            parts.removeFirst()
            guard let name = parts.first else { return "Claude" }
            let version = parts.dropFirst().prefix { Int($0) != nil }
            let rest = parts.dropFirst(1 + version.count).map(\.capitalized)
            return ([name.capitalized, version.joined(separator: ".")] + rest).filter { !$0.isEmpty }.joined(separator: " ")
        }
        if family == "gpt", parts.count > 1 {
            return (["GPT-" + parts[1]] + parts.dropFirst(2).map(\.capitalized)).joined(separator: " ")
        }
        return parts.map(\.capitalized).joined(separator: " ")
    }
}

func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }
func int(_ v: Any?) -> Int { (v as? NSNumber)?.intValue ?? 0 }

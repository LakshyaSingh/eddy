import CryptoKit
import Foundation
import Testing
@testable import EddyCore

@Test func zstdDecodesCompressedBlocks() throws {
    let packed = Data(base64Encoded: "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")!
    let plain = try Zstd.decompress(packed)
    let hash = SHA256.hash(data: plain).map { String(format: "%02x", $0) }.joined()
    #expect(hash == "d57f3c8f025667a1c1968986459a333c6c1ad73c948301bdd20eff47743fecb0")
    #expect(throws: (any Error).self) { try Zstd.decompress(packed.prefix(packed.count / 2)) }
}

/// Checks the decoder against the real tool on this Mac's Codex sessions, where both exist.
@Test func zstdMatchesReferenceTool() throws {
    let tool = "/opt/homebrew/bin/zstd"
    let root = URL(filePath: NSHomeDirectory()).appending(path: ".codex/sessions")
    guard FileManager.default.isExecutableFile(atPath: tool),
          let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
    for case let url as URL in walker where url.pathExtension == "zst" {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(filePath: tool)
        p.arguments = ["-dc", url.path]
        p.standardOutput = pipe
        try p.run()
        let expected = pipe.fileHandleForReading.readDataToEndOfFile()
        #expect(try Zstd.decompress(Data(contentsOf: url)) == expected, "\(url.lastPathComponent)")
    }
}

@Test func modelNames() {
    #expect(Pricing.canonical("claude-opus-5-5-medium") == "claude-opus-5-5")
    #expect(Pricing.canonical("claude-haiku-4-5-20251001") == "claude-haiku-4-5")
    #expect(Pricing.canonical("claude-fable-5-1-thinking-high") == "claude-fable-5-1")
    #expect(Pricing.canonical("grok-4.7-high-fast") == "grok-4.7-fast")
    #expect(Pricing.canonical("claude-opus-5-6[1m]") == "claude-opus-5-6")
    #expect(Pricing.displayName("claude-opus-5-5") == "Opus 5.5")
    #expect(Pricing.displayName("gpt-6.3-astra") == "GPT-6.3 Astra")
}

@Test func pricesMatchClaudeCodesOwnTotal() {
    // Token counts and cost from a real Claude Code `cost-state` row.
    let t = Tokens(input: 6306, output: 158_519, cacheRead: 24_559_292, cacheWriteLong: 263_994)
    #expect(abs(Pricing.bundled["claude-opus-5-5"]!.cost(t) - 10.2194144) < 1e-6)
}

@Test func longContextPrices() {
    let sol = Pricing.bundled["gpt-6.2-sol"]!
    #expect(abs(sol.cost(Tokens(input: 272_000)) - 0.544) < 1e-9)
    #expect(abs(sol.cost(Tokens(input: 300_000)) - 1.2) < 1e-9)
}

@Test func projectGrouping() {
    let base = "/Users/me/Documents/Code/"
    let starts = ["Atlas", "Web", "Notes", "Radio", "Garden", "Work/ops"].map { base + $0 } + ["/Users/me"]
    let visited = [base + "Atlas/website/assets", base + "Atlas/Sources", base + "Web/node_modules/next/dist"]
    let map = ProjectMap(starts: starts, visited: visited, home: "/Users/me")
    #expect(map.project(for: base + "Atlas/website/assets") == "Atlas")
    #expect(map.project(for: base + "Web/node_modules/next/dist") == "Web")
    #expect(map.project(for: base + "Work/ops") == "ops")
    #expect(map.project(for: "/private/tmp/x") == "Scratch")
    #expect(map.isVague("/Users/me"))
    #expect(!map.isVague(base + "Atlas"))
}

@Test func claudeRowsAreDeduplicatedAcrossForks() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let folder = home.appending(path: ".claude/projects/p")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    func reply(_ id: String, _ out: Int) -> String {
        #"{"type":"assistant","timestamp":"2026-12-01T10:00:00.000Z","cwd":"\#(home.path)/Demo","message":{"id":"\#(id)","model":"claude-opus-5-5","content":[],"usage":{"input_tokens":1,"output_tokens":\#(out),"cache_read_input_tokens":0,"cache_creation_input_tokens":0}}}"#
    }
    let prompt = #"{"type":"user","uuid":"u1","timestamp":"2026-12-01T09:59:00.000Z","origin":{"kind":"human"},"message":{"content":"Hi"}}"#
    let result = #"{"type":"user","uuid":"u2","timestamp":"2026-12-01T10:01:00.000Z","message":{"content":[{"type":"tool_result","content":"x"}]}}"#
    let lines = [prompt, reply("m1", 5), reply("m1", 40), result].joined(separator: "\n") + "\n"
    try lines.write(to: folder.appending(path: "a.jsonl"), atomically: true, encoding: .utf8)
    try (lines + reply("m2", 7) + "\n").write(to: folder.appending(path: "b.jsonl"), atomically: true, encoding: .utf8)

    let scanner = LogScanner(home: home.path, support: nil)
    var t = Analytics.totals(await scanner.scan().entries)
    #expect(t.turns == 1)
    #expect(t.messages == 3)
    #expect(t.tokens.output == 47)

    // Appended rows are picked up without counting the earlier ones again.
    let handle = try FileHandle(forWritingTo: folder.appending(path: "b.jsonl"))
    try handle.seekToEnd()
    try handle.write(contentsOf: Data((reply("m3", 3) + "\n").utf8))
    try handle.close()
    t = Analytics.totals(await scanner.scan().entries)
    #expect(t.messages == 4)
    #expect(t.tokens.output == 50)
}

@Test func grokTimestamps() {
    let t = GrokReader.stamp("<timestamp>Saturday, Dec 12, 2026, 1:42 PM (UTC-8)</timestamp>")
    #expect(t == parseTime("2026-12-12T21:42:00.000Z"))
}

@Test func intervals() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let now = Date(timeIntervalSince1970: parseTime("2026-12-25T08:48:00.000Z")!)
    let week = Span.week.interval(earliest: nil, now: now, calendar: calendar)
    #expect(calendar.dateComponents([.day], from: week.start, to: week.end).day == 7)
    #expect(week.end > now)
}

@Test func priceFeed() throws {
    var models = (0..<20).map { "\"gpt-test-\($0)\": {\"cost\": {\"input\": 1, \"output\": 5}}" }
    models.append("\"gpt-6.2-sol\": {\"cost\": {\"input\": 3, \"output\": 12, \"cache_read\": 0.1, \"cache_write\": 3.75, \"tiers\": [{\"input\": 6, \"output\": 18, \"cache_read\": 0.2, \"cache_write\": 7.5, \"tier\": {\"type\": \"context\", \"size\": 272000}}]}}")
    let json = "{\"openai\": {\"models\": {\(models.joined(separator: ","))}}, \"reseller\": {\"models\": {\"claude-opus-5-6\": {\"cost\": {\"input\": 99, \"output\": 99}}}}}"
    let feed = try PriceFeed(json: Data(json.utf8))
    #expect(feed.rates["claude-opus-5-6"] == nil)
    let sol = try #require(feed.rates["gpt-6.2-sol"])
    #expect(sol.base.cacheWriteLong == 7.5)
    #expect(abs(sol.cost(Tokens(input: 272_000)) - 0.816) < 1e-9)
    #expect(abs(sol.cost(Tokens(input: 272_001)) - 1.632006) < 1e-9)
    #expect(throws: PriceFeed.Failure.self) { try PriceFeed(json: Data("{\"openai\": {}}".utf8)) }
}

@Test func priceOrder() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let sol = Rate(base: .init(input: 7, output: 8, cacheRead: 1, cacheWrite: 2, cacheWriteLong: 3))
    var feed = try PriceFeed(json: Data("{\"openai\": {\"models\": {\((0..<20).map { "\"m\($0)\": {\"cost\": {\"input\": 1, \"output\": 5}}" }.joined(separator: ","))}}}".utf8))
    feed.rates = ["gpt-6.2-sol": sol, "gpt-6-sol": sol]
    try feed.save(to: folder)
    try Pricing.setOverride("gpt-6-sol", .init(input: 9, output: 9, cacheRead: 9, cacheWrite: 9, cacheWriteLong: 9), in: folder)
    let p = Pricing(folder: folder)
    #expect(p.rates["gpt-6.2-sol"]?.base.input == 7 && p.origin("gpt-6.2-sol") == .list)
    #expect(p.rates["gpt-6-sol"]?.base.input == 9 && p.origin("gpt-6-sol") == .yours)
    #expect(p.origin("composer-2.5") == .builtIn)
    #expect(PriceChange.between(Pricing(), p, models: ["gpt-6-sol", "composer-2.5"]).map(\.model) == ["gpt-6-sol"])
    try Pricing.setOverride("gpt-6-sol", nil, in: folder)
    #expect(Pricing(folder: folder).rates["gpt-6-sol"]?.base.input == 7)
    // A file with a typo is left alone rather than replaced.
    let file = folder.appending(path: "prices.json")
    try Data("{ oops".utf8).write(to: file)
    #expect(throws: (any Error).self) { try Pricing.setOverride("gpt-6-sol", nil, in: folder) }
    #expect(try String(contentsOf: file, encoding: .utf8) == "{ oops")
}

@Test func pace() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    // Noon on December 21, which leaves this day and ten more.
    let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 12))!
    func entry(_ daysBack: Int, _ hour: Int, _ cost: Double) -> Entry {
        let day = calendar.date(byAdding: .day, value: -daysBack, to: calendar.startOfDay(for: now))!
        return Entry(time: calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)!, agent: .claude, session: "s", project: "p", model: "m",
                     tokens: Tokens(), cost: cost, uncachedCost: cost, turns: 0, messages: 1, isSubagent: false)
    }
    // Ten earlier days at $2 in the morning and $4 in the evening, then $1 this morning.
    let entries = (1...10).reversed().flatMap { [entry($0, 9, 2), entry($0, 20, 4)] } + [entry(0, 9, 1)]
    let p = Analytics.pace(entries, now: now, calendar: calendar)
    #expect(abs(p.today - 1) < 1e-9 && abs(p.usual - 2) < 1e-9)
    #expect(abs(p.month - 61) < 1e-9)
    // The rest of today brings it to the usual $6, and ten full days follow.
    #expect(abs(p.monthEnd - (61 + 5 + 60)) < 1e-9)
    let empty = Analytics.pace([], now: now, calendar: calendar)
    #expect(empty.month == 0 && empty.monthEnd == 0)
}

@Test func makers() {
    #expect(Pricing.maker("claude-opus-5-6") == .anthropic && Pricing.maker("gpt-6.3-astra") == .openAI && Pricing.maker("o3-mini") == .openAI)
    #expect(Pricing.maker("gemini-4-neon") == .google && Pricing.maker("grok-4.7-fast") == .xAI && Pricing.maker("composer-2.5-fast") == .cursor)
    #expect(Pricing.maker("llama-5") == .other && Pricing.maker("") == .other)
}

@Test func columnsAddUpToThePeriod() {
    let calendar = Calendar.current, start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 2))!
    func entry(_ day: Int, _ cost: Double) -> Entry {
        let time = calendar.date(byAdding: .day, value: day, to: start)!.addingTimeInterval(3600 * 9)
        return Entry(time: time, agent: .claude, session: "s", project: "p", model: "m", tokens: Tokens(output: 10), cost: cost, uncachedCost: cost, turns: 1, messages: 2, isSubagent: false)
    }
    let week = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 4, to: start)!)
    let entries = [entry(0, 1), entry(0, 2), entry(2, 4)]
    let each = Analytics.columns(entries, of: week, unit: .day), total = Analytics.columns(entries, of: week, unit: .day, running: true)
    // A day without use still has its column.
    #expect(each.map(\.cost) == [3, 0, 4, 0] && each.map(\.turns) == [2, 0, 1, 0])
    #expect(total.map(\.cost) == [3, 3, 7, 7] && total.last?.messages == 6 && total.last?.tokens.total == 30 && total.last?.requests == 3)
}

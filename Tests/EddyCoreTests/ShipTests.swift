import Foundation
import Testing
@testable import EddyCore

/// A home folder that goes away with the test.
private final class Home {
    let url = URL(filePath: "/private" + FileManager.default.temporaryDirectory.path).appending(path: UUID().uuidString)
    func write(_ path: String, _ text: String) throws {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
    }
    func scan(support: URL? = nil) async -> Library { await LogScanner(home: url.path, support: support).scan() }
    deinit { try? FileManager.default.removeItem(at: url) }
}

// MARK: Grok Build

private func grokUsage(_ turns: [(id: String, end: String, input: Int, output: Int, calls: Int)]) -> String {
    let rows = turns.map { #"{"turnId":"\#($0.id)","endedAt":"\#($0.end)","primaryModelId":"grok-4.7-build","inputTokens":\#($0.input),"outputTokens":\#($0.output),"cachedReadTokens":600,"cacheCreationTokens":300,"modelCalls":\#($0.calls)}"# }
    return #"{"session":{"primaryModelId":"grok-4.7"},"turns":[\#(rows.joined(separator: ","))]}"#
}
private func update(_ kind: String, _ rest: String, at ms: Int) -> String {
    #"{"timestamp":1797000000,"params":{"update":{"sessionUpdate":"\#(kind)",\#(rest)},"_meta":{"agentTimestampMs":\#(ms)}}}"#
}

@Test func grokReadsItsNewerFolders() async throws {
    let home = Home()
    // The same session in all four places counts once, from the service's own record.
    let id = "019f0000-0000-7000-8000-00000000000a", dir = ".grok/sessions/%2FUsers%2Fme%2FAtlas/\(id)"
    try home.write(".grok/agent-host/sessions/\(id)/usage.json", grokUsage([("t1", "2026-12-13T15:46:47.093193+02:00", 3000, 301, 3), ("t2", "2026-12-13T14:00:00Z", 1000, 10, 1)]))
    try home.write(".grok/agent-host/sessions/\(id)/meta.json", #"{"title":"Fix the map","workspacePaths":["\#(home.url.path)/Code/Atlas"],"createdAtMs":1797000000000}"#)
    try home.write("\(dir)/usage.json", grokUsage([("t1", "2026-12-13T13:46:47Z", 3000, 301, 3)]))
    try home.write("\(dir)/summary.json", #"{"info":{"cwd":"\#(home.url.path)/Code/Atlas"},"generated_title":"Fix the map"}"#)
    try home.write("\(dir)/updates.jsonl", [
        update("user_message_chunk", #""content":{"type":"text","text":"Fix it"},"_meta":{"promptIndex":0,"modelId":"grok-4.7"}"#, at: 1_797_000_000_000),
        update("turn_completed", #""prompt_id":"p1","usage":{"inputTokens":3000,"outputTokens":301,"cachedReadTokens":600,"modelCalls":3}"#, at: 1_797_000_100_000),
    ].joined(separator: "\n") + "\n")
    try home.write(".grok/logs/unified.jsonl", #"{"ts":"2026-12-13T13:46:40Z","sid":"\#(id)","msg":"shell.turn.inference_done","ctx":{"prompt_tokens":3000,"cached_prompt_tokens":600,"completion_tokens":301}}"# + "\n")
    let library = await home.scan(), t = Analytics.totals(library.entries)
    #expect(t.turns == 2 && t.requests == 4)
    #expect(t.tokens == Tokens(input: 2200, output: 311, cacheRead: 1200, cacheWrite: 600))
    #expect(Set(library.entries.map(\.model)) == ["", "grok-4.7"] && library.unpriced.isEmpty)
    #expect(abs((library.entries.first?.time ?? .now).timeIntervalSince(ISO8601DateFormatter().date(from: "2026-12-13T13:46:47Z")!) - 0.093) < 0.001)
    let s = try #require(library.sessions["grok" + id])
    #expect(s.title == "Fix the map")
    #expect(s.project == "Atlas")
    #expect(s.resume == "cd '\(home.url.path)/Code/Atlas' && grok --resume \(id)")
}

@Test func grokReadsConversationsAndItsLog() async throws {
    let home = Home(), folder = ".grok/sessions/%2FUsers%2Fme%2FAtlas"
    func talk(_ turns: [String], usage: Bool = true) -> String {
        turns.enumerated().flatMap { i, id in
            [update("user_message_chunk", #""content":{"type":"text","text":"Do "},"_meta":{"promptIndex":\#(i),"modelId":"grok-4.7"}"#, at: 1_797_000_000_000 + i * 100_000),
             update("user_message_chunk", #""content":{"type":"text","text":"this"},"_meta":{"promptIndex":\#(i)}"#, at: 1_797_000_000_001 + i * 100_000),
             update("agent_message_chunk", #""content":{"type":"text","text":"ok"}"#, at: 1_797_000_010_000 + i * 100_000)]
             // Reported twice, and the last one stands.
             + (usage ? [50, 100].map { update("turn_completed", #""prompt_id":"\#(id)","usage":{"inputTokens":1000,"outputTokens":\#($0),"modelCalls":1}"#, at: 1_797_000_050_000 + i * 100_000) } : [])
        }.joined(separator: "\n") + "\n"
    }
    try home.write("\(folder)/main/updates.jsonl", talk(["a", "b"]))
    try home.write("\(folder)/main/summary.json", #"{"info":{"cwd":"/Users/me/Atlas"},"created_at":"2026-12-10T00:00:00Z"}"#)
    // A fork repeats the first two turns under other ids, then has one of its own.
    try home.write("\(folder)/fork/updates.jsonl", talk(["x", "y", "z"]))
    try home.write("\(folder)/fork/summary.json", #"{"parent_session_id":"main","forked_at":"\#(Date(timeIntervalSince1970: 1_797_000_160).ISO8601Format())","created_at":"2026-12-11T00:00:00Z"}"#)
    // What a helper used is already in the turn that started it.
    try home.write("\(folder)/helper/updates.jsonl", talk(["h"]))
    try home.write("\(folder)/helper/summary.json", #"{"session_kind":"subagent"}"#)
    // An older session with nothing but rows in the log.
    try home.write("\(folder)/old/updates.jsonl", talk(["o"], usage: false))
    try home.write(".grok/logs/unified.jsonl", [
        #"{"sid":"old","msg":"model changed","ctx":{"model":"grok-4.6-build"}}"#,
        #"{"ts":"2026-12-13T13:46:40Z","sid":"old","msg":"shell.turn.inference_done","ctx":{"prompt_tokens":500,"cached_prompt_tokens":100,"completion_tokens":7}}"#,
        #"{"ts":"2026-12-13T13:46:41Z","sid":"main","msg":"shell.turn.inference_done","ctx":{"prompt_tokens":1000,"completion_tokens":100}}"#,
    ].joined(separator: "\n") + "\n")
    let entries = await home.scan().entries
    func total(_ id: String) -> Totals { Analytics.totals(entries.filter { $0.session == "grok" + id }) }
    #expect(total("main").tokens == Tokens(input: 2000, output: 200) && total("main").turns == 2)
    #expect(total("fork").tokens == Tokens(input: 1000, output: 100) && total("fork").turns == 1)
    #expect(total("helper").tokens.total == 0 && total("helper").turns == 0)
    #expect(total("old").tokens == Tokens(input: 400, output: 7, cacheRead: 100) && total("old").turns == 1)
    #expect(entries.first { $0.session == "grokold" && !$0.model.isEmpty }?.model == "grok-4.6")
}

// MARK: Codex

private func codex(_ time: String, _ type: String, _ payload: String) -> String { #"{"timestamp":"\#(time)","type":"\#(type)","payload":{\#(payload)}}"# }
private func count(_ time: String, _ total: Int) -> String {
    codex(time, "event_msg", #""type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":0}}"#)
}

@Test func codexSkipsWhatAForkCopied() async throws {
    let home = Home(), folder = ".codex/sessions/2026/12/01"
    let context = codex("2026-12-01T10:00:00Z", "turn_context", #""model":"gpt-6.2-sol","cwd":"/Users/me/Atlas","effort":"high""#)
    try home.write("\(folder)/a.jsonl", [codex("2026-12-01T10:00:00Z", "session_meta", #""id":"parent","timestamp":"2026-12-01T10:00:00Z","cwd":"/Users/me/Atlas""#), context,
        count("2026-12-01T10:01:00Z", 5000), count("2026-12-01T10:02:00Z", 9000)].joined(separator: "\n") + "\n")
    // The copy keeps some old times, writes others in a burst, and brings the parent's own first row along.
    try home.write("\(folder)/b.jsonl", [codex("2026-12-01T12:00:00Z", "session_meta", #""id":"child","forked_from_id":"parent","timestamp":"2026-12-01T12:00:00Z","cwd":"/Users/me/Atlas""#),
        codex("2026-12-01T12:00:00Z", "session_meta", #""id":"parent","cwd":"/Users/me/Atlas""#), context,
        count("2026-12-01T10:01:00Z", 5000), count("2026-12-01T12:00:00.400Z", 9000), count("2026-12-01T12:00:09Z", 10_500)].joined(separator: "\n") + "\n")
    let entries = await home.scan().entries
    #expect(Analytics.totals(entries).tokens.input == 10_500)
    #expect(entries.filter { $0.session == "codexchild" }.map(\.tokens.input) == [1500])
    #expect(Set(entries.map(\.effort)) == ["high"])
}

@Test func codexSpeedsHaveTheirOwnPrices() async throws {
    let home = Home()
    func record(_ id: String) -> String { codex("2026-12-01T10:01:00Z", "token_usage_record", #""response_id":"\#(id)","usage":{"input_tokens":100000,"output_tokens":0}"#) }
    func settings(_ tier: String?) -> String { codex("2026-12-01T10:00:30Z", "event_msg", #""type":"thread_settings_applied","thread_settings":{"model":"gpt-6.2-sol"\#(tier.map { #","service_tier":"\#($0)""# } ?? "")}"#) }
    try home.write(".codex/sessions/a.jsonl", [codex("2026-12-01T10:00:00Z", "session_meta", #""id":"s""#), codex("2026-12-01T10:00:00Z", "turn_context", #""model":"gpt-6.2-sol""#),
        record("plain"), settings("priority"), record("fast"), settings("flex"), record("flex"), settings(nil), record("back")].joined(separator: "\n") + "\n")
    let costs = await home.scan().entries.map(\.cost).sorted()
    for (is_, want) in zip(costs, [0.1, 0.2, 0.2, 0.4]) { #expect(abs(is_ - want) < 1e-9) }
    #expect(costs.count == 4)
    #expect(Pricing.speed("fast", "gpt-5.5") == 2.5)
}

// MARK: Claude Code

private func reply(_ id: String, _ prompt: Int, session: String = "s", effort: String? = nil, tool: String = "") -> String {
    #"{"type":"assistant","timestamp":"2026-12-01T10:00:00.000Z","sessionId":"\#(session)","cwd":"/Users/me/Atlas",\#(effort.map { #""effort":"\#($0)","# } ?? "")"message":{"id":"\#(id)","model":"claude-opus-5-6","content":[\#(tool)],"usage":{"input_tokens":\#(prompt),"output_tokens":1}}}"#
}

@Test func claudeStartsAndEfforts() async throws {
    let home = Home(), words = String(repeating: "x", count: 2800)
    let rows = [
        #"{"type":"attachment","attachment":{"type":"skill_listing","names":["ship","paint:paint"],"content":"- ship: \#(words)\nmore\n- paint:paint: \#(words)"}}"#,
        #"{"type":"attachment","attachment":{"type":"mcp_instructions_delta","addedNames":["ab12-cd"],"addedBlocks":["This connector is named \"Paint\", really. \#(words)"]}}"#,
        #"{"type":"api-request-shape","shape":{"system":[{"type":"text","text":"\#(words)"}],"tools":[{"name":"Read","description":"\#(words)"},{"name":"mcp__ab12-cd__make","description":"\#(words)"},{"name":"Later","description":"\#(words)","defer_loading":true}]}}"#,
        // A small request on the side does not count as the start.
        reply("title", 200), reply("m1", 20_000, effort: "high", tool: #"{"type":"tool_use","name":"Skill","input":{"skill":"ship"}}"#), reply("m2", 30_000, effort: "medium"),
    ]
    try home.write(".claude/projects/p/s.jsonl", rows.joined(separator: "\n") + "\n")
    // A session that goes on from another, and a fork with its rows, did not start fresh.
    try home.write(".claude/projects/p/t.jsonl", #"{"type":"user","isCompactSummary":true,"message":{"content":"So far"}}"# + "\n" + reply("m3", 50_000, session: "t") + "\n")
    try home.write(".claude/projects/p/u.jsonl", reply("m1", 20_000) + "\n")
    let library = await home.scan()
    #expect(library.starts.map(\.tokens) == [20_000])
    let parts = try #require(library.starts.first?.parts)
    #expect(parts.reduce(0) { $0 + $1.tokens } == 20_000)
    #expect(parts.first { $0.name == "ship" }?.lastUsed != nil && parts.first { $0.name == "paint:paint" }?.lastUsed == nil)
    let connector = try #require(parts.first { $0.kind == .connector })
    #expect(connector.name == "Paint" && (2000...2100).contains(connector.tokens))
    #expect(!parts.contains { $0.name == "Later" })
    #expect(library.entries.map(\.effort).sorted() == ["", "", "high", "medium"])
}

@Test func newReadersKeepWhatOldOnesSaw() async throws {
    let home = Home(), support = home.url.appending(path: "support"), log = home.url.appending(path: ".claude/projects/p/s.jsonl")
    try home.write(".claude/projects/p/s.jsonl", reply("kept", 10, effort: "high") + "\n")
    try home.write(".claude/projects/p/gone.jsonl", reply("gone", 10) + "\n")
    let first = LogScanner(home: home.url.path, support: support)
    _ = await first.scan()
    await first.flush()
    // The cache as a version of Eddy without the newer fields left it.
    let file = support.appending(path: "cache.plist")
    var cache = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any])
    cache["files"] = try #require(cache["files"] as? [String: [String: Any]]).mapValues { r in
        var r = r
        for k in ["reader", "start", "lastUse"] { r[k] = nil }
        r["entries"] = (r["entries"] as? [[String: Any]])?.map { $0.filter { $0.key != "effort" } }
        return r
    }
    try PropertyListSerialization.data(fromPropertyList: cache, format: .binary, options: 0).write(to: file)
    try FileManager.default.removeItem(at: home.url.appending(path: ".claude/projects/p/gone.jsonl"))
    let entries = await home.scan(support: support).entries
    #expect(entries.count == 2 && entries.map(\.effort).sorted() == ["", "high"])
    #expect(FileManager.default.fileExists(atPath: log.path))
}

@Test func resumeCommands() {
    func s(_ a: Agent, _ id: String, _ folder: String?, _ log: String = "") -> String? { Session(id: a.rawValue + id, agent: a, title: "", project: "", folder: folder, log: log).resume }
    #expect(s(.claude, "ab-1", "/Users/me/It's here") == #"cd '/Users/me/It'\''s here' && claude --resume ab-1"#)
    #expect(s(.codex, "ab-1", nil) == "codex resume ab-1")
    #expect(s(.codex, "ab-1", nil, "/x/.codex/archived_sessions/a.jsonl") == nil)
    #expect(s(.grok, "ab-1", nil, "/x/.grok/agent-host-daemon/projects/a.jsonl") == nil)
    // Nothing from a log ever becomes part of a command.
    #expect(s(.claude, "a; rm -rf ~", nil) == nil)
}

// MARK: Forecast and comparison

@Test func forecasts() {
    let now = Date(timeIntervalSince1970: 1_798_200_000), hour = 3600.0
    func f(_ used: Double, gone: Double, asOf: Double = 0) -> Forecast? {
        Forecast(Limit(name: "5-hour", used: used, resets: now.addingTimeInterval((5 - gone) * hour)), asOf: now.addingTimeInterval(-asOf * hour), now: now)
    }
    #expect(f(0.4, gone: 1)?.outcome == .runsOut(now.addingTimeInterval(1.5 * hour)))
    #expect(f(0.2, gone: 2)?.outcome == .lasts(0.5))
    #expect(f(0.2, gone: 2)?.even == 0.4)
    #expect(f(0.01, gone: 0.1)?.outcome == .early)
    #expect(f(1, gone: 2)?.outcome == .out)
    // An old reading is judged by when it was taken, and never runs out in the past.
    #expect(f(0.9, gone: 4, asOf: 3)?.outcome == .runsOut(now))
    #expect(Forecast(Limit(name: "5-hour", used: 0, resets: nil), asOf: now, now: now) == nil)
    let month = Forecast(Limit(name: "Monthly", used: 0.5, resets: now.addingTimeInterval(10 * 86400), minutes: 43200), asOf: now, now: now)
    #expect(month?.outcome == .lasts(0.75) && abs((month?.perDay ?? 0) - 0.05) < 1e-9)
}

@Test func comparisonsAddUp() throws {
    let calendar = Calendar.current, start = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_797_000_000))
    func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: start)! }
    func entry(_ n: Int, _ project: String, _ cost: Double, _ tokens: Int, turns: Int = 0) -> Entry {
        Entry(time: day(n).addingTimeInterval(3600), agent: .claude, session: "s", project: project, model: turns > 0 ? "" : "m", tokens: Tokens(input: tokens), cost: cost, uncachedCost: cost, turns: turns, messages: 1, isSubagent: false)
    }
    let entries = [entry(0, "A", 0, 0, turns: 1), entry(0, "A", 10, 1000), entry(1, "B", 4, 400),
                   entry(2, "A", 0, 0, turns: 2), entry(2, "A", 20, 1500), entry(3, "A", 10, 1500), entry(3, "C", 6, 300)]
    let c = Comparison(entries, before: DateInterval(start: day(0), end: day(2)), after: DateInterval(start: day(2), end: day(4)))
    #expect(!c.perDay && c.value(c.before, .cost) == 14 && c.value(c.after, .cost) == 36)
    #expect(abs(c.factors.reduce(0) { $0 + $1.effect } - 22) < 1e-9 && c.factors.count == 4)
    #expect(c.movers(by: \.project).map(\.id) == ["A", "C", "B"] && c.movers(by: \.project).reduce(0) { $0 + $1.change } == 22)
    let uneven = Comparison(entries, before: DateInterval(start: day(0), end: day(1)), after: DateInterval(start: day(2), end: day(4)))
    #expect(uneven.perDay && uneven.value(uneven.after, .cost) == 18)
    #expect(abs(uneven.factors.reduce(0) { $0 + $1.effect } - 8) < 1e-9)
    #expect(Comparison([], before: c.before.interval, after: c.after.interval).factors.isEmpty)
}

@Test func watcherHearsNewUsage() async throws {
    let home = Home()
    try home.write(".claude/projects/p/a.jsonl", "")
    let (heard, tell) = AsyncStream.makeStream(of: Void.self)
    let watcher = LogWatcher(home: home.url.path, delay: 0.1) { tell.yield() }
    try await Task.sleep(for: .milliseconds(300))
    try home.write(".claude/projects/p/b.jsonl", "x")
    let got = await withTaskGroup(of: Bool.self) { g in
        g.addTask { for await _ in heard { return true }; return false }
        g.addTask { try? await Task.sleep(for: .seconds(10)); return false }
        defer { g.cancelAll() }
        return await g.next() ?? false
    }
    #expect(got)
    _ = watcher
}

@Test func panelRemembersWhatWasLeftOut() {
    #expect(PanelPart.hidden("").isEmpty)
    #expect(PanelPart.saved([.updates, .limits]) == "limits,updates")
    #expect(PanelPart.hidden("limits,updates") == [.limits, .updates])
    // A part that an older or newer version does not know is skipped.
    #expect(PanelPart.hidden("limits,gone") == [.limits])
    #expect(PanelPart.hidden(PanelPart.saved(Set(PanelPart.allCases))) == Set(PanelPart.allCases))
}

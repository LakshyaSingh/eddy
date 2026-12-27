import Foundation
import Testing
@testable import EddyCore

private let now = Date(timeIntervalSince1970: 1_798_200_000)

@Test func readsTheLastCodexLimits() throws {
    func line(_ used: Int, _ time: String) -> String { #"{"timestamp":"\#(time)","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":\#(used),"window_minutes":300,"resets_at":1798210000},"secondary":{"used_percent":7,"window_minutes":10080,"resets_at":1798500000},"plan_type":"plus"}}}"# }
    let r = try #require(LimitReader.codex(line(5, "2026-12-24T10:00:00Z") + "\n" + line(91, "2026-12-24T11:00:00Z") + "\n{\"type\":\"other\"}\n"))
    #expect(r.limits.map(\.name) == ["5-hour", "Weekly"] && r.limits[0].used == 0.91 && r.plan == "Plus")
    #expect(r.limits[0].resets == Date(timeIntervalSince1970: 1_798_210_000))
    #expect(LimitReader.codex("{}") == nil)
    #expect(Limit.name(minutes: 43200) == "Monthly" && Limit.name(minutes: 43800) == "Monthly" && Limit.name(minutes: 120) == "2-hour")
}

@Test func readsLiveCodexLimits() throws {
    let out = #"{"id":1,"result":{}}"# + "\n" + #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":79,"windowDurationMins":43200,"resetsAt":1800559519},"secondary":null,"planType":"go"},"rateLimitResetCredits":{"availableCount":1,"credits":[{"status":"available","expiresAt":1798258869}]}}}"#
    let r = try #require(LimitReader.codexLive(out))
    #expect(r.limits == [Limit(name: "Monthly", used: 0.79, resets: Date(timeIntervalSince1970: 1_800_559_519), minutes: 43200)])
    #expect(r.plan == "Go" && r.gifts == 1 && r.giftEnds == Date(timeIntervalSince1970: 1_798_258_869))
    #expect(LimitReader.codexLive(#"{"id":2,"error":{"message":"not signed in"}}"#) == nil)
}

@Test func readsGrokPercentAsPercent() throws {
    let r = try #require(LimitReader.grok(#"{"status":"ok","plan":"Pro","period":"monthly","usedPercent":0.15,"resetsAt":"2027-01-23T09:02:46Z"}"#))
    #expect(r.limits == [Limit(name: "Monthly", used: 0.0015, resets: ISO8601DateFormatter().date(from: "2027-01-23T09:02:46Z"))])
    #expect(LimitReader.grok(#"{"status":"error"}"#) == nil)
}

@Test func onlyNearlyUsedLimitsAreWorthHearingAbout() {
    let board = LimitBoard(readings: [
        LimitReading(agent: .claude, state: .ok, limits: [Limit(name: "5-hour", used: 0.93, resets: now + 60), Limit(name: "Weekly", used: 0.5, resets: now + 60)]),
        LimitReading(agent: .codex, state: .ok, limits: [Limit(name: "5-hour", used: 1, resets: now - 60)]),
    ])
    #expect(board.waiting(now: now).map(\.limit.name) == ["5-hour"] && board.waiting(now: now).first?.agent == .claude)
    // Codex has reset, so what it last said no longer holds.
    #expect(board.tightest(at: now)?.agent == .claude)
    #expect(board.readings[1].limits[0].at(now).used == 0)
}

@Test func agentsCanBeLeftOut() throws {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: home) }
    #expect(LimitBoard.hidden(home: home).isEmpty)
    try LimitBoard.hide([.grok], home: home)
    let board = LimitBoard(readings: [LimitReading(agent: .codex, state: .ok), LimitReading(agent: .grok, state: .ok, limits: [Limit(name: "Weekly", used: 0.9, resets: nil)])])
    // Saving new limits must not bring an agent back.
    try board.save(home: home)
    #expect(LimitBoard.hidden(home: home) == [.grok])
    #expect(board.without([.grok]).readings.map(\.agent) == [.codex] && board.without([.grok]).tightest() == nil)
    // Something always stays in view.
    try LimitBoard.hide(Set(Agent.allCases), home: home)
    #expect(LimitBoard.hidden(home: home).isEmpty)
}

@Test func modelsShareAFamily() {
    #expect(Pricing.family("claude-opus-5-6") == "Opus" && Pricing.family("claude-haiku-5-5") == "Haiku")
    #expect(Pricing.family("grok-4.7") == "Grok" && Pricing.family("composer-2.5-fast") == "Grok" && Pricing.family("gpt-6-luna") == "OpenAI")
}

@Test func sumsUpAYear() throws {
    let cal = Calendar.current
    func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: 14))! }
    func entry(_ t: Date, _ model: String, turns: Int) -> Entry {
        Entry(time: t, agent: .claude, session: "claudea", project: "Site", model: model, tokens: Tokens(output: 10), cost: 1, uncachedCost: 1, turns: turns, messages: 1, isSubagent: false)
    }
    let entries = [entry(day(12, 31, 2025), "claude-haiku-5-5", turns: 1), entry(day(5, 1), "", turns: 1), entry(day(5, 2), "claude-opus-5-6", turns: 2), entry(day(5, 4), "claude-opus-5-5", turns: 0), entry(day(5, 4), "claude-opus-5-5", turns: 0)]
    let said = ["Change the font and the color of the website", "can you make the layout wider?", "Yes, publish", "Yes, publish", "What is the best way to host a website?", "You are a bot"]
    let prompts = said.enumerated().map { Prompt(id: "\($0)", time: day(5, 2), agent: .claude, session: "claudea", text: $1) }
    let y = Yearbook(2026, entries: entries, prompts: prompts, sessions: ["claudea": Session(id: "claudea", agent: .claude, title: "", project: "Site")])
    #expect(y.totals.turns == 3 && y.activeDays == 2 && y.streak == 2 && y.months[4] == 3 && y.peakHour == 14)
    #expect(y.models.first?.value == "claude-opus-5-5" && y.families.first?.share == 1)
    #expect(y.saying?.value == "Yes, publish" && y.saying?.count == 2)
    #expect(y.kinds.first?.value == .websites && y.kinds.first?.share == 1)
    let lens = Dictionary(uniqueKeysWithValues: y.lenses.map { ($0.value, $0.count) })
    #expect(lens[.designer] == 2 && lens[.shipper] == 2 && lens[.explorer] == 1)
    let shown = [day(12, 14), day(12, 15), day(12, 31), day(1, 1, 2027), day(1, 15, 2027), day(1, 16, 2027), day(7, 1, 2027)].map { Yearbook.inSeason($0) }
    #expect(shown == [false, true, true, true, true, false, false])
    #expect(Yearbook.current(day(1, 5, 2027)) == 2026 && Yearbook.current(day(2, 5, 2027)) == 2027)
    #expect(Yearbook(2020, entries: entries, prompts: prompts, sessions: [:]).models.isEmpty)
}

@Test func asksOnlyWhenThereIsSomethingToLearn() {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func board(_ asOf: Date) -> LimitBoard {
        LimitBoard(readings: [LimitReading(agent: .claude, state: .signedOut, asOf: asOf), LimitReading(agent: .codex, state: .ok, limits: [Limit(name: "5-hour", used: 0.5, resets: start + 400)], asOf: asOf),
                              LimitReading(agent: .grok, state: .ok, asOf: asOf)])
    }
    var p = Pace(board(start))
    #expect(p.take(now: start) == Set(Agent.allCases))
    p.learn(board(start + 1), asked: Set(Agent.allCases))
    // Nothing happens: only the reset wakes it before the next round.
    #expect(p.next(now: start + 1) == start + 420)
    // Use is asked about a moment later, but not within a minute of the last time. A signed-out agent is left alone.
    p.used(.grok, now: start + 5); p.used(.claude, now: start + 5)
    #expect(p.take(now: start + 59).isEmpty)
    #expect(p.take(now: start + 60) == [.grok])
    p.used(.grok, now: start + 200); p.used(.grok, now: start + 205)
    #expect(p.next(now: start + 205) == start + 210)
    #expect(p.take(now: start + 210) == [.grok])
    // Right after the reset, once.
    #expect(p.take(now: start + 420) == [.codex])
    #expect(p.take(now: start + 421).isEmpty)
    // After a long sleep everyone, once. Who gave no new answer is asked again a minute later.
    #expect(p.take(now: start + 30_000) == Set(Agent.allCases))
    p.learn(board(start + 421), asked: [.codex])
    #expect(p.next(now: start + 30_001) == start + 30_060)
    #expect(p.take(now: start + 30_060) == [.codex])
    p.learn(board(start + 421), asked: [])
    #expect(p.next(now: start + 30_061) == start + 30_900)
    // The clock was set back.
    #expect(p.take(now: start) == Set(Agent.allCases))
}

@Test func widgetsUpdateOnlyForWhatShows() {
    let t = Date(timeIntervalSince1970: 1_800_000_000)
    func board(_ used: Double, _ reset: Date, _ asOf: Date) -> LimitBoard { LimitBoard(readings: [LimitReading(agent: .codex, state: .ok, limits: [Limit(name: "5-hour", used: used, resets: reset)], asOf: asOf)]) }
    #expect(board(0.501, t, t).looks(like: board(0.504, t + 3, t + 900)))
    #expect(!board(0.50, t, t).looks(like: board(0.52, t, t)))
    #expect(!board(0.50, t, t).looks(like: board(0.50, t + 18_000, t)))
}

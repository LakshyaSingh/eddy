import Foundation
import EddyCore

// Prints per-agent, per-model and per-project totals as JSON, without touching the app's cache.
let start = Date.now
let library = await LogScanner(support: nil).scan()
let seconds = Date.now.timeIntervalSince(start)

// `eddy-check limits` prints what each agent says about its plan, and `eddy-check year` the year so far.
if CommandLine.arguments.dropFirst().first == "limits" {
    for r in await LimitBoard.read().readings { print(r.agent.name, r.state, r.plan ?? "", r.limits.map { "\($0.name) \($0.used) \($0.resets?.description ?? "")" }, r.asOf) }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "start" {
    for s in library.starts.suffix(12) { print(s.time.formatted(.iso8601), s.agent.name, s.tokens, Dictionary(grouping: s.parts, by: \.kind).mapValues { $0.reduce(0) { $0 + $1.tokens } }.map { "\($0.key) \($0.value)" }.sorted()) }
    if let last = library.starts.last(where: { !$0.parts.isEmpty }) { for p in last.parts.prefix(80) { print(p.kind, p.name, p.tokens, p.lastUsed?.formatted(.iso8601) ?? "never") } }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "reach" {
    let texts = await PromptStore().read().prompts.map(\.text), skills = try Shelf.load().skills, began = Date.now
    print(zip(skills.map(\.name), Habits.count(skills.map(\.replaces), in: texts)).map { "\($0) \($1)" }, Date.now.timeIntervalSince(began), "s")
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "icons" {
    for (name, folders) in library.folders.sorted(by: { $0.key < $1.key }) { print(name, "|", folders.lazy.compactMap { IconFinder.find(in: URL(filePath: $0)) }.first?.path ?? IconFinder.app(named: name)?.path ?? "none") }
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "year" {
    let y = Yearbook(Yearbook.current(), entries: library.entries, prompts: await PromptStore().read().prompts, sessions: library.sessions)
    print(y.year, y.since, y.totals.turns, "prompts", y.words, "words", y.sessions, "sessions", y.projects, "projects", y.activeDays, "days", y.streak, "streak", y.biggestDay as Any, y.peakHour, y.months)
    print(y.models.prefix(5).map { "\($0.value) \($0.share)" }, y.families.map { "\($0.value) \($0.share)" })
    print(y.phrases.map { "\($0.value) \($0.count)" }, y.saying.map { "\($0.value) \($0.count)" } ?? "")
    print(y.kinds.map { "\($0.value) \($0.share)" }, y.lenses.map { "\($0.value) \($0.share)" })
    exit(0)
}

// `eddy-check prompts` prints what you repeat, and `eddy-check request` the exact text an analysis would send.
if CommandLine.arguments.count > 1 {
    let began = Date.now
    let store = PromptStore()
    let prompts = await store.read().prompts
    let read = Date.now.timeIntervalSince(began)
    let habits = Habits.find(prompts)
    let found = Date.now.timeIntervalSince(began) - read
    if CommandLine.arguments[1] == "request" {
        print(Analysis(prompts: prompts, habits: habits, library: library, entries: library.entries[...]).text)
    } else {
        print("\(prompts.count) prompts read in \(read) s, grouped in \(found) s, median \(habits.medianWords) words, \(habits.goAheads) go-aheads, \(habits.fixes) fixes")
        for g in habits.groups.prefix(40) where g.count > 1 { print(g.count, g.kind.rawValue, g.text.prefix(100).replacingOccurrences(of: "\n", with: " ")) }
        print(habits.phrases.map { "\($0.text) \($0.count)" }.joined(separator: ", "))
    }
    exit(0)
}

func totals(_ entries: [Entry]) -> [String: Any] {
    var t = Tokens()
    for e in entries { t += e.tokens }
    return ["input": t.input, "output": t.output, "read": t.cacheRead, "write": t.cacheWrite, "writeLong": t.cacheWriteLong,
            "cost": entries.reduce(0) { $0 + $1.cost }, "turns": entries.reduce(0) { $0 + $1.turns },
            "messages": entries.reduce(0) { $0 + $1.messages }, "sessions": Set(entries.map(\.session)).count]
}
let report: [String: Any] = [
    "agents": Dictionary(grouping: library.entries, by: \.agent.rawValue).mapValues(totals),
    "models": Dictionary(grouping: library.entries.filter { !$0.model.isEmpty }, by: { "\($0.agent.rawValue) \($0.model)" }).mapValues(totals),
    "projects": Dictionary(grouping: library.entries, by: \.project).mapValues(totals),
    "sessions": Dictionary(grouping: library.entries, by: \.session).mapValues { e in e.reduce(0) { $0 + $1.cost } },
    "unpriced": library.unpriced,
    "notes": library.sources.compactMap(\.note),
    "seconds": seconds,
]
print(String(decoding: try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))

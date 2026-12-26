import Foundation
import Testing
@testable import EddyCore

private let day = 86400.0

/// A made-up home with settings for all three agents.
private func home() throws -> URL {
    let h = FileManager.default.temporaryDirectory.appending(path: "eddy-tidy-" + UUID().uuidString)
    func put(_ path: String, _ text: String) throws {
        let at = h.appending(path: path)
        try FileManager.default.createDirectory(at: at.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: at)
    }
    try put(".claude/settings.json", """
    {
      "model": "opus",
      "enabledPlugins": { "alpha@shop": true, "beta@shop": true, "off@shop": false },
      "note": "a \\"quoted\\" { brace"
    }

    """)
    try put(".claude.json", #"{"mcpServers": {"files": {"command": "/usr/bin/true", "env": {"KEY": "hush"}}, "web": {"url": "https://mcp.example.com/x?key=hush"}}}"#)
    try put(".claude/plugins/installed_plugins.json", """
    {"plugins": {"alpha@shop": [{"installPath": "\(h.path)/alpha", "installedAt": "2026-01-01T00:00:00.000Z"}],
                 "beta@shop": [{"installPath": "\(h.path)/beta", "installedAt": "2026-01-01T00:00:00.000Z"}]}}
    """)
    try put("alpha/.claude-plugin/plugin.json", #"{"name": "alpha", "description": "Does alpha things."}"#)
    try put("beta/hooks/hooks.json", "{}")
    try put(".claude/skills/draw/SKILL.md", "---\nname: draw\ndescription: Draws things.\n---\nx\n")
    try put(".codex/config.toml", """
    model = "x" # mine

    [plugins."docs@openai"]
    enabled = true

    [mcp_servers.notes] # keep
    command = "npx"
    args = ["-y",
      "[notes]", # with a ] in it
    ]

    [mcp_servers.notes.env]
    enabled = "no"

    """)
    try put(".agents/skills/plan/SKILL.md", "---\nname: plan\ndescription: Plans things.\n---\nx\n")
    try put(".grok/config.toml", """
    [cli]
    theme = "dark"

    [plugins]
    enabled = ["team/1/tools"]

    [mcp_servers.search]
    url = "https://example.com"

    """)
    return h
}

private func library(_ now: Date) -> Library {
    var l = Library()
    let old = now.addingTimeInterval(-200 * day)
    l.entries = [Entry(time: old, agent: .claude, session: "a", project: "p", model: "m", tokens: Tokens(), cost: 0, uncachedCost: 0, turns: 1, messages: 1, isSubagent: false, effort: "")]
    l.starts = [SessionStart(id: "1", time: now, agent: .claude, session: "a", project: "p", model: "m", tokens: 9000, parts: [
        StartPart(kind: .system, name: "", tokens: 5000, lastUsed: nil),
        StartPart(kind: .skill, name: "alpha:one", tokens: 300, lastUsed: nil), StartPart(kind: .skill, name: "alpha:two", tokens: 200, lastUsed: old),
        StartPart(kind: .skill, name: "beta:one", tokens: 100, lastUsed: nil), StartPart(kind: .skill, name: "draw", tokens: 50, lastUsed: nil),
        StartPart(kind: .connector, name: "files", tokens: 400, lastUsed: now.addingTimeInterval(-3 * day)), StartPart(kind: .connector, name: "web", tokens: 700, lastUsed: old)])]
    return l
}

@Test func findsWhatCanBeSwitchedOff() throws {
    let h = try home(), now = Date.now, all = Tidy(home: h.path, support: h.appending(path: "eddy")).all(library(now), now: now)
    func item(_ id: String) -> Loadable? { all.first { $0.id == id } }
    let alpha = try #require(item("claude plugin alpha@shop"))
    #expect(alpha.tokens == 500 && alpha.isIdle && alpha.about == "Does alpha things.")
    // Works through hooks, so nothing shows whether it is used.
    #expect(item("claude plugin beta@shop")?.isIdle == false)
    #expect(item("claude plugin off@shop") == nil)
    // Added just now.
    #expect(item("claude skill draw")?.isNew == true && item("claude skill draw")?.isIdle == false)
    #expect(item("claude server files")?.isIdle == false && item("claude server web")?.isIdle == true)
    #expect(!all.contains { $0.about.contains("hush") })
    #expect(all.filter { $0.agent == .codex }.map(\.name) == ["docs", "plan", "notes"])
    #expect(all.filter { $0.agent == .grok }.map(\.name) == ["tools", "plan", "draw", "search", "files", "web"])
    #expect(all.filter { $0.agent != .claude }.allSatisfy { $0.tokens == nil && !$0.isIdle })
}

@Test func switchesOffAndBackOn() throws {
    let h = try home(), t = Tidy(home: h.path, support: h.appending(path: "eddy")), files = Agent.allCases.map(t.settings)
    let before = try files.map { try String(contentsOf: $0, encoding: .utf8) }, all = t.all(library(.now))
    try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: files[0].path)
    #expect(t.switchOff(all) == [])
    #expect(t.all(library(.now)).isEmpty)
    #expect(t.changes().count == all.count)
    let after = try files.map { try String(contentsOf: $0, encoding: .utf8) }
    #expect(after.contains { $0.contains(#""note": "a \"quoted\" { brace""#) } && after.contains { $0.contains("[mcp_servers.notes] # keep\nenabled = false\n") && $0.contains("enabled = \"no\"") })
    #expect(try FileManager.default.attributesOfItem(atPath: files[0].path)[.posixPermissions] as? Int == 0o640)
    // A copy of each file from before is kept, for this person only.
    let copies = try FileManager.default.contentsOfDirectory(at: h.appending(path: "eddy/settings before"), includingPropertiesForKeys: nil)
    #expect(try Set(copies.map { try String(contentsOf: $0, encoding: .utf8) }) == Set(before))
    #expect(try copies.allSatisfy { try FileManager.default.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int == 0o600 })

    // An edit made since then survives.
    let codex = t.settings(.codex)
    try Data((String(contentsOf: codex, encoding: .utf8) + "\n[later]\nkeep = 1\n").utf8).write(to: codex)
    #expect(t.switchOn(t.changes()) == [])
    #expect(t.changes().isEmpty && t.all(library(.now)).map(\.id) == all.map(\.id))
    #expect(try String(contentsOf: codex, encoding: .utf8) == before[Agent.allCases.firstIndex(of: .codex)!] + "\n[later]\nkeep = 1\n")
    let claude = try JSONSerialization.jsonObject(with: Data(contentsOf: t.settings(.claude))) as? [String: Any]
    #expect(claude?["enabledPlugins"] as? [String: Bool] == ["alpha@shop": true, "beta@shop": true, "off@shop": false])
}

@Test func oneChangeAtATimeComesBackAlone() throws {
    let h = try home(), t = Tidy(home: h.path, support: h.appending(path: "eddy")), all = t.all(library(.now))
    for i in all { #expect(t.switchOff([i]) == []) }
    let changes = t.changes()
    #expect(changes.count == all.count)
    for (n, c) in changes.shuffled().enumerated() {
        #expect(t.switchOn([c]) == [])
        #expect(t.changes().count == all.count - n - 1)
        #expect(t.all(library(.now)).contains { $0.key == c.key && $0.agent == c.agent })
    }
}

@Test func leavesAloneWhatItCannotRead() throws {
    let h = try home(), t = Tidy(home: h.path, support: h.appending(path: "eddy")), all = t.all(library(.now))
    let odd: [(Agent, String)] = [(.claude, "{ \"enabledPlugins\": { // a comment\n } }"), (.codex, "plugins = \"\"\"\nnever closed"), (.grok, "skills.disabled = [\"a\"]\nplugins.disabled = []\ndisabled_mcp_servers = 3\n")]
    for (a, text) in odd { try Data(text.utf8).write(to: t.settings(a)) }
    for (a, text) in odd {
        #expect(t.switchOff(all.filter { $0.agent == a }).count == 1)
        #expect(try String(contentsOf: t.settings(a), encoding: .utf8) == text)
    }
    #expect(t.changes().isEmpty)
}

@Test func followsLinkedSettings() throws {
    let h = try home(), t = Tidy(home: h.path, support: h.appending(path: "eddy")), link = h.appending(path: ".claude/settings.json"), real = h.appending(path: "dotfiles.json")
    try FileManager.default.moveItem(at: link, to: real)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
    #expect(t.switchOff(t.all(library(.now)).filter { $0.agent == .claude }) == [])
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path).hasSuffix("dotfiles.json"))
    #expect(try String(contentsOf: real, encoding: .utf8).contains("skillOverrides"))
}

@Test func editsListsInPlace() throws {
    let s = "a = 1\n[plugins] # p\ndisabled = [\n  'one', # first\n  \"two\",\n]\n"
    let more = try SettingsText.list(s, ["plugins"], "disabled", "three", on: true)
    #expect(try SettingsText.names(more, ["plugins"], "disabled") == ["three", "one", "two"])
    #expect(try SettingsText.list(more, ["plugins"], "disabled", "three", on: false) == s)
    #expect(try SettingsText.names(SettingsText.list(s, ["plugins"], "disabled", "two", on: false), ["plugins"], "disabled") == ["one"])
    #expect(try SettingsText.list("", [], "disabled_mcp_servers", "x", on: true).hasPrefix("disabled_mcp_servers = [\"x\"]\n"))
    #expect(try SettingsText.json("", "skillOverrides", "a", set: "\"off\"").contains("\"a\": \"off\""))
}

@Test func codexAndGrokCallsShowUse() {
    var r = FileRecord(agent: .codex, path: "")
    let line = #"{"timestamp":"2026-12-01T10:00:00.000Z","type":"response_item","payload":{"type":"custom_tool_call","input":"cat ~/.agents/skills/plan/SKILL.md; mcp__my_notes__find"}}"#
    Data(line.utf8).withUnsafeBytes { Used.note($0, into: &r) }
    #expect(Set((r.lastUse ?? [:]).keys) == ["skill:plan", "server:my_notes"])
}

@Test func connectorsWithoutASwitchAreNamed() throws {
    let h = try home(), t = Tidy(home: h.path, support: h.appending(path: "eddy")), old = Date.now.addingTimeInterval(-90 * day)
    var l = library(.now)
    l.starts = [SessionStart(id: "1", time: .now, agent: .claude, session: "a", project: "p", model: "m", tokens: 9, parts: [
        StartPart(kind: .connector, name: "Maps", tokens: 5, lastUsed: old), StartPart(kind: .connector, name: "Mail", tokens: 5, lastUsed: .now), StartPart(kind: .connector, name: "web", tokens: 5, lastUsed: nil),
        StartPart(kind: .skill, name: "app:one", tokens: 2, lastUsed: nil), StartPart(kind: .skill, name: "app:two", tokens: 2, lastUsed: old), StartPart(kind: .skill, name: "alpha:one", tokens: 5, lastUsed: nil), StartPart(kind: .skill, name: "simplify", tokens: 3, lastUsed: nil)])]
    #expect(t.outside(l).map(\.name) == ["Maps", "app (2 unused skills)"])
    // One that Eddy switched off itself is not among them.
    #expect(t.switchOff(t.all(l).filter { $0.key == "web" }) == [])
    // Built in, with no folder of its own.
    #expect(t.all(l).first { $0.key == "simplify" }?.isIdle == true)
    #expect(t.outside(l).map(\.name) == ["Maps", "app (2 unused skills)"])
}

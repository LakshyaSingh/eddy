import Foundation
import Testing
@testable import EddyCore

@Suite struct StoryTests {
    private func at(_ minutes: Double) -> Date { Date(timeIntervalSince1970: 1_790_000_000 + minutes * 60) }
    private func said(_ id: String, _ minutes: Double, _ text: String) -> Prompt { Prompt(id: id, time: at(minutes), agent: .claude, session: "claudea", text: text) }
    private func ran(_ minutes: Double, _ cost: Double, size: Int = 100, helper: Bool = false, model: String = "m") -> Entry {
        Entry(time: at(minutes), agent: .claude, session: "claudea", project: "p", model: model, tokens: Tokens(input: size), cost: cost, uncachedCost: cost, turns: model.isEmpty ? 1 : 0, messages: 1, isSubagent: helper)
    }

    @Test func eachMessageGetsWhatCameAfterIt() {
        let story = SessionStory(prompts: [said("1", 10, "Add a legend to the map"), said("2", 20, "yes"), said("3", 300, "it doesn't work")],
            entries: [ran(5, 1), ran(10, 0, model: ""), ran(12, 2, size: 200), ran(13, 3, helper: true), ran(14, 4, size: 300), ran(21, 5, size: 400), ran(200, 6, size: 500)])
        #expect(story.before == 1)
        #expect(story.turns.map(\.cost) == [9, 11, 0])
        #expect(story.turns.map(\.requests) == [3, 2, 0])
        #expect(story.turns.map(\.kind) == [.build, .goAhead, .fix])
        #expect(story.carried == [100, 200, 300, 400, 500])
        #expect(story.turns.map(\.span) == [1..<3, 3..<5, 5..<5])
        // The long silence before the last request was waiting, not work.
        #expect(story.turns.map(\.work) == [240, 60, 0])
        #expect(story.work == 300)
    }

    @Test func summariesMarkTheNextRequest() {
        let entries = [ran(1, 1, size: 300), ran(5, 1, size: 90, helper: true), ran(6, 1, size: 150), ran(7, 1, size: 200), ran(9, 1, size: 100)]
        let story = SessionStory(prompts: [], entries: entries, summaries: [at(0), at(4), at(8), at(8.5), at(20)])
        // Not before the first request, not on a helper's, and two in a row are one drop.
        #expect(story.carried == [300, 150, 200, 100] && story.summarized == [1, 3])
    }

    @Test func summariesComeFromTheLogs() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "eddy-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        func write(_ path: String, _ lines: [String]) throws {
            let url = home.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
        let boundary = #"{"type":"system","subtype":"compact_boundary","isSidechain":false,"uuid":"b1","timestamp":"2026-09-20T10:00:00.000Z"}"#
        try write(".claude/projects/p/one.jsonl", [boundary, #"{"type":"user","uuid":"u","timestamp":"2026-09-20T10:01:00.000Z","message":{"role":"user","content":"what is \"subtype\":\"compact_boundary\""}}"#])
        // A resumed session repeats the rows of the first one.
        try write(".claude/projects/p/two.jsonl", [boundary])
        try write(".codex/sessions/2026/x.jsonl", [#"{"timestamp":"2026-09-20T09:00:00.000Z","type":"session_meta","payload":{"id":"c"}}"#,
            #"{"timestamp":"2026-09-20T11:00:00.000Z","type":"compacted","payload":{"message":""}}"#])
        let got = await PromptStore(home: home.path).read().summaries
        #expect(got.mapValues(\.count) == ["claudeone": 1, "codexc": 1])
    }

    @Test func emptySessions() {
        #expect(SessionStory(prompts: [], entries: []).turns.isEmpty)
        #expect(SessionStory(prompts: [], entries: [ran(1, 2)]).before == 2)
    }

    /// Runs the real script with a stand-in for the agent and for the shell that stays open.
    @Test func theScriptOpensTheSessionInItsFolder() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appending(path: "eddy-\(UUID().uuidString)")
        let folder = root.appending(path: "it's a $(touch bad) folder"), file = root.appending(path: "go.command"), out = root.appending(path: "out")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try "#!/bin/sh\nif [ \"$1\" = -ilc ]; then PATH=\"\(root.path):$PATH\" exec /bin/zsh -fc \"$2\"; else echo stays >> \"\(out.path)\"; fi\n".write(to: root.appending(path: "shell"), atomically: true, encoding: .utf8)
        try "#!/bin/sh\necho \"$PWD|$*\" >> \"\(out.path)\"\n".write(to: root.appending(path: "claude"), atomically: true, encoding: .utf8)
        try #require(Session(id: "claudeab-12", agent: .claude, title: "", project: "", folder: folder.path).script).write(to: file, atomically: true, encoding: .utf8)
        for f in ["shell", "claude", "go.command"] { try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appending(path: f).path) }
        let p = Process()
        p.executableURL = file
        p.environment = ["SHELL": root.appending(path: "shell").path, "PATH": "/usr/bin:/bin", "TERM": "xterm"]
        p.standardOutput = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        let lines = try String(contentsOf: out, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2 && lines[0].hasSuffix("it's a $(touch bad) folder|--resume ab-12") && lines[1] == "stays")
        #expect(!fm.fileExists(atPath: file.path))
        #expect(!fm.fileExists(atPath: folder.appending(path: "bad").path))
        #expect(Session(id: "claude", agent: .claude, title: "", project: "").script == nil)
    }

    @Test func spans() { #expect([20, 3060, 7980].map { Format.span($0) } == ["<1 min", "51 min", "2h 13m"]) }
}

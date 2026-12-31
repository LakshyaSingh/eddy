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

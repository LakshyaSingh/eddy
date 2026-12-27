import Foundation
import Testing
@testable import EddyCore

struct UpdateTests {
    private func json(tag: String = "v2.10", digest: String = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", image: String = "https://example.com/Eddy.dmg") -> Data {
        Data(#"{"tag_name":"\#(tag)","html_url":"https://example.com/r","body":"- New","assets":[{"name":"notes.txt"},{"name":"Eddy.dmg","digest":"\#(digest)","browser_download_url":"\#(image)"}]}"#.utf8)
    }

    @Test func readsARelease() throws {
        let r = try Release(json: json())
        #expect(r.version == "2.10" && r.notes == "- New")
        #expect(r.isNewer(than: "2.9") && r.isNewer(than: "2.9.9") && !r.isNewer(than: "2.10") && !r.isNewer(than: "3.0"))
    }

    @Test func onlyTakesWhatWasPublished() throws {
        let r = try Release(json: json())
        #expect(r.matches(Data("abc".utf8)))
        #expect(!r.matches(Data("abd".utf8)))
    }

    @Test func refusesAReleaseItCannotCheck() {
        #expect(throws: (any Error).self) { try Release(json: json(digest: "")) }
        #expect(throws: (any Error).self) { try Release(json: json(image: "http://example.com/Eddy.dmg")) }
        #expect(throws: (any Error).self) { try Release(json: Data("{}".utf8)) }
    }

    @Test func updateKeepsTheAppsOwnFolder() throws {
        let fm = FileManager.default, home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        func make(_ name: String, _ text: String) throws -> URL {
            let app = home.appending(path: name)
            try fm.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: app.appending(path: "Contents/version"))
            return app
        }
        let app = try make("A.app", "old"), new = try make("B.app", "new")
        func number() throws -> Int? { try fm.attributesOfItem(atPath: app.path)[.systemFileNumber] as? Int }
        let before = try number()
        try AppSwap.swap(app, with: new)
        #expect(try String(contentsOf: app.appending(path: "Contents/version"), encoding: .utf8) == "new")
        #expect(try number() == before)
        // Without anything to put in place, the app stays as it is.
        try fm.removeItem(at: new)
        #expect(throws: (any Error).self) { try AppSwap.swap(app, with: new) }
        #expect(try String(contentsOf: app.appending(path: "Contents/version"), encoding: .utf8) == "new")
    }

    @Test func knowsAProgramWhoseFileAnUpdateTookAway() throws {
        let fm = FileManager.default, home = fm.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        for name in ["A.app", "B.app"] {
            try fm.createDirectory(at: home.appending(path: name + "/Contents"), withIntermediateDirectories: true)
            try fm.copyItem(atPath: "/bin/sleep", toPath: home.appending(path: name + "/Contents/program").path)
        }
        let app = home.appending(path: "A.app"), new = home.appending(path: "B.app"), p = Process()
        p.executableURL = app.appending(path: "Contents/program")
        p.arguments = ["20"]
        try p.run()
        defer { p.terminate() }
        try AppSwap.swap(app, with: new)
        try fm.removeItem(at: new)
        #expect(RunningProgram.started(p.processIdentifier) == app.appending(path: "Contents/program").path)
    }
}

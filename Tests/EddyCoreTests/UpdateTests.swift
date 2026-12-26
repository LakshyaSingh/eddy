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
}

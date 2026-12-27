import Testing
@testable import EddyCore

struct SkillLookTests {
    @Test func readsTheName() {
        #expect(SkillLook(name: "apple-design").kind == .design)
        #expect(SkillLook(name: "image-to-code").kind == .code)
        #expect(SkillLook(name: "split-to-prs").kind == .code)
        #expect(SkillLook(name: "imagegen-frontend-web").kind == .media)
        #expect(SkillLook(name: "find-skills").kind == .agents)
        // The telling word wins over the common one.
        #expect(SkillLook(name: "review-security") == SkillLook(kind: .checks, symbol: "lock.fill"))
    }

    @Test func readsTheDescriptionIfTheNameSaysNothing() {
        #expect(SkillLook(name: "impeccable", about: "Use when the user wants to design, redesign or audit a page. Also fixes bugs.").kind == .design)
        #expect(SkillLook(name: "origin", about: "Clones a repository. Then reviews it.").kind == .code)
        #expect(SkillLook(name: "banana").kind == .other)
        // "Find" says how, not what for.
        #expect(SkillLook(name: "find-a-claimed-speedup").kind == .checks)
        #expect(SkillLook(name: "find-it", about: "Looks for unused files").kind == .checks)
        #expect(SkillLook(name: "write-a-project-story").kind == .writing)
    }
}

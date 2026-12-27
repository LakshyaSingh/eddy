import Foundation

public struct SavedPrompt: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var text: String
    /// When to use it.
    public var use = ""
    public init(title: String, text: String, use: String = "") { self.title = title; self.text = text; self.use = use }
}

public struct Skill: Codable, Identifiable, Hashable, Sendable {
    /// One place a skill can be: one agent, for every project or a single one.
    public struct Spot: Hashable, Sendable, Identifiable {
        public let agent: Agent
        /// The folder of the only project that gets it, or nil for all of them.
        public let project: String?
        public init(_ agent: Agent, project: String? = nil) { self.agent = agent; self.project = project }

        /// How it is written down in the library.
        public var id: String { project.map { "\(agent.rawValue) \($0)" } ?? agent.rawValue }
        init?(id: String) {
            let parts = id.split(separator: " ", maxSplits: 1).map(String.init)
            guard let first = parts.first, let agent = Agent(rawValue: first) else { return nil }
            self.init(agent, project: parts.count > 1 ? parts[1] : nil)
        }
        func folder(_ home: String) -> URL { URL(filePath: project ?? home).appending(path: ".\(agent.rawValue)/skills") }
        func shown(_ name: String) -> String { "\(project.map { ($0 as NSString).lastPathComponent } ?? "~")/.\(agent.rawValue)/skills/\(name)" }
    }
    public var id = UUID()
    public var name: String
    public var title: String
    public var why = ""
    /// What the agent reads to decide whether to load the skill.
    public var about: String
    public var body: String
    /// Prompts it stands in for, to see later whether it helped.
    public var replaces: [String] = []
    /// What it does beyond the prompts it stands in for, in a few words each.
    public var steps: [String]?
    /// Set once you changed it, so a new analysis leaves it alone.
    public var edited: Bool?
    /// Set on the skill made from your lessons: the instructions as Eddy wrote them, to notice new lessons and your own changes.
    public var lessons: String?
    /// A one-line idea or prompt from version 1.1, not yet built into a full skill.
    public var isRough: Bool { steps == nil && replaces.isEmpty && edited != true && written.isEmpty }
    public var made = Date.now
    public var added: Date?
    /// What Eddy last wrote to each place, to notice changes made elsewhere.
    public var written: [String: String] = [:]

    public init(name: String, title: String, why: String = "", about: String, body: String, replaces: [String] = []) {
        self.name = name; self.title = title; self.why = why; self.about = about; self.body = body; self.replaces = replaces
    }

    public static func slug(_ s: String) -> String {
        let parts = s.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        return String(parts.joined(separator: "-").prefix(64)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    public var file: String {
        func quoted(_ s: String) -> String {
            let flat = s.split(whereSeparator: \.isNewline).joined(separator: " ")
            return "\"" + flat.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        }
        return "---\nname: \(name)\ndescription: \(quoted(about))\n---\n\n" + body.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    /// Why this cannot be added yet, or nil.
    public var problem: String? {
        if name.isEmpty || name != Self.slug(name) { return "The name can only have lowercase letters, numbers and hyphens." }
        if about.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Add a description, so the agent knows when to use this skill." }
        if about.count > 1024 { return "The description can be at most 1,024 characters. This one has \(about.count.formatted())." }
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Add instructions for the agent." }
        return nil
    }

    public enum Trouble: LocalizedError, Equatable {
        case taken(String), changed(String), invalid(String), gone(String)
        public var errorDescription: String? {
            switch self {
            case .taken(let at): "There is already a skill at \(at) that Eddy did not make, so Eddy left it alone. Choose another name."
            case .changed(let at): "\(at) was changed outside Eddy, so Eddy left it alone. Move or delete that file first."
            case .invalid(let why): why
            case .gone(let project): "The folder of \(project) is not there anymore."
            }
        }
    }

    /// Every place Eddy put it.
    public var spots: [Spot] { written.keys.compactMap(Spot.init(id:)).sorted { ($0.project ?? "", $0.agent.rawValue) < ($1.project ?? "", $1.agent.rawValue) } }

    private func url(_ spot: Spot, _ home: String) -> URL { spot.folder(home).appending(path: "\(name)/SKILL.md") }

    public func isIn(_ spot: Spot, home: String = NSHomeDirectory()) -> Bool {
        written[spot.id] != nil && FileManager.default.fileExists(atPath: url(spot, home).path)
    }

    /// Whether what is installed is older than what is in the library.
    public var isStale: Bool { written.values.contains { $0 != file } }

    /// Writes the skill where an agent will find it. Never replaces a file that Eddy did not write.
    public mutating func add(to spot: Spot, home: String = NSHomeDirectory()) throws {
        if let problem { throw Trouble.invalid(problem) }
        // A project that moved is not made again as an empty folder.
        if let project = spot.project, !FileManager.default.fileExists(atPath: project) { throw Trouble.gone((project as NSString).lastPathComponent) }
        let at = url(spot, home), folder = at.deletingLastPathComponent()
        if FileManager.default.fileExists(atPath: folder.path) {
            guard let mine = written[spot.id] else { throw Trouble.taken(spot.shown(name)) }
            if let now = try? String(contentsOf: at, encoding: .utf8), now != mine { throw Trouble.changed(spot.shown(name) + "/SKILL.md") }
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(file.utf8).write(to: at, options: .atomic)
        written[spot.id] = file
        if added == nil { added = .now }
    }

    /// Moves the installed copy to the Trash. The skill stays in the library.
    public mutating func remove(from spot: Spot, home: String = NSHomeDirectory()) throws {
        let at = url(spot, home)
        if let now = try? String(contentsOf: at, encoding: .utf8) {
            guard now == written[spot.id] else { throw Trouble.changed(spot.shown(name) + "/SKILL.md") }
            try FileManager.default.trashItem(at: at.deletingLastPathComponent(), resultingItemURL: nil)
        }
        written[spot.id] = nil
        if written.isEmpty { added = nil }
    }
}

/// A skill found on this Mac, whoever made it.
public struct InstalledSkill: Identifiable, Hashable, Sendable {
    public let name: String
    public let about: String
    /// The agents that load it.
    public let agents: [Agent]
    public let folder: URL
    public let look: SkillLook
    public var id: String { name }

    /// Where agents look for skills that work in every project. Codex and Grok Build share one folder, and Grok Build reads
    /// Claude Code's as well.
    private static let roots: [(path: String, agents: [Agent])] = [
        (".claude/skills", [.claude, .grok]), (".codex/skills", [.codex]), (".grok/skills", [.grok]), (".agents/skills", [.codex, .grok]),
    ]

    public static func all(home: String = NSHomeDirectory()) -> [InstalledSkill] {
        var found: [String: (about: String, folder: URL, agents: Set<Agent>)] = [:]
        for root in roots {
            let at = URL(filePath: home).appending(path: root.path)
            for name in (try? FileManager.default.contentsOfDirectory(atPath: at.path)) ?? [] where !name.hasPrefix(".") {
                let folder = at.appending(path: name)
                guard let text = try? String(contentsOf: folder.appending(path: "SKILL.md"), encoding: .utf8) else { continue }
                found[name, default: (description(in: text), folder, [])].agents.formUnion(root.agents)
            }
        }
        return found.map { name, s in InstalledSkill(name: name, about: s.about, agents: Agent.allCases.filter(s.agents.contains), folder: s.folder, look: SkillLook(name: name, about: s.about)) }.sorted { $0.name < $1.name }
    }

    static func description(in text: String) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first == "---", let i = lines.firstIndex(where: { $0.hasPrefix("description:") }) else { return "" }
        var out = [lines[i].dropFirst("description:".count).trimmingCharacters(in: .whitespaces)]
        for l in lines[(i + 1)...] { if l.hasPrefix(" ") { out.append(l.trimmingCharacters(in: .whitespaces)) } else { break } }
        return out.filter { ![">", "|", ">-", "|-"].contains($0) }.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
    }
}

/// What you keep in Eddy: skills and reports. One private file on this Mac.
public struct Shelf: Codable, Sendable {
    /// From version 1.1, which kept prompts apart from skills.
    public var prompts: [SavedPrompt] = []
    public var skills: [Skill] = []
    public var reports: [Report] = []
    /// Also from version 1.1: prompts an analysis suggested.
    public var ideas: [SavedPrompt]?
    public init() {}

    /// Makes a draft skill of every prompt from version 1.1. Says whether there were any.
    public mutating func adoptPrompts() -> Bool {
        let kept = Set(prompts.map(\.id)), old = prompts + (ideas ?? [])
        guard !old.isEmpty else { return false }
        for p in old {
            var name = Skill.slug(p.title)
            if name.isEmpty { name = "saved-prompt" }
            let base = name
            var n = 2
            while skills.contains(where: { $0.name == name }) { name = "\(base)-\(n)"; n += 1 }
            var s = Skill(name: name, title: p.title, why: p.use, about: p.use.isEmpty ? p.title : "\(p.title). \(p.use)", body: p.text)
            if kept.contains(p.id) { s.edited = true }
            skills.append(s)
        }
        prompts = []
        ideas = nil
        return true
    }

    /// Adds what an analysis made. A better version of a draft takes its place, unless you installed or changed it.
    /// Rough ideas were part of the request, so the new skills cover them and they go.
    public mutating func add(_ found: [Skill]) {
        var fresh: [Skill] = []
        for var s in found {
            guard let i = skills.firstIndex(where: { $0.name == s.name }) else { fresh.append(s); continue }
            guard skills[i].written.isEmpty, skills[i].edited != true, skills[i].lessons == nil else { continue }
            s.id = skills[i].id
            skills.remove(at: i)
            fresh.append(s)
        }
        if !found.isEmpty { skills.removeAll(where: \.isRough) }
        skills.insert(contentsOf: fresh, at: 0)
    }

    static func url(_ folder: URL) -> URL { folder.appending(path: "library.json") }

    /// Throws when there is a file that cannot be read, so it is never replaced with an empty one.
    public static func load(from folder: URL = LogScanner.supportFolder) throws -> Shelf {
        guard FileManager.default.fileExists(atPath: url(folder).path) else { return Shelf() }
        return try JSONDecoder().decode(Shelf.self, from: Data(contentsOf: url(folder)))
    }

    public func save(to folder: URL = LogScanner.supportFolder) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: Self.url(folder), options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.url(folder).path)
    }
}

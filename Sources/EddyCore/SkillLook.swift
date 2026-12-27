import Foundation

/// What a skill is for, and a picture of it, read from its name and, if that says nothing, from what it says about itself.
public struct SkillLook: Hashable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        case design, code, checks, media, writing, agents, other
        public var name: String {
            switch self {
            case .design: "Design"
            case .code: "Code"
            case .checks: "Checks"
            case .media: "Pictures and video"
            case .writing: "Writing"
            case .agents: "Agent setup"
            case .other: "Other"
            }
        }
        /// Stands for the whole kind.
        public var symbol: String {
            switch self {
            case .design: "paintbrush.fill"
            case .code: "chevron.left.forwardslash.chevron.right"
            case .checks: "checkmark.seal.fill"
            case .media: "photo.fill"
            case .writing: "doc.text.fill"
            case .agents: "gearshape.fill"
            case .other: "wand.and.sparkles"
            }
        }
    }
    public let kind: Kind
    /// An SF Symbol.
    public let symbol: String

    public init(kind: Kind, symbol: String) { self.kind = kind; self.symbol = symbol }

    public init(name: String, about: String = "") {
        // The first sentence says what a skill does. The rest often lists everything it could touch.
        let first = about.prefix(240).split(separator: ".", maxSplits: 1).first.map(String.init) ?? ""
        let said = Self.find(Self.words(name)), told = Self.words(first).lazy.compactMap { Self.find([$0]) }
        // A word like "find" gives a picture but no kind, so the description may still know better.
        self = (said?.kind == .other ? nil : said) ?? told.first { $0.kind != .other } ?? said ?? told.first ?? SkillLook(kind: .other, symbol: "wand.and.sparkles")
    }

    private static func words(_ text: String) -> [String] { text.lowercased().split { !$0.isLetter }.map(String.init) }

    private static func find(_ words: [String]) -> SkillLook? {
        // "PRs" and "skills" count as "PR" and "skill".
        let all = Set(words + words.filter { $0.count > 2 && $0.hasSuffix("s") }.map { String($0.dropLast()) })
        return known.first { !all.isDisjoint(with: $0.words) }.map { SkillLook(kind: $0.kind, symbol: $0.symbol) }
    }

    /// In a name the first match in this list counts, so the telling words come before the common ones.
    private static let known: [(kind: Kind, symbol: String, words: Set<String>)] = [
        // Agents and how they work
        (.agents, "terminal.fill", ["statusline"]),
        (.agents, "gearshape.fill", ["setting", "config", "configure", "preference", "permission", "keybinding"]),
        (.agents, "point.3.filled.connected.trianglepath.dotted", ["subagent", "agent", "mcp"]),
        (.agents, "wand.and.sparkles", ["skill"]),
        (.agents, "link", ["hook"]),
        (.agents, "list.bullet.rectangle.fill", ["rule", "instruction"]),
        (.agents, "brain.fill", ["memory"]),
        (.agents, "bubble.left.and.bubble.right.fill", ["chat", "conversation"]),
        (.agents, "target", ["goal"]),
        (.agents, "repeat", ["loop", "automate", "automation", "autopilot", "schedule"]),
        (.agents, "text.alignleft", ["output", "prompt"]),
        // Checks
        (.checks, "lock.fill", ["security", "secret", "auth", "vulnerability"]),
        (.checks, "ladybug.fill", ["bug", "bugbot", "debug", "fix", "error", "crash"]),
        (.checks, "gauge.with.needle.fill", ["optimize", "optimizer", "performance", "speed", "speedup", "bottleneck", "faster", "slow"]),
        (.checks, "checkmark.seal.fill", ["review", "test", "testing", "verify", "check", "audit", "quality", "lint"]),
        (.checks, "scissors", ["simplify", "refactor", "cleanup", "clean", "unused", "dead"]),
        // Pictures and video
        (.media, "play.rectangle.fill", ["video", "film", "remotion"]),
        (.media, "photo.fill", ["imagegen", "photo", "picture"]),
        (.media, "waveform", ["audio", "music", "sound", "voice", "speech"]),
        // Code
        (.code, "paperplane.fill", ["deploy", "publish", "ship", "release", "push", "launch"]),
        (.code, "arrow.triangle.branch", ["pr", "git", "commit", "merge", "branch"]),
        (.code, "folder.fill", ["repo", "repository"]),
        (.code, "apple.terminal.fill", ["shell", "bash", "command", "cli"]),
        (.code, "cylinder.split.1x2.fill", ["database", "sql", "schema", "supabase"]),
        (.code, "chevron.left.forwardslash.chevron.right", ["code", "sdk", "api", "backend", "typescript", "python", "swift", "react"]),
        // Design
        (.design, "wand.and.rays", ["animate", "animation", "motion"]),
        (.design, "swatchpalette.fill", ["brand", "brandkit", "color", "palette", "theme"]),
        (.design, "drop.fill", ["glass"]),
        (.design, "eye.fill", ["taste"]),
        (.design, "arrow.triangle.2.circlepath", ["redesign"]),
        (.design, "rectangle.3.group.fill", ["ui", "ux", "interface", "layout", "canvas", "component"]),
        (.design, "paintbrush.fill", ["design", "style", "visual", "polish", "beautiful"]),
        (.media, "photo.fill", ["image"]),
        (.design, "globe", ["website", "web", "landing", "frontend", "portfolio"]),
        (.design, "iphone", ["mobile", "ios", "android", "iphone"]),
        // Writing
        (.writing, "briefcase.fill", ["job", "resume", "career"]),
        (.writing, "envelope.fill", ["email", "mail", "outreach"]),
        (.writing, "doc.text.fill", ["pdf", "docx", "document", "doc", "note", "readme", "write", "writing", "story", "copy", "pptx", "slide"]),
        // Known, but of no kind above
        (.other, "tablecells.fill", ["spreadsheet", "xlsx", "csv", "excel"]),
        (.other, "magnifyingglass", ["research", "search", "find", "explore", "compare"]),
        (.other, "chart.bar.fill", ["data", "chart", "report"]),
        (.code, "square.and.arrow.up.fill", ["share"]),
        (.code, "macwindow", ["app", "mac", "macos", "build"]),
    ]
}

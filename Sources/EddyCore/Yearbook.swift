import Foundation

/// What someone pays attention to when they build, going by the words in their prompts.
public enum Lens: String, CaseIterable, Identifiable, Sendable {
    case designer, engineer, fixer, shipper, explorer, storyteller
    public var id: String { rawValue }
    public var name: String { rawValue.capitalized }
    /// Completes "You are the Designer."
    public var about: String {
        switch self {
        case .designer: "You care how it looks and feels. Fonts, color, layout and motion come up in your prompts again and again."
        case .engineer: "You care how it works underneath. You talk about data, speed and structure, not just screens."
        case .fixer: "You don’t let things slide. When something is off you say so, and you keep at it until it is right."
        case .shipper: "You like things out in the world. A lot of what you say is some form of “publish it.”"
        case .explorer: "You ask before you build. You want to know what is possible and what others have done."
        case .storyteller: "You think in words. Copy, names and the way things are explained matter to you."
        }
    }
    /// Completes "with ...", for the second strongest.
    public var side: String {
        switch self {
        case .designer: "an eye for design"
        case .engineer: "an engineer’s mind"
        case .fixer: "a fixer’s patience"
        case .shipper: "a habit of shipping"
        case .explorer: "an explorer’s curiosity"
        case .storyteller: "a way with words"
        }
    }

    private static let design: Set<String> = ["design", "designs", "color", "colors", "font", "fonts", "layout", "animation", "animations", "animate", "ui", "ux", "icon", "icons", "spacing", "padding", "beautiful", "aesthetic", "glass", "style", "styling", "theme", "logo", "typography", "gradient", "polish", "minimal", "visually", "visual", "rounded", "corner", "corners", "transition", "transitions", "sleek", "redesign"]
    private static let technical: Set<String> = ["api", "database", "server", "backend", "frontend", "function", "code", "codebase", "performance", "cache", "query", "schema", "architecture", "refactor", "test", "tests", "component", "endpoint", "deploy", "algorithm", "memory", "latency", "optimize", "typescript", "swift", "python", "react", "sql", "json", "cli", "sdk", "repo", "dependencies", "async", "token", "tokens", "model", "models", "script"]
    private static let words: Set<String> = ["copy", "headline", "wording", "write", "writing", "blog", "story", "tone", "paragraph", "sentence", "sentences", "tagline", "caption", "article", "essay", "words", "rewrite", "email", "phrasing"]

    static func of(_ text: String, _ w: [String]) -> Set<Lens> {
        var out = Set<Lens>()
        let mine = Set(w)
        if !mine.isDisjoint(with: design) { out.insert(.designer) }
        if !mine.isDisjoint(with: technical) { out.insert(.engineer) }
        if !mine.isDisjoint(with: words) { out.insert(.storyteller) }
        switch Habits.kind(text, w) {
        case .ship: out.insert(.shipper)
        // "Can you make it blue?" asks for work, not for an answer.
        case .question: if mine.isDisjoint(with: ["can", "could", "would", "will"]) || mine.contains("possible") { out.insert(.explorer) }
        default: if Habits.isFix(text) { out.insert(.fixer) }
        }
        return out
    }
}

/// The kind of thing a project is, going by its name and what was said in it.
public enum ProjectKind: String, CaseIterable, Identifiable, Sendable {
    case websites, apps, ai, motion, data, jobs, writing, games, other
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .websites: "Websites"
        case .apps: "Apps"
        case .ai: "AI tools"
        case .motion: "Video and motion"
        case .data: "Data and dashboards"
        case .jobs: "Job search"
        case .writing: "Writing"
        case .games: "Games"
        case .other: "Everything else"
        }
    }
    private static let terms: [(ProjectKind, Set<String>)] = [
        (.websites, ["website", "site", "web", "page", "landing", "portfolio", "vercel", "seo", "hero", "browser", "domain", "blog", "section", "nextjs", "homepage", "navbar", "footer"]),
        (.apps, ["app", "ios", "iphone", "mobile", "macos", "mac", "swift", "swiftui", "xcode", "simulator", "widget", "testflight", "android", "window", "menu", "notch", "dmg", "install"]),
        (.ai, ["ai", "llm", "prompt", "agent", "agents", "chatbot", "assistant", "transcription", "embedding", "openai", "gemini", "whisper", "rag"]),
        (.motion, ["video", "videos", "animation", "motion", "remotion", "render", "clip", "footage", "frames", "wallpaper", "scene", "blender"]),
        (.data, ["dashboard", "chart", "charts", "data", "analytics", "spreadsheet", "csv", "graph", "metrics", "usage", "tracker"]),
        (.jobs, ["job", "jobs", "resume", "application", "applications", "linkedin", "recruiter", "interview", "salary", "hiring", "autofill", "scraper", "cover"]),
        (.writing, ["essay", "document", "report", "letter", "article", "paper", "lease", "form", "contract", "slides"]),
        (.games, ["game", "games", "player", "enemy", "level", "score", "sim", "driving", "unity", "physics"]),
    ]

    static func of(name: String, words: [[String]]) -> ProjectKind {
        guard !words.isEmpty else { return .other }
        var spaced = ""
        for c in name { if c.isUppercase, let l = spaced.last, l.isLowercase { spaced.append(" ") }; spaced.append(c) }
        let title = Set(Habits.words(spaced))
        let scores = terms.map { kind, terms in
            // The name was chosen for the project, so it says more than any one prompt.
            (kind, Double(words.reduce(0) { $0 + (terms.isDisjoint(with: $1) ? 0 : 1) }) / Double(words.count) + (terms.isDisjoint(with: title) ? 0 : 0.5))
        }
        let best = scores.max { $0.1 < $1.1 }!
        return best.1 >= 0.1 ? best.0 : .other
    }
}

/// A year of building, summed up on this Mac without any AI.
public struct Yearbook: Sendable {
    public struct Share<Value: Sendable>: Sendable {
        public let value: Value
        public let share: Double
        public let count: Int
    }
    public let year: Int
    /// The first day on record, which is later than January 1 when the agents had already cleared older sessions.
    public var since = Date.now
    public var totals = Totals()
    public var sessions = 0
    public var projects = 0
    public var activeDays = 0
    public var words = 0
    /// Prompts per month, January first.
    public var months = [Int](repeating: 0, count: 12)
    /// By share of the replies.
    public var models: [Share<String>] = []
    public var families: [Share<String>] = []
    public var phrases: [Share<String>] = []
    public var saying: Share<String>?
    public var biggestDay: (day: Date, prompts: Int)?
    public var streak = 0
    public var hours = [Int](repeating: 0, count: 24)
    public var kinds: [Share<ProjectKind>] = []
    /// By share of the prompts, strongest first.
    public var lenses: [Share<Lens>] = []
    public var peakHour: Int { hours.indices.max { (hours[$0], $1) < (hours[$1], $0) } ?? 0 }
    public var persona: Lens? { lenses.first?.value }

    /// The year to look back on: through January it is still the one that just ended.
    public static func current(_ now: Date = .now, calendar: Calendar = .current) -> Int {
        let c = calendar.dateComponents([.year, .month], from: now)
        return c.month == 1 ? c.year! - 1 : c.year!
    }

    /// Whether it is time to look back: from December 15 through January 15.
    public static func inSeason(_ now: Date = .now, calendar: Calendar = .current) -> Bool {
        let c = calendar.dateComponents([.month, .day], from: now)
        return c.month == 12 && c.day! >= 15 || c.month == 1 && c.day! <= 15
    }

    public init(_ year: Int, entries all: [Entry], prompts everything: [Prompt], sessions known: [String: Session], calendar: Calendar = .current) {
        self.year = year
        let start = calendar.date(from: DateComponents(year: year))!, end = calendar.date(from: DateComponents(year: year + 1))!
        let entries = Analytics.within(all, DateInterval(start: start, end: end))
        guard let first = entries.first else { return }
        since = first.time
        totals = Analytics.totals(entries)
        sessions = Set(entries.map(\.session)).count
        projects = Set(entries.filter { $0.turns > 0 }.map(\.project)).count
        let days = Analytics.daily(entries, calendar: calendar)
        activeDays = days.values.filter { $0.turns > 0 }.count
        streak = Analytics.streaks(days, calendar: calendar).longest
        biggestDay = days.max { ($0.value.turns, $1.key) < ($1.value.turns, $0.key) }.map { ($0.key, $0.value.turns) }
        for e in entries where e.turns > 0 {
            let c = calendar.dateComponents([.month, .hour], from: e.time)
            months[c.month! - 1] += e.turns
            hours[c.hour!] += e.turns
        }
        func shares(_ key: (String) -> String) -> [Share<String>] {
            var n: [String: Int] = [:]
            for e in entries where !e.model.isEmpty { n[key(e.model), default: 0] += 1 }
            let sum = Double(max(1, n.values.reduce(0, +)))
            return n.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { Share(value: $0.key, share: Double($0.value) / sum, count: $0.value) }
        }
        models = shares { $0 }
        families = shares(Pricing.family)

        // Text an app sent through an agent is not something the person said.
        let prompts = everything.filter { $0.time >= start && $0.time < end && !$0.text.hasPrefix("You are ") }
        guard !prompts.isEmpty else { return }
        let habits = Habits.find(prompts), many = Double(prompts.count)
        phrases = habits.phrases.map { Share(value: Self.capitalize($0.text), share: Double($0.count) / many, count: $0.count) }
        saying = habits.groups.first { $0.count > 1 && $0.text.count <= 60 }.map { Share(value: $0.text, share: Double($0.count) / many, count: $0.count) }
        let split = prompts.map { Habits.words($0.text) }
        words = split.reduce(0) { $0 + $1.count }
        var seen: [Lens: Int] = [:], places: [String: [[String]]] = [:]
        for (p, w) in zip(prompts, split) {
            for l in Lens.of(p.text, w) { seen[l, default: 0] += 1 }
            places[known[p.session]?.project ?? "Scratch", default: []].append(w)
        }
        lenses = seen.sorted { ($1.value, $0.key.rawValue) < ($0.value, $1.key.rawValue) }.map { Share(value: $0.key, share: Double($0.value) / many, count: $0.value) }
        var kinds: [ProjectKind: Int] = [:]
        for (name, said) in places { kinds[["Scratch", "Home folder", "Downloads", "Codex chats"].contains(name) ? .other : .of(name: name, words: said), default: 0] += said.count }
        self.kinds = kinds.sorted { ($0.key == .other ? 1 : 0, $1.value, $0.key.rawValue) < ($1.key == .other ? 1 : 0, $0.value, $1.key.rawValue) }
            .map { Share(value: $0.key, share: Double($0.value) / many, count: $0.value) }
    }

    /// Phrases are counted in lowercase; "i" is always a capital in English.
    public static func capitalize(_ s: String) -> String {
        s.split(separator: " ").map { $0 == "i" || $0.hasPrefix("i'") ? "I" + $0.dropFirst() : String($0) }.joined(separator: " ")
    }
}

import Foundation

/// Prompts that say the same thing, in the words used most often.
public struct PromptGroup: Identifiable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case goAhead, ship, fix, review, question, build
        public var name: String {
            switch self {
            case .goAhead: "Go-aheads"
            case .ship: "Shipping"
            case .fix: "Fixes"
            case .review: "Reviews"
            case .question: "Questions"
            case .build: "Building"
            }
        }
    }
    public let id: String
    public let text: String
    public let kind: Kind
    public let prompts: [Prompt]
    public var count: Int { prompts.count }
    public var last: Date { prompts.last?.time ?? .distantPast }
}

public struct Habits: Sendable {
    public var prompts = 0
    /// Every group, most used first, including prompts sent only once.
    public var groups: [PromptGroup] = []
    public var phrases: [(text: String, count: Int)] = []
    public var medianWords = 0
    public var goAheads = 0
    public var fixes = 0
    public init() {}

    static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'").split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    private static let fillers: Set<String> = ["now", "ok", "okay", "please", "and", "so", "also", "just", "then", "yes", "yeah", "yep", "sure"]
    private static let agree: Set<String> = ["yes", "yeah", "yep", "ok", "okay", "sure", "go", "do", "continue", "proceed", "sounds", "perfect", "great", "good", "start", "keep"]
    private static let ship: Set<String> = ["publish", "commit", "push", "deploy", "merge", "release", "install", "ship"]
    private static let review: Set<String> = ["review", "audit", "optimize", "refactor", "dead", "unused", "cleanup"]
    private static let ask: Set<String> = ["what", "how", "why", "which", "where", "when", "who", "is", "are", "does", "do", "did", "should"]

    /// Whether a prompt says that the last attempt did not work.
    public static func isFix(_ text: String) -> Bool { isFix(words(text)) }
    private static func isFix(_ w: [String]) -> Bool {
        let line = " " + w.prefix(120).joined(separator: " ") + " "
        return ["fix", "wrong", "undo", "revert", "broken", "doesn't work", "not working", "isn't working", "didn't work", "still not", "still see", "still doesn't", "still broken", "doesnt work"]
            .contains { line.contains(" \($0) ") }
    }

    public static func kind(of text: String) -> PromptGroup.Kind { kind(text, words(text)) }
    static func kind(_ text: String, _ w: [String]) -> PromptGroup.Kind {
        if w.count <= 14, w.contains(where: ship.contains) { return .ship }
        if w.count <= 6, let first = w.first, agree.contains(first) { return .goAhead }
        if w.contains(where: review.contains) { return .review }
        if isFix(w) { return .fix }
        if text.hasSuffix("?") || w.count < 40 && w.first.map(ask.contains) == true { return .question }
        return .build
    }

    public static func find(_ prompts: [Prompt]) -> Habits {
        var out = Habits()
        out.prompts = prompts.count
        guard !prompts.isEmpty else { return out }
        let split = prompts.map { words($0.text) }
        out.medianWords = split.map(\.count).sorted()[split.count / 2]
        out.fixes = split.filter(isFix).count

        // Same words first, then nearly the same words.
        var exact: [String: [Int]] = [:]
        for (i, w) in split.enumerated() where !w.isEmpty {
            var core = Array(w.drop(while: fillers.contains))
            // "Yes, publish it" and "Publish" are the same request.
            if core.count == 2, core[1] == "it", ship.contains(core[0]) { core.removeLast() }
            exact[(core.isEmpty ? w : core).joined(separator: " "), default: []].append(i)
        }
        var numbers: [String: Int] = [:]
        func set(_ key: String) -> [Int] {
            Set(key.split(separator: " ").map { word in
                let known = numbers[String(word)] ?? numbers.count
                numbers[String(word)] = known
                return known
            }).sorted()
        }
        var leaders: [(set: [Int], at: Int)] = []
        var gathered: [(key: String, members: [Int])] = []
        for (key, members) in exact.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            let mine = set(key)
            // Short prompts differ by meaning with one word changed, so only longer ones are matched loosely.
            if mine.count >= 4, let home = leaders.first(where: { alike($0.set, mine) }) {
                gathered[home.at].members += members
                continue
            }
            if mine.count >= 4 { leaders.append((mine, gathered.count)) }
            gathered.append((key, members))
        }
        out.groups = gathered.map { g in
            let mine = g.members.sorted().map { prompts[$0] }
            var said: [String: Int] = [:]
            for p in mine { said[p.text, default: 0] += 1 }
            let text = said.max { ($0.value, $1.key.count, $1.key) < ($1.value, $0.key.count, $0.key) }!.key
            return PromptGroup(id: g.key, text: text, kind: kind(text, words(text)), prompts: mine)
        }
        .sorted { ($0.count, $0.last) > ($1.count, $1.last) }
        out.goAheads = out.groups.filter { $0.kind == .goAhead }.reduce(0) { $0 + $1.count }
        out.phrases = phrases(split)
        return out
    }

    /// At least three quarters of all their words in common.
    static func alike(_ a: [Int], _ b: [Int]) -> Bool {
        let small = min(a.count, b.count), large = max(a.count, b.count)
        guard small * 4 >= large * 3 else { return false }
        var i = 0, j = 0, both = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] { both += 1; i += 1; j += 1 } else if a[i] < b[j] { i += 1 } else { j += 1 }
        }
        return both * 4 >= (a.count + b.count - both) * 3
    }

    /// Whether two prompts say nearly the same thing.
    public static func alike(_ a: String, _ b: String) -> Bool {
        same(Set(words(a)), Set(words(b)))
    }
    private static func same(_ x: Set<String>, _ y: Set<String>) -> Bool {
        if x == y { return true }
        // Too different in length to share three quarters.
        guard x.count >= 4, min(x.count, y.count) * 4 >= max(x.count, y.count) * 3 else { return false }
        let both = x.intersection(y).count
        return both * 4 >= (x.count + y.count - both) * 3
    }

    /// How many of the prompts say nearly the same as any of the examples, for each list of examples.
    public static func count(_ examples: [[String]], in prompts: [String]) -> [Int] {
        let wanted = examples.map { $0.map { Set(words($0)) } }
        var out = examples.map { _ in 0 }
        for (text, n) in Dictionary(grouping: prompts, by: { $0 }).mapValues(\.count) where text.count < 4000 {
            let mine = Set(words(text))
            for (i, list) in wanted.enumerated() where list.contains(where: { same($0, mine) }) { out[i] += n }
        }
        return out
    }

    private static let plain: Set<String> = ["the", "a", "an", "of", "to", "in", "is", "it", "and", "on", "for", "that", "this", "i", "you", "be", "with", "so", "at", "as", "or", "if", "are", "was"]

    private static func phrases(_ split: [[String]]) -> [(text: String, count: Int)] {
        var counts: [String: Int] = [:]
        for w in split where w.count < 400 {
            var mine = Set<String>()
            for n in 3...4 where w.count >= n {
                for i in 0...(w.count - n) {
                    let gram = w[i..<i + n]
                    if gram.filter({ !plain.contains($0) }).count >= 2, !gram.contains(where: { $0.allSatisfy(\.isNumber) }) { mine.insert(gram.joined(separator: " ")) }
                }
            }
            for m in mine { counts[m, default: 0] += 1 }
        }
        var out: [(text: String, count: Int)] = []
        for (text, count) in counts.filter({ $0.value >= 4 }).sorted(by: { ($1.value, $0.key) < ($0.value, $1.key) }) {
            // "can you make" and "you make it" are one habit.
            let w = Set(text.split(separator: " "))
            if out.contains(where: { w.intersection($0.text.split(separator: " ")).count >= 2 }) { continue }
            out.append((text, count))
            if out.count == 8 { break }
        }
        return out
    }
}

import Foundation

/// The parts of a Markdown text that skills use, enough to show one as a page.
public struct Prose: Sendable {
    public enum Block: Hashable, Sendable {
        case heading(Int, String), text(String), code(String), quote(String), rule
        /// A list item: how deep it sits, its number or nil for a bullet, and whether it is a checked or open box.
        case item(depth: Int, number: String?, done: Bool?, String)
    }
    public var blocks: [Block] = []

    /// - Parameter text: a whole SKILL.md works too: the part between the dashes on top is left out.
    public init(_ text: String) {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") { lines.removeFirst(end + 1) }
        var open: [String] = [], code: [String]?, fence = ""
        func close() {
            if !open.isEmpty { blocks.append(.text(open.joined(separator: " "))) }
            open = []
        }
        for line in lines {
            let t = line.trimmingCharacters(in: .whitespaces)
            if let mine = code {
                if t.hasPrefix(fence), t.allSatisfy({ $0 == fence.first }) { blocks.append(.code(mine.joined(separator: "\n"))); code = nil } else { code = mine + [line] }
                continue
            }
            if t.hasPrefix("```") || t.hasPrefix("~~~") { close(); fence = String(t.prefix(3)); code = []; continue }
            if t.isEmpty { close(); continue }
            let hashes = t.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), t.dropFirst(hashes).hasPrefix(" ") { close(); blocks.append(.heading(hashes, t.dropFirst(hashes).trimmingCharacters(in: .whitespaces))); continue }
            if t.count >= 3, Set(t).count == 1, "-*_".contains(t.first!) { close(); blocks.append(.rule); continue }
            if t.hasPrefix(">") {
                close()
                let said = t.dropFirst().trimmingCharacters(in: .whitespaces)
                if case .quote(let before)? = blocks.last { blocks[blocks.count - 1] = .quote(before + "\n" + said) } else { blocks.append(.quote(said)) }
                continue
            }
            let depth = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if let (number, rest) = Self.marker(t) {
                close()
                var said = rest, done: Bool?
                for (box, on) in [("[ ] ", false), ("[x] ", true), ("[X] ", true)] where said.hasPrefix(box) { said.removeFirst(4); done = on }
                blocks.append(.item(depth: min(depth / 2, 3), number: number, done: done, said))
                continue
            }
            // An indented line right under a list item belongs to it.
            if open.isEmpty, depth >= 2, case .item(let d, let n, let done, let said)? = blocks.last { blocks[blocks.count - 1] = .item(depth: d, number: n, done: done, said + " " + t); continue }
            open.append(t)
        }
        close()
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
    }

    private static func marker(_ t: String) -> (String?, String)? {
        for m in ["- ", "* ", "+ ", "• "] where t.hasPrefix(m) { return (nil, t.dropFirst(2).trimmingCharacters(in: .whitespaces)) }
        let digits = t.prefix { $0.isNumber }
        guard (1...3).contains(digits.count), let mark = t.dropFirst(digits.count).first, mark == "." || mark == ")", t.dropFirst(digits.count + 1).hasPrefix(" ") else { return nil }
        return (String(digits), t.dropFirst(digits.count + 1).trimmingCharacters(in: .whitespaces))
    }
}

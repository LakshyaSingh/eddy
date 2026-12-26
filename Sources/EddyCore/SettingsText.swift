import Foundation

/// Changes single values in settings files and leaves every other character alone, comments and order included.
enum SettingsText {
    enum Trouble: Error { case shape }

    // MARK: JSON

    /// Where a member of an object stands: the whole of it, and its value.
    private struct Member { let name: String, all: Range<Int>, value: Range<Int> }

    /// The raw text of `parent.key`, or nil when it is not there.
    static func json(_ text: String, _ parent: String, _ key: String) throws -> String? {
        guard !text.allSatisfy(\.isWhitespace) else { return nil }
        let b = Array(text.utf8)
        guard let p = try members(b, object(b)).first(where: { $0.name == parent }) else { return nil }
        guard b[p.value.lowerBound] == UInt8(ascii: "{") else { throw Trouble.shape }
        return try members(b, p.value).first { $0.name == key }.map { String(decoding: b[$0.value], as: UTF8.self) }
    }

    /// Sets `parent.key` to a raw value, or takes it out when the value is nil.
    static func json(_ text: String, _ parent: String, _ key: String, set raw: String?) throws -> String {
        var b = Array((text.allSatisfy(\.isWhitespace) ? "{}\n" : text).utf8)
        let root = try object(b)
        guard let p = try members(b, root).first(where: { $0.name == parent }) else {
            guard let raw else { return text }
            try insert(quoted(parent) + ": {\n    " + quoted(key) + ": " + raw + "\n  }", into: root, indent: "  ", &b)
            return String(decoding: b, as: UTF8.self)
        }
        guard b[p.value.lowerBound] == UInt8(ascii: "{") else { throw Trouble.shape }
        let all = try members(b, p.value)
        if let i = all.firstIndex(where: { $0.name == key }) {
            if let raw { b.replaceSubrange(all[i].value, with: Array(raw.utf8)) } else if all.count == 1 {
                b.replaceSubrange((p.value.lowerBound + 1)..<(p.value.upperBound - 1), with: [])
            } else if i > 0 { b.removeSubrange(all[i - 1].all.upperBound..<all[i].all.upperBound) } else { b.removeSubrange(all[0].all.lowerBound..<all[1].all.lowerBound) }
        } else if let raw { try insert(quoted(key) + ": " + raw, into: p.value, indent: "    ", &b) }
        return String(decoding: b, as: UTF8.self)
    }

    static func jsonHolds(_ text: String, _ key: String, _ element: [String: String]) throws -> Bool {
        let b = Array(text.utf8)
        return try elements(b, key).contains { same(b, $0, element) }
    }

    /// Adds an element to a list at the top of the file, or takes it out.
    static func jsonList(_ text: String, _ key: String, _ element: [String: String], on: Bool) throws -> String {
        var b = Array((text.allSatisfy(\.isWhitespace) ? "{}\n" : text).utf8)
        let raw = "{ " + element.sorted { $0.key < $1.key }.map { quoted($0.key) + ": " + quoted($0.value) }.joined(separator: ", ") + " }"
        let root = try object(b), all = try elements(b, key), mine = all.firstIndex { same(b, $0, element) }
        guard (mine != nil) != on else { return text }
        if let i = mine {
            if all.count == 1 { b.removeSubrange(all[0]) } else if i > 0 { b.removeSubrange(all[i - 1].upperBound..<all[i].upperBound) } else { b.removeSubrange(all[0].lowerBound..<all[1].lowerBound) }
        } else if let last = all.last { b.insert(contentsOf: Array((", " + raw).utf8), at: last.upperBound) } else if let list = try members(b, root).first(where: { $0.name == key }) {
            b.replaceSubrange(list.value, with: Array(("[" + raw + "]").utf8))
        } else { try insert(quoted(key) + ": [" + raw + "]", into: root, indent: "  ", &b) }
        return String(decoding: b, as: UTF8.self)
    }

    private static func same(_ b: [UInt8], _ r: Range<Int>, _ element: [String: String]) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(b[r]))) as? [String: String] == element
    }

    private static func elements(_ b: [UInt8], _ key: String) throws -> [Range<Int>] {
        guard !b.allSatisfy({ [32, 9, 10, 13].contains($0) }), let list = try members(b, object(b)).first(where: { $0.name == key }) else { return [] }
        guard b[list.value.lowerBound] == UInt8(ascii: "[") else { throw Trouble.shape }
        var out: [Range<Int>] = [], i = list.value.lowerBound + 1
        while true {
            space(b, &i)
            guard i < list.value.upperBound - 1 else { return out }
            if b[i] == UInt8(ascii: ",") { i += 1; continue }
            let from = i
            try value(b, &i)
            guard i > from else { throw Trouble.shape }
            out.append(from..<i)
        }
    }

    static func quoted(_ s: String) -> String {
        String(decoding: (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed, .withoutEscapingSlashes])) ?? Data(), as: UTF8.self)
    }

    private static func insert(_ member: String, into object: Range<Int>, indent: String, _ b: inout [UInt8]) throws {
        if let last = try members(b, object).last { b.insert(contentsOf: Array((",\n" + indent + member).utf8), at: last.all.upperBound) } else {
            let close = String(indent.dropLast(2))
            b.replaceSubrange((object.lowerBound + 1)..<(object.upperBound - 1), with: Array(("\n" + indent + member + "\n" + close).utf8))
        }
    }

    private static func space(_ b: [UInt8], _ i: inout Int) { while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 } }

    private static func string(_ b: [UInt8], _ i: inout Int) throws {
        guard i < b.count, b[i] == UInt8(ascii: "\"") else { throw Trouble.shape }
        i += 1
        while i < b.count, b[i] != UInt8(ascii: "\"") { i += b[i] == UInt8(ascii: "\\") ? 2 : 1 }
        guard i < b.count else { throw Trouble.shape }
        i += 1
    }

    private static func value(_ b: [UInt8], _ i: inout Int) throws {
        guard i < b.count else { throw Trouble.shape }
        if b[i] == UInt8(ascii: "\"") { return try string(b, &i) }
        var depth = 0
        while i < b.count {
            switch b[i] {
            case UInt8(ascii: "\""): try string(b, &i); continue
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                if depth == 0 { return }
                depth -= 1
                if depth == 0 { i += 1; return }
            case UInt8(ascii: ","), 32, 9, 10, 13: if depth == 0 { return }
            default: break
            }
            i += 1
        }
        if depth > 0 { throw Trouble.shape }
    }

    private static func object(_ b: [UInt8]) throws -> Range<Int> {
        var i = 0
        space(b, &i)
        guard i < b.count, b[i] == UInt8(ascii: "{") else { throw Trouble.shape }
        let from = i
        try value(b, &i)
        return from..<i
    }

    private static func members(_ b: [UInt8], _ object: Range<Int>) throws -> [Member] {
        var out: [Member] = [], i = object.lowerBound + 1
        while true {
            space(b, &i)
            guard i < object.upperBound - 1 else { return out }
            if b[i] == UInt8(ascii: ",") { i += 1; continue }
            let from = i
            try string(b, &i)
            guard let name = try? JSONSerialization.jsonObject(with: Data(b[from..<i]), options: .fragmentsAllowed) as? String else { throw Trouble.shape }
            space(b, &i)
            guard i < b.count, b[i] == UInt8(ascii: ":") else { throw Trouble.shape }
            i += 1
            space(b, &i)
            let at = i
            try value(b, &i)
            guard i > at else { throw Trouble.shape }
            out.append(Member(name: name, all: from..<i, value: at..<i))
        }
    }

    // MARK: TOML

    /// A line that starts something: the header of a table, or a key with its value, which can run over several lines.
    struct Row { let header: Bool, array: Bool, path: [String], lines: Range<Int> }

    static func rows(_ lines: [String]) throws -> [Row] {
        var out: [Row] = [], i = 0
        while i < lines.count {
            let t = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty || t.hasPrefix("#") { i += 1; continue }
            if t.hasPrefix("[") {
                let array = t.hasPrefix("[["), (path, rest) = try keys(String(t.dropFirst(array ? 2 : 1)))
                guard rest.hasPrefix(array ? "]]" : "]") else { throw Trouble.shape }
                out.append(Row(header: true, array: array, path: path, lines: i..<(i + 1)))
                i += 1
                continue
            }
            let (path, rest) = try keys(t)
            guard rest.hasPrefix("=") else { throw Trouble.shape }
            var state = Reach(), end = i
            state.read(String(rest.dropFirst()))
            while state.open {
                end += 1
                guard end < lines.count else { throw Trouble.shape }
                state.read(lines[end])
            }
            out.append(Row(header: false, array: false, path: path, lines: i..<(end + 1)))
            i = end + 1
        }
        return out
    }

    /// Follows a value until its brackets and long strings are closed.
    private struct Reach {
        var depth = 0, long: Character?
        var open: Bool { depth > 0 || long != nil }
        mutating func read(_ line: String) {
            let c = Array(line)
            var i = 0
            func triple(_ q: Character) -> Bool { i + 2 < c.count && c[i] == q && c[i + 1] == q && c[i + 2] == q }
            while i < c.count {
                if let q = long {
                    if q == "\"", c[i] == "\\" { i += 2 } else if triple(q) { long = nil; i += 3; while i < c.count, c[i] == q { i += 1 } } else { i += 1 }
                    continue
                }
                switch c[i] {
                case "#": return
                case "\"", "'":
                    let q = c[i]
                    if triple(q) { long = q; i += 3; continue }
                    i += 1
                    while i < c.count, c[i] != q { i += q == "\"" && c[i] == "\\" ? 2 : 1 }
                case "[", "{": depth += 1
                case "]", "}": depth -= 1
                default: break
                }
                i += 1
            }
        }
    }

    /// Reads `a."b.c".d` and says what comes after it.
    private static func keys(_ s: String) throws -> ([String], Substring) {
        var rest = Substring(s), out: [String] = []
        while true {
            rest = rest.drop { $0 == " " || $0 == "\t" }
            if let q = rest.first, q == "\"" || q == "'" {
                var i = rest.index(after: rest.startIndex)
                while i < rest.endIndex, rest[i] != q { i = rest.index(i, offsetBy: q == "\"" && rest[i] == "\\" ? 2 : 1, limitedBy: rest.endIndex) ?? rest.endIndex }
                guard i < rest.endIndex else { throw Trouble.shape }
                let raw = rest[rest.startIndex...i]
                if q == "'" { out.append(String(raw.dropFirst().dropLast())) } else {
                    guard let name = try? JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed) as? String else { throw Trouble.shape }
                    out.append(name)
                }
                rest = rest[rest.index(after: i)...]
            } else {
                let name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber) || $0 == "_" || $0 == "-" }
                guard !name.isEmpty else { throw Trouble.shape }
                out.append(String(name))
                rest = rest[name.endIndex...]
            }
            rest = rest.drop { $0 == " " || $0 == "\t" }
            guard rest.first == "." else { return (out, rest) }
            rest = rest.dropFirst()
        }
    }

    /// The rows that belong to a table, without its header. An empty path is the top of the file.
    static func table(_ rows: [Row], _ path: [String]) -> (header: Row?, rows: ArraySlice<Row>)? {
        let from: Int
        if path.isEmpty { from = 0 } else {
            guard let h = rows.firstIndex(where: { $0.header && !$0.array && $0.path == path }) else { return nil }
            from = h + 1
        }
        let to = rows[from...].firstIndex(where: \.header) ?? rows.count
        return (path.isEmpty ? nil : rows[from - 1], rows[from..<to])
    }

    /// The line of `enabled` in a table that is there, or nil.
    static func enabled(_ text: String, _ path: [String]) throws -> String? {
        let lines = text.components(separatedBy: "\n")
        guard let t = table(try rows(lines), path) else { throw Trouble.shape }
        return t.rows.first { $0.path == ["enabled"] }.map { lines[$0.lines.lowerBound] }
    }

    /// Replaces the line of `enabled` in a table, or takes it out when nil.
    static func enabled(_ text: String, _ path: [String], set line: String?) throws -> String {
        var lines = text.components(separatedBy: "\n")
        guard let t = table(try rows(lines), path), let header = t.header else { throw Trouble.shape }
        if let row = t.rows.first(where: { $0.path == ["enabled"] }) {
            guard row.lines.count == 1 else { throw Trouble.shape }
            lines.replaceSubrange(row.lines, with: line.map { [$0] } ?? [])
        } else if let line { lines.insert(line, at: header.lines.upperBound) }
        return lines.joined(separator: "\n")
    }

    static func holds(_ text: String, _ path: [String], _ key: String, _ name: String) throws -> Bool {
        try names(text, path, key).contains(name)
    }

    /// What a list holds.
    static func names(_ text: String, _ path: [String], _ key: String) throws -> [String] {
        let lines = text.components(separatedBy: "\n")
        guard let row = table(try rows(lines), path)?.rows.first(where: { $0.path == [key] }) else { return [] }
        return strings(lines[row.lines].joined(separator: "\n")).map(\.name)
    }

    /// Puts a name into a list, or takes it out. Makes the table and the list when they are missing.
    static func list(_ text: String, _ path: [String], _ key: String, _ name: String, on: Bool) throws -> String {
        guard try holds(text, path, key, name) != on else { return text }
        var lines = text.components(separatedBy: "\n")
        let rows = try rows(lines)
        // The same table written another way, such as `skills.disabled = […]`, would clash with a new one.
        if let first = path.first, rows.prefix(while: { !$0.header }).contains(where: { $0.path.first == first }) { throw Trouble.shape }
        if let row = table(rows, path)?.rows.first(where: { $0.path == [key] }) {
            var value = lines[row.lines].joined(separator: "\n")
            if on {
                guard let eq = value.firstIndex(of: "="), let open = value[eq...].firstIndex(of: "["), value[value.index(after: eq)..<open].allSatisfy(\.isWhitespace) else { throw Trouble.shape }
                let after = value[value.index(after: open)...], empty = after.first { !$0.isWhitespace } == "]"
                value.insert(contentsOf: quoted(name) + (empty ? "" : ", "), at: value.index(after: open))
            } else if let spot = strings(value).first(where: { $0.name == name }) {
                var end = spot.range.upperBound
                let comma = value[end...].firstIndex { !$0.isWhitespace }
                if let comma, value[comma] == "," {
                    end = value.index(after: comma)
                    while end < value.endIndex, value[end] == " " { end = value.index(after: end) }
                    value.removeSubrange(spot.range.lowerBound..<end)
                } else {
                    // The last one: the comma before it goes too.
                    var from = spot.range.lowerBound
                    if let before = value[..<from].lastIndex(where: { !$0.isWhitespace }), value[before] == "," { from = before }
                    value.removeSubrange(from..<end)
                }
            }
            lines.replaceSubrange(row.lines, with: value.components(separatedBy: "\n"))
        } else if on {
            let line = "\(key) = [\(quoted(name))]"
            if path.isEmpty {
                let top = rows.prefix { !$0.header }.last?.lines.upperBound
                if let top { lines.insert(line, at: top) } else { lines.insert(contentsOf: [line, ""], at: 0) }
            } else if let header = table(rows, path)?.header { lines.insert(line, at: header.lines.upperBound) } else {
                return append(text, "[\(path.joined(separator: "."))]\n\(line)\n")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func append(_ text: String, _ block: String) -> String {
        text.isEmpty ? block : text + (text.hasSuffix("\n") ? "\n" : "\n\n") + block
    }

    /// The plain strings in a piece of TOML, comments left out.
    private static func strings(_ s: String) -> [(name: String, range: Range<String.Index>)] {
        var out: [(String, Range<String.Index>)] = [], i = s.startIndex
        while i < s.endIndex {
            if s[i] == "#" { i = s[i...].firstIndex(of: "\n") ?? s.endIndex; continue }
            guard s[i] == "\"" || s[i] == "'" else { i = s.index(after: i); continue }
            let q = s[i], from = i
            i = s.index(after: i)
            while i < s.endIndex, s[i] != q { i = s.index(i, offsetBy: q == "\"" && s[i] == "\\" ? 2 : 1, limitedBy: s.endIndex) ?? s.endIndex }
            guard i < s.endIndex else { break }
            let end = s.index(after: i)
            let name = q == "'" ? String(s[from..<end].dropFirst().dropLast()) : (try? JSONSerialization.jsonObject(with: Data(s[from..<end].utf8), options: .fragmentsAllowed) as? String) ?? ""
            out.append((name, from..<end))
            i = end
        }
        return out
    }
}

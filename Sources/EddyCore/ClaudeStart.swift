import Foundation

/// Adds up what Claude Code loads before the first reply of a session, from the rows it writes down before asking.
enum ClaudeStart {
    /// More than this typed or pasted before the first reply, and the first request says little about what the agent itself loads.
    private static let most = 40_000

    static func read(_ line: UnsafeRawBufferPointer, into r: inout FileRecord) {
        if line.contains("\"type\":\"user\"") {
            var s = r.start ?? StartLoad()
            s.typed += line.count
            // The rest of an earlier conversation is not a fresh start.
            if s.typed > most || line.contains("\"isCompactSummary\":true") { s = StartLoad(closed: true) }
            r.start = s
            return
        }
        let isShape = line.contains("\"type\":\"api-request-shape\"")
        guard isShape || line.contains("\"type\":\"attachment\""), let d = line.json else { return }
        var s = r.start ?? StartLoad()
        func add(_ kind: StartLoad.Part.Kind, _ name: String, _ chars: Int) {
            guard chars > 0 else { return }
            if let i = s.parts.firstIndex(where: { $0.kind == kind && $0.name == name }) { s.parts[i].chars += chars } else { s.parts.append(.init(kind: kind, name: name, chars: chars)) }
        }
        if isShape {
            // Each request repeats it. The first holds the exact tools and system text that were sent.
            guard s.shaped != true, let shape = d["shape"] as? [String: Any] else { return }
            s.shaped = true
            s.parts.removeAll { $0.kind == .system }
            add(.system, "", length(shape["system"]))
            for tool in shape["tools"] as? [[String: Any]] ?? [] {
                // A deferred tool is only a name until the agent looks it up.
                guard tool["defer_loading"] as? Bool != true, let name = tool["name"] as? String else { continue }
                if let server = server(name) { add(.connector, server, length(tool)) } else { add(.tool, name, length(tool)) }
            }
        } else if let a = d["attachment"] as? [String: Any] {
            switch a["type"] as? String {
            case "prompt_snapshot":
                if !s.parts.contains(where: { $0.kind == .system }) { add(.system, "", length(a["systemPrompt"])) }
            case "skill_listing":
                for (name, chars) in skills(a["content"] as? String ?? "", names: a["names"] as? [String] ?? []) { add(.skill, name, chars) }
            case "deferred_tools_delta":
                for name in a["addedNames"] as? [String] ?? [] { if let server = server(name) { add(.connector, server, name.count + 1) } else { add(.tool, name, name.count + 1) } }
            case "mcp_instructions_delta":
                for (name, block) in zip(a["addedNames"] as? [String] ?? [], a["addedBlocks"] as? [String] ?? []) {
                    let id = String(name.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
                    add(.connector, id, block.count)
                    // Connectors from claude.ai go by an id. Their text says what they are called.
                    if let given = PromptText.between(block, "This connector is named \"", "\""), given.count < 60, given != block { s.names = s.names ?? [:]; s.names![id] = given }
                }
            case "agent_listing_delta": add(.agents, "", length(a["addedLines"]))
            case "instructions":
                for f in a["files"] as? [[String: Any]] ?? [] { add(.instructions, ((f["path"] as? String ?? "") as NSString).lastPathComponent, (f["content"] as? String ?? "").count) }
            default: return
            }
        }
        r.start = s
    }

    /// The first real request ends the count.
    static func close(_ id: String, _ time: Double, _ prompt: Int, _ session: String?, _ r: inout FileRecord) {
        // Small requests on the side, such as one for a title, come before some first replies.
        guard prompt >= 3000 else { return }
        guard session == nil || session == r.session else { r.start = StartLoad(closed: true); return }
        var s = r.start ?? StartLoad()
        s.id = id
        s.time = time
        s.total = prompt
        s.closed = true
        r.start = s
    }

    /// `mcp__github__create_issue` belongs to `github`.
    static func server(_ tool: String) -> String? {
        guard tool.hasPrefix("mcp__") else { return nil }
        let rest = tool.dropFirst(5)
        guard let end = rest.range(of: "__") else { return String(rest) }
        return String(rest[..<end.lowerBound])
    }

    /// Splits the list Claude is given, "- name: what it is for" each, some over several lines.
    static func skills(_ text: String, names: [String]) -> [(String, Int)] {
        let known = Set(names)
        var out: [(String, Int)] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("- ") {
                let rest = line.dropFirst(2)
                // Names from plugins hold a colon of their own.
                let name = rest.range(of: ": ").map { String(rest[..<$0.lowerBound]) } ?? String(rest)
                if known.isEmpty ? !name.contains(" ") : known.contains(name) { out.append((name, line.count + 1)); continue }
            }
            if !out.isEmpty { out[out.count - 1].1 += line.count + 1 }
        }
        return out
    }

    /// The characters in every text of a value, names of fields included.
    static func length(_ v: Any?) -> Int {
        switch v {
        case let s as String: s.count
        case let a as [Any]: a.reduce(0) { $0 + length($1) }
        case let d as [String: Any]: d.reduce(0) { $0 + $1.key.count + 4 + length($1.value) }
        case nil: 0
        default: 4
        }
    }
}

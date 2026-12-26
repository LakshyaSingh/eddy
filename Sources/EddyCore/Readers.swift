import Foundation

/// A read-only view over a log file that walks it line by line without copying.
struct Lines {
    static func forEach(in data: Data, from start: Int = 0, _ body: (UnsafeRawBufferPointer) -> Void) -> Int {
        data.withUnsafeBytes { all in
            guard let base = all.baseAddress else { return 0 }
            var at = start
            while at < all.count, let nl = memchr(base + at, 10, all.count - at) {
                let end = base.distance(to: UnsafeRawPointer(nl))
                if end > at { body(UnsafeRawBufferPointer(start: base + at, count: end - at)) }
                at = end + 1
            }
            // An unfinished last line is left for the next read.
            return at
        }
    }
}

extension UnsafeRawBufferPointer {
    func contains(_ needle: StaticString) -> Bool {
        memmem(baseAddress!, count, needle.utf8Start, needle.utf8CodeUnitCount) != nil
    }

    var json: [String: Any]? {
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: baseAddress!), count: count, deallocator: .none)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Parses `2026-12-25T08:48:36.971Z`. Date formatters are far too slow for this many rows.
func parseTime(_ s: String?) -> Double? {
    guard let s else { return nil }
    let u = Array(s.utf8)
    guard u.count >= 19 else { return nil }
    func n(_ from: Int, _ count: Int) -> Int {
        var v = 0
        for i in from..<from + count { v = v * 10 + Int(u[i]) - 48 }
        return v
    }
    var t = tm()
    t.tm_year = Int32(n(0, 4) - 1900)
    t.tm_mon = Int32(n(5, 2) - 1)
    t.tm_mday = Int32(n(8, 2))
    t.tm_hour = Int32(n(11, 2))
    t.tm_min = Int32(n(14, 2))
    t.tm_sec = Int32(n(17, 2))
    let fraction = u.count >= 23 && u[19] == 46 ? Double(n(20, 3)) / 1000 : 0
    // Nearly all are UTC. A few logs write the zone out: `+02:00`.
    var zone = 0.0
    if u.count >= 25, u[u.count - 3] == 58, u[u.count - 6] == 43 || u[u.count - 6] == 45 {
        zone = Double(n(u.count - 5, 2) * 3600 + n(u.count - 2, 2) * 60) * (u[u.count - 6] == 45 ? -1 : 1)
    }
    return Double(timegm(&t)) + fraction - zone
}

func snippet(_ text: String) -> String {
    let flat = text.split(whereSeparator: \.isWhitespace).prefix(16).joined(separator: " ")
    return flat.count > 90 ? String(flat.prefix(89)) + "…" : flat
}

// MARK: - Claude Code

enum ClaudeReader {
    static func read(_ data: Data, into r: inout FileRecord) {
        var index: [String: Int] = [:]
        for (i, e) in r.entries.enumerated() { index[e.id] = i }

        let wantsStart = !r.isSubagent
        r.offset = Lines.forEach(in: data, from: r.offset) { line in
            if wantsStart, r.start?.closed != true { ClaudeStart.read(line, into: &r) }
            if line.contains("\"type\":\"assistant\"") {
                if let d = line.json, d["type"] as? String == "assistant" { assistant(d, &r, &index) }
            } else if line.contains("\"type\":\"user\"") {
                // Tool results are logged as user rows and hold most of the bytes.
                if line.contains("\"type\":\"tool_result\"") { return }
                if let d = line.json, d["type"] as? String == "user" { user(d, &r, &index) }
            } else if line.contains("\"type\":\"queued_command\"") {
                guard let d = line.json, let a = d["attachment"] as? [String: Any], a["commandMode"] as? String == "prompt",
                      (a["origin"] as? [String: Any])?["kind"] as? String == "human",
                      let time = parseTime(d["timestamp"] as? String) else { return }
                prompt(id: a["source_uuid"] as? String ?? d["uuid"] as? String ?? "", time, d["cwd"] as? String, &r, &index)
            } else if line.contains("\"type\":\"custom-title\"") {
                if let t = line.json?["customTitle"] as? String { r.title = t }
            } else if line.contains("\"type\":\"relocated\"") {
                // The session was moved to another folder, and Claude Code files it there from now on.
                if let moved = line.json?["relocatedCwd"] as? String { r.cwd = moved }
            }
        }
    }

    private static func assistant(_ d: [String: Any], _ r: inout FileRecord, _ index: inout [String: Int]) {
        guard let m = d["message"] as? [String: Any], let u = m["usage"] as? [String: Any],
              let model = m["model"] as? String, model != "<synthetic>",
              let id = m["id"] as? String, let time = parseTime(d["timestamp"] as? String) else { return }
        let cwd = d["cwd"] as? String
        if r.cwd == nil { r.cwd = cwd }
        for b in m["content"] as? [[String: Any]] ?? [] {
            guard let name = b["name"] as? String else { continue }
            if name == "Skill", let skill = (b["input"] as? [String: Any])?["skill"] as? String { use("skill:" + skill, time, &r) }
            if let server = ClaudeStart.server(name) { use("server:" + server, time, &r) }
        }

        let writes = int(u["cache_creation_input_tokens"])
        let long = int((u["cache_creation"] as? [String: Any])?["ephemeral_1h_input_tokens"])
        let tokens = Tokens(input: int(u["input_tokens"]), output: int(u["output_tokens"]), cacheRead: int(u["cache_read_input_tokens"]),
                            cacheWrite: max(0, writes - long), cacheWriteLong: long)
        let at: Int
        if let known = index[id] {
            at = known
            r.entries[at].tokens.formMax(tokens)
        } else {
            at = r.entries.count
            index[id] = at
            var e = RawEntry(id: id, time: time, kind: .meteredReply, model: Pricing.canonical(model), tokens: tokens, cwd: cwd,
                             effort: d["effort"] as? String ?? Pricing.effort(in: model))
            if u["speed"] as? String == "fast" { e.multiplier *= 2 }
            if u["inference_geo"] as? String == "us" { e.multiplier *= 1.1 }
            r.entries.append(e)
        }
        if !r.isSubagent, r.start?.closed != true { ClaudeStart.close(id, time, tokens.prompt, d["sessionId"] as? String, &r) }
        r.entries[at].searches = max(r.entries[at].searches, int((u["server_tool_use"] as? [String: Any])?["web_search_requests"]))
    }

    private static func user(_ d: [String: Any], _ r: inout FileRecord, _ index: inout [String: Int]) {
        if r.cwd == nil { r.cwd = d["cwd"] as? String }
        guard let time = parseTime(d["timestamp"] as? String), let text = typed(d) else { return }
        let start = text.drop(while: \.isWhitespace)
        if r.firstPrompt == nil, !start.isEmpty, !start.hasPrefix("<") { r.firstPrompt = snippet(String(start)) }
        if let command = PromptText.between(text, "<command-name>", "</command-name>") {
            use("skill:" + command.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n")), time, &r)
        }
        prompt(id: d["uuid"] as? String ?? "", time, d["cwd"] as? String, &r, &index)
    }

    private static func use(_ what: String, _ time: Double, _ r: inout FileRecord) {
        r.lastUse = r.lastUse ?? [:]
        r.lastUse![what] = max(r.lastUse![what] ?? 0, time)
    }

    /// The text of a row the person typed, or nil when the app wrote it.
    static func typed(_ d: [String: Any]) -> String? {
        guard d["isMeta"] as? Bool != true, d["isSidechain"] as? Bool != true, d["isCompactSummary"] as? Bool != true,
              let content = (d["message"] as? [String: Any])?["content"] else { return nil }
        let text = content as? String
            ?? (content as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: " ")
        let start = text.drop(while: \.isWhitespace)
        if let origin = d["origin"] as? [String: Any] { return origin["kind"] as? String == "human" ? text : nil }
        // Older rows carry no origin; app-injected text is wrapped in tags.
        return start.hasPrefix("[Request interrupted") || (start.hasPrefix("<") && !start.hasPrefix("<command-message>")) ? nil : text
    }

    private static func prompt(id: String, _ time: Double, _ cwd: String?, _ r: inout FileRecord, _ index: inout [String: Int]) {
        guard !id.isEmpty, index[id] == nil else { return }
        index[id] = r.entries.count
        r.entries.append(RawEntry(id: id, time: time, kind: .prompt, cwd: cwd))
    }
}

/// Finds the skills and tool servers a call mentions. Codex and Grok Build don't name them in a field of their own.
enum Used {
    nonisolated(unsafe) private static let skill = #/skills/([A-Za-z0-9._-]+)/SKILL\.md/#
    nonisolated(unsafe) private static let server = #/mcp__([A-Za-z0-9-]+(?:_[A-Za-z0-9-]+)*)__/#
    nonisolated(unsafe) private static let namespace = #/"namespace":\s?"([^"]+)"/#
    nonisolated(unsafe) private static let stamp = #/"timestamp":\s?"([^"]+)"/#

    static func note(_ line: UnsafeRawBufferPointer, at time: Double? = nil, into r: inout FileRecord) {
        guard line.contains("SKILL.md") || line.contains("mcp__") || line.contains("\"namespace\"") else { return }
        let s = String(decoding: line, as: UTF8.self)
        guard let time = time ?? s.firstMatch(of: stamp).flatMap({ parseTime(String($0.1)) }) else { return }
        for what in s.matches(of: skill).map({ "skill:" + $0.1 }) + s.matches(of: server).map({ "server:" + $0.1 }) + s.matches(of: namespace).map({ "server:" + $0.1.replacing("mcp__", with: "") }) {
            r.lastUse = r.lastUse ?? [:]
            r.lastUse![what] = max(r.lastUse![what] ?? 0, time)
        }
    }
}

// MARK: - Codex

enum CodexReader {
    /// Codex files are small, so each is read whole.
    static func read(_ data: Data, into r: inout FileRecord) {
        r.entries = []
        r.isImport = false
        var model = "", cwd: String?, turn = "", native = true
        var last = Tokens(), hasRecords = false, named = false
        var effort: String?, tier: String?, own = r.session
        var replay = Replay()
        r.start = nil
        var seen = Set<String>()
        var legacy: [RawEntry] = []

        func usage(_ u: [String: Any]) -> Tokens {
            let read = int(u["cached_input_tokens"]), write = int(u["cache_write_input_tokens"])
            return Tokens(input: max(0, int(u["input_tokens"]) - read - write), output: int(u["output_tokens"]), cacheRead: read, cacheWrite: write)
        }

        _ = Lines.forEach(in: data) { line in
            if line.contains("tool_call\"") || line.contains("function_call\"") { Used.note(line, into: &r) }
            // Skip bulk rows (message bodies, tool output) before decoding.
            guard line.contains("\"session_meta\"") || line.contains("\"turn_context\"") || line.contains("\"token_") || line.contains("\"task_started\"")
                || line.contains("\"role\":\"user\"") || line.contains("\"thread_settings_applied\"") else { return }
            guard let d = line.json, let p = d["payload"] as? [String: Any], let time = parseTime(d["timestamp"] as? String) else { return }
            switch (d["type"] as? String, p["type"] as? String) {
            case ("session_meta", _):
                // A fork copies its parent's rows after its own, that one included.
                guard !named else { return }
                named = true
                r.session = p["id"] as? String ?? r.session
                cwd = p["cwd"] as? String
                r.cwd = cwd
                own = r.session
                r.isSubagent = (p["source"] as? [String: Any])?["subagent"] != nil
                replay = Replay(p, at: time)
                // Its work belongs to the session that started it.
                if r.isSubagent, let parent = replay.parent { r.session = parent }
                r.forkOf = replay.parent
            case ("turn_context", _):
                model = Pricing.canonical(p["model"] as? String ?? model)
                effort = p["effort"] as? String ?? (p["model"] as? String).flatMap(Pricing.effort) ?? effort
                cwd = p["cwd"] as? String ?? cwd
            case ("event_msg", "thread_settings_applied"):
                // Without a tier it is the standard one.
                tier = (p["thread_settings"] as? [String: Any])?["service_tier"] as? String
            case ("event_msg", "task_started"):
                turn = p["turn_id"] as? String ?? ""
                // Sessions Codex imported from another agent replay that agent's turns. They are not Codex usage.
                native = !turn.hasPrefix("external-import")
                if !native { r.isImport = true } else if !r.isSubagent, seen.insert(turn).inserted {
                    r.entries.append(RawEntry(id: "codex-turn-" + turn, time: time, kind: .prompt, cwd: cwd))
                }
            case ("token_usage_record", _):
                guard native, let u = p["usage"] as? [String: Any], let id = p["response_id"] as? String, seen.insert(id).inserted else { return }
                hasRecords = true
                r.entries.append(RawEntry(id: id, time: time, kind: .meteredReply, model: model, tokens: usage(u), multiplier: Pricing.speed(tier, model), cwd: cwd, effort: effort))
            case ("event_msg", "token_count"):
                // Older Codex versions log only a running total.
                guard native, let u = (p["info"] as? [String: Any])?["total_token_usage"] as? [String: Any] else { return }
                let now = usage(u)
                guard now != last, now.total > 0 else { return }
                let step = now.total > last.total
                    ? Tokens(input: max(0, now.input - last.input), output: max(0, now.output - last.output),
                             cacheRead: max(0, now.cacheRead - last.cacheRead), cacheWrite: max(0, now.cacheWrite - last.cacheWrite))
                    : now
                last = now
                // What a fork copied was counted in the session it came from. The running total goes on from there.
                if replay.covers(time) { return }
                legacy.append(RawEntry(id: "\(own)-\(now.total)", time: time, kind: .meteredReply, model: model, tokens: step, multiplier: Pricing.speed(tier, model), cwd: cwd, effort: effort))
            case ("response_item", "message"):
                guard r.firstPrompt == nil, p["role"] as? String == "user" else { return }
                for block in p["content"] as? [[String: Any]] ?? [] {
                    guard let text = block["text"] as? String else { continue }
                    let start = text.drop(while: \.isWhitespace)
                    if !start.isEmpty, !start.hasPrefix("<"), !start.hasPrefix("#") { r.firstPrompt = snippet(text); break }
                }
            default: break
            }
        }
        if !hasRecords { r.entries += legacy }
        if !r.isSubagent, !r.isImport, r.forkOf == nil, let first = r.entries.first(where: { $0.tokens.prompt >= 3000 }) {
            r.start = StartLoad(id: first.id, time: first.time, total: first.tokens.prompt, closed: true)
        }
        r.offset = data.count
    }

    /// Tells the rows a forked session copied from its parent. They keep their old times, or are written out in one burst
    /// right after the session begins.
    struct Replay {
        private(set) var parent: String?
        private var began = 0.0, last = 0.0, over = true

        init() {}
        init(_ meta: [String: Any], at time: Double) {
            let spawn = ((meta["source"] as? [String: Any])?["subagent"] as? [String: Any])?["thread_spawn"] as? [String: Any]
            parent = meta["forked_from_id"] as? String ?? spawn?["parent_thread_id"] as? String
            began = parseTime(meta["timestamp"] as? String) ?? time
            last = began
            over = parent == nil
        }

        mutating func covers(_ time: Double) -> Bool {
            if over { return false }
            if time < began { return true }
            if time - last <= 1, time - began <= 5 { last = time; return true }
            over = true
            return false
        }
    }
}

// MARK: - Grok Build

enum GrokReader {
    /// Token usage exists only in the daemon's debug log, one row per model request and with no session on it.
    /// Each request is announced by `RunInference invocation=<turn>-…`, and turns are tied to sessions when routed.
    static func readLog(_ data: Data, into r: inout FileRecord) {
        r.entries = []
        var turns: [String: (session: String, model: String)] = [:]
        var recent: [String] = []

        r.offset = Lines.forEach(in: data) { line in
            if line.contains("turn-routing: Selected") {
                let s = String(decoding: line, as: UTF8.self)
                guard let brace = s.firstIndex(of: "{"),
                      let d = try? JSONSerialization.jsonObject(with: Data(s[brace...].utf8)) as? [String: Any],
                      let session = d["conversationId"] as? String, let turn = d["generationUUID"] as? String else { return }
                turns[turn] = (session, Pricing.canonical(d["modelId"] as? String ?? ""))
                recent.removeAll { $0 == turn }
                recent.append(turn)
            } else if line.contains("RunInference invocation=") {
                let s = String(decoding: line, as: UTF8.self)
                guard let eq = s.range(of: "RunInference invocation=") else { return }
                let turn = String(s[eq.upperBound...].prefix(36))
                guard turns[turn] != nil else { return }
                recent.removeAll { $0 == turn }
                recent.append(turn)
            } else if line.contains("cacheWriteTokens: "), line.contains("inputTokens: ") {
                let s = String(decoding: line, as: UTF8.self)
                guard let time = parseTime(String(s.prefix(24))) else { return }
                func field(_ name: String) -> Int {
                    guard let at = s.range(of: " \(name): ") else { return 0 }
                    return Int(s[at.upperBound...].prefix { $0.isNumber }) ?? 0
                }
                guard let at = s.range(of: "modelName: \"") else { return }
                let model = Pricing.canonical(String(s[at.upperBound...].prefix { $0 != "\"" }))
                let input = field("inputTokens"), read = field("cacheReadTokens"), write = field("cacheWriteTokens")
                let turn = recent.last { turns[$0]?.model == model } ?? recent.last
                let logged = String(s[at.upperBound...].prefix { $0 != "\"" })
                r.entries.append(RawEntry(
                    id: "grok-\(s.prefix(24))-\(input)", time: time, kind: .request, model: model,
                    tokens: Tokens(input: max(0, input - read - write), output: field("outputTokens"), cacheRead: read, cacheWrite: write),
                    session: turn.flatMap { turns[$0]?.session }, effort: Pricing.effort(in: logged)))
            }
        }
    }

    /// Transcripts hold the conversation. Only prompts are timestamped, so replies take the time of their prompt.
    static func readTranscript(_ data: Data, into r: inout FileRecord, fallback: Double) {
        r.entries = []
        var time = fallback, n = 0
        r.offset = Lines.forEach(in: data) { line in
            if line.contains("\"tool_use\"") { Used.note(line, at: time, into: &r) }
            guard let d = line.json, let role = d["role"] as? String else { return }
            let blocks = (d["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            n += 1
            let id = "grok-\(r.session)-\(n)"
            if role == "user" {
                let text = blocks.compactMap { $0["text"] as? String }.joined(separator: "\n")
                if let t = stamp(text) { time = t }
                if r.isSubagent { return }
                guard let q = text.range(of: "<user_query>") else { return }
                if r.firstPrompt == nil {
                    r.firstPrompt = snippet(text[q.upperBound...].replacingOccurrences(of: "</user_query>", with: ""))
                }
                r.entries.append(RawEntry(id: id, time: time, kind: .prompt))
            } else if role == "assistant" {
                r.entries.append(RawEntry(id: id, time: time, kind: .reply))
            }
        }
    }

    /// Parses `<timestamp>Saturday, Dec 12, 2026, 1:42 PM (UTC-8)</timestamp>`.
    static func stamp(_ text: String) -> Double? {
        guard let a = text.range(of: "<timestamp>"), let b = text.range(of: "</timestamp>", range: a.upperBound..<text.endIndex) else { return nil }
        let raw = text[a.upperBound..<b.lowerBound]
        guard let open = raw.range(of: " (UTC") else { return nil }
        let zone = raw[open.upperBound...].dropLast().replacingOccurrences(of: "−", with: "-")
        let hm = zone.split(separator: ":")
        let hours = Double(hm.first ?? "0") ?? 0
        let minutes = hm.count > 1 ? Double(hm[1]) ?? 0 : 0
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: Int(hours * 3600 + (zone.hasPrefix("-") ? -minutes : minutes) * 60))
        f.dateFormat = "EEEE, MMM d, yyyy, h:mm a"
        return f.date(from: String(raw[..<open.lowerBound]).replacingOccurrences(of: "\u{202F}", with: " "))?.timeIntervalSince1970
    }
}

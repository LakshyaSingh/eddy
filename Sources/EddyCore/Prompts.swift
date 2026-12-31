import Foundation

/// Something you typed to an agent.
public struct Prompt: Identifiable, Sendable, Codable {
    public let id: String
    public let time: Date
    public let agent: Agent
    /// Matches `Entry.session`.
    public let session: String
    public let text: String
    public init(id: String, time: Date, agent: Agent, session: String, text: String) {
        self.id = id; self.time = time; self.agent = agent; self.session = session; self.text = text
    }
}

/// One time Claude Code loaded a skill, or you typed its slash command.
public struct SkillUse: Sendable {
    public let skill: String
    public let time: Date
}

/// Reads what you typed from the same logs the totals come from. The text stays in memory: Eddy never writes it to disk.
public actor PromptStore {
    private struct File {
        var size = 0, modified = 0.0, offset = 0
        var prompts: [Prompt] = []
        var uses: [(id: String, use: SkillUse)] = []
        var summaries: [(id: String, session: String, time: Date)] = []
    }
    private let home: String
    private var files: [String: File] = [:]

    public init(home: String = NSHomeDirectory()) { self.home = home }

    /// Only files that changed since the last call are read again. The summaries are the times at which an agent replaced
    /// the older part of a session with a summary to make room, for each session.
    public func read() async -> (prompts: [Prompt], uses: [SkillUse], summaries: [String: [Date]]) {
        var jobs: [(agent: Agent, url: URL, file: File)] = []
        for (agent, url) in logs() {
            guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]), let size = v.fileSize, size > 0 else { continue }
            let modified = v.contentModificationDate?.timeIntervalSince1970 ?? 0
            var f = files[url.path] ?? File()
            if f.size == size, f.modified == modified { continue }
            if size < f.offset || agent != .claude { f = File() }
            f.size = size
            f.modified = modified
            jobs.append((agent, url, f))
        }
        await withTaskGroup(of: (String, File)?.self) { group in
            var queue = jobs.sorted { $0.file.size - $0.file.offset > $1.file.size - $1.file.offset }.makeIterator()
            func next() { if let j = queue.next() { group.addTask { Self.read(j.agent, j.url, j.file).map { (j.url.path, $0) } } } }
            for _ in 0..<max(2, ProcessInfo.processInfo.activeProcessorCount / 2) { next() }
            for await done in group { if let done { files[done.0] = done.1 }; next() }
        }
        // Resumed sessions copy earlier rows into a new file, so each row counts once.
        var seen = Set<String>()
        let all = files.sorted { $0.key < $1.key }.map(\.value)
        let prompts = all.flatMap(\.prompts).sorted { $0.time < $1.time }.filter { seen.insert($0.id).inserted }
        let uses = all.flatMap(\.uses).filter { seen.insert($0.id).inserted }.map(\.use)
        let summaries = Dictionary(grouping: all.flatMap(\.summaries).filter { seen.insert($0.id).inserted }, by: \.session).mapValues { $0.map(\.time).sorted() }
        return (prompts, uses, summaries)
    }

    private func logs() -> [(Agent, URL)] {
        func files(_ root: String, _ suffixes: [String]) -> [URL] {
            let base = URL(filePath: home).appending(path: root)
            guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return [] }
            return walker.compactMap { $0 as? URL }.filter { u in suffixes.contains { u.lastPathComponent.hasSuffix($0) } && !u.path.contains("/subagents/") }
        }
        return [".claude/projects", ".config/claude/projects"].flatMap { files($0, [".jsonl"]) }.map { (.claude, $0) }
            + [".codex/sessions", ".codex/archived_sessions"].flatMap { files($0, [".jsonl", ".jsonl.zst"]) }.map { (.codex, $0) }
            + files(".grok/agent-host-daemon/projects", [".jsonl"]).filter { $0.path.contains("/agent-transcripts/") }.map { (.grok, $0) }
            + files(".grok/sessions", ["updates.jsonl"]).map { (.grok, $0) }
    }

    private static func read(_ agent: Agent, _ url: URL, _ file: File) -> File? {
        guard var data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        var f = file
        var session = url.deletingPathExtension().lastPathComponent
        func add(_ id: String, _ time: Double, _ raw: String) {
            guard let text = PromptText.clean(raw), !Analysis.markers.contains(where: text.hasPrefix) else { return }
            f.prompts.append(Prompt(id: id, time: Date(timeIntervalSince1970: time), agent: agent, session: agent.rawValue + session, text: text))
        }
        func summary(_ id: String, _ time: Double) { f.summaries.append((id, agent.rawValue + session, Date(timeIntervalSince1970: time))) }
        switch agent {
        case .claude:
            f.offset = Lines.forEach(in: data, from: f.offset) { line in
                if line.contains("\"type\":\"assistant\"") {
                    guard line.contains("\"name\":\"Skill\""), let d = line.json, let time = parseTime(d["timestamp"] as? String) else { return }
                    for b in (d["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] where b["name"] as? String == "Skill" {
                        if let id = b["id"] as? String, let skill = (b["input"] as? [String: Any])?["skill"] as? String {
                            f.uses.append((id, SkillUse(skill: skill, time: Date(timeIntervalSince1970: time))))
                        }
                    }
                } else if line.contains("\"type\":\"user\"") {
                    if line.contains("\"type\":\"tool_result\"") { return }
                    guard let d = line.json, let id = d["uuid"] as? String, let time = parseTime(d["timestamp"] as? String),
                          let text = ClaudeReader.typed(d) else { return }
                    if let command = PromptText.between(text, "<command-name>", "</command-name>") {
                        f.uses.append((id, SkillUse(skill: command.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n")), time: Date(timeIntervalSince1970: time))))
                    }
                    add(id, time, text)
                } else if line.contains("\"type\":\"queued_command\"") {
                    guard let d = line.json, let a = d["attachment"] as? [String: Any], a["commandMode"] as? String == "prompt",
                          (a["origin"] as? [String: Any])?["kind"] as? String == "human", let time = parseTime(d["timestamp"] as? String),
                          let id = a["source_uuid"] as? String ?? d["uuid"] as? String, let text = a["prompt"] as? String else { return }
                    add(id, time, text)
                } else if line.contains("\"subtype\":\"compact_boundary\"") {
                    guard let d = line.json, d["subtype"] as? String == "compact_boundary", d["isSidechain"] as? Bool != true,
                          let id = d["uuid"] as? String, let time = parseTime(d["timestamp"] as? String) else { return }
                    summary(id, time)
                }
            }
        case .codex:
            if url.pathExtension == "zst" {
                guard let plain = try? Zstd.decompress(data) else { return nil }
                data = plain
            }
            var native = true, n = 0, named = false, replay = CodexReader.Replay()
            _ = Lines.forEach(in: data) { line in
                guard line.contains("\"session_meta\"") || line.contains("\"task_started\"") || line.contains("\"role\":\"user\"")
                    || line.contains("\"context_compacted\"") || line.contains("\"type\":\"compacted\""),
                      let d = line.json, let p = d["payload"] as? [String: Any] else { return }
                switch (d["type"] as? String, p["type"] as? String) {
                case ("session_meta", _):
                    guard !named else { return }
                    named = true
                    session = p["id"] as? String ?? session
                    replay = CodexReader.Replay(p, at: parseTime(d["timestamp"] as? String) ?? 0)
                    if (p["source"] as? [String: Any])?["subagent"] != nil { native = false }
                case ("event_msg", "task_started"): native = !(p["turn_id"] as? String ?? "").hasPrefix("external-import")
                case ("response_item", "message"):
                    guard native, p["role"] as? String == "user", let time = parseTime(d["timestamp"] as? String), !replay.covers(time) else { return }
                    for b in p["content"] as? [[String: Any]] ?? [] {
                        guard let text = b["text"] as? String, !text.drop(while: \.isWhitespace).hasPrefix("# AGENTS") else { continue }
                        n += 1
                        add("codex-\(session)-\(n)", time, text)
                    }
                case ("compacted", _), ("event_msg", "context_compacted"):
                    guard native, let time = parseTime(d["timestamp"] as? String), !replay.covers(time) else { return }
                    summary("codex-\(session)-\(time)", time)
                default: break
                }
            }
        case .grok:
            if url.lastPathComponent == "updates.jsonl" {
                session = url.deletingLastPathComponent().lastPathComponent
                // Nobody typed what a session told its helper.
                if GrokStores.isHelper(url) { return f }
                for p in GrokStores.prompts(data) { add("grok-\(session)-\(p.n)", p.time, p.text) }
                return f
            }
            var time = f.modified, n = 0
            _ = Lines.forEach(in: data) { line in
                guard let d = line.json, d["role"] as? String == "user" else { return }
                let text = ((d["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
                if let t = GrokReader.stamp(text) { time = t }
                n += 1
                if let query = PromptText.between(text, "<user_query>", "</user_query>") { add("grok-\(session)-\(n)", time, query) }
            }
        }
        return f
    }
}

enum PromptText {
    static func between(_ s: String, _ open: String, _ close: String) -> String? {
        guard let a = s.range(of: open) else { return nil }
        let end = s.range(of: close, range: a.upperBound..<s.endIndex)?.lowerBound ?? s.endIndex
        return String(s[a.upperBound..<end])
    }

    /// What the person wrote, without what the app wrapped around it. Nil when nothing is left.
    static func clean(_ raw: String) -> String? {
        var s = raw
        if s.contains("<command-name>") { s = between(s, "<command-args>", "</command-args>") ?? "" }
        if s.contains("<") {
            // Text the app added goes. Text the person pasted stays, without its tags.
            s = s.replacing(#/<(system-reminder|local-command-stdout|local-command-caveat|bash-stdout|bash-stderr|task-notification|side-sessions-event|ci-monitor-event)[^>]*>[\s\S]*?</\1>/#, with: "")
            s = s.replacing(#/</?pasted_content[^>]*>/#, with: "")
        }
        s = s.replacing(#/\[Image[^\]]*\]/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s.hasPrefix("[Request interrupted") || s.hasPrefix("<") || s == "Tool loaded." || s.hasPrefix("Briefly inform the user about the task result") { return nil }
        return s
    }
}

/// Takes out what should never leave the Mac. It catches the common shapes of keys and passwords, not every possible one,
/// which is why Details shows the whole text to anyone who wants to read it first.
public enum Secrets {
    private struct Rule: @unchecked Sendable {
        let pattern: NSRegularExpression, name: String
        /// Decides whether a match is really a secret. Gets the match and its groups.
        var check: (@Sendable ([String]) -> Bool)?
        /// Kept in front of the replacement: the name of the setting, for example.
        var keeps = 0
        init(_ pattern: String, _ name: String, keeps: Int = 0, check: (@Sendable ([String]) -> Bool)? = nil) {
            self.pattern = try! NSRegularExpression(pattern: pattern)
            self.name = name; self.check = check; self.keeps = keeps
        }
    }

    private static let rules: [Rule] = [
        Rule(#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|\z)"#, "key"),
        Rule(#"\b(?:sk|pk|rk|xai|gsk|npm|pat|shpat|whsec|glpat|dop_v1|hf|ghp|gho|ghu|ghs|ghr|github_pat|xox[abeoprs]|sbp|sb_secret|re|r8|vercel|lin_api|ntn|secret)[-_][A-Za-z0-9_\-]{12,}"#, "key") {
            // "re-" and "pat-" also start ordinary hyphenated words.
            $0[0].contains(where: \.isNumber) || $0[0].contains(where: \.isUppercase)
        },
        Rule(#"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b"#, "key"),
        Rule(#"\bAIza[A-Za-z0-9_\-]{30,}"#, "key"),
        Rule(#"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}(?:\.[A-Za-z0-9_\-]*)?"#, "key"),
        Rule(#"[a-zA-Z][a-zA-Z0-9+.\-]*://[^\s/:@]*:[^\s/@]+@[^\s"'<>]+"#, "address with password"),
        // "password: hunter2", "API_KEY=abc", "the token is abc123"
        Rule(#"(?i)\b([a-z0-9_\-]*(?:password|passwd|passcode|passphrase|secret|token|api[_\- ]?key|access[_\- ]?key|auth[_\- ]?key|bearer)[a-z0-9_]*["']?(\s*[:=]\s*|\s+is\s+|\s+)["']?)([^\s"',;]{6,})"#, "password", keeps: 1) { m in
            // Ordinary words follow these names in ordinary sentences, so without a sign the value has to look like one.
            let value = m[3], signed = m[2].contains { $0 == ":" || $0 == "=" }
            let odd = value.contains(where: \.isNumber) && value.contains(where: \.isLetter) || value.contains { "!@#$%^&*".contains($0) }
            return !value.hasPrefix("[") && (odd || signed && !value.allSatisfy { $0.isLowercase || $0 == "." })
        },
        // Long runs of mixed letters and digits are keys far more often than words, inside addresses too.
        Rule(#"[A-Za-z0-9_\-+=]{32,}"#, "key") {
            let digits = $0[0].filter(\.isNumber).count
            return digits >= 4 && $0[0].contains(where: \.isLetter) || digits >= 2 && $0[0].contains(where: \.isUppercase) && $0[0].contains(where: \.isLowercase)
        },
        Rule(#"\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b"#, "email"),
        Rule(#"\b(?:\d[ \-]?){13,19}\b"#, "number"),
        Rule(#"(?<![\w.])\+?\d{0,3}[ \-.]?\(?\d{3}\)?[ \-.]\d{3}[ \-.]\d{4}\b"#, "phone number"),
    ]

    public static func remove(_ text: String, home: String = NSHomeDirectory()) -> (text: String, removed: Int) {
        var s = text, n = 0
        for rule in rules {
            let ns = s as NSString
            var out = "", at = 0
            for m in rule.pattern.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                let groups = (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
                if let check = rule.check, !check(groups) { continue }
                out += ns.substring(with: NSRange(location: at, length: m.range.location - at)) + (rule.keeps > 0 ? groups[rule.keeps] : "") + "[\(rule.name) removed]"
                at = m.range.location + m.range.length
                n += 1
            }
            if at > 0 { s = out + ns.substring(from: at) }
        }
        // The folder name is often a person's own name.
        s = s.replacingOccurrences(of: home, with: "~").replacingOccurrences(of: #"/Users/[^/\s]+"#, with: "~", options: .regularExpression)
        return (s, n)
    }
}

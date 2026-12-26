import Foundation

/// The places newer versions of Grok Build write usage to. They can hold the same turns, so each record carries a rank and
/// the scanner takes a session from one of them only.
///
/// - `~/.grok/agent-host/sessions/<id>/usage.json`, from its background service: rank 3
/// - `~/.grok/sessions/<folder>/<id>/usage.json`, from the command line: rank 2
/// - `~/.grok/sessions/<folder>/<id>/updates.jsonl`, the conversation, with usage after each turn: rank 1
/// - `~/.grok/logs/unified.jsonl`, one row per request of every session, trimmed as it grows: rank 0
enum GrokStores {
    static func rank(_ path: String) -> Int? {
        if path.contains("/.grok/agent-host/sessions/") { return 3 }
        if path.contains("/.grok/sessions/") { return path.hasSuffix("/usage.json") ? 2 : 1 }
        return path.hasSuffix("/.grok/logs/unified.jsonl") ? 0 : nil
    }

    /// Titles, folders and forks, from the small files beside the usage.
    static func describe(_ url: URL, _ r: inout FileRecord) {
        let dir = url.deletingLastPathComponent()
        r.session = dir.lastPathComponent
        r.rank = rank(url.path)
        if let meta = json(dir.appending(path: "meta.json")), r.rank == 3 {
            r.title = text(meta["title"]) ?? r.title
            r.cwd = (meta["workspacePaths"] as? [String])?.first ?? r.cwd
            if let made = number(meta["createdAtMs"]) { r.created = made / 1000 }
        }
        if let summary = json(dir.appending(path: "summary.json")) {
            r.title = text(summary["generated_title"]) ?? text(summary["session_summary"]) ?? r.title
            r.cwd = text((summary["info"] as? [String: Any])?["cwd"]) ?? r.cwd
            // What a helper used is also part of its parent's turn, and counts there.
            r.isSubagent = summary["session_kind"] as? String == "subagent"
            r.forkOf = text(summary["parent_session_id"])
            r.forkedAt = parseTime(summary["forked_at"] as? String)
            if let made = parseTime(summary["created_at"] as? String) { r.created = made }
        }
    }

    static func isHelper(_ url: URL) -> Bool { json(url.deletingLastPathComponent().appending(path: "summary.json"))?["session_kind"] as? String == "subagent" }

    // MARK: usage.json

    static func readUsage(_ data: Data, into r: inout FileRecord) {
        r.offset = data.count
        guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let turns = d["turns"] as? [[String: Any]] else { return }
        r.entries = []
        let usual = text((d["session"] as? [String: Any])?["primaryModelId"])
        for (i, turn) in turns.enumerated() {
            guard let time = parseTime(turn["endedAt"] as? String) else { continue }
            let id = text(turn["turnId"]) ?? "\(r.session)-\(i + 1)"
            r.entries.append(RawEntry(id: "grok-turn-\(id)", time: time, kind: .prompt))
            r.entries += usage(turn, id: id, time: time, model: text(turn["primaryModelId"]) ?? usual ?? "grok-build")
        }
    }

    /// A turn's record holds the sum of its requests. They are split evenly again, because the price of a request depends on
    /// how long it is, and every request of a turn sends nearly the same context.
    private static func usage(_ record: [String: Any], id: String, time: Double, model: String) -> [RawEntry] {
        func tokens(_ d: [String: Any]) -> Tokens {
            let read = max(0, int(d["cachedReadTokens"])), write = max(0, int(d["cacheCreationTokens"]))
            return Tokens(input: max(0, int(d["inputTokens"]) - read - write), output: max(0, int(d["outputTokens"])), cacheRead: read, cacheWrite: write)
        }
        let whole = tokens(record)
        guard whole.total > 0 else { return [] }
        var parts = (record["modelUsage"] as? [String: [String: Any]] ?? [:]).map { (model: $0.key, tokens: tokens($0.value), calls: int($0.value["modelCalls"])) }
            .filter { $0.tokens.total > 0 }.sorted { $0.model < $1.model }
        var sum = Tokens()
        for p in parts { sum += p.tokens }
        // The split by model counts only when it adds up to the turn.
        if parts.count < 2 || sum != whole { parts = [(model, whole, int(record["modelCalls"]))] }
        return parts.flatMap { part -> [RawEntry] in
            let calls = min(10_000, max(1, part.calls)), name = self.model(part.model)
            func share(_ total: Int, _ i: Int) -> Int { total / calls + (i < total % calls ? 1 : 0) }
            return (0..<calls).map { i in
                RawEntry(id: "grok-turn-\(id)-\(name)-\(i)", time: time, kind: .meteredReply, model: name,
                         tokens: Tokens(input: share(part.tokens.input, i), output: share(part.tokens.output, i), cacheRead: share(part.tokens.cacheRead, i), cacheWrite: share(part.tokens.cacheWrite, i)),
                         effort: Pricing.effort(in: part.model))
            }
        }
    }

    /// Usage names the route that served a model: `grok-4.7-build` is `grok-4.7`.
    static func model(_ raw: String) -> String {
        let name = Pricing.canonical(raw)
        return name.hasPrefix("grok-") && name.dropFirst(5).first?.isNumber == true && name.hasSuffix("-build") ? String(name.dropLast(6)) : name
    }

    // MARK: updates.jsonl

    static func readUpdates(_ data: Data, into r: inout FileRecord) {
        r.entries = []
        var model = "grok-build", n = 0
        var open: Any? = nil, answered = true
        var turns: [(id: String, time: Double, usage: [String: Any], model: String)] = []
        r.offset = Lines.forEach(in: data) { line in
            // Everything else is the conversation itself, in small pieces.
            guard line.contains("user_message_chunk") || line.contains("turn_completed") || (!answered && line.contains("agent_")),
                  let d = line.json, let params = d["params"] as? [String: Any], let update = params["update"] as? [String: Any] else { return }
            let meta = params["_meta"] as? [String: Any]
            let time = number(meta?["agentTimestampMs"]).map { $0 / 1000 } ?? parseTime(d["timestamp"] as? String) ?? number(d["timestamp"]) ?? r.created
            switch update["sessionUpdate"] as? String {
            case "user_message_chunk":
                let own = update["_meta"] as? [String: Any]
                model = text(own?["modelId"]) ?? model
                if r.firstPrompt == nil, let typed = (update["content"] as? [String: Any])?["text"] as? String, let clean = PromptText.clean(query(typed)) { r.firstPrompt = snippet(clean) }
                // One prompt can come in several pieces.
                let index = own?["promptIndex"]
                if !answered, let a = index as? NSNumber, let b = open as? NSNumber, a == b { return }
                if !answered, index == nil, open == nil, n > 0 { return }
                (open, answered) = (index, false)
                n += 1
                r.entries.append(RawEntry(id: "grok-prompt-\(r.session)-\(n)", time: time, kind: .prompt))
            case "turn_completed":
                answered = true
                guard let u = update["usage"] as? [String: Any] else { return }
                let id = text(update["prompt_id"]) ?? "\(r.session)-\(turns.count + 1)"
                // A turn reported again replaces what it said before.
                if let i = turns.firstIndex(where: { $0.id == id }) { turns[i].usage = u } else { turns.append((id, time, u, model)) }
            default: answered = true
            }
        }
        for t in turns { r.entries += usage(t.usage, id: t.id, time: t.time, model: (t.usage["modelUsage"] as? [String: Any]).flatMap { $0.count == 1 ? $0.keys.first : nil } ?? t.model) }
    }

    /// What was typed, without what the app put around it.
    static func query(_ s: String) -> String { PromptText.between(s, "<user_query>", "</user_query>") ?? s }

    /// Everything typed, with the pieces of one prompt put together.
    static func prompts(_ data: Data) -> [(n: Int, time: Double, text: String)] {
        var out: [(n: Int, time: Double, text: String)] = [], index: NSNumber?, open = false
        _ = Lines.forEach(in: data) { line in
            guard line.contains("user_message_chunk") || (open && line.contains("agent_")) else { return }
            guard line.contains("user_message_chunk"), let params = line.json?["params"] as? [String: Any], let update = params["update"] as? [String: Any],
                  let text = (update["content"] as? [String: Any])?["text"] as? String else { open = false; return }
            let own = (update["_meta"] as? [String: Any])?["promptIndex"] as? NSNumber
            if open, own == index { out[out.count - 1].text += text; return }
            (index, open) = (own, true)
            out.append((out.count + 1, (number((params["_meta"] as? [String: Any])?["agentTimestampMs"]) ?? 0) / 1000, text))
        }
        return out.map { ($0.n, $0.time, query($0.text)) }
    }

    // MARK: unified.jsonl

    static func readLog(_ data: Data, into r: inout FileRecord) {
        r.entries = []
        var models: [String: String] = [:]
        r.offset = Lines.forEach(in: data) { line in
            let done = line.contains("shell.turn.inference_done")
            guard done || line.contains("model changed"), let d = line.json, let session = d["sid"] as? String, let c = d["ctx"] as? [String: Any] else { return }
            if !done { models[session] = text(c["model"]) ?? models[session]; return }
            guard let stamp = d["ts"] as? String, let time = parseTime(stamp) else { return }
            let prompt = max(0, int(c["prompt_tokens"])), read = min(prompt, max(0, int(c["cached_prompt_tokens"]))), output = max(0, int(c["completion_tokens"]))
            guard prompt + output > 0 else { return }
            let name = text(c["model"]) ?? models[session] ?? "grok-build"
            r.entries.append(RawEntry(id: "grok-log-\(session)-\(stamp)-\(prompt)", time: time, kind: .request, model: model(name),
                                      tokens: Tokens(input: prompt - read, output: output, cacheRead: read), session: session, effort: Pricing.effort(in: name)))
        }
    }

    private static func json(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }
    private static func text(_ v: Any?) -> String? { (v as? String).flatMap { $0.isEmpty ? nil : $0 } }
}

import Foundation

/// Finds log files, reads whatever is new in them, and resolves the result into a `Library`.
/// Only reads: nothing under the agents' folders is ever written.
public actor LogScanner {
    private struct Cache: Codable {
        static let current = 4
        var version = current
        var files: [String: FileRecord] = [:]
    }

    private let home: String
    private let support: URL?
    private var cache = Cache()
    private var loaded = false
    private var unsaved = false
    private var saved = Date.distantPast

    public static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "Eddy")
    }

    /// - Parameter support: where the cache and price overrides live. Pass nil to keep nothing on disk.
    public init(home: String = NSHomeDirectory(), support: URL? = LogScanner.supportFolder) {
        self.home = home
        self.support = support
    }

    public func scan() async -> Library {
        _ = await readNew()
        return resolve()
    }

    /// Nil when no log has changed since the last scan, which saves the caller from working anything out again.
    public func scanIfChanged() async -> Library? {
        await readNew() ? resolve() : nil
    }

    /// Writes the cache now if anything in it is newer than the copy on disk.
    public func flush() { if unsaved { save() } }

    private func readNew() async -> Bool {
        if !loaded { load() }
        let jobs = discover()
        var changed = false
        await withTaskGroup(of: FileRecord?.self) { group in
            // Largest first, so one big file does not finish last on its own.
            var queue = jobs.sorted { $0.size - $0.offset > $1.size - $1.offset }.makeIterator()
            for _ in 0..<max(2, ProcessInfo.processInfo.activeProcessorCount) {
                if let job = queue.next() { group.addTask { Self.read(job) } }
            }
            for await record in group {
                if let record { cache.files[record.path] = record; changed = true }
                if let job = queue.next() { group.addTask { Self.read(job) } }
            }
        }
        if changed { unsaved = true }
        // While an agent works its log changes all the time. Rewriting the whole cache each minute would be waste:
        // anything not saved yet is simply read again from the log.
        if unsaved, saved.distance(to: .now) > 300 { save() }
        return changed
    }

    // MARK: Discovery

    /// Records for files that are new or have changed since they were last read.
    private func discover() -> [FileRecord] {
        var jobs: [FileRecord] = []
        func add(_ agent: Agent, _ url: URL, _ setUp: (inout FileRecord) -> Void) {
            guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .creationDateKey]),
                  let size = v.fileSize, size > 0 else { return }
            let modified = v.contentModificationDate?.timeIntervalSince1970 ?? 0
            let created = v.creationDate?.timeIntervalSince1970 ?? modified
            var r = cache.files[url.path] ?? FileRecord(agent: agent, path: url.path)
            if r.size == size, r.modified == modified { return }
            // A shorter file was rewritten, so start again.
            if size < r.offset {
                r.offset = 0
                if agent != .grok { r.entries = [] }
            }
            r.size = size
            r.modified = modified
            r.created = created
            setUp(&r)
            jobs.append(r)
        }

        for root in [".claude/projects", ".config/claude/projects"] {
            let base = URL(filePath: home).appending(path: root)
            for url in files(base, [".jsonl"]) {
                let parts = url.path.dropFirst(base.path.count + 1).split(separator: "/")
                guard parts.count >= 2 else { continue }
                add(.claude, url) {
                    $0.session = String(parts[1]).replacingOccurrences(of: ".jsonl", with: "")
                    $0.isSubagent = parts.contains("subagents")
                }
            }
        }

        for root in [".codex/sessions", ".codex/archived_sessions"] {
            for url in files(URL(filePath: home).appending(path: root), [".jsonl", ".jsonl.zst"]) {
                add(.codex, url) { if $0.session.isEmpty { $0.session = url.lastPathComponent } }
            }
        }

        let grok = URL(filePath: home).appending(path: ".grok/agent-host-daemon")
        add(.grok, grok.appending(path: "daemon.log")) { _ in }
        for url in files(grok.appending(path: "projects"), [".jsonl"]) where url.path.contains("/agent-transcripts/") {
            let session = url.deletingPathExtension().lastPathComponent
            let subagent = url.path.contains("/subagents/")
            add(.grok, url) { r in
                r.session = session
                r.isSubagent = subagent
                func meta(_ id: String) -> [String: Any]? {
                    guard let data = try? Data(contentsOf: grok.appending(path: "sessions/\(id)/meta.json")) else { return nil }
                    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                }
                let own = meta(session)
                r.title = own?["title"] as? String ?? r.title
                r.cwd = (own?["workspacePaths"] as? [String])?.first ?? r.cwd
                if subagent {
                    let parent = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
                    r.cwd = (meta(parent)?["workspacePaths"] as? [String])?.first ?? r.cwd
                }
                if let made = number(own?["createdAtMs"]) { r.created = made / 1000 }
            }
        }
        return jobs
    }

    private func files(_ root: URL, _ suffixes: [String]) -> [URL] {
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey]) else { return [] }
        return walker.compactMap { $0 as? URL }.filter { url in suffixes.contains { url.lastPathComponent.hasSuffix($0) } }
    }

    private static func read(_ job: FileRecord) -> FileRecord? {
        guard var data = try? Data(contentsOf: URL(filePath: job.path), options: .alwaysMapped) else { return nil }
        var r = job
        switch job.agent {
        case .claude: ClaudeReader.read(data, into: &r)
        case .codex:
            if job.path.hasSuffix(".zst") {
                guard let plain = try? Zstd.decompress(data) else { return nil }
                data = plain
            }
            CodexReader.read(data, into: &r)
        case .grok:
            if job.path.hasSuffix(".log") {
                let old = r.entries
                GrokReader.readLog(data, into: &r)
                // The daemon trims its log, so usage already seen is kept.
                let now = Set(r.entries.map(\.id))
                r.entries += old.filter { !now.contains($0.id) }
            } else {
                GrokReader.readTranscript(data, into: &r, fallback: r.created)
            }
        }
        return r
    }

    // MARK: Cache

    private func load() {
        loaded = true
        guard let support, let data = try? Data(contentsOf: support.appending(path: "cache.plist")),
              let saved = try? PropertyListDecoder().decode(Cache.self, from: data), saved.version == Cache.current else { return }
        cache = saved
    }

    private func save() {
        guard let support else { return }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(cache) else { return }
        unsaved = false
        saved = .now
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: support.appending(path: "cache.plist"), options: .atomic)
    }

    // MARK: Resolving

    private func resolve() -> Library {
        let pricing = Pricing(folder: support)
        // Resumed and forked sessions copy earlier rows into a new file, so the oldest file owns them.
        let files = cache.files.values.sorted { ($0.created, $0.path) < ($1.created, $1.path) }
        let map = ProjectMap(starts: files.filter { !$0.isSubagent && !$0.isImport }.compactMap(\.cwd),
                             visited: files.flatMap { Set($0.entries.compactMap(\.cwd)) }, home: home)

        var library = Library()
        library.pricing = pricing
        var position: [String: Int] = [:]
        var raw: [(entry: RawEntry, file: Int)] = []
        for (i, f) in files.enumerated() {
            for e in f.entries {
                if let at = position[e.id] {
                    raw[at].entry.tokens.formMax(e.tokens)
                } else {
                    position[e.id] = raw.count
                    raw.append((e, i))
                }
            }
        }

        // A session started in a real project belongs to it, even if the agent later changes directory.
        var fileProject = files.map { map.isVague($0.cwd) ? nil : map.project(for: $0.cwd) }
        // Subagents work for the session that started them.
        var main: [String: String] = [:]
        for (i, f) in files.enumerated() where !f.isSubagent { main[f.agent.rawValue + f.session] = fileProject[i] }
        for (i, f) in files.enumerated() where f.isSubagent { fileProject[i] = main[f.agent.rawValue + f.session] ?? fileProject[i] }
        for (i, f) in files.enumerated() where !f.session.isEmpty && !f.isSubagent {
            let title = f.title ?? f.firstPrompt ?? "Untitled session"
            let key = f.agent.rawValue + f.session
            if library.sessions[key] == nil || f.title != nil {
                library.sessions[key] = Session(id: key, agent: f.agent, title: title, project: fileProject[i] ?? map.project(for: f.cwd))
            }
        }
        var used: [String: Int] = [:]
        for f in files { if let folder = map.folder(for: f.cwd) { used[folder, default: 0] += 1 } }
        library.folders = Dictionary(grouping: used.keys) { ($0 as NSString).lastPathComponent }.mapValues { $0.sorted { (used[$0]!, $1) > (used[$1]!, $0) } }
        var grokFile: [String: Int] = [:]
        for (i, f) in files.enumerated() where f.agent == .grok && !f.session.isEmpty { grokFile[f.session] = i }

        var unpriced = Set<String>()
        // One shared string per session and model instead of a new copy in every entry.
        var shared: [String: String] = [:]
        func share(_ s: String) -> String {
            if let known = shared[s] { return known }
            shared[s] = s
            return s
        }
        let keys = files.map { share($0.agent.rawValue + $0.session) }
        library.entries.reserveCapacity(raw.count)
        for (e, i) in raw {
            let owner = e.session.flatMap { grokFile[$0] } ?? i
            let f = files[owner]
            let project = fileProject[owner] ?? (map.isVague(e.cwd) ? map.project(for: f.cwd ?? e.cwd) : map.project(for: e.cwd))
            var cost = 0.0, uncached = 0.0
            if !e.model.isEmpty {
                // A fast variant without its own price falls back to twice the standard one.
                if let rate = pricing.rates[e.model] {
                    cost = rate.cost(e.tokens) * e.multiplier
                    uncached = rate.uncachedCost(e.tokens) * e.multiplier
                } else if e.model.hasSuffix("-fast"), let rate = pricing.rates[String(e.model.dropLast(5))] {
                    cost = rate.cost(e.tokens) * 2 * e.multiplier
                    uncached = rate.uncachedCost(e.tokens) * 2 * e.multiplier
                } else if e.tokens.total > 0 {
                    unpriced.insert(e.model)
                }
                let searches = Double(e.searches) * Pricing.webSearch
                cost += searches
                uncached += searches
            }
            library.entries.append(Entry(
                time: Date(timeIntervalSince1970: e.time), agent: f.agent, session: e.session.map { share(f.agent.rawValue + $0) } ?? keys[owner],
                project: share(project), model: share(e.model), tokens: e.tokens, cost: cost, uncachedCost: uncached,
                turns: e.kind == .prompt ? 1 : 0, messages: e.kind == .request ? 0 : 1,
                isSubagent: f.isSubagent))
        }
        library.entries.sort { $0.time < $1.time }
        library.unpriced = unpriced.sorted()
        library.sources = Agent.allCases.map { agent in source(agent, files.filter { $0.agent == agent }, library) }
        library.scanned = .now
        return library
    }

    private func source(_ agent: Agent, _ files: [FileRecord], _ library: Library) -> SourceStatus {
        let mine = library.entries.filter { $0.agent == agent }
        let imports = files.filter { f in f.isImport && f.entries.isEmpty }.count
        var note: String?
        switch agent {
        case .claude: break
        case .codex:
            if imports > 0 { note = "\(imports) sessions Codex imported from Claude Code are left out, because they are already counted there." }
        case .grok:
            let metered = Set(mine.filter { $0.tokens.total > 0 }.map(\.session))
            let missing = Set(mine.map(\.session)).subtracting(metered).count
            if missing > 0 {
                note = "Grok Build logs token use only in its daemon log. \(missing) of its sessions have none recorded there, so they count towards turns and messages but not tokens or cost."
            }
        }
        let folder = [Agent.claude: "~/.claude/projects", .codex: "~/.codex/sessions", .grok: "~/.grok/agent-host-daemon"][agent]!
        return SourceStatus(agent: agent, folder: folder, files: files.count, sessions: Set(mine.map(\.session)).count,
                            skippedImports: imports, earliest: mine.first?.time, latest: mine.last?.time, note: note)
    }
}

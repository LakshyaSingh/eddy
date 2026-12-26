import Foundation

/// Something an agent loads that can be switched off in its own settings.
public struct Loadable: Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case plugin, skill, server }
    public let agent: Agent
    public let kind: Kind
    /// How the agent's settings call it: an id, a name or the path of a skill.
    public let key: String
    public let name: String
    public let about: String
    /// Nil when the agent does not say how much it loads.
    public var tokens: Int?
    public var lastUsed: Date?
    /// Added in the last 60 days, so there was little chance to use it.
    public var isNew = false
    /// Unused for 60 days, as far as solid records go.
    public var isIdle = false
    public var id: String { "\(agent.rawValue) \(kind.rawValue) \(key)" }

    public init(agent: Agent, kind: Kind, key: String, name: String, about: String) { self.agent = agent; self.kind = kind; self.key = key; self.name = name; self.about = about }
}

/// Something Eddy switched off, with what it takes to switch it back on.
public struct SwitchedOff: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var time = Date.now
    public let agent: Agent
    public let kind: Loadable.Kind
    public let key: String
    public let name: String
    public var tokens: Int?
    /// What stood in the settings before. Nil when there was nothing.
    var was: String?
}

/// Switches things off in the settings of Claude Code, Codex and Grok Build, and back on. It only ever changes the lines it needs,
/// after keeping a copy of the file, and never deletes a skill, a plugin or a server.
public struct Tidy: Sendable {
    public enum Trouble: LocalizedError {
        case shape(String), busy(String), noFolder
        public var errorDescription: String? {
            switch self {
            case .shape(let file): "\(file) is written in a way Eddy doesn’t understand, so Eddy left it alone."
            case .busy(let file): "\(file) changed at the same moment, so Eddy left it alone. Try again."
            case .noFolder: "Eddy couldn’t keep a copy of the settings, so it changed nothing."
            }
        }
    }
    static let idle = 60 * 86400.0
    static let hidden = "\"user-invocable-only\""

    let home: URL, support: URL
    public init(home: String = NSHomeDirectory(), support: URL = LogScanner.supportFolder) { self.home = URL(filePath: home); self.support = support }

    func settings(_ a: Agent) -> URL {
        home.appending(path: [.claude: ".claude/settings.json", .codex: ".codex/config.toml", .grok: ".grok/config.toml"][a]!).resolvingSymlinksInPath()
    }
    public static func file(_ a: Agent) -> String { [.claude: "~/.claude/settings.json", .codex: "~/.codex/config.toml", .grok: "~/.grok/config.toml"][a]! }

    /// Empty when there is no file yet. Throws when there is one that cannot be read, so it is never written over.
    private func text(_ a: Agent) throws -> String {
        let at = settings(a)
        guard FileManager.default.fileExists(atPath: at.path) else { return "" }
        guard let s = try? String(contentsOf: at, encoding: .utf8) else { throw Trouble.shape(Self.file(a)) }
        return s
    }

    // MARK: Finding

    /// Everything that is on now. What is written in a way Eddy cannot change is left out.
    public func all(_ library: Library, now: Date = .now) -> [Loadable] {
        Agent.allCases.flatMap { a -> [Loadable] in
            guard let s = try? text(a) else { return [] }
            let found = switch a {
            case .claude: claude(s, library, now)
            case .codex: codex(s)
            case .grok: grok(s)
            }
            return found.filter { (try? isOff($0.agent, $0.kind, $0.key, s)) == false && (try? switched($0.agent, $0.kind, $0.key, s)) != nil }.map { item in
                guard a != .claude else { return item }
                var i = item
                i.lastUsed = i.kind == .plugin ? nil : library.lastUse["\(a.rawValue) \(i.kind.rawValue):\(i.name)"] ?? library.lastUse["\(a.rawValue) \(i.kind.rawValue):\(i.name.replacingOccurrences(of: "-", with: "_"))"]
                return i
            }
        }
    }

    /// Unused connectors and skills that come from the Claude account or its app. No settings file here switches them off.
    public func outside(_ library: Library, now: Date = .now) -> [StartPart] {
        func plain(_ s: String) -> String { String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }) }
        let mine = Set((object(home.appending(path: ".claude.json"))["mcpServers"] as? [String: Any] ?? [:]).keys.map(plain))
        let set = (try? text(.claude)).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:]
        let plugins = Set((set["enabledPlugins"] as? [String: Any] ?? [:]).keys.compactMap { $0.split(separator: "@").first.map(String.init) })
        let parts = library.starts.last { $0.agent == .claude && !$0.parts.isEmpty }?.parts ?? []
        let idle = parts.filter { now.timeIntervalSince($0.lastUsed ?? .distantPast) >= Self.idle }
        let sets = Dictionary(grouping: idle.filter { $0.kind == .skill && $0.name.contains(":") }) { String($0.name.prefix { $0 != ":" }) }.filter { !plugins.contains($0.key) }
        let skills = sets.map { name, all in StartPart(kind: .skill, name: "\(name) (\(all.count) unused \(all.count == 1 ? "skill" : "skills"))", tokens: all.reduce(0) { $0 + $1.tokens }, lastUsed: nil) }
        return (skills + idle.filter {
            $0.kind == .connector && !mine.contains(plain($0.name)) && !plain($0.name).hasPrefix("plugin_")
        }).sorted { ($0.tokens, $1.name) > ($1.tokens, $0.name) }
    }

    private func object(_ url: URL) -> [String: Any] { (try? Data(contentsOf: url)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:] }

    private func skills(_ root: String) -> [(folder: String, name: String, about: String, file: URL, made: Date)] {
        let at = home.appending(path: root)
        return ((try? FileManager.default.contentsOfDirectory(atPath: at.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted().compactMap { folder in
            let file = at.appending(path: "\(folder)/SKILL.md")
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            let name = text.split(separator: "\n").prefix(20).first { $0.hasPrefix("name:") }.map { $0.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \"'\r")) } ?? folder
            // Without a date it counts as old. A copy made by hand has the day it was copied.
            let made = (try? at.appending(path: folder).resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            return (folder, name, InstalledSkill.description(in: text), file, made)
        }
    }

    private static func about(server d: [String: Any]) -> String {
        // The command or its values can hold a key, so only the host is shown.
        (d["url"] as? String).flatMap { URL(string: $0)?.host() }.map { "Extra tools from \($0)." } ?? "Extra tools from a program on this Mac."
    }

    private func claude(_ s: String, _ library: Library, _ now: Date) -> [Loadable] {
        let set = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:], own = object(home.appending(path: ".claude.json"))
        let parts = library.starts.last { $0.agent == .claude && !$0.parts.isEmpty }?.parts ?? []
        // Too short a history says nothing about what is unused.
        let first = library.entries.first { $0.agent == .claude }?.time ?? now, knows = !parts.isEmpty && now.timeIntervalSince(first) >= Self.idle
        func used(_ list: String, _ name: String) -> Date? {
            (own[list] as? [String: Any] ?? [:]).filter { $0.key == name || $0.key.hasPrefix(name + "@") }.compactMap { (($0.value as? [String: Any])?["lastUsedAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) } }.max()
        }
        func done(_ item: Loadable, _ mine: [StartPart], _ dates: [Date?], made: Date, sure: Bool = true) -> Loadable {
            var i = item
            i.tokens = mine.isEmpty ? nil : mine.reduce(0) { $0 + $1.tokens }
            i.lastUsed = (dates + mine.map(\.lastUsed)).compactMap { $0 }.max()
            i.isNew = now.timeIntervalSince(made) < Self.idle
            // What is not in a session's list costs nothing there.
            i.isIdle = sure && knows && !mine.isEmpty && !i.isNew && now.timeIntervalSince(i.lastUsed ?? .distantPast) >= Self.idle
            return i
        }
        func plain(_ s: String) -> String { String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }) }

        let installed = object(home.appending(path: ".claude/plugins/installed_plugins.json"))["plugins"] as? [String: Any] ?? [:]
        let plugins = (set["enabledPlugins"] as? [String: Any] ?? [:]).filter { $0.value as? Bool == true }.keys.sorted().map { id -> Loadable in
            let name = id.split(separator: "@").first.map(String.init) ?? id, copy = (installed[id] as? [[String: Any]])?.last
            let folder = (copy?["installPath"] as? String).map { URL(filePath: $0) }
            let about = folder.flatMap { object($0.appending(path: ".claude-plugin/plugin.json"))["description"] as? String } ?? ""
            let mine = parts.filter { $0.kind == .skill && $0.name.hasPrefix(name + ":") || $0.kind == .connector && plain($0.name).hasPrefix("plugin_\(plain(name))_") }
            // These work without being called by name, so nothing on record says they are unused.
            let quiet = folder.map { f in ["hooks", "agents", "output-styles", ".lsp.json", "themes", "monitors"].contains { FileManager.default.fileExists(atPath: f.appending(path: $0).path) } } ?? true
            return done(Loadable(agent: .claude, kind: .plugin, key: id, name: name, about: about), mine, [used("pluginUsage", name)],
                        made: (copy?["installedAt"] as? String).flatMap(parseTime).map { Date(timeIntervalSince1970: $0) } ?? now, sure: !quiet)
        }
        let skills = skills(".claude/skills").map { k in
            done(Loadable(agent: .claude, kind: .skill, key: k.folder, name: k.folder, about: k.about), parts.filter { $0.kind == .skill && $0.name == k.folder },
                 [used("skillUsage", k.folder), library.lastUse["claude skill:" + k.folder]], made: k.made)
        }
        // Listed without a folder of their own: they come with Claude Code, or with a project.
        let known = Set(skills.map(\.key)), full = library.starts.filter { $0.agent == .claude && !$0.parts.isEmpty }
        let builtIn = parts.filter { $0.kind == .skill && !$0.name.contains(":") && !known.contains($0.name) }.map { p in
            // It is new when earlier sessions did not have it.
            let first = full.firstIndex { $0.parts.contains { $0.kind == .skill && $0.name == p.name } } ?? 0
            return done(Loadable(agent: .claude, kind: .skill, key: p.name, name: p.name, about: "Comes with Claude Code or with a project you worked in."), [p], [used("skillUsage", p.name)], made: first == 0 ? .distantPast : full[first].time)
        }
        let servers = (own["mcpServers"] as? [String: Any] ?? [:]).sorted { $0.key < $1.key }.map { name, d in
            done(Loadable(agent: .claude, kind: .server, key: name, name: name, about: Self.about(server: d as? [String: Any] ?? [:])),
                 parts.filter { $0.kind == .connector && plain($0.name) == plain(name) }, [library.lastUse["claude server:" + name]], made: .distantPast)
        }
        return plugins + skills + builtIn + servers
    }

    /// The tables right under one, such as every `[plugins."name"]`.
    private func tables(_ s: String, _ parent: String) -> [String] {
        ((try? SettingsText.rows(s.components(separatedBy: "\n"))) ?? []).filter { $0.header && !$0.array && $0.path.count == 2 && $0.path[0] == parent }.map { $0.path[1] }
    }

    private func codex(_ s: String) -> [Loadable] {
        let cache = home.appending(path: ".codex/plugins/cache")
        let plugins = tables(s, "plugins").map { id -> Loadable in
            let p = id.split(separator: "@").map(String.init), name = p.first ?? id
            let versions = p.count == 2 ? cache.appending(path: "\(p[1])/\(name)") : cache
            let last = ((try? FileManager.default.contentsOfDirectory(atPath: versions.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted { $0.compare($1, options: .numeric) == .orderedAscending }.last
            let about = last.map { object(versions.appending(path: "\($0)/.codex-plugin/plugin.json"))["description"] as? String ?? "" } ?? ""
            return Loadable(agent: .codex, kind: .plugin, key: id, name: name, about: about)
        }
        let skills = [".codex/skills", ".agents/skills"].flatMap(skills).map { Loadable(agent: .codex, kind: .skill, key: $0.file.path, name: $0.folder, about: $0.about) }
        return plugins + skills + tables(s, "mcp_servers").map { Loadable(agent: .codex, kind: .server, key: $0, name: $0, about: "") }
    }

    private func grok(_ s: String) -> [Loadable] {
        func names(_ key: String) -> [String] { (try? SettingsText.names(s, ["plugins"], key)) ?? [] }
        let plugins = names("enabled").map { Loadable(agent: .grok, kind: .plugin, key: $0, name: $0.split(separator: "/").last.map(String.init) ?? $0, about: "") }
        var seen = Set<String>()
        let skills = [".grok/skills", ".agents/skills", ".claude/skills"].flatMap(skills).filter { seen.insert($0.name).inserted }.map { Loadable(agent: .grok, kind: .skill, key: $0.name, name: $0.name, about: $0.about) }
        // Grok Build also loads the servers set up for Claude Code.
        let shared = (object(home.appending(path: ".claude.json"))["mcpServers"] as? [String: Any] ?? [:])
        let own = tables(s, "mcp_servers")
        let servers = own.map { Loadable(agent: .grok, kind: .server, key: $0, name: $0, about: "") }
            + (FileManager.default.fileExists(atPath: home.appending(path: ".grok").path) ? shared.keys.sorted().filter { !own.contains($0) }.map { Loadable(agent: .grok, kind: .server, key: $0, name: $0, about: "Set up for Claude Code. Grok Build loads it too.") } : [])
        let here = FileManager.default.fileExists(atPath: home.appending(path: ".grok").path)
        return here ? plugins + skills + servers : []
    }

    // MARK: Settings

    private func block(_ path: String) -> String { "[[skills.config]]\npath = \(SettingsText.quoted(path))\nenabled = false\n" }

    /// The blocks of `[[skills.config]]` that name a skill, in order. Codex goes by the last one.
    private func rules(_ s: String, _ path: String) throws -> [(lines: Range<Int>, on: Bool)] {
        let lines = s.components(separatedBy: "\n"), rows = try SettingsText.rows(lines)
        return rows.indices.filter { rows[$0].array && rows[$0].path == ["skills", "config"] }.compactMap { h in
            let mine = rows[(h + 1)...].prefix { !$0.header }
            func value(_ key: String) -> String? { mine.first { $0.path == [key] }.map { lines[$0.lines.lowerBound] } }
            guard value("path").map({ $0.contains(SettingsText.quoted(path)) || $0.contains("'\(path)'") }) == true else { return nil }
            return (rows[h].lines.lowerBound..<(mine.last ?? rows[h]).lines.upperBound, value("enabled")?.contains("false") != true)
        }
    }

    func isOff(_ a: Agent, _ kind: Loadable.Kind, _ key: String, _ s: String) throws -> Bool {
        switch (a, kind) {
        case (.claude, .plugin): try SettingsText.json(s, "enabledPlugins", key) == "false"
        case (.claude, .skill): try ["\"off\"", Self.hidden].contains(SettingsText.json(s, "skillOverrides", key))
        case (.claude, .server): try SettingsText.jsonHolds(s, "deniedMcpServers", ["serverName": key])
        case (.codex, .skill): try rules(s, key).last?.on == false
        case (.codex, _): try Self.isFalse(SettingsText.enabled(s, [kind == .plugin ? "plugins" : "mcp_servers", key]))
        case (.grok, .server):
            try SettingsText.holds(s, [], "disabled_mcp_servers", key) || (tables(s, "mcp_servers").contains(key) && Self.isFalse(SettingsText.enabled(s, ["mcp_servers", key])))
        case (.grok, _): try SettingsText.holds(s, [kind == .plugin ? "plugins" : "skills"], "disabled", key)
        }
    }

    private static func isFalse(_ line: String?) -> Bool { line?.split(separator: "=", maxSplits: 1).last?.split(separator: "#").first?.trimmingCharacters(in: .whitespacesAndNewlines) == "false" }

    /// The settings with one thing switched off, and what stood there before.
    func switched(_ a: Agent, _ kind: Loadable.Kind, _ key: String, _ s: String) throws -> (text: String, was: String?) {
        switch (a, kind) {
        case (.claude, .plugin): return (try SettingsText.json(s, "enabledPlugins", key, set: "false"), try SettingsText.json(s, "enabledPlugins", key))
        // Hidden from Claude, but typing its name still works.
        case (.claude, .skill): return (try SettingsText.json(s, "skillOverrides", key, set: Self.hidden), try SettingsText.json(s, "skillOverrides", key))
        case (.claude, .server): return (try SettingsText.jsonList(s, "deniedMcpServers", ["serverName": key], on: true), nil)
        case (.codex, .skill):
            _ = try SettingsText.rows(s.components(separatedBy: "\n"))
            return (SettingsText.append(s, block(key)), nil)
        case (.codex, _):
            let path = [kind == .plugin ? "plugins" : "mcp_servers", key]
            return (try SettingsText.enabled(s, path, set: "enabled = false"), try SettingsText.enabled(s, path))
        case (.grok, .server): return (try SettingsText.list(s, [], "disabled_mcp_servers", key, on: true), nil)
        case (.grok, _): return (try SettingsText.list(s, [kind == .plugin ? "plugins" : "skills"], "disabled", key, on: true), nil)
        }
    }

    /// The settings with one thing back the way it was. The same text when somebody switched it on already.
    func restored(_ c: SwitchedOff, _ s: String) throws -> String {
        switch (c.agent, c.kind) {
        case (.claude, .plugin): return try SettingsText.json(s, "enabledPlugins", c.key) == "false" ? SettingsText.json(s, "enabledPlugins", c.key, set: c.was) : s
        case (.claude, .skill): return try SettingsText.json(s, "skillOverrides", c.key) == Self.hidden ? SettingsText.json(s, "skillOverrides", c.key, set: c.was) : s
        case (.claude, .server): return try SettingsText.jsonList(s, "deniedMcpServers", ["serverName": c.key], on: false)
        case (.codex, .skill):
            guard let last = try rules(s, c.key).last, !last.on else { return s }
            var lines = s.components(separatedBy: "\n"), from = last.lines.lowerBound
            // The empty line that came with it.
            if from > 0, lines[from - 1].isEmpty { from -= 1 }
            lines.removeSubrange(from..<last.lines.upperBound)
            return lines.joined(separator: "\n")
        case (.codex, _):
            let path = [c.kind == .plugin ? "plugins" : "mcp_servers", c.key]
            // Gone since then, so there is nothing to switch on.
            guard tables(s, path[0]).contains(c.key), Self.isFalse(try SettingsText.enabled(s, path)) else { return s }
            return try SettingsText.enabled(s, path, set: c.was)
        case (.grok, .server): return try SettingsText.list(s, [], "disabled_mcp_servers", c.key, on: false)
        case (.grok, _): return try SettingsText.list(s, [c.kind == .plugin ? "plugins" : "skills"], "disabled", c.key, on: false)
        }
    }

    // MARK: Doing

    private var record: URL { support.appending(path: "switched-off.json") }

    /// What Eddy switched off and nobody has switched on since, newest first.
    public func changes() -> [SwitchedOff] {
        let all = (try? saved()) ?? []
        return all.filter { c in (try? isOff(c.agent, c.kind, c.key, text(c.agent))) ?? true }.sorted { $0.time > $1.time }
    }

    private func saved() throws -> [SwitchedOff] {
        guard FileManager.default.fileExists(atPath: record.path) else { return [] }
        return try JSONDecoder().decode([SwitchedOff].self, from: Data(contentsOf: record))
    }

    private func save(_ c: [SwitchedOff]) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try keep(e.encode(c), at: record)
    }

    private func keep(_ data: Data, at url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try data.write(to: url, options: .atomic)
        // Settings can hold keys.
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func write(_ new: String, over old: String, _ a: Agent) throws {
        guard new != old else { return }
        let at = settings(a), fm = FileManager.default
        if a == .claude, (try? JSONSerialization.jsonObject(with: Data(new.utf8))) as? [String: Any] == nil { throw Trouble.shape(Self.file(a)) }
        if !old.isEmpty {
            let stamp = Date.now.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
            do { try keep(Data(old.utf8), at: support.appending(path: "settings before/\(stamp) \(a.rawValue)-\(at.lastPathComponent)")) } catch { throw Trouble.noFolder }
        }
        let mode = (try? fm.attributesOfItem(atPath: at.path))?[.posixPermissions]
        guard try text(a) == old else { throw Trouble.busy(Self.file(a)) }
        try Data(new.utf8).write(to: at, options: .atomic)
        try? fm.setAttributes([.posixPermissions: mode ?? 0o600], ofItemAtPath: at.path)
    }

    /// Switches everything off that is given. An agent whose settings cannot be changed is left as it was, and its reason returned.
    public func switchOff(_ items: [Loadable]) -> [String] {
        var wrong: [String] = []
        for a in Agent.allCases {
            let mine = items.filter { $0.agent == a }
            guard !mine.isEmpty else { continue }
            do {
                let old = try text(a), before = try saved()
                var s = old, made: [SwitchedOff] = []
                for i in mine where try !isOff(a, i.kind, i.key, s) {
                    let (next, was) = try switched(a, i.kind, i.key, s)
                    guard try isOff(a, i.kind, i.key, next) else { throw SettingsText.Trouble.shape }
                    s = next
                    made.append(SwitchedOff(agent: a, kind: i.kind, key: i.key, name: i.name, tokens: i.tokens, was: was))
                }
                // Written down first: a change without a way back must not happen.
                try save(before.filter { b in !made.contains { $0.agent == b.agent && $0.kind == b.kind && $0.key == b.key } } + made)
                do { try write(s, over: old, a) } catch { try? save(before); throw error }
            } catch { wrong.append(Self.words(error, a)) }
        }
        return wrong
    }

    public func switchOn(_ items: [SwitchedOff]) -> [String] {
        var wrong: [String] = []
        for a in Agent.allCases {
            let mine = items.filter { $0.agent == a }.sorted { $0.time > $1.time }
            guard !mine.isEmpty else { continue }
            do {
                let old = try text(a)
                try write(mine.reduce(old) { try restored($1, $0) }, over: old, a)
                let gone = Set(mine.map(\.id))
                try save(saved().filter { !gone.contains($0.id) })
            } catch { wrong.append(Self.words(error, a)) }
        }
        return wrong
    }

    private static func words(_ e: Error, _ a: Agent) -> String { e is SettingsText.Trouble ? Trouble.shape(file(a)).localizedDescription : e.localizedDescription }
}

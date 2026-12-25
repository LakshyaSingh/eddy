import Foundation

/// An AI reached through its own command-line tool, with the sign-in that tool already has. Eddy never sees the sign-in.
public enum Assistant: String, CaseIterable, Identifiable, Codable, Sendable {
    case grok, claude, codex
    public var id: String { rawValue }
    public var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .grok: "Grok"
        }
    }
    public var command: String { rawValue }
    public var signIn: String {
        switch self {
        case .claude: "claude auth login --console"
        case .codex: "codex login"
        case .grok: "grok login"
        }
    }

    public var site: String {
        switch self {
        case .claude: "https://code.claude.com/docs/en/quickstart"
        case .codex: "https://developers.openai.com/codex/cli"
        case .grok: "https://docs.x.ai/build/overview"
        }
    }

    public struct Model: Identifiable, Hashable, Sendable {
        /// What the tool calls it. Empty means the tool's own default.
        public let id: String
        public let name: String
        public static let standard = Model(id: "", name: "Default")
    }

    /// `needsAPI` is Claude signed in with something other than API billing.
    public enum State: Hashable, Sendable { case missing, signedOut, needsAPI, ready }

    public struct Status: Identifiable, Sendable {
        public let assistant: Assistant
        public var state: State
        public var path: String?
        public var models: [Model] = [.standard]
        public var id: Assistant { assistant }
        public init(assistant: Assistant, state: State, path: String? = nil, models: [Model] = [.standard]) {
            self.assistant = assistant; self.state = state; self.path = path; self.models = models
        }
    }

    public enum Problem: LocalizedError, Equatable {
        case missing(Assistant), signedOut(Assistant), needsAPI(Assistant), limit(Assistant), timeout(Assistant), noAnswer(Assistant, String)
        public var errorDescription: String? {
            switch self {
            case .missing(let a): "The \(a.name) command-line tool is not on this Mac."
            case .signedOut(let a): "\(a.name) is not signed in. Run “\(a.signIn)” in Terminal, then try again."
            case .needsAPI(let a): "\(a.name) is not signed in with API billing, so nothing was sent."
            case .limit(let a): "\(a.name) has reached its usage limit. Try again later, or choose another AI."
            case .timeout(let a): "\(a.name) took longer than 15 minutes, so Eddy stopped it. Try a shorter period."
            case .noAnswer(let a, let why): "\(a.name) did not give a usable answer." + (why.isEmpty ? "" : " It said: \(why)")
            }
        }
    }

    // MARK: Finding

    /// Where these tools install themselves. An app opened from Finder does not get the PATH of your shell.
    static func folders(home: String) -> [String] {
        ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.grok/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin", "\(home)/.bun/bin", "\(home)/.volta/bin"]
    }

    public func find(home: String = NSHomeDirectory()) -> String? {
        Self.folders(home: home).map { $0 + "/" + command }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public func status(home: String = NSHomeDirectory()) async -> Status {
        guard let path = find(home: home) else { return Status(assistant: self, state: .missing) }
        var s = Status(assistant: self, state: .signedOut, path: path)
        @Sendable func ask(_ arguments: [String]) async -> String {
            guard let r = try? await Command.run(path, arguments, home: home, limit: 25) else { return "" }
            return r.out + "\n" + r.error
        }
        switch self {
        case .claude:
            s.state = await Self.claudeState(path, home)
            s.models += [("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku"), ("fable", "Fable")].map { Model(id: $0.0, name: $0.1) }
        case .codex:
            async let login = ask(["login", "status"])
            async let list = ask(["debug", "models"])
            if await login.contains("Logged in") { s.state = .ready }
            s.models += Self.codexModels(await list)
        case .grok:
            let list = await ask(["models"])
            if !list.isEmpty, !list.localizedCaseInsensitiveContains("not authenticated"), !list.localizedCaseInsensitiveContains("not logged in"), list.contains("Available models") { s.state = .ready }
            s.models += Self.grokModels(list)
        }
        return s
    }

    /// Lets through only what is known to be API billing: a key, a cloud provider, or a Claude Console sign-in.
    private static func claudeState(_ path: String, _ home: String) async -> State {
        func ask(_ more: [String]) async -> String { (try? await Command.run(path, ["auth", "status"] + more, home: home, limit: 25))?.out ?? "" }
        let d = (try? JSONSerialization.jsonObject(with: Data((PromptText.json(in: await ask([])) ?? "").utf8))) as? [String: Any]
        guard d?["loggedIn"] as? Bool == true else { return .signedOut }
        switch d?["authMethod"] as? String {
        case "api_key", "api_key_helper", "third_party": return .ready
        // Both a Console sign-in and a long-lived plan token are called this. Only the text form tells them apart.
        case "oauth_token": return await ask(["--text"]).split(separator: "\n").contains { $0.hasPrefix("Profile:") } ? .ready : .needsAPI
        default: return .needsAPI
        }
    }

    static func codexModels(_ text: String) -> [Model] {
        guard let json = PromptText.json(in: text), let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return [] }
        return (d["models"] as? [[String: Any]] ?? []).filter { $0["visibility"] as? String == "list" }
            .compactMap { m in (m["slug"] as? String).map { Model(id: $0, name: m["display_name"] as? String ?? $0) } }
    }

    /// Lines such as `  * grok-4.7 (default)`.
    static func grokModels(_ text: String) -> [Model] {
        guard let start = text.range(of: "Available models:") else { return [] }
        return text[start.upperBound...].split(separator: "\n").compactMap { line in
            let l = line.trimmingCharacters(in: .whitespaces)
            guard l.hasPrefix("*") || l.hasPrefix("-"), let id = l.dropFirst().split(separator: " ").first.map(String.init), id != "default" else { return nil }
            return Model(id: id, name: Pricing.displayName(id))
        }
    }

    // MARK: Asking

    /// The tools are used as plain text models: every ability to run commands, change files or browse is turned off, and
    /// they start in an empty folder.
    func arguments(model: String, schema: String, schemaFile: String, answerFile: String, folder: String, session: String) -> [String] {
        let pick = model.isEmpty ? [] : ["--model", model]
        switch self {
        case .claude:
            return ["-p", "--output-format", "json", "--json-schema", schema, "--tools", "", "--safe-mode", "--no-session-persistence"] + pick
        case .codex:
            return ["exec", "--ephemeral", "--skip-git-repo-check", "--ignore-user-config", "--ignore-rules", "--sandbox", "read-only", "--color", "never",
                    "--output-schema", schemaFile, "--output-last-message", answerFile, "--cd", folder] + pick + ["-"]
        case .grok:
            // No --json-schema: Grok refuses it for some accounts. The request itself describes the answer.
            return ["--no-auto-update", "--no-subagents", "--no-memory", "--no-plan", "--disable-web-search",
                    "--disallowed-tools", "run_terminal_cmd,task,read_file,grep,list_dir,StrReplace,write,Delete,web_search,web_fetch,image_gen,Execute"]
                + ["Bash", "Read", "Grep", "Edit", "Write", "WebFetch", "MCPTool"].flatMap { ["--deny", $0] }
                + ["--session-id", session, "--cwd", folder, "--output-format", "json"] + pick + ["-p", "-"]
        }
    }

    /// Sends one request and returns the JSON object that answers it.
    public func ask(_ prompt: String, schema: Schema, model: String = "", home: String = NSHomeDirectory(), support: URL = LogScanner.supportFolder) async throws -> Data {
        guard let path = find(home: home) else { throw Problem.missing(self) }
        // The sign-in may have changed since Eddy last looked.
        if self == .claude {
            switch await Self.claudeState(path, home) {
            case .ready: break
            case .needsAPI: throw Problem.needsAPI(self)
            default: throw Problem.signedOut(self)
            }
            try Task.checkCancellation()
        }
        let fm = FileManager.default
        let folder = support.appending(path: "work/" + UUID().uuidString)
        let inside = folder.appending(path: "empty")
        try fm.createDirectory(at: inside, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Nothing of the request or the answer stays behind.
        defer {
            try? fm.removeItem(at: folder)
            if self == .grok { Self.clearGrokHistory(of: folder.lastPathComponent, home: home) }
        }
        let schemaFile = folder.appending(path: "schema.json"), answerFile = folder.appending(path: "answer.json")
        let text = schema.json
        try Data(text.utf8).write(to: schemaFile)
        let session = UUID().uuidString.lowercased()
        let r: Command.Result
        do {
            r = try await Command.run(path, arguments(model: model, schema: text, schemaFile: schemaFile.path, answerFile: answerFile.path, folder: inside.path, session: session),
                                      input: prompt, home: home, folder: inside, limit: 900)
        } catch {
            await forget(session, path, home)
            if case Command.Failure.timeout = error { throw Problem.timeout(self) }
            throw error
        }
        await forget(session, path, home)
        let answers = [try? Data(contentsOf: answerFile), Data(r.out.utf8)].compactMap(\.self)
        for a in answers { if let found = Self.object(in: a, with: schema.keys) { return found } }
        let said = [Self.message(in: r.out), r.error, r.out].compactMap(\.self).first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
        let low = said.lowercased()
        if ["not logged in", "not authenticated", "not signed in", "/login", "log in", "unauthorized", "401"].contains(where: low.contains) { throw Problem.signedOut(self) }
        if ["usage limit", "rate limit", "quota", "out of credits", "hit your", "429"].contains(where: low.contains) { throw Problem.limit(self) }
        throw Problem.noAnswer(self, String(said.split(whereSeparator: \.isWhitespace).joined(separator: " ").suffix(240)))
    }

    /// Grok keeps a transcript of every run. This one is Eddy's, so Eddy takes it away again, also after Stop.
    private func forget(_ session: String, _ path: String, _ home: String) async {
        guard self == .grok else { return }
        await Task.detached { _ = try? await Command.run(path, ["sessions", "delete", session], home: home, limit: 20) }.value
    }

    /// Grok also keeps each prompt in a folder named after the folder it ran in. Eddy's has a unique name, so only that one goes.
    static func clearGrokHistory(of run: String, home: String) {
        let sessions = URL(filePath: home).appending(path: ".grok/sessions")
        guard run.count == 36, let names = try? FileManager.default.contentsOfDirectory(atPath: sessions.path) else { return }
        for name in names where name.hasSuffix("%2F" + run + "%2Fempty") { try? FileManager.default.removeItem(at: sessions.appending(path: name)) }
    }

    /// Finds the answer wherever a tool puts it: as an object, inside another object, or as text.
    static func object(in data: Data, with keys: [String]) -> Data? {
        func look(_ v: Any, _ depth: Int) -> [String: Any]? {
            if depth > 6 { return nil }
            if let d = v as? [String: Any] {
                if keys.allSatisfy({ d[$0] != nil }) { return d }
                for (_, inner) in d.sorted(by: { $0.key < $1.key }) { if let hit = look(inner, depth + 1) { return hit } }
            } else if let list = v as? [Any] {
                for inner in list.reversed() { if let hit = look(inner, depth + 1) { return hit } }
            } else if let s = v as? String, s.contains("{"), let json = PromptText.json(in: s), let inner = try? JSONSerialization.jsonObject(with: Data(json.utf8)) {
                return look(inner, depth + 1)
            }
            return nil
        }
        return look(String(decoding: data, as: UTF8.self), 0).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
    }

    private static func message(in out: String) -> String? {
        guard let json = PromptText.json(in: out), let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return nil }
        if let list = d["errors"] as? [Any], !list.isEmpty { return list.map { "\($0)" }.joined(separator: " ") }
        return d["structuredOutputError"] as? String ?? d["result"] as? String ?? d["error"] as? String ?? d["message"] as? String ?? d["text"] as? String
    }
}

extension PromptText {
    /// The outermost JSON object in a text that may have words or code fences around it.
    static func json(in s: String) -> String? {
        guard let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b else { return nil }
        return String(s[a...b])
    }
}

/// Describes the answer an AI must give. Every field is required, which all three tools accept.
public indirect enum Schema: Sendable {
    case text(String)
    case list(Schema)
    case object([(String, Schema)])

    var keys: [String] { if case .object(let fields) = self { fields.map(\.0) } else { [] } }

    private var value: [String: Any] {
        switch self {
        case .text(let about): about.isEmpty ? ["type": "string"] : ["type": "string", "description": about]
        case .list(let of): ["type": "array", "items": of.value]
        case .object(let fields):
            ["type": "object", "additionalProperties": false, "required": fields.map(\.0), "properties": Dictionary(uniqueKeysWithValues: fields.map { ($0.0, $0.1.value) })]
        }
    }
    var json: String { String(decoding: (try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys)) ?? Data(), as: UTF8.self) }
}

/// Runs a command-line tool to its end.
enum Command {
    struct Result: Sendable { let code: Int32; let out: String; let error: String }
    enum Failure: Error { case timeout }

    private final class Box: @unchecked Sendable {
        let process = Process()
        private let lock = NSLock()
        private var stopped = false, started = false
        func start() throws {
            lock.lock(); defer { lock.unlock() }
            if stopped { throw CancellationError() }
            try process.run()
            started = true
        }
        func stop() {
            lock.lock(); defer { lock.unlock() }
            stopped = true
            guard started, process.isRunning else { return }
            process.terminate()
            let pid = process.processIdentifier
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [process] in if process.isRunning { kill(pid, SIGKILL) } }
        }
    }

    /// - Parameter answer: for a tool that stops as soon as its input ends: the input stays open until this shows up in what it prints.
    static func run(_ path: String, _ arguments: [String], input: String? = nil, until answer: String? = nil, home: String, folder: URL? = nil, limit: Double) async throws -> Result {
        let fm = FileManager.default
        // Output goes to files, because a helper the tool leaves running would keep a pipe open forever.
        let scratch = fm.temporaryDirectory.appending(path: "eddy-" + UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: scratch) }
        func file(_ name: String) -> URL { scratch.appending(path: name) }
        for name in ["in", "out", "error"] { try Data((name == "in" ? input ?? "" : "").utf8).write(to: file(name)) }

        let box = Box(), p = box.process
        p.executableURL = URL(filePath: path)
        p.arguments = arguments
        p.currentDirectoryURL = folder ?? scratch
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = (Assistant.folders(home: home) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":")
        environment["HOME"] = home
        environment["NO_COLOR"] = "1"
        p.environment = environment
        let pipe = answer == nil ? nil : Pipe()
        if let pipe {
            // A tool that quits early must not take Eddy with it.
            _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            p.standardInput = pipe
        } else { p.standardInput = try FileHandle(forReadingFrom: file("in")) }
        p.standardOutput = try FileHandle(forWritingTo: file("out"))
        p.standardError = try FileHandle(forWritingTo: file("error"))

        let talk = Task {
            guard let pipe, let answer else { return }
            try? pipe.fileHandleForWriting.write(contentsOf: Data((input ?? "").utf8))
            let out = scratch.appending(path: "out")
            while !Task.isCancelled, (try? String(decoding: Data(contentsOf: out), as: UTF8.self))?.contains(answer) != true { try? await Task.sleep(for: .milliseconds(80)) }
            try? pipe.fileHandleForWriting.close()
        }
        defer { talk.cancel() }
        let late = Task { try await Task.sleep(for: .seconds(limit)); box.stop() }
        let began = Date.now
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                p.terminationHandler = { _ in c.resume() }
                do { try box.start() } catch { p.terminationHandler = nil; c.resume(throwing: error) }
            }
        } onCancel: { box.stop() }
        late.cancel()
        try Task.checkCancellation()
        if p.terminationReason == .uncaughtSignal, began.distance(to: .now) >= limit { throw Failure.timeout }
        func text(_ name: String) -> String { (try? String(decoding: Data(contentsOf: file(name)), as: UTF8.self)) ?? "" }
        return Result(code: p.terminationStatus, out: text("out"), error: text("error"))
    }
}

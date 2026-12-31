import SwiftUI
import EddyCore

/// Your prompts, the AI you connected, and what you keep: everything behind Skills and Coach.
/// It reads prompts only once one of those pages, or the year, is opened.
@MainActor @Observable
final class Studio {
    private(set) var habits = Habits()
    private(set) var ready = false
    /// Every skill on this Mac, and how often Claude Code used it.
    private(set) var installed: [InstalledSkill] = []
    private(set) var uses: [String: (count: Int, last: Date)] = [:]
    /// Every project with prompts, whatever the period.
    private(set) var projects: [String] = []
    /// How often each model's work was followed by a request to fix it, in the period on show.
    private(set) var fixRates: [Analysis.FixRate] = []

    /// The share of prompts that asked for a fix, over up to 12 equal parts of the period.
    struct FixPoint: Identifiable { let start: Date, end: Date, prompts: Int, share: Double; var id: Date { start } }
    private(set) var fixTrend: [FixPoint] = []
    /// How often you typed what each skill stands in for.
    private(set) var reach: [Skill.ID: Int] = [:]

    private(set) var shelf = Shelf()
    /// Set when the saved library could not be read. Nothing is written then, so the file is never lost.
    private(set) var shelfProblem: String?
    /// An earlier report picked to look at. A new analysis goes back to the latest.
    var chosen: Report.ID?
    var report: Report? { shelf.reports.first { $0.id == chosen } ?? shelf.reports.first }
    /// Prompts typed since the latest analysis read them.
    func newSince(_ report: Report) -> Int {
        let last = shelf.reports.first?.through ?? report.made
        return all.reduce(0) { $0 + ($1.time > last && !excluded.contains(places[$1.session] ?? "") ? 1 : 0) }
    }

    // MARK: Your AI

    private(set) var statuses: [Assistant.Status] = []
    private(set) var checking = false
    var assistant = Assistant(rawValue: UserDefaults.standard.string(forKey: "assistant") ?? "") ?? .grok {
        didSet { UserDefaults.standard.set(assistant.rawValue, forKey: "assistant") }
    }
    private var models = UserDefaults.standard.dictionary(forKey: "assistantModels") as? [String: String] ?? [:]
    var model: String {
        get { Assistant.current(models[assistant.rawValue] ?? "", in: status.models) }
        set { models[assistant.rawValue] = newValue; UserDefaults.standard.set(models, forKey: "assistantModels") }
    }
    /// Remembered for each AI. A model that does not know the level uses its own.
    private var efforts = UserDefaults.standard.dictionary(forKey: "assistantEfforts") as? [String: String] ?? [:]
    var effort: String {
        get {
            let chosen = efforts[assistant.rawValue] ?? ""
            return levels.contains { $0.id == chosen } ? chosen : ""
        }
        set { efforts[assistant.rawValue] = newValue; UserDefaults.standard.set(efforts, forKey: "assistantEfforts") }
    }
    private var chosenModel: Assistant.Model? { status.models.first { $0.id == model } }
    var levels: [EffortLevel] { chosenModel?.efforts ?? [] }
    /// The level the chosen model uses by itself, if known.
    var usualEffort: EffortLevel? { levels.first { $0.id == chosenModel?.usual } }
    var status: Assistant.Status { statuses.first { $0.assistant == assistant } ?? .init(assistant: assistant, state: .missing) }

    /// Projects whose prompts are never sent.
    var excluded = Set(UserDefaults.standard.stringArray(forKey: "excludedProjects") ?? []) {
        didSet { UserDefaults.standard.set(excluded.sorted(), forKey: "excludedProjects") }
    }

    struct Run { let assistant: Assistant; let prompts: Int; let sample: [String]; let began = Date.now; var stopped = false }
    private(set) var run: Run?
    private var job: Task<Void, Never>?
    var problem: String?

    private let store = PromptStore()
    private var all: [Prompt] = []
    private var places: [String: String] = [:]
    private var read = Date.distantPast
    private var generation = 0

    /// Somewhere else than your library, to try things out: `-shelf /some/folder`.
    private static let folder = UserDefaults.standard.string(forKey: "shelf").map { URL(filePath: $0) } ?? LogScanner.supportFolder

    init() {
        do {
            shelf = try Shelf.load(from: Self.folder)
            var new = shelf
            if new.adoptPrompts() {
                // The file from version 1.1 stays beside the new one.
                let backup = Self.folder.appending(path: "library-1.1.json")
                if !FileManager.default.fileExists(atPath: backup.path) { try FileManager.default.copyItem(at: Self.folder.appending(path: "library.json"), to: backup) }
                try new.save(to: Self.folder)
                shelf = new
            }
        } catch { shelfProblem = "Your saved library could not be read, so Eddy will not change it. The file is library.json in Eddy’s Application Support folder." }
    }

    // MARK: Reading

    /// Works out the habits for what is on show: the period, the day and the agents.
    func load(_ app: AppModel) async {
        generation += 1
        let mine = generation
        await readPrompts(app)
        guard mine == generation else { return }
        let prompts = shown(app)
        let entries = app.snapshot.entries
        let (found, rates, trend) = await Task.detached(priority: .userInitiated) { (Habits.find(prompts), Analysis.fixRates(prompts, entries, atLeast: 20), Self.trend(prompts)) }.value
        guard mine == generation else { return }
        habits = found
        fixRates = rates
        fixTrend = trend
        withAnimation(Motion.settle) { ready = true }
    }

    private nonisolated static func trend(_ prompts: [Prompt]) -> [FixPoint] {
        guard let first = prompts.first?.time, let last = prompts.last?.time, prompts.count >= 40 else { return [] }
        let parts = min(12, prompts.count / 10), step = max(first.distance(to: last), 1) / Double(parts)
        let sorted = Dictionary(grouping: prompts) { min(parts - 1, Int(first.distance(to: $0.time) / step)) }
        // A stretch with only a few prompts says nothing.
        return sorted.filter { $0.value.count >= 8 }.map { i, mine in
            FixPoint(start: first + Double(i) * step, end: first + Double(i + 1) * step, prompts: mine.count, share: Double(mine.filter { Habits.isFix($0.text) }.count) / Double(mine.count))
        }.sorted { $0.start < $1.start }
    }

    private func countReach() async {
        let skills = shelf.skills.filter { !$0.replaces.isEmpty }, texts = all.map(\.text)
        let counts = await Task.detached(priority: .utility) { Habits.count(skills.map(\.replaces), in: texts) }.value
        reach = Dictionary(zip(skills.map(\.id), counts), uniquingKeysWith: { a, _ in a })
    }

    private func readPrompts(_ app: AppModel) async {
        guard app.library.scanned > read else { return }
        let scanned = app.library.scanned, got = await store.read()
        all = got.prompts
        summaries = got.summaries
        places = app.library.sessions.mapValues(\.project)
        projects = Set(all.map { app.project($0) }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        read = scanned
        uses = Dictionary(grouping: got.uses, by: \.skill).mapValues { ($0.count, $0.map(\.time).max()!) }
        installed = await Task.detached { InstalledSkill.all() }.value
        await countReach()
    }

    /// The year in review, over every agent and whatever period is on show.
    private(set) var year: Yearbook?
    func loadYear(_ app: AppModel) async {
        await readPrompts(app)
        let prompts = all, library = app.library
        year = await Task.detached(priority: .userInitiated) {
            Yearbook(Yearbook.current(), entries: library.entries, prompts: prompts, sessions: library.sessions)
        }.value
    }

    /// Reads the prompts alone, for the Sessions page.
    func loadPrompts(_ app: AppModel) async { await readPrompts(app); if !promptsRead { promptsRead = true } }
    private(set) var promptsRead = false

    /// When agents replaced the older part of a session with a summary, for each session.
    private(set) var summaries: [String: [Date]] = [:]
    func prompts(in session: String) -> [Prompt] { all.filter { $0.session == session } }

    /// The sessions in which you typed this, each with the words around the latest place.
    func search(_ words: String) async -> [String: String] {
        let all = all
        return await Task.detached(priority: .userInitiated) {
            var found: [String: String] = [:]
            for p in all.reversed() where found[p.session] == nil {
                guard let r = p.text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
                let from = p.text.index(r.lowerBound, offsetBy: -40, limitedBy: p.text.startIndex) ?? p.text.startIndex
                let to = p.text.index(r.upperBound, offsetBy: 80, limitedBy: p.text.endIndex) ?? p.text.endIndex
                let flat = p.text[from..<to].split(whereSeparator: \.isWhitespace).joined(separator: " ")
                found[p.session] = (from > p.text.startIndex ? "…" : "") + flat + (to < p.text.endIndex ? "…" : "")
            }
            return found
        }.value
    }

    private func shown(_ app: AppModel) -> [Prompt] {
        let period = app.snapshot.interval, hidden = app.hidden
        return all.filter { $0.time >= period.start && $0.time < period.end && !hidden.contains($0.agent) }
    }

    /// The exact request that would be sent now. It covers everything on record, so one answer serves every period.
    func request(_ app: AppModel) async -> Analysis {
        let excluded = excluded, library = app.library
        let prompts = all.filter { !excluded.contains(app.project($0)) }
        let known = installed.map { ($0.name, $0.about) }, drafts = shelf.skills.filter { $0.written.isEmpty && $0.edited != true && $0.lessons == nil }
        return await Task.detached(priority: .userInitiated) {
            Analysis(prompts: prompts, habits: Habits.find(prompts), library: library, entries: library.entries[...], known: known, drafts: drafts)
        }.value
    }

    // MARK: Asking

    func check() async {
        guard !checking else { return }
        checking = true
        await withTaskGroup(of: Assistant.Status.self) { group in
            for a in Assistant.allCases { group.addTask { await a.status() } }
            var found: [Assistant.Status] = []
            for await s in group { found.append(s) }
            statuses = Assistant.allCases.compactMap { a in found.first { $0.assistant == a } }
        }
        // The first time, start with one that works.
        if UserDefaults.standard.string(forKey: "assistant") == nil, status.state != .ready, let works = statuses.first(where: { $0.state == .ready && $0.assistant != .codex }) {
            assistant = works.assistant
        }
        checking = false
    }

    func start(_ app: AppModel) {
        guard run == nil, job == nil else { return }
        problem = nil
        let assistant = assistant, model = model, effort = effort
        let id = UUID()
        let new = Task {
            defer { Self.jobs[id] = nil }
            // After Stop another run may have begun, and this one no longer has a say.
            defer { if !Task.isCancelled { job = nil } }
            await readPrompts(app)
            let request = await request(app)
            guard !Task.isCancelled else { return }
            guard request.prompts >= 5 else {
                problem = "There are not enough prompts yet. Use your agents a little more, then come back."
                return
            }
            // What you say most comes first, then a few others so there is enough to show.
            func short(_ texts: [String]) -> [String] { texts.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { (6...64).contains($0.count) } }
            let again = short(habits.groups.filter { $0.count > 1 && $0.kind != .goAhead }.prefix(40).map(\.text)), rest = short(all.suffix(400).map(\.text)).filter { $0.count >= 16 }
            var seen = Set<String>()
            let sample = (again + rest.shuffled()).filter { seen.insert($0.lowercased()).inserted }.prefix(64)
            withAnimation(Motion.settle) { run = Run(assistant: assistant, prompts: request.prompts, sample: Array(sample)) }
            do {
                let answer = try await assistant.ask(request.text, schema: Analysis.schema, model: model, effort: effort)
                try Task.checkCancellation()
                let found = try request.findings(from: answer, assistant: assistant, model: model)
                change {
                    $0.reports.insert(found.report, at: 0)
                    $0.add(found.skills)
                }
                chosen = nil
                await countReach()
            } catch where Task.isCancelled {
                return
            } catch is DecodingError {
                problem = "\(assistant.name)’s answer was not in the form Eddy asked for. Trying again usually helps."
            } catch {
                problem = error.localizedDescription
                switch error {
                case Assistant.Problem.signedOut, Assistant.Problem.needsAPI: Task { await check() }
                default: break
                }
            }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.settle) { run = nil }
        }
        job = new
        Self.jobs[id] = new
    }

    /// Every run that has not ended yet, also those that were stopped and are still cleaning up.
    private static var jobs: [UUID: Task<Void, Never>] = [:]
    static var busy: Bool { !jobs.isEmpty }
    /// Stops them all and waits until they are done, though never for long.
    static func finish() async {
        jobs.values.forEach { $0.cancel() }
        for _ in 0..<80 where busy { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// The page goes back at once. The AI's tool may need a few seconds to quit and clean up, which nobody has to wait for.
    /// - Parameter pause: how long the page stays to show it falling apart. The work itself ends at once.
    func stop(pause: Double) {
        job?.cancel()
        job = nil
        guard pause > 0, let began = run?.began else { return withAnimation(Motion.settle) { run = nil } }
        withAnimation(.smooth(duration: 0.25)) { run?.stopped = true }
        Task {
            try? await Task.sleep(for: .seconds(pause))
            if run?.began == began { withAnimation(Motion.settle) { run = nil } }
        }
    }

    // MARK: Keeping

    func change(_ edit: (inout Shelf) -> Void) {
        guard shelfProblem == nil else { problem = shelfProblem; return }
        var new = shelf
        edit(&new)
        do { try new.save(to: Self.folder); withAnimation(Motion.settle) { shelf = new } } catch { problem = "This could not be saved. \(error.localizedDescription)" }
    }

    func save(_ skill: Skill) {
        change { s in if let i = s.skills.firstIndex(where: { $0.id == skill.id }) { s.skills[i] = skill } else { s.skills.insert(skill, at: 0) } }
    }

    /// Puts a skill where an agent finds it, or takes it away again. Returns what went wrong.
    func set(_ skill: Skill, in spot: Skill.Spot, on: Bool) -> String? {
        guard shelfProblem == nil else { return shelfProblem }
        var s = skill
        do { if on { try s.add(to: spot) } else { try s.remove(from: spot) } } catch { return error.localizedDescription }
        save(s)
        Task { installed = await Task.detached { InstalledSkill.all() }.value }
        return nil
    }

    /// Saves a new version of a skill and brings the installed copies up to date. One place that refuses does not hold up the others.
    func update(_ skill: Skill) -> String? {
        save(skill)
        var wrong: String?
        for spot in skill.spots where skill.written[spot.id] != skill.file {
            guard let now = shelf.skills.first(where: { $0.id == skill.id }) else { break }
            if let w = set(now, in: spot, on: true) { wrong = w }
        }
        return wrong ?? shelfProblem
    }

    /// The skill made from your lessons, if you made it.
    var askFirst: Skill? { shelf.skills.first { $0.lessons != nil } }

    /// How often you typed what a skill replaces, per week, before it was added and since.
    func effect(of skill: Skill) -> (before: Double, after: Double, days: Int)? {
        guard let added = skill.added, !skill.replaces.isEmpty else { return nil }
        let days = added.distance(to: .now) / 86400
        guard days >= 3 else { return nil }
        let start = added.addingTimeInterval(-28 * 86400)
        let like = all.filter { p in p.time >= start && skill.replaces.contains { Habits.alike($0, p.text) } }
        let before = like.filter { $0.time < added }.count
        return (Double(before) / 4, Double(like.count - before) / days * 7, Int(days))
    }
}

extension AppModel {
    func project(_ p: Prompt) -> String { library.sessions[p.session]?.project ?? "Scratch" }
}

func copy(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

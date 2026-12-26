import SwiftUI
import EddyCore

enum Page: String, CaseIterable, Identifiable {
    case overview, sessions, projects, models, rhythm, insights, compare, start, limits, year, skills, coach, sources
    /// Pages that always show the same span of time.
    static let undated: [Page] = [.compare, .limits, .year, .sources]
    /// Pages keep the number they first had, whatever comes in between.
    var shortcut: KeyEquivalent? {
        let numbers: [Page] = [.sessions, .overview, .projects, .models, .rhythm, .insights, .limits, .year, .skills, .coach]
        return numbers.firstIndex(of: self).map { KeyEquivalent(Character("\($0)")) }
    }
    var id: String { rawValue }
    var title: String {
        switch self {
        case .sources: "Prices & Sources"
        case .year: "Your \(String(Yearbook.current()))"
        case .compare: "Before & After"
        case .start: "Lighter Start"
        default: rawValue.capitalized
        }
    }
}

/// A row in the sidebar. Pages that answer the same kind of question share one and are its tabs.
enum Place: CaseIterable, Identifiable {
    case overview, sessions, breakdown, limits, improve, skills, year
    var id: Self { self }
    var pages: [Page] {
        switch self {
        case .overview: [.overview]
        case .sessions: [.sessions]
        case .breakdown: [.projects, .models, .rhythm]
        case .limits: [.limits]
        case .improve: [.insights, .compare, .start, .coach]
        case .skills: [.skills]
        case .year: [.year]
        }
    }
    var title: String {
        switch self {
        case .breakdown: "Breakdown"
        case .improve: "Improve"
        default: pages[0].title
        }
    }
}

extension Page {
    /// Nil for a page that is not one of the places, but opens from the foot of the sidebar.
    var place: Place? { Place.allCases.first { $0.pages.contains(self) } }
}

extension Span {
    var short: String {
        switch self {
        case .today: "Today"
        case .week: "7D"
        case .month: "30D"
        case .quarter: "90D"
        case .year: "1Y"
        case .all: "All"
        }
    }
    /// Completes a sentence: "$40 of inference in the last 7 days".
    var phrase: String {
        switch self {
        case .today: "today"
        case .week: "in the last 7 days"
        case .month: "in the last 30 days"
        case .quarter: "in the last 90 days"
        case .year: "in the last year"
        case .all: "in all"
        }
    }
    var previous: String {
        switch self {
        case .today: "yesterday"
        case .week: "previous 7 days"
        case .month: "previous 30 days"
        case .quarter: "previous 90 days"
        case .year: "previous year"
        case .all: ""
        }
    }
}

/// Narrows the Sessions page to what someone clicked elsewhere.
struct SessionFilter: Equatable {
    var project: String?
    var model: String?
    /// "" stands for not recorded.
    var effort: String?
    /// Instead of the period in the toolbar.
    var interval: DateInterval?

    func takes(_ e: Entry) -> Bool {
        (project == nil || e.project == project) && (model == nil || e.model == model) && (effort == nil || !e.model.isEmpty && e.effort == effort)
    }
}

/// Everything the pages show for one combination of period and agents, worked out once per change.
struct Snapshot {
    var interval = DateInterval(start: .now, duration: 1)
    var entries: ArraySlice<Entry> = []
    /// The same length of time just before, when there is a full one on record.
    var previousEntries: ArraySlice<Entry> = []
    var totals = Totals()
    var previous: Totals?
    var projects: [Ranked] = []
    /// Totals per project in the previous period.
    var projectsBefore: [String: Totals] = [:]
    /// Totals per project for each step of the period, for the small charts.
    var projectTrends: [String: [Totals]] = [:]
    var models: [Ranked] = []
    var sessionCount = 0
    /// The model that answered most often.
    var favorite: Ranked? { models.max { $0.totals.requests < $1.totals.requests } }
}

@MainActor @Observable
final class AppModel {
    private(set) var page = Page.overview { didSet { if let place = page.place { tabs[place] = page } } }
    /// The tab each place was left on, so it opens there again.
    private var tabs: [Place: Page] = [:]
    var places: [Place] { Place.allCases.filter { pages.contains($0.pages[0]) } }
    /// Every page there is right now. The year comes only when it ends.
    private(set) var pages = AppModel.openPages
    private static var openPages: [Page] { Page.allCases.filter { $0 != .year || Yearbook.inSeason() } }
    var span = Span(rawValue: UserDefaults.standard.string(forKey: "span") ?? "") ?? .month {
        didSet { UserDefaults.standard.set(span.rawValue, forKey: "span"); day = nil; rebuild() }
    }
    /// The periods worth offering. All is left out while everything on record fits in the last year, where it would match 1Y.
    var spans: [Span] {
        let more = library.entries.first.map { $0.time < Span.year.interval(earliest: nil).start } ?? false
        return Span.allCases.filter { $0 != .all || more || (loading && span == .all) }
    }
    /// A single day picked from a chart. Narrows the period until cleared.
    var day: Date? { didSet { if day != oldValue { rebuild() } } }
    /// How today and this month are going. Does not depend on the period.
    private(set) var pace = Analytics.Pace()
    private(set) var hidden = AppModel.savedHidden {
        didSet { UserDefaults.standard.set(hidden.map(\.rawValue).sorted(), forKey: "hiddenAgents"); rebuild() }
    }
    /// The agents left out last time. Something always stays on show.
    private static var savedHidden: Set<Agent> {
        let saved = Set((UserDefaults.standard.stringArray(forKey: "hiddenAgents") ?? []).compactMap(Agent.init))
        return saved.count < Agent.allCases.count ? saved : []
    }
    /// The project open on the Projects page, or nil for the list.
    var selectedProject: String?
    /// The model on its own on the Models page, or nil for all of them.
    var selectedModel: String?

    var sessionFilter = SessionFilter()
    /// The session whose details are open, over whatever page is on show.
    var openSession: String?

    /// Opens the sessions behind a number.
    func showSessions(_ filter: SessionFilter) {
        go(to: .sessions)
        sessionFilter = filter
    }

    func go(to place: Place) { go(to: tabs[place] ?? place.pages[0]) }

    func go(to page: Page, project: String? = nil, model: String? = nil) {
        selectedProject = project
        selectedModel = model
        sessionFilter = SessionFilter()
        self.page = page
    }

    private(set) var library = Library()
    private(set) var snapshot = Snapshot()
    /// Every day on record for the visible agents, whatever the period.
    private(set) var days: [Date: Totals] = [:]
    private(set) var agentCosts: [Agent: Double] = [:]
    private(set) var loading = true
    /// The welcome is on show in place of the pages.
    var welcoming = Welcome.isDue()

    func showAll() { withAnimation(Motion.settle) { hidden = [] } }

    /// Adds an agent to the ones on show, or takes it away.
    func toggle(_ agent: Agent) {
        withAnimation(Motion.settle) {
            if hidden.contains(agent) { hidden.remove(agent) } else if hidden.count < Agent.allCases.count - 1 { hidden.insert(agent) }
        }
    }

    // MARK: Prices

    enum PriceStatus {
        case idle, checking, failed(String)
        /// The prices that moved, and what that did to the all-time total.
        case done([PriceChange], before: Double, after: Double)
    }
    private(set) var priceStatus = PriceStatus.idle
    var checksPricesDaily = UserDefaults.standard.object(forKey: "checksPricesDaily") as? Bool ?? true {
        didSet { UserDefaults.standard.set(checksPricesDaily, forKey: "checksPricesDaily") }
    }
    private var triedPrices = Date.distantPast

    func updatePrices() async {
        if case .checking = priceStatus { return }
        priceStatus = .checking
        triedPrices = .now
        do {
            let feed = try await PriceFeed.fetch()
            try feed.save(to: LogScanner.supportFolder)
            let old = library.pricing, before = library.entries.reduce(0) { $0 + $1.cost }
            await refresh(waiting: true)
            let changes = PriceChange.between(old, library.pricing, models: Set(library.entries.map(\.model)))
            withAnimation(Motion.settle) {
                priceStatus = .done(changes, before: before, after: library.entries.reduce(0) { $0 + $1.cost })
            }
        } catch {
            withAnimation(Motion.settle) { priceStatus = .failed(error.localizedDescription) }
        }
    }

    /// Saves a price of the user's own, or goes back to the list price when `tier` is nil.
    func setPrice(_ model: String, _ tier: Rate.Tier?) async throws {
        try Pricing.setOverride(model, tier, in: LogScanner.supportFolder)
        await refresh(waiting: true)
    }

    private func updatePricesIfDue() async {
        let last = max(library.pricing.fetched ?? .distantPast, triedPrices)
        if checksPricesDaily, last < .now.addingTimeInterval(-86400) { await updatePrices() }
    }

    private let scanner = LogScanner()
    private var busy = false
    private var modelColors: [String: Color] = [:]
    private var lastRefresh = Date.distantPast

    @ObservationIgnored private var watcher: LogWatcher?
    @ObservationIgnored private var catchingUp: Task<Void, Never>?
    /// Something changed that was not looked at yet.
    @ObservationIgnored private var stirred = false
    private var inView: Bool { NSApp.occlusionState.contains(.visible) && NSApp.windows.contains { $0.isVisible && $0.canBecomeMain } }

    /// macOS says when a log changes. While an agent works that is all the time, so it is read every few seconds at most,
    /// less often when Eddy is not in front, and not at all when there is nothing of it to see.
    private func heard() {
        stirred = true
        guard catchingUp == nil else { return }
        catchingUp = Task {
            let gap = inView ? (NSApp.isActive ? 3.0 : 10) : 30, since = lastRefresh.distance(to: .now)
            if since < gap { try? await Task.sleep(for: .seconds(gap - since)) }
            catchingUp = nil
            if inView || MenuBar.saved != .off { await refresh() }
        }
    }

    /// Also looks on its own now and then, because the day moves on without any usage. `wake` catches up when Eddy comes back.
    func run() async {
        watcher = LogWatcher { [weak self] in Task { @MainActor in self?.heard() } }
        await refresh(waiting: true)
        await updatePricesIfDue()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(60), tolerance: .seconds(10))
            guard inView || MenuBar.saved != .off else { continue }
            if NSApp.isActive || lastRefresh.distance(to: .now) > 290 {
                await refresh()
                await updatePricesIfDue()
            }
        }
    }

    func wake() async { if !loading, stirred || lastRefresh.distance(to: .now) > 20 { await refresh() } }
    func rest() async { await scanner.flush() }

    /// - Parameter waiting: wait for a scan already under way and then work everything out again, to pick up new prices.
    func refresh(waiting: Bool = false) async {
        while waiting, busy { try? await Task.sleep(for: .milliseconds(50)) }
        guard !busy else { return }
        busy = true
        stirred = false
        let new = waiting ? await scanner.scan() : await scanner.scanIfChanged()
        busy = false
        lastRefresh = .now
        // A new day moves every period along even when nothing was logged.
        guard new != nil || !Calendar.current.isDate(built, inSameDayAs: .now) else {
            // What is usual by now depends on the time of day.
            pace = Analytics.pace(visible)
            return
        }
        if let new { library = new }
        loading = false
        modelColors = assignColors()
        if !spans.contains(span) { span = .year }
        if pages != Self.openPages { pages = Self.openPages }
        if !pages.contains(page) { page = .overview }
        rebuild(animated: false)
    }

    /// Colors do not depend on the period or filter, so a model looks the same everywhere. Shades go to the models that
    /// matter most lately, then overall, so a barely used new one does not take a shade from an old favorite.
    private func assignColors() -> [String: Color] {
        let recent = library.entries.filter { $0.time > .now.addingTimeInterval(-45 * 86400) }
        var weight: [String: Double] = [:]
        for (list, worth) in [(Analytics.rank(recent, by: \.model), 2.0), (Analytics.rank(library.entries, by: \.model), 1)] {
            let all = max(list.reduce(0) { $0 + $1.totals.cost }, .leastNonzeroMagnitude)
            for m in list { weight[m.id, default: 0] += worth * m.totals.cost / all }
        }
        var out: [String: Color] = [:]
        crowded = []
        for (family, ids) in Dictionary(grouping: weight.keys, by: Pricing.family) {
            let shades = Theme.shades(family), ranked = ids.sorted { (weight[$0]!, $1) > (weight[$1]!, $0) }
            // With more models than shades, the last shade stands for all the rest, which charts add up under one name.
            let own = ranked.count > shades.count ? shades.count - 1 : ranked.count
            for (i, id) in ranked.enumerated() { out[id] = shades[min(i, own, shades.count - 1)] }
            crowded.formUnion(ranked.dropFirst(own))
        }
        return out
    }

    /// Models with no shade to themselves.
    private var crowded: Set<String> = []

    /// What a chart calls a model: its own name, or its family's "Other" when it has no shade to itself.
    func chartName(_ model: String) -> String {
        crowded.contains(model) ? "Other \(Pricing.family(model))".trimmingCharacters(in: .whitespaces) : Pricing.displayName(model)
    }

    /// A shade of the color of the model's family.
    func color(_ model: String) -> Color { modelColors[model] ?? Theme.other }

    /// Sums up what changed for a project since the previous period, or nil when there is nothing to compare with.
    func change(_ project: Ranked, _ metric: Metric = .cost) -> String? {
        guard snapshot.previous != nil else { return nil }
        guard let was = snapshot.projectsBefore[project.id].map(metric.value), was > 0 else { return "New" }
        let d = metric.value(project.totals) - was
        return metric.format(abs(d)) == metric.format(0) ? "Same" : (d > 0 ? "+" : "\u{2212}") + metric.format(abs(d))
    }

    /// Worked out only when a page asks, and once per snapshot.
    var insights: [Insight] {
        let entries = snapshot.entries
        if let cached = insightCache, cached.version == version { return cached.found }
        let found = Insights.find(entries, sessions: library.sessions, pricing: library.pricing)
        insightCache = (version, found)
        return found
    }
    @ObservationIgnored private var insightCache: (version: Int, found: [Insight])?
    private(set) var version = 0
    @ObservationIgnored private var built = Date.distantPast

    /// Everything on record for the agents on show.
    var visible: [Entry] { hidden.isEmpty ? library.entries : library.entries.filter { !hidden.contains($0.agent) } }

    /// - Parameter animated: true when the person changed something. New usage arriving in the background just appears.
    private func rebuild(animated: Bool = true) {
        version += 1
        built = .now
        let visible = visible
        let calendar = Calendar.current
        let interval = day.flatMap { calendar.dateInterval(of: .day, for: $0) } ?? span.interval(earliest: visible.first?.time)
        let entries = Analytics.within(visible, interval)
        var s = Snapshot(interval: interval, entries: entries, totals: Analytics.totals(entries))
        if day != nil || span != .all {
            let count = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 1
            let start = calendar.date(byAdding: .day, value: -count, to: interval.start)!
            // Without a full earlier period on record a change would be meaningless.
            if let first = visible.first?.time, first < start {
                s.previousEntries = Analytics.within(visible, DateInterval(start: start, end: interval.start))
                s.previous = Analytics.totals(s.previousEntries)
            }
        }
        s.projects = Analytics.rank(entries, by: \.project)
        s.models = Analytics.rank(entries, by: \.model)
        s.sessionCount = Set(entries.map(\.session)).count
        if s.previous != nil {
            s.projectsBefore = Dictionary(uniqueKeysWithValues: Analytics.rank(s.previousEntries, by: \.project).map { ($0.id, $0.totals) })
        }
        let unit = Analytics.unit(for: interval)
        let steps = Analytics.steps(of: interval, unit: unit)
        let position = Dictionary(uniqueKeysWithValues: steps.enumerated().map { ($1, $0) })
        for b in Analytics.buckets(entries, unit: unit, key: \.project) {
            if let i = position[b.bucket] { s.projectTrends[b.key, default: Array(repeating: Totals(), count: steps.count)][i] = b.totals }
        }
        if animated { withAnimation(Motion.settle) { snapshot = s } } else { snapshot = s }
        pace = Analytics.pace(visible)
        days = Analytics.daily(visible)
        agentCosts = Analytics.within(library.entries, interval).reduce(into: [:]) { $0[$1.agent, default: 0] += $1.cost }
    }

    var periodPhrase: String {
        if let day { return "on " + day.formatted(.dateTime.month(.wide).day()) }
        if span == .all, let first = snapshot.entries.first?.time { return "since " + first.formatted(.dateTime.month(.wide).day().year()) }
        return span.phrase
    }
    /// Names the period: "Last 7 days".
    var periodName: String {
        if let day { return day.formatted(.dateTime.month(.wide).day()) }
        return switch span {
        case .today: "Today"
        case .week: "Last 7 days"
        case .month: "Last 30 days"
        case .quarter: "Last 90 days"
        case .year: "Last year"
        case .all: "Everything so far"
        }
    }
    var previousPhrase: String { day == nil ? span.previous : "the day before" }
}

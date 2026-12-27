import LimitViews
import SwiftUI
import EddyCore
import WidgetKit

private struct Moment: TimelineEntry { let date: Date; let board: LimitBoard; var hidden: Set<Agent> = [] }

/// Shows what the app or its helper last wrote. The widget itself asks nothing of any agent.
private struct Provider: TimelineProvider {
    /// The sandbox gives the widget a home of its own, so the real one comes from the user record.
    private func saved() -> (board: LimitBoard, hidden: Set<Agent>) {
        guard let home = getpwuid(getuid())?.pointee.pw_dir.map({ String(cString: $0) }) else { return (LimitBoard(), []) }
        return (.load(home: home), LimitBoard.hidden(home: home))
    }
    static let sample = LimitBoard(readings: [
        LimitReading(agent: .claude, state: .ok, limits: [Limit(name: "5-hour", used: 0.62, resets: .now + 8040), Limit(name: "Weekly", used: 0.31, resets: .now + 300_000)]),
        LimitReading(agent: .codex, state: .ok, limits: [Limit(name: "5-hour", used: 0.18, resets: .now + 12600)]),
        LimitReading(agent: .grok, state: .ok, limits: [Limit(name: "Weekly", used: 0.44, resets: .now + 350_000)]),
    ])
    func placeholder(in context: Context) -> Moment { Moment(date: .now, board: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (Moment) -> Void) {
        if context.isPreview { return completion(Moment(date: .now, board: Self.sample)) }
        let (board, hidden) = saved()
        completion(Moment(date: .now, board: board, hidden: hidden))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Moment>) -> Void) {
        let (board, hidden) = saved(), now = Date.now, later = now + 3600
        // A reset is known ahead of time, so the ring empties on the minute even if nothing else runs. The last day of a
        // countdown looks different, so that moment gets an entry too.
        let resets = board.readings.flatMap(\.limits).compactMap(\.resets)
        let moments = Set(resets + resets.map { $0 - 86399 }).filter { $0 > now && $0 < now + 172_800 }.sorted()
        // Eddy and its helper say when there is something new, so asking often would only use up what macOS allows.
        completion(Timeline(entries: ([now] + moments).map { Moment(date: $0, board: board, hidden: hidden) }, policy: .after(later)))
    }
}

private struct All: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "all", provider: Provider()) { m in
            AllLimits(board: m.board, hidden: m.hidden, now: m.date).containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("All Limits").description("The agents you choose in Eddy, under Limits.")
        .supportedFamilies([.systemMedium])
    }
}

private func one(_ agent: Agent) -> some WidgetConfiguration {
    StaticConfiguration(kind: agent.rawValue, provider: Provider()) { m in
        AgentLimit(agent: agent, board: m.board, now: m.date, large: true).containerBackground(.background, for: .widget)
    }
    .configurationDisplayName(agent.name).description("What you have used, and when it resets.")
    .supportedFamilies([.systemSmall])
}
private struct ClaudeWidget: Widget { var body: some WidgetConfiguration { one(.claude) } }
private struct CodexWidget: Widget { var body: some WidgetConfiguration { one(.codex) } }
private struct GrokWidget: Widget { var body: some WidgetConfiguration { one(.grok) } }

@main
private struct EddyWidgets: WidgetBundle {
    var body: some Widget { All(); ClaudeWidget(); CodexWidget(); GrokWidget() }
}

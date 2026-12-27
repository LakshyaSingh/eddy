import SwiftUI
import EddyCore

public enum LimitLook {
    public static func color(_ agent: Agent) -> Color {
        switch agent {
        case .claude: Color(red: 0.851, green: 0.467, blue: 0.341)
        case .codex: .primary
        case .grok: Color(red: 0.49, green: 0.57, blue: 0.67)
        }
    }
    /// Nearly used up. Always shown next to the number, so the color is never the only sign.
    public static let high = Color(red: 0.84, green: 0.2, blue: 0.2)
    public static func percent(_ v: Double) -> String { v > 0 && v < 0.01 ? "<1%" : "\(Int((v * 100).rounded()))%" }

    /// "2h 14m" under a day, "20 days" above.
    public static func left(until reset: Date, from now: Date) -> String {
        let minutes = max(0, Int((now.distance(to: reset) / 60).rounded(.up)))
        if minutes >= 2880 { return "\(minutes / 1440) days" }
        if minutes >= 1440 { return "1 day \((minutes - 1440) / 60)h" }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    static func problem(_ reading: LimitReading?) -> String {
        switch reading?.state {
        case .signedOut: "Sign in"
        case .missing: "Not installed"
        case .never: "Not used yet"
        default: "No data"
        }
    }
}

public struct LimitRing: View {
    let used: Double?, color: Color, width: Double, font: Double
    /// - Parameter used: nil when it is not known.
    public init(used: Double?, color: Color, width: Double = 9, font: Double = 20) { self.used = used; self.color = color; self.width = width; self.font = font }
    public var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.1), lineWidth: width)
            if let used, used > 0 {
                Circle().trim(from: 0, to: max(used, 0.012))
                    .stroke(used >= 0.9 ? LimitLook.high : color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Text(used.map(LimitLook.percent) ?? "–").font(.system(size: font, weight: .semibold)).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1).padding(width)
        }
        .padding(width / 2)
        .accessibilityElement().accessibilityLabel(used.map { "\(LimitLook.percent($0)) used" } ?? "Unknown")
    }
}

/// One agent: how much is used, and when it starts over.
public struct AgentLimit: View {
    let agent: Agent, reading: LimitReading?, now: Date, large: Bool, even: Bool
    /// - Parameter even: keeps the line of a second limit free, so rings side by side are the same size.
    public init(agent: Agent, board: LimitBoard, now: Date, large: Bool = false, even: Bool = false) {
        self.agent = agent; reading = board.readings.first { $0.agent == agent }; self.now = now; self.large = large; self.even = even
    }

    public var body: some View {
        let limits = (reading?.limits ?? []).map { $0.at(now) }, first = limits.first
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                if let brand = Brand(agent.name) { brand.picture(large ? 14 : 13).foregroundStyle(LimitLook.color(agent)).accessibilityHidden(true) }
                Text(agent.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            LimitRing(used: first?.used, color: LimitLook.color(agent), width: large ? 8 : 7, font: large ? 19 : 17)
                .opacity(first == nil ? 0.35 : 1)
            VStack(spacing: 1) {
                if let first {
                    // The small widget may have a second limit to fit in, so there the first takes one line.
                    let line = large ? AnyLayout(HStackLayout(spacing: 4)) : AnyLayout(VStackLayout(spacing: 1))
                    line {
                        Text(first.name).foregroundStyle(.secondary)
                        reset(first).fontWeight(.medium).monospacedDigit()
                    }
                    .font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                    if large, limits.count > 1 { Text("\(limits[1].name) \(LimitLook.percent(limits[1].used))").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                    else if even { Text(" ").font(.system(size: 11)) }
                } else {
                    Text(LimitLook.problem(reading)).font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(" ").font(.system(size: 11))
                }
            }
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Under a day the system counts down by itself, so a widget stays right between updates.
    @ViewBuilder private func reset(_ limit: Limit) -> some View {
        if let date = limit.resets {
            if now.distance(to: date) < 86400 { Text(timerInterval: now...max(now, date), countsDown: true, showsHours: true) } else { Text("\(LimitLook.left(until: date, from: now)) left") }
        } else {
            Text("Ready")
        }
    }
}

/// The agents you chose, side by side.
public struct AllLimits: View {
    let board: LimitBoard, agents: [Agent], now: Date
    public init(board: LimitBoard, hidden: Set<Agent> = [], now: Date) { self.board = board; agents = Agent.allCases.filter { !hidden.contains($0) }; self.now = now }
    public var body: some View {
        // Fewer than three leave room for a second limit each.
        let large = agents.count < 3, even = large && board.readings.contains { agents.contains($0.agent) && $0.limits.count > 1 }
        HStack(spacing: 10) { ForEach(agents) { AgentLimit(agent: $0, board: board, now: now, large: large, even: even) } }
    }
}

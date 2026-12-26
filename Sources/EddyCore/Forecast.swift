import Foundation

/// Whether an allowance lasts until it resets, if you go on as you have since it began.
public struct Forecast: Sendable, Equatable {
    public enum Outcome: Sendable, Equatable {
        /// Nothing is left.
        case out
        /// Too little time has passed to say.
        case early
        /// The share that will be used when it resets.
        case lasts(Double)
        case runsOut(Date)
    }
    public let outcome: Outcome
    /// The share an even pace would have used by now.
    public let even: Double
    /// What is left, spread over the days that are left. Nil when it resets within two days.
    public let perDay: Double?

    /// - Parameter asOf: when the agent gave the number. It can be a while ago.
    /// - Returns: nil when the length of the period or its end is not known.
    public init?(_ limit: Limit, asOf: Date, now: Date = .now, calendar: Calendar = .current) {
        guard let resets = limit.resets, resets > now, let began = Self.start(limit, resets, calendar), asOf > began else { return nil }
        let length = began.distance(to: resets), gone = began.distance(to: asOf)
        even = min(1, began.distance(to: now) / length)
        let left = now.distance(to: resets) / 86400
        perDay = left > 2 && limit.used < 1 ? (1 - limit.used) / left : nil
        if limit.used >= 1 { outcome = .out; return }
        // A twentieth of the period: 15 minutes of 5 hours, a day and a half of a month. Before that one busy hour looks like a trend.
        guard gone >= length * 0.05 || limit.used >= 0.5 else { outcome = .early; return }
        let end = limit.used * length / max(gone, 1)
        if end < 1 { outcome = .lasts(end); return }
        outcome = .runsOut(max(now, began.addingTimeInterval(gone / limit.used)))
    }

    private static func start(_ limit: Limit, _ resets: Date, _ calendar: Calendar) -> Date? {
        if let minutes = limit.minutes, minutes > 0 { return resets.addingTimeInterval(-minutes * 60) }
        let name = limit.name.lowercased()
        if name.hasPrefix("5-hour") { return resets.addingTimeInterval(-18000) }
        if name.hasPrefix("daily") { return resets.addingTimeInterval(-86400) }
        if name.hasPrefix("weekly") { return resets.addingTimeInterval(-604800) }
        if name.hasPrefix("monthly") { return calendar.date(byAdding: .month, value: -1, to: resets) }
        return nil
    }
}

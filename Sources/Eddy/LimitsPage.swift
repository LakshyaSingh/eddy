import LimitViews
import SwiftUI
import EddyCore

struct LimitsPage: View {
    @Environment(Meter.self) private var meter

    var body: some View {
        TimelineView(.everyMinute) { time in
            let now = max(time.date, .now), top = meter.board.tightest(at: now)
            PageScroll {
                Headline(lead: lead(top), rest: rest(top, now)).reveal()
                HStack(alignment: .top, spacing: 20) {
                    ForEach(Agent.allCases) { a in
                        LimitCard(agent: a, reading: meter.board.readings.first { $0.agent == a }, now: now).frame(maxHeight: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .reveal(1)
                AwayCard().reveal(2)
                WidgetCard(now: now).reveal()
            }
        }
        .task { if meter.checked.distance(to: .now) > 60 { await meter.refresh() } }
    }

    private func lead(_ top: (agent: Agent, limit: Limit)?) -> String {
        guard let top else { return "No limits to show yet." }
        if fallsShort(top) { return "\(top.agent.name) won’t last." }
        return top.limit.used >= 0.9 ? "\(top.agent.name) is almost out." : top.limit.used >= 0.6 ? "\(top.agent.name) is filling up." : "Plenty of room."
    }
    /// Nearly used up is only bad news when the reset is far off.
    private func fallsShort(_ top: (agent: Agent, limit: Limit)) -> Bool {
        guard let r = meter.board.readings.first(where: { $0.agent == top.agent }), case .runsOut = Forecast(top.limit, asOf: r.asOf)?.outcome else { return false }
        return true
    }
    private func rest(_ top: (agent: Agent, limit: Limit)?, _ now: Date) -> String {
        guard let top else { return "Sign in to an agent to see them." }
        if top.limit.used >= 0.6, let reset = top.limit.resets { return "\(Format.percent(top.limit.used)) used. Resets in \(LimitLook.left(until: reset, from: now))." }
        return "The most used is \(top.agent.name), at \(Format.percent(top.limit.used))."
    }
}

private struct LimitCard: View {
    @Environment(Meter.self) private var meter
    let agent: Agent, reading: LimitReading?, now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text(agent.name).font(.system(size: 17, weight: .semibold)).tracking(-0.2).foregroundStyle(Theme.ink)
                Spacer()
                if let plan = reading?.plan { Text("\(plan) plan").font(.system(size: 12)).foregroundStyle(Theme.quiet) }
            }
            if let reading, !reading.limits.isEmpty {
                ForEach(reading.limits.map { $0.at(now) }) { LimitRow(limit: $0, agent: agent, asOf: reading.asOf, now: now) }
                if let n = reading.gifts, reading.giftEnds.map({ $0 > now }) ?? true {
                    Label { Text("\(Format.plural(n, "free reset")) waiting" + (reading.giftEnds.map { ". Use it within \(LimitLook.left(until: $0, from: now))." } ?? ".")).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "gift.fill") }
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                        .help("Codex gives these out. Use it in Codex or ChatGPT.")
                }
                Spacer(minLength: 0)
                Text(asOf(reading)).font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(why).font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                if reading?.state == .signedOut, let a = Assistant(rawValue: agent.rawValue) {
                    CommandLineText(a.signIn)
                    LiveButton("Check Again", "arrow.clockwise", .spin) { Task { await meter.refresh() } }.disabled(meter.checking)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .card()
    }

    private var why: String {
        switch reading?.state {
        case nil: "Checking…"
        case .missing: "Its command-line tool is not on this Mac."
        case .never: "Shows up after you use it once."
        case .signedOut: "Its command-line tool is signed out. Run this in Terminal once. The desktop app’s own sign-in does not count."
        default: agent == .claude
            ? "Claude’s limits belong to Claude plans. Eddy works with Claude through API billing only, which has none."
            : "It did not answer. Eddy will try again in a few minutes."
        }
    }

    private func asOf(_ r: LimitReading) -> String {
        if r.asOf.distance(to: now) < 600 { return "Up to date" }
        let when = r.asOf.formatted(.relative(presentation: .named))
        return agent == .codex ? "From the last Codex session on this Mac, \(when)" : "Last answered \(when)"
    }
}

private struct LimitRow: View {
    let limit: Limit, agent: Agent, asOf: Date, now: Date
    var body: some View {
        let forecast = Forecast(limit, asOf: asOf, now: now)
        VStack(alignment: .leading, spacing: 9) {
            VStack(alignment: .leading, spacing: 1) {
                Text(limit.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.quiet)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(LimitLook.percent(limit.used)).font(.system(size: 34, weight: .bold)).tracking(-0.8).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
                    Text("used").font(.system(size: 14)).foregroundStyle(Theme.quiet)
                }
                .lineLimit(1).fixedSize()
                .frame(maxWidth: .infinity, alignment: .leading)
                // ChatGPT and others count down instead of up, so both are here.
                .overlay(alignment: .bottomTrailing) { Text("\(LimitLook.percent(1 - limit.used)) left").font(.system(size: 14)).monospacedDigit().foregroundStyle(Theme.quiet).padding(.bottom, 6) }
            }
            LimitBar(limit: limit, agent: agent, forecast: forecast)
            if let forecast { Outlook(forecast: forecast, resets: limit.resets, now: now) }
            Text(limit.resets.map { "Resets in \(LimitLook.left(until: $0, from: now)), \(day($0))" } ?? "Reset, and ready to use")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .accessibilityElement(children: .combine)
    }
    private func day(_ d: Date) -> String {
        now.distance(to: d) < 86400 ? "at \(d.formatted(date: .omitted, time: .shortened))" : "on \(d.formatted(.dateTime.month(.wide).day()))"
    }
}

/// Whether it lasts, at the pace so far.
private struct Outlook: View {
    let forecast: Forecast, resets: Date?, now: Date
    var body: some View {
        let (symbol, title, detail) = words
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            if !detail.isEmpty { Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 2)
        .help("Estimated from how much is used and how much of the period has passed. The mark on the bar is where an even pace would be by now.")
    }
    private var words: (String, String, String) {
        let daily = forecast.perDay.map { "To make it last, use up to \($0 < 0.001 ? "0.1%" : $0.formatted(.percent.precision(.fractionLength($0 < 0.1 ? 1 : 0)))) a day." } ?? ""
        switch forecast.outcome {
        case .out: return ("xmark.circle.fill", "All used", "")
        case .early: return ("hourglass", "Too early to tell", "It has only just started.")
        case .lasts(let share): return ("checkmark.circle.fill", "Should last", "At this pace about \(LimitLook.percent(share)) is used by the reset.")
        case .runsOut(let date):
            let soon = now.distance(to: date) < 600
            let early = resets.map { " That is \(LimitLook.left(until: $0, from: date)) before the reset." } ?? ""
            return ("exclamationmark.triangle.fill", soon ? "Runs out any minute at this pace" : "Runs out in \(LimitLook.left(until: date, from: now)) at this pace", daily.isEmpty ? early.trimmingCharacters(in: .whitespaces) : daily)
        }
    }
}

private struct AwayCard: View {
    @Environment(Meter.self) private var meter
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            CardTitle("When you hit a limit")
            row("Tell me when it resets", "A notification when a limit starts over, only if you had used 90% or more of it.",
                Binding(get: { meter.notifies }, set: { meter.setNotifies($0) }))
            row("Keep checking while Eddy is closed", "A small helper keeps the widget and notifications current. It rests until you use an agent, and uses none of your plan.",
                Binding(get: { meter.watches }, set: { meter.setWatches($0) }))
            if let problem = meter.problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill").font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }
    private func row(_ title: String, _ detail: String, _ on: Binding<Bool>) -> some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                Text(detail).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(title, isOn: on).labelsHidden().toggleStyle(.switch)
        }
    }
}

private struct WidgetCard: View {
    @Environment(Meter.self) private var meter
    let now: Date
    var body: some View {
        HStack(spacing: 36) {
            VStack(alignment: .leading, spacing: 10) {
                CardTitle("Keep it on your desktop")
                Text("Right-click the desktop, choose Edit Widgets, and search for Eddy. There is one for the agents you choose here, and a small one for each. They count down on their own, even when Eddy is closed.")
                    .font(.system(size: 13)).lineSpacing(2).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
                Text("Show in the widget and the menu bar").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).padding(.top, 6)
                AgentChoice()
            }
            Spacer(minLength: 0)
            AllLimits(board: meter.board, hidden: meter.hidden, now: now)
                .padding(16)
                .frame(width: 338, height: 158)
                .background(Theme.canvas, in: .rect(cornerRadius: 24, style: .continuous))
                .foregroundStyle(Theme.ink)
        }
        .card()
    }
}

/// Which agents the widget and the menu bar show. At least one stays.
struct AgentChoice: View {
    @Environment(Meter.self) private var meter
    var body: some View {
        HStack(spacing: 5) {
            ForEach(Agent.allCases) { a in
                let on = !meter.hidden.contains(a), last = on && meter.hidden.count == Agent.allCases.count - 1
                Button { meter.show(a, !on) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 13)).foregroundStyle(on ? Theme.accent : Theme.quiet).contentTransition(.symbolEffect(.replace))
                        Text(a.name).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Theme.ink : Theme.quiet).lineLimit(1).fixedSize()
                    }
                    .padding(.leading, 6).padding(.trailing, 8).frame(height: 30)
                    .background(Theme.ink.opacity(0.06), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(PressStyle()).disabled(last)
                .help(last ? "One agent always stays." : on ? "Leave \(a.name) out" : "Show \(a.name)")
                .accessibilityLabel(a.name).accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
            }
        }
    }
}

/// A command to run in Terminal, with a button to copy it.
struct CommandLineText: View {
    let text: String
    @State private var copied = false
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.system(size: 13, design: .monospaced)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7).textSelection(.enabled)
            Spacer(minLength: 0)
            Button { copy(text); copied = true } label: { Image(systemName: copied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace)) }
                .buttonStyle(.plain).foregroundStyle(Theme.accent).help("Copy").accessibilityLabel("Copy command")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.canvas, in: .rect(cornerRadius: 10, style: .continuous))
    }
}

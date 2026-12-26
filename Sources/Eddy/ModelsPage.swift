import SwiftUI
import EddyCore

struct ModelsPage: View {
    @Environment(AppModel.self) private var app
    @State private var metric = Metric.cost
    @State private var style = ChartStyle.bars

    var body: some View {
        @Bindable var app = app
        let focus = app.selectedModel
        let s = app.snapshot
        let models = s.models.sorted { $0.totals.requests > $1.totals.requests }
        let one = models.first { $0.id == focus }
        let entries = one == nil ? s.entries : s.entries.filter { $0.model == one!.id }[...]
        PageScroll {
            Group {
                if let one {
                    Headline(lead: "\(Pricing.displayName(one.id)).",
                             rest: "\(Format.money(one.totals.cost)) of inference over \(Format.plural(one.totals.requests, "request")) \(app.periodPhrase).")
                } else if let top = models.first {
                    Headline(lead: "\(Pricing.displayName(top.id)) is your favorite.",
                             rest: "It answered \(Format.count(top.totals.requests)) of \(Format.count(s.totals.requests)) requests \(app.periodPhrase).")
                } else {
                    Headline(lead: "No models.", rest: "Nothing ran \(app.periodPhrase).")
                }
            }
            .id(one?.id)
            .reveal()

            if models.count > 1 { ModelChips(models: models, focus: $app.selectedModel).padding(.bottom, 4).reveal(1) }

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    CardTitle(one.map { Pricing.displayName($0.id) + " over time" } ?? "Models over time", model: one?.id)
                    Spacer()
                    if one == nil { Segments("Chart", selection: $style, options: [(.bars, "Amount"), (.share, "Share")]) }
                    Segments("Measure", metric: $metric, [.cost, .tokens])
                }
                UsageChart(entries: entries, interval: s.interval, metric: metric, style: one == nil ? style : .bars, tint: one.map { app.color($0.id) } ?? Theme.accent, split: one == nil, height: 270)
            }
            .card()
            .reveal(2)

            if let one { ModelDetail(model: one, entries: entries).reveal() }
            Makeup(entries: entries, name: one.map { Pricing.displayName($0.id) }).reveal()
            EffortCard(entries: entries, model: one?.id).reveal()
            if one == nil { ModelTable(models: s.models, focus: $app.selectedModel).reveal() }
        }
    }
}

/// One chip per model. Choosing one narrows the whole page to it.
private struct ModelChips: View {
    @Environment(AppModel.self) private var app
    let models: [Ranked]
    @Binding var focus: String?

    var body: some View {
        Flow(spacing: 8) {
            chip(nil, "All models", nil)
            ForEach(models) { chip($0.id, Pricing.displayName($0.id), app.color($0.id)) }
        }
    }

    private func chip(_ id: String?, _ name: String, _ color: Color?) -> some View {
        let on = focus == id
        return Button { focus = on ? nil : id } label: {
            HStack(spacing: 7) {
                if let id, let color { Logo(id, color: color) }
                Text(name).font(.system(size: 13, weight: on ? .semibold : .medium)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(on ? Theme.ink.opacity(0.16) : Theme.card, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct ModelDetail: View {
    @Environment(AppModel.self) private var app
    let model: Ranked
    let entries: ArraySlice<Entry>

    var body: some View {
        let t = model.totals, n = Double(max(1, t.requests))
        let projects = Analytics.rank(entries, by: \.project).prefix(5), most = max(projects.first?.totals.cost ?? 0, .leastNonzeroMagnitude)
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    CardTitle("In numbers")
                    Spacer()
                    Button("See sessions") { app.showSessions(SessionFilter(model: model.id)) }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.accent)
                }
                Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 20) {
                    GridRow { stat(t.cost, .money, "inference"); stat(t.cost / n, .money, "per request") }
                    GridRow { stat(Double(t.requests), .count, "requests"); stat(Double(t.tokens.prompt) / n, .count, "average context") }
                    GridRow { stat(Double(t.tokens.output), .count, "tokens written"); stat(Double(t.tokens.cacheRead) / Double(max(1, t.tokens.prompt)), .percent, "read from cache") }
                }
            }
            .frame(maxHeight: .infinity, alignment: .top).card()
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Where you use it")
                VStack(spacing: 0) {
                    ForEach(Array(projects.enumerated()), id: \.element.id) { i, p in
                        Button { app.go(to: .projects, project: p.id) } label: {
                            RankBar(name: p.id, value: Format.money(p.totals.cost), caption: Format.plural(p.sessions, "session"),
                                    fraction: p.totals.cost / most, color: app.color(model.id), order: i)
                        }
                        .buttonStyle(PressStyle(scale: 0.985))
                    }
                }
                .padding(.horizontal, -12)
            }
            .frame(maxHeight: .infinity, alignment: .top).card()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stat(_ v: Double, _ style: Ticker.Style, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Ticker(v, style).font(.system(size: 28, weight: .bold)).tracking(-0.8).foregroundStyle(Theme.ink)
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.quiet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What each effort level cost. Agents record it only lately, so older usage has none.
private struct EffortCard: View {
    @Environment(AppModel.self) private var app
    let entries: ArraySlice<Entry>
    let model: String?

    var body: some View {
        let levels = entries.reduce(into: [String: Totals]()) { if !$1.model.isEmpty { $0[$1.effort, default: Totals()].add($1) } }
            .filter { $0.value.requests > 0 }.sorted { (Effort.order.firstIndex(of: $0.key) ?? 50, $0.key) < (Effort.order.firstIndex(of: $1.key) ?? 50, $1.key) }
        let sum = max(levels.reduce(0) { $0 + $1.value.cost }, .leastNonzeroMagnitude), most = max(levels.map(\.value.cost).max() ?? 0, .leastNonzeroMagnitude)
        if levels.contains(where: { !$0.key.isEmpty }) {
            VStack(alignment: .leading, spacing: 8) {
                CardTitle("Cost by thinking effort", "Harder tasks often get more effort, so a level that costs more isn’t wasteful by itself.")
                VStack(spacing: 0) {
                    ForEach(Array(levels.enumerated()), id: \.element.key) { i, l in
                        Button { app.showSessions(SessionFilter(model: model, effort: l.key)) } label: {
                            RankBar(name: Effort.name(l.key), value: Format.money(l.value.cost),
                                    caption: "\(Format.percent(l.value.cost / sum)) of the cost, \(Format.money(l.value.cost / Double(l.value.requests))) per request, \(Format.plural(l.value.requests, "request"))",
                                    fraction: l.value.cost / most, color: l.key.isEmpty ? Theme.other : Theme.accent, order: i)
                        }
                        .buttonStyle(PressStyle(scale: 0.985)).help("See the sessions")
                    }
                }
                .padding(.horizontal, -12)
            }
            .card()
        }
    }
}

private struct ModelTable: View {
    @Environment(AppModel.self) private var app
    let models: [Ranked]
    @Binding var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle("Every model", "At current API list prices. Click one to see it alone.")
            Grid(alignment: .trailing, horizontalSpacing: 26, verticalSpacing: 0) {
                GridRow {
                    Text("Model").gridColumnAlignment(.leading)
                    Text("Requests")
                    Text("Tokens")
                    Text("From cache").help("How much of what you sent was read from the prompt cache, at a fraction of the price.")
                    Text("Per request")
                    Text("Per 1M tokens").help("What a million tokens really cost you, all kinds together.")
                    Text("Cost")
                }
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.bottom, 8)
                ForEach(models) { m in
                    Theme.hairline.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        Button { focus = m.id } label: {
                            HStack(spacing: 8) {
                                Logo(m.id)
                                Text(Pricing.displayName(m.id)).fontWeight(.medium)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressStyle())
                        Text(m.totals.requests.formatted())
                        Text(Format.count(m.totals.tokens.total))
                        Text(Format.percent(Double(m.totals.tokens.cacheRead) / Double(max(1, m.totals.tokens.prompt))))
                        Text(app.library.unpriced.contains(m.id) ? "No price" : Format.money(m.totals.cost / Double(max(1, m.totals.requests))))
                        Text(app.library.unpriced.contains(m.id) || m.totals.tokens.total == 0 ? "–" : Format.money(m.totals.cost / Double(m.totals.tokens.total) * 1e6))
                        Text(app.library.unpriced.contains(m.id) ? "No price" : Format.money(m.totals.cost)).fontWeight(.medium)
                    }
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink)
                    .padding(.vertical, 10)
                }
            }
        }
        .card()
    }
}

/// Where tokens go against where money goes. The two look nothing alike.
private struct Makeup: View {
    @Environment(AppModel.self) private var app
    let entries: ArraySlice<Entry>
    let name: String?

    var body: some View {
        let t = Analytics.totals(entries).tokens
        let cost = costs()
        let names = ["Cache reads", "Cache writes", "Fresh input", "Output"]
        let colors = Theme.blues + [Theme.other]
        let tokens = [t.cacheRead, t.cacheWrite + t.cacheWriteLong, t.input, t.output].map(Double.init)
        let a = max(tokens.reduce(0, +), 1), b = max(cost.reduce(0, +), .leastNonzeroMagnitude)
        VStack(alignment: .leading, spacing: 18) {
            CardTitle("Where tokens go, and where money goes", "Output is a sliver of the volume, but the priciest kind per token.")
            VStack(alignment: .leading, spacing: 6) {
                Text("\(Format.count(a)) tokens").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                Ribbons(top: tokens, bottom: cost, colors: colors).id(name).frame(height: 190)
                Text(Format.money(b)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            HStack(alignment: .top, spacing: 20) {
                ForEach(0..<4) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Circle().fill(colors[i]).frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(names[i]).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text("\(precise(tokens[i] / a)) of tokens").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                            Text("\(precise(cost[i] / b)) of cost").font(.system(size: 12)).foregroundStyle(Theme.quiet)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .card()
    }

    private func precise(_ v: Double) -> String { v > 0 && v < 0.0005 ? "<0.1%" : v.formatted(.percent.precision(.fractionLength(v < 0.1 ? 1 : 0))) }

    private func costs() -> [Double] {
        var out = [0.0, 0, 0, 0]
        let rates = app.library.pricing.rates
        for e in entries where e.tokens.total > 0 {
            guard let r = rates[e.model] else { continue }
            let t = e.tokens
            let parts = [r.cost(Tokens(cacheRead: t.cacheRead)), r.cost(Tokens(cacheWrite: t.cacheWrite, cacheWriteLong: t.cacheWriteLong)),
                         r.cost(Tokens(input: t.input)), r.cost(Tokens(output: t.output))]
            // Scale to the real cost, which can carry long-context or fast-mode prices.
            let sum = parts.reduce(0, +)
            if sum > 0 { for i in 0..<4 { out[i] += parts[i] / sum * e.cost } }
        }
        return out
    }
}

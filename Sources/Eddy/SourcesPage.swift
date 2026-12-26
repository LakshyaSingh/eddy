import SwiftUI
import EddyCore

struct SourcesPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        PageScroll {
            Headline(lead: "Current prices.", rest: "Your sessions, read on this Mac.").reveal()
            PriceCard().reveal(1)

            VStack(alignment: .leading, spacing: 18) {
                CardTitle("Where the numbers come from", "Eddy opens these folders read-only, and changes an agent’s settings only when you switch something off in Lighter Start. It downloads a public price list and looks for new versions of itself. Nothing about you leaves this Mac unless you press Analyze or Suggest in the Library, which sends the text you can review there to the AI you chose.")
                ForEach(app.library.sources) { s in
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(s.files == 0 ? Theme.other : Theme.accent).frame(width: 9, height: 9).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(s.agent.name).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                            Text(s.files == 0 ? "Nothing found in \(s.folder)" : "\(Format.plural(s.sessions, "session")) in \(s.folder)\(since(s))")
                                .font(.system(size: 13)).foregroundStyle(Theme.quiet)
                            if let note = s.note { Text(note).font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            .card()
            .reveal(2)

            VStack(alignment: .leading, spacing: 10) {
                CardTitle("How things are counted")
                ForEach(Metric.allCases) { m in
                    Text("\(Text(m.title + ".").fontWeight(.medium).foregroundStyle(Theme.ink)) \(Text(m.help).foregroundStyle(Theme.quiet))")
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                Text("Agents don’t write every background request, such as compacting a long conversation, to their session files. True usage is a little higher than shown.")
                    .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            }
            .card()
            .reveal()

            Text("Eddy is an independent project, not affiliated with or endorsed by Anthropic, OpenAI, Google, xAI, Cursor or any other company named here. Product and model names are trademarks of their owners.")
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func since(_ s: SourceStatus) -> String { s.earliest.map { ", since " + $0.formatted(.dateTime.month(.wide).day().year()) } ?? "" }
}

private struct PriceCard: View {
    @Environment(AppModel.self) private var app
    @State private var editing: String?

    var body: some View {
        @Bindable var app = app
        let pricing = app.library.pricing
        let models = Set(app.library.entries.map(\.model)).filter { !$0.isEmpty }.sorted { Pricing.displayName($0) < Pricing.displayName($1) }
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                CardTitle("API prices for your models", "USD per million tokens. " + (pricing.fetched.map { "Updated \($0.formatted(.relative(presentation: .named)))." } ?? "Built in, checked \(Pricing.checked)."))
                Spacer()
                Toggle("Update daily", isOn: $app.checksPricesDaily).toggleStyle(.switch).controlSize(.small).font(.system(size: 13)).padding(.top, 7)
                Button { Task { await app.updatePrices() } } label: {
                    Label(checking ? "Updating…" : "Update Prices", systemImage: "arrow.triangle.2.circlepath")
                        .symbolEffect(.rotate, options: .repeat(.continuous), isActive: checking)
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.glassProminent).controlSize(.large)
                .disabled(checking)
            }
            status
            Grid(alignment: .trailing, horizontalSpacing: 26, verticalSpacing: 0) {
                GridRow {
                    Text("Model").gridColumnAlignment(.leading)
                    Text("Input"); Text("Cache read"); Text("Cache write"); Text("Output")
                    Text("Source").gridColumnAlignment(.leading)
                    Text("")
                }
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).padding(.bottom, 8)
                ForEach(models, id: \.self) { id in
                    Theme.hairline.frame(height: 1).gridCellUnsizedAxes(.horizontal)
                    GridRow {
                        HStack(spacing: 8) { Logo(id); Text(Pricing.displayName(id)).fontWeight(.medium) }.frame(maxWidth: .infinity, alignment: .leading)
                        if let r = pricing.rates[id]?.base {
                            Text(price(r.input)); Text(price(r.cacheRead)); Text(price(id.hasPrefix("claude") ? r.cacheWriteLong : r.cacheWrite)); Text(price(r.output))
                            Text(origin(pricing.origin(id))).foregroundStyle(Theme.quiet)
                        } else {
                            Text("–"); Text("–"); Text("–"); Text("–")
                            Text("No price, counted as $0").foregroundStyle(Theme.quiet)
                        }
                        Button("Edit") { editing = id }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                            .popover(isPresented: Binding(get: { editing == id }, set: { if !$0, editing == id { editing = nil } }), arrowEdge: .leading) {
                                PriceEditor(model: id, start: pricing.rates[id]?.base, mine: pricing.origin(id) == .yours) { editing = nil }
                            }
                    }
                    .font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.ink).padding(.vertical, 10)
                    .contentTransition(.numericText())
                }
            }
            Text("Cache writes show the 1-hour price for Claude, which Claude Code uses most. Long-context prices apply where a provider has them. All usage, old and new, is costed at the prices shown here.")
                .font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                Text("Check a price:").foregroundStyle(Theme.quiet)
                ForEach(Pricing.pages, id: \.url) { Link($0.name, destination: URL(string: $0.url)!) }
                Link("models.dev", destination: URL(string: "https://models.dev")!)
            }
            .font(.system(size: 13)).tint(Theme.accent)
        }
        .card()
    }

    private var checking: Bool { if case .checking = app.priceStatus { true } else { false } }

    @ViewBuilder private var status: some View {
        switch app.priceStatus {
        case .idle, .checking: EmptyView()
        case .failed(let why):
            banner("exclamationmark.triangle.fill", Theme.series[1]) { Text("Prices were not updated. \(why) Eddy is still using the last ones.") }
        case .done(let changes, let before, let after):
            banner("checkmark.circle.fill", Theme.series[2]) {
                VStack(alignment: .leading, spacing: 4) {
                    if changes.isEmpty { Text("Your prices are current. Nothing changed.") } else {
                        Text("\(Format.plural(changes.count, "price")) changed. Your all-time total went from \(Format.money(before)) to \(Format.money(after)).").fontWeight(.semibold)
                        ForEach(changes) { c in
                            HStack(spacing: 6) {
                                Logo(c.model, size: 12)
                                Text("\(Pricing.displayName(c.model)): input \(price(c.old.base.input)) to \(price(c.new.base.input)), output \(price(c.old.base.output)) to \(price(c.new.base.output))").foregroundStyle(Theme.quiet)
                            }
                        }
                    }
                }
            }
        }
    }

    private func banner(_ symbol: String, _ color: Color, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).symbolEffect(.bounce, options: .nonRepeating)
            content()
            Spacer(minLength: 0)
        }
        .font(.system(size: 13)).foregroundStyle(Theme.ink)
        .padding(14)
        .background(color.opacity(0.14), in: .rect(cornerRadius: 16, style: .continuous))
        .transition(.blurReplace)
    }

    private func origin(_ o: Pricing.Origin) -> String {
        switch o {
        case .builtIn: "Built in"
        case .list: "Price list"
        case .yours: "Yours"
        }
    }
}

private func price(_ v: Double) -> String { "$" + v.formatted(.number.precision(.fractionLength(2...3))) }

/// Sets a price by hand, for a negotiated rate or a model the list does not have.
private struct PriceEditor: View {
    @Environment(AppModel.self) private var app
    let model: String
    let mine: Bool
    let done: () -> Void
    @State private var tier: Rate.Tier
    @State private var problem: String?

    init(model: String, start: Rate.Tier?, mine: Bool, done: @escaping () -> Void) {
        self.model = model
        self.mine = mine
        self.done = done
        _tier = State(initialValue: start ?? .init(input: 0, output: 0, cacheRead: 0, cacheWrite: 0, cacheWriteLong: 0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardTitle(Pricing.displayName(model), "USD per million tokens, any length", model: model)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                row("Input", $tier.input)
                row("Output", $tier.output)
                row("Cache read", $tier.cacheRead)
                row(model.hasPrefix("claude") ? "Cache write, 5 min" : "Cache write", $tier.cacheWrite)
                row(model.hasPrefix("claude") ? "Cache write, 1 hour" : "Long cache write", $tier.cacheWriteLong)
            }
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(Theme.series[1]).frame(width: 240, alignment: .leading).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if mine { Button("Use List Price") { save(nil) }.buttonStyle(.glass) }
                Spacer()
                Button("Save") { save(tier) }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                    .disabled(![tier.input, tier.output, tier.cacheRead, tier.cacheWrite, tier.cacheWriteLong].allSatisfy { $0 >= 0 })
            }
        }
        .padding(20)
        .frame(width: 290)
    }

    private func row(_ name: String, _ value: Binding<Double>) -> some View {
        GridRow {
            Text(name).font(.system(size: 13)).foregroundStyle(Theme.quiet).frame(maxWidth: .infinity, alignment: .leading)
            PriceField(name: name, value: value)
        }
    }

    private func save(_ tier: Rate.Tier?) {
        Task {
            do { try await app.setPrice(model, tier); done() } catch { problem = "This price could not be saved. The file prices.json in Eddy’s Application Support folder has an error in it." }
        }
    }
}

/// Takes every keystroke, so Save never misses a number that was just typed. Anything that is not a number becomes NaN, which turns Save off.
private struct PriceField: View {
    let name: String
    @Binding var value: Double
    @State private var text: String

    init(name: String, value: Binding<Double>) {
        self.name = name
        _value = value
        _text = State(initialValue: value.wrappedValue.formatted(.number.precision(.fractionLength(0...4)).grouping(.never)))
    }

    var body: some View {
        TextField(name, text: $text).labelsHidden().textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 84)
            .onChange(of: text) { value = (try? Double(text.trimmingCharacters(in: .whitespaces), format: .number)) ?? .nan }
    }
}

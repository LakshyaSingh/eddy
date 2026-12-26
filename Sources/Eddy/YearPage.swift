import SwiftUI
import EddyCore
import UniformTypeIdentifiers

/// The year as a set of cards to page through and share. All of it is worked out on this Mac, without any AI.
struct YearPage: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @State private var index = 0
    @State private var forward = true
    @State private var playing = true
    @State private var anchor = ShareAnchor.Box()
    @State private var problem: String?
    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Group {
            if let book = studio.year {
                if book.totals.turns < 20 {
                    ContentUnavailableView("Not enough yet", systemImage: "sparkles", description: Text("Your \(String(book.year)) appears here after 20 prompts."))
                } else {
                    stage(book, YearSlide.all(book))
                }
            } else {
                ProgressView("Adding up your year…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.canvas)
        .task(id: app.library.scanned) { await studio.loadYear(app) }
        .alert("That did not work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private func stage(_ book: Yearbook, _ slides: [YearSlide]) -> some View {
        let i = min(index, slides.count - 1)
        return VStack(spacing: 18) {
            GeometryReader { g in
                let scale = min(1.15, g.size.height / YearCard.size.height, (g.size.width - 160) / YearCard.size.width)
                HStack(spacing: 24) {
                    arrow("chevron.left", "Previous", i > 0) { step(-1, slides.count) }.keyboardShortcut(.leftArrow, modifiers: [])
                    LiveCard(slide: slides[i], book: book)
                        .id(i)
                        .transition(still ? .opacity : .asymmetric(insertion: .offset(x: forward ? 60 : -60).combined(with: .opacity), removal: .opacity))
                        .frame(width: YearCard.size.width, height: YearCard.size.height)
                        .clipShape(.rect(cornerRadius: 32, style: .continuous))
                        .scaleEffect(scale)
                        .frame(width: YearCard.size.width * scale, height: YearCard.size.height * scale)
                        .offset(x: pull)
                    arrow("chevron.right", "Next", i < slides.count - 1) { step(1, slides.count) }.keyboardShortcut(.rightArrow, modifiers: [])
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { Swipe(pull: follow) { by in swipe(by, slides.count) } }
            }
            HStack(spacing: 7) {
                ForEach(slides.indices, id: \.self) { n in
                    Button { go(to: n) } label: {
                        Capsule().fill(n == i ? Theme.ink : Theme.ink.opacity(0.2)).frame(width: n == i ? 22 : 7, height: 7).padding(.vertical, 8).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Card \(n + 1) of \(slides.count)")
                }
            }
            HStack(spacing: 10) {
                Button { withAnimation { if i == slides.count - 1 { forward = false; index = 0; playing = true } else { playing.toggle() } } } label: {
                    Label(i == slides.count - 1 ? "Play Again" : playing ? "Pause" : "Play", systemImage: i == slides.count - 1 ? "arrow.counterclockwise" : playing ? "pause.fill" : "play.fill").frame(minWidth: 84)
                }
                LiveButton("Save Image", "square.and.arrow.down", .drop) { save(slides[i], book) }
                LiveButton("Share", "square.and.arrow.up", .hop) { share(slides[i], book) }
                    .buttonStyle(.glassProminent).background(ShareAnchor(box: anchor))
            }
            .controlSize(.large)
            Text("Made from sessions on this Mac since \(book.since.formatted(.dateTime.month(.wide).day())). Project names never appear on a card.")
                .font(.system(size: 12)).foregroundStyle(Theme.quiet)
        }
        .padding(.vertical, 22)
        // A new card restarts the wait, so stepping by hand never cuts one short.
        .task(id: "\(i) \(playing)") {
            guard playing, !still, i < slides.count - 1 else { return }
            try? await Task.sleep(for: .seconds(6.5))
            if !Task.isCancelled { step(1, slides.count) }
        }
    }

    private func arrow(_ symbol: String, _ name: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40) }
            .buttonStyle(.glass).buttonBorderShape(.circle).disabled(!on).accessibilityLabel(name)
    }
    private func step(_ by: Int, _ count: Int) { let new = index + by; if new >= 0, new < count { go(to: new) } }
    /// The card gives a little under two fingers, and springs back when they let go.
    private func follow(_ x: CGFloat) { withAnimation(x == 0 ? .smooth(duration: 0.35) : nil) { pull = still ? 0 : x * 0.35 } }
    private func swipe(_ by: Int, _ count: Int) {
        let new = index + by
        guard new >= 0, new < count else { return Touch.bump() }
        if new == 0 || new == count - 1 { Touch.bump() } else { Touch.tick() }
        go(to: new)
    }
    private func go(to new: Int) { forward = new >= index; withAnimation(.smooth(duration: 0.4)) { index = new } }

    // MARK: Sharing

    private func png(_ slide: YearSlide, _ book: Yearbook) -> Data? {
        let r = ImageRenderer(content: YearCard(slide: slide, book: book).environment(app).environment(\.colorScheme, .light))
        r.scale = 2
        guard let image = r.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
    private func name(_ slide: YearSlide, _ book: Yearbook) -> String { "My \(book.year) in code, \(slide.name).png" }

    private func save(_ slide: YearSlide, _ book: Yearbook) {
        playing = false
        guard let data = png(slide, book) else { problem = "The card could not be turned into an image."; return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = name(slide, book)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try data.write(to: url) } catch { problem = error.localizedDescription }
    }
    private func share(_ slide: YearSlide, _ book: Yearbook) {
        playing = false
        let url = FileManager.default.temporaryDirectory.appending(path: name(slide, book))
        guard let data = png(slide, book), (try? data.write(to: url)) != nil, let view = anchor.view else { problem = "The card could not be turned into an image."; return }
        NSSharingServicePicker(items: [url]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}

/// Gives the system's share menu a place to open from.
private struct ShareAnchor: NSViewRepresentable {
    final class Box { weak var view: NSView? }
    let box: Box
    func makeNSView(context: Context) -> NSView { let v = NSView(); box.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { box.view = v }
}

enum YearSlide: Int, CaseIterable {
    case cover, model, words, days, projects, persona, summary
    var name: String { "\(self)" }
    /// Cards without anything to say are left out.
    static func all(_ b: Yearbook) -> [YearSlide] {
        allCases.filter {
            switch $0 {
            case .model: !b.models.isEmpty
            case .words: !b.phrases.isEmpty || b.saying != nil
            case .projects: b.kinds.contains { $0.value != .other }
            case .persona: b.persona != nil
            default: true
            }
        }
    }
}

/// Plays its entrance each time it comes on.
private struct LiveCard: View {
    let slide: YearSlide, book: Yearbook
    @State private var on = false
    var body: some View {
        YearCard(slide: slide, book: book).environment(\.revealed, on).onAppear { on = true }
    }
}

/// One card, at a fixed size so the saved image is exactly what was on screen. The set uses one hue, the color of the
/// year's favorite model, with ink and paper.
struct YearCard: View {
    static let size = CGSize(width: 540, height: 675)
    let slide: YearSlide, book: Yearbook
    @Environment(AppModel.self) private var app

    private static let night = Color(red: 0.075, green: 0.075, blue: 0.082), paper = Color(red: 0.972, green: 0.961, blue: 0.941)
    private var hue: Color {
        switch book.families.first?.value {
        case "OpenAI": Color(red: 0.36, green: 0.36, blue: 0.4)
        case "Gemini": Color(red: 0.26, green: 0.52, blue: 0.96)
        case "Grok": Color(red: 0.49, green: 0.57, blue: 0.67)
        default: Color(red: 0.851, green: 0.467, blue: 0.341)
        }
    }
    private var back: Color {
        switch slide {
        case .cover, .persona: hue
        case .words, .projects: Self.paper
        default: Self.night
        }
    }
    private var ink: Color { slide == .words || slide == .projects || slide == .cover || slide == .persona ? Self.night : Self.paper }
    private var soft: Color { ink.opacity(slide == .cover || slide == .persona ? 0.78 : 0.62) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Spacer(minLength: 0)
            HStack { Text("My \(String(book.year)) in code"); Spacer(); Text("Eddy") }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(soft)
        }
        .padding(40)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(back)
        .foregroundStyle(ink)
    }

    @ViewBuilder private var content: some View {
        switch slide {
        case .cover: cover
        case .model: model
        case .words: words
        case .days: days
        case .projects: projects
        case .persona: persona
        case .summary: summary
        }
    }

    private func big(_ s: String, _ size: CGFloat = 64) -> some View {
        Text(s).font(.system(size: size, weight: .bold)).tracking(-size * 0.03).lineSpacing(-2).minimumScaleFactor(0.5).fixedSize(horizontal: false, vertical: true)
            .emerge(x: 0.94, y: 0.94, .leading)
    }
    private func small(_ s: String) -> some View {
        Text(s).font(.system(size: 19, weight: .medium)).lineSpacing(3).foregroundStyle(soft).fixedSize(horizontal: false, vertical: true)
    }

    private var cover: some View {
        let most = Double(max(1, book.months.max() ?? 1))
        return VStack(alignment: .leading, spacing: 14) {
            Text(String(book.year)).font(.system(size: 188, weight: .bold)).tracking(-10).lineLimit(1).minimumScaleFactor(0.5).padding(.leading, -8).emerge(y: 0.8, .bottom)
            Text("\(book.totals.turns.formatted()) prompts. \(Format.plural(book.activeDays, "day")). \(Format.plural(book.projects, "project")).")
                .font(.system(size: 25, weight: .semibold)).tracking(-0.4).fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .bottom, spacing: 9) {
                ForEach(0..<12, id: \.self) { m in
                    VStack(spacing: 9) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(ink.opacity(book.months[m] == 0 ? 0.2 : 1))
                            .frame(height: max(8, 190 * Double(book.months[m]) / most)).emerge(y: 0.04, .bottom, delay: 0.25 + Double(m) * 0.05)
                        Text(Calendar.current.veryShortMonthSymbols[m]).font(.system(size: 13, weight: .semibold)).foregroundStyle(soft)
                    }
                }
            }
            .frame(height: 222, alignment: .bottom).padding(.top, 34)
        }
    }

    private var model: some View {
        let top = book.models[0], family = book.families[0]
        return VStack(alignment: .leading, spacing: 14) {
            small("Your model of the year")
            big(Pricing.displayName(top.value), 84).foregroundStyle(hue)
            small(book.models.count > 1 && family.share > 0.8 && family.value == "Opus" ? "You are an Opus person. It wrote \(Format.percent(family.share)) of your replies."
                  : "It wrote \(Format.percent(top.share)) of your replies.")
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(book.models.prefix(5).enumerated()), id: \.offset) { i, m in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(Pricing.displayName(m.value)); Spacer(); Text(Format.percent(m.share)).monospacedDigit() }.font(.system(size: 17, weight: .semibold))
                        Capsule().fill(hue.opacity(1 - Double(i) * 0.14)).frame(width: max(8, 460 * m.share / top.share), height: 10).emerge(x: 0.02, .leading, delay: 0.2 + Double(i) * 0.08)
                    }
                }
            }
            .padding(.top, 28)
        }
    }

    private var words: some View {
        let first = book.phrases.first ?? book.saying!
        return VStack(alignment: .leading, spacing: 14) {
            small("What you said most")
            big("“\(first.value)”", 78)
            small("In \(Format.plural(first.count, "prompt")). You typed or dictated \(Format.count(book.words)) words in all.")
            VStack(alignment: .leading, spacing: 15) {
                ForEach(Array(book.phrases.dropFirst().prefix(5).enumerated()), id: \.offset) { i, p in
                    HStack(alignment: .firstTextBaseline) {
                        Text(p.value).lineLimit(1)
                        Spacer()
                        Text(p.count.formatted()).monospacedDigit().foregroundStyle(soft)
                    }
                    .font(.system(size: 21, weight: .semibold)).emerge(x: 0.9, .leading, delay: 0.25 + Double(i) * 0.08)
                }
            }
            .padding(.top, 28)
        }
    }

    private var days: some View {
        let most = Double(max(1, book.hours.max() ?? 1))
        return VStack(alignment: .leading, spacing: 14) {
            small("Your longest streak")
            big(Format.plural(book.streak, "day"), 96).foregroundStyle(hue)
            if let d = book.biggestDay {
                small("The busiest was \(d.day.formatted(.dateTime.weekday(.wide).month(.wide).day())), with \(Format.plural(d.prompts, "prompt")).")
            }
            Spacer(minLength: 0)
            Text("You peak at \(hourName(book.peakHour)).").font(.system(size: 25, weight: .semibold)).tracking(-0.4)
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<24, id: \.self) { h in
                    Capsule().fill(h == book.peakHour ? hue : ink.opacity(0.32)).frame(height: max(8, 150 * Double(book.hours[h]) / most))
                        .emerge(y: 0.05, .bottom, delay: 0.2 + Double(h) * 0.02)
                }
            }
            .frame(height: 150, alignment: .bottom)
            HStack { Text(hourName(0)); Spacer(); Text(hourName(12)); Spacer(); Text(hourName(23)) }.font(.system(size: 13, weight: .medium)).foregroundStyle(soft).padding(.bottom, 22)
        }
    }

    private var projects: some View {
        let first = book.kinds.first { $0.value != .other }!
        return VStack(alignment: .leading, spacing: 14) {
            small("What you built")
            big("Mostly \(first.value == .ai ? first.value.name : first.value.name.lowercased()).", 72)
            small("\(Format.plural(book.projects, "project")), by share of your prompts.")
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Array(book.kinds.prefix(5).enumerated()), id: \.offset) { i, k in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(k.value.name); Spacer(); Text(Format.percent(k.share)).monospacedDigit() }.font(.system(size: 18, weight: .semibold))
                        Capsule().fill(i == 0 ? hue : ink.opacity(0.24)).frame(width: max(10, 460 * k.share / max(first.share, book.kinds.map(\.share).max() ?? 1)), height: 12)
                            .emerge(x: 0.02, .leading, delay: 0.2 + Double(i) * 0.08)
                    }
                }
            }
            .padding(.top, 28)
        }
    }

    private var persona: some View {
        let me = book.persona!, most = book.lenses.map(\.share).max() ?? 1
        return VStack(alignment: .leading, spacing: 14) {
            small("Your builder personality")
            big("The \(me.name)", 80)
            if book.lenses.count > 1 { Text("With \(book.lenses[1].value.side).").font(.system(size: 25, weight: .semibold)).tracking(-0.4) }
            small(me.about)
            Spacer(minLength: 0)
            VStack(spacing: 11) {
                ForEach(Array(book.lenses.enumerated()), id: \.offset) { i, l in
                    HStack(spacing: 14) {
                        Text(l.value.name).font(.system(size: 15, weight: .semibold)).frame(width: 92, alignment: .leading)
                        Capsule().fill(ink.opacity(i == 0 ? 1 : 0.45)).frame(width: max(8, 300 * l.share / most), height: 9).emerge(x: 0.02, .leading, delay: 0.2 + Double(i) * 0.07)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.bottom, 26)
        }
    }

    private var summary: some View {
        let rows: [(String, String)] = [
            ("Prompts", book.totals.turns.formatted()),
            ("Model of the year", book.models.first.map { Pricing.displayName($0.value) } ?? ""),
            ("Longest streak", Format.plural(book.streak, "day")),
            ("Mostly built", book.kinds.first { $0.value != .other }?.value.name ?? ""),
            ("Tokens", Format.count(book.totals.tokens.total)),
            ("Worth, at API prices", Format.money(book.totals.cost)),
        ].filter { !$0.1.isEmpty }
        return VStack(alignment: .leading, spacing: 14) {
            small("My \(String(book.year)), in short")
            big(book.persona.map { "The \($0.name)" } ?? String(book.year), 72).foregroundStyle(hue)
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline) {
                        Text(r.0).font(.system(size: 17, weight: .medium)).foregroundStyle(soft)
                        Spacer()
                        Text(r.1).font(.system(size: 24, weight: .bold)).tracking(-0.4).monospacedDigit()
                    }
                    .padding(.vertical, 15)
                    .overlay(alignment: .top) { if i > 0 { Rectangle().fill(ink.opacity(0.14)).frame(height: 1) } }
                    .emerge(x: 0.95, .leading, delay: 0.15 + Double(i) * 0.06)
                }
            }
            .padding(.top, 16)
        }
    }
}

import EddyCore
import SwiftUI
import UniformTypeIdentifiers

/// The first minute with Eddy: a glass fills with what is already on this Mac, shows what it found, and lets the person
/// choose how Eddy looks. It can be skipped at any time and comes back from the Help menu.
enum Welcome {
    private static let key = "welcomed"
    /// Only for someone new. Whoever used Eddy before this existed knows it already.
    static func isDue() -> Bool {
        let saved = UserDefaults.standard
        if saved.object(forKey: key) == nil { saved.set(FileManager.default.fileExists(atPath: LogScanner.supportFolder.path), forKey: key) }
        return !saved.bool(forKey: key)
    }
    static func done() { UserDefaults.standard.set(true, forKey: key) }
}

/// The welcome or the app, with the flood that leads from one to the other.
struct Home: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var flood: Date?

    var body: some View {
        ZStack {
            if app.welcoming { WelcomeView(finish: finish).transition(.opacity) } else { RootView() }
            if let flood { Flood(since: flood).ignoresSafeArea().allowsHitTesting(false) }
        }
    }

    private func finish() {
        Welcome.done()
        guard flood == nil else { return }
        if still { return withAnimation(.smooth(duration: 0.4)) { app.welcoming = false } }
        flood = .now
        Task {
            try? await Task.sleep(for: .seconds(Flood.up / Motion.speed))
            app.go(to: .overview)
            app.welcoming = false
            try? await Task.sleep(for: .seconds((Flood.stay + Flood.down) / Motion.speed))
            flood = nil
        }
    }
}

/// Water that rises over the whole window and runs off again.
private struct Flood: View {
    static let up = 0.95, stay = 0.35, down = 1.1
    let since: Date
    var body: some View {
        TimelineView(.animation) { line in
            let t = line.date.timeIntervalSince(since) * Motion.speed
            Canvas { ctx, size in
                let rise = min(1, max(0, t / Self.up)), fall = min(1, max(0, (t - Self.up - Self.stay) / Self.down))
                let full = rise * rise * (3 - 2 * rise) - fall * fall * (3 - 2 * fall)
                for (k, color) in [Color(red: 0.72, green: 0.92, blue: 1), Color(red: 0.36, green: 0.68, blue: 1), Color(red: 0.12, green: 0.37, blue: 0.9)].enumerated() {
                    let ahead = Double(2 - k) * 46, tall = 34.0 - Double(k) * 6, top = (size.height + 190) * (1 - full) - 70 - ahead * sin(.pi * min(1, full))
                    let body = Path { p in
                        p.move(to: CGPoint(x: 0, y: size.height + 60))
                        for i in 0...48 {
                            let x = size.width * Double(i) / 48
                            p.addLine(to: CGPoint(x: x, y: top + sin(x / 170 + t * 5 + Double(k) * 1.6) * tall + sin(x / 74 - t * 7 + Double(k)) * tall * 0.3))
                        }
                        p.addLine(to: CGPoint(x: size.width, y: size.height + 60))
                        p.closeSubpath()
                    }
                    if k < 2 { ctx.fill(body, with: .color(color.opacity(0.75))) } else {
                        ctx.fill(body, with: .linearGradient(Gradient(colors: [Color(red: 0.24, green: 0.58, blue: 1), color, Color(red: 0.05, green: 0.16, blue: 0.5)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: top + size.height)))
                    }
                }
            }
        }
        // Reaches past the edges, so the water never ends inside the window.
        .padding(-80)
        .accessibilityHidden(true)
    }
}

struct WelcomeView: View {
    enum Step: Int, CaseIterable { case hello, found, yours, card }

    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var still
    let finish: () -> Void
    @State private var water = Water()
    @State private var step = Step.hello
    @State private var story: Story?
    @State private var ready = false
    @State private var size = CGSize.zero
    @AppStorage(Appearance.key) private var look = Appearance.system
    @AppStorage(MenuBar.key) private var menuBar = MenuBar.spend

    var body: some View {
        ZStack {
            backdrop
            TimelineView(.animation(minimumInterval: still ? 0.25 : nil)) { line in
                let _ = water.step(line.date, still: still)
                ZStack {
                    Canvas { ctx, _ in water.draw(ctx); water.drawDrops(ctx) }.accessibilityHidden(true)
                    if step == .found, let story {
                        ForEach(Array(story.facts.enumerated()), id: \.element.id) { i, fact in
                            if water.bubbles.indices.contains(i) { bubble(fact, water.bubbles[i], i) }
                        }
                    }
                }
            }
            .contentShape(.rect)
            .onContinuousHover { phase in if case .active(let p) = phase { water.stir(to: p) } else { water.stir(to: nil) } }
            words
            if step == .yours { choices.transition(Drift(still: still)) }
            if step == .card, let story { cardStage(story).transition(Drift(still: still)) }
            controls
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0; place() }
        .task(id: app.loading) { await begin() }
        .onChange(of: look) { look.apply() }
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .title)
        .navigationTitle("Welcome to Eddy")
    }

    // MARK: Course

    /// While the sessions are read, a little water runs in. When they are there, the glass fills up.
    private func begin() async {
        if app.loading { water.fill = 0.2; water.pours = !still; return }
        guard story == nil else { return }
        let entries = app.library.entries
        let found = await Task.detached { Story(entries) }.value
        water.pours = !still
        water.fill = found.sessions == 0 ? 0.16 : 0.56
        withAnimation(.smooth(duration: 0.6).delay(still ? 0 : 0.5)) { story = found }
        place()
        // Long enough to see it happen, also when reading took no time at all.
        if !still { try? await Task.sleep(for: .seconds(1.7 / Motion.speed)) }
        withAnimation(.smooth(duration: 0.6)) { ready = true }
        water.pours = false
    }

    /// Someone without any sessions has nothing to be shown yet.
    private var steps: [Step] { story?.sessions == 0 ? [.hello, .yours] : Step.allCases }
    private func next() {
        guard let i = steps.firstIndex(of: step), i + 1 < steps.count else { return finish() }
        go(steps[i + 1])
    }
    private func go(_ to: Step) {
        withAnimation(.smooth(duration: still ? 0.2 : 0.6 / Motion.speed)) { step = to }
        place()
    }

    /// The middle of the part beside the words.
    private var stage: CGPoint { CGPoint(x: size.width * 0.69, y: size.height * 0.5) }

    /// Tells the glass where it stands in this step.
    private func place() {
        let w = size.width, h = size.height
        guard w > 0 else { return }
        switch step {
        case .hello: water.target = (CGPoint(x: w / 2, y: h * 0.35), h * 0.2, 1)
        case .found: water.target = (CGPoint(x: stage.x, y: h * 0.86), h * 0.17, 1)
        case .yours: water.target = (CGPoint(x: stage.x, y: h * 0.2), h * 0.095, 1)
        case .card: water.target = (stage, h * 0.05, 0)
        }
        guard step == .found, let story else { return water.bubbles = [] }
        let spots: [(Double, Double, Double)] = [(0, -0.17, 0.27), (-0.185, -0.31, 0.175), (0.175, -0.34, 0.175), (-0.215, -0.03, 0.17), (0.21, -0.06, 0.18), (0.02, -0.4, 0.13)]
        let fresh = water.bubbles.isEmpty
        water.bubbles = story.facts.indices.map { i in
            let s = spots[i], home = CGPoint(x: stage.x + s.0 * min(w * 0.95, h * 1.35), y: h * 0.56 + s.1 * h)
            var b = fresh ? Water.Bubble(at: CGPoint(x: stage.x, y: h * 0.84 + Double(i) * 34), home: home, size: s.2 * h) : water.bubbles[i]
            b.home = home
            b.size = s.2 * h
            return b
        }
    }

    // MARK: Pieces

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.02, green: 0.04, blue: 0.11), Color(red: 0.03, green: 0.09, blue: 0.24), Color(red: 0.02, green: 0.05, blue: 0.14)], startPoint: .top, endPoint: .bottom)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { line in
                Whirl(center: UnitPoint(x: step == .hello ? 0.5 : 0.69, y: step == .hello ? 0.35 : 0.5), turned: still ? 0 : line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36000) * 2.2).opacity(0.34)
            }
        }
        .accessibilityHidden(true)
    }

    private func bubble(_ fact: Story.Fact, _ b: Water.Bubble, _ i: Int) -> some View {
        let popped = b.popped >= 0
        return Button { water.pop(i) } label: {
            ZStack {
                Circle().fill(RadialGradient(colors: [.white.opacity(0.02), Color(red: 0.35, green: 0.7, blue: 1).opacity(0.12), .white.opacity(0.3)], center: .center, startRadius: b.size * 0.2, endRadius: b.size * 0.5))
                Circle().strokeBorder(AngularGradient(colors: [.white.opacity(0.9), .cyan.opacity(0.5), .purple.opacity(0.4), .white.opacity(0.35), .blue.opacity(0.5), .white.opacity(0.9)], center: .center, angle: .degrees(210)), lineWidth: 1.2)
                Ellipse().fill(.white.opacity(0.7)).frame(width: b.size * 0.16, height: b.size * 0.08).blur(radius: 1.5).rotationEffect(.degrees(-38)).offset(x: -b.size * 0.27, y: -b.size * 0.3)
                VStack(spacing: b.size * 0.015) {
                    Text(fact.value).font(.system(size: b.size * (i == 0 ? 0.23 : 0.2), weight: .bold)).tracking(-0.5).minimumScaleFactor(0.5).lineLimit(1)
                    Text(fact.caption).font(.system(size: max(10, b.size * 0.085), weight: .medium)).foregroundStyle(.white.opacity(0.78)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }
                .padding(.horizontal, b.size * 0.13)
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .frame(width: b.size, height: b.size)
        .scaleEffect(popped ? 1 + min(1, b.popped * 6) * 0.25 : max(0.01, b.shown))
        .opacity(popped ? max(0, 1 - b.popped * 9) : min(1, b.shown * 1.4))
        .position(b.at)
        .allowsHitTesting(!popped)
        .accessibilityLabel("\(fact.value) \(fact.caption)")
    }

    @ViewBuilder private var words: some View {
        if step == .hello {
            VStack(spacing: 14) {
                Text("Welcome to Eddy.").font(.system(size: 54, weight: .bold)).tracking(-1.6)
                Text("See where your AI coding goes, and get more out of it.").font(.system(size: 19)).foregroundStyle(.white.opacity(0.78))
                Group {
                    if let story {
                        Text(story.sessions == 0 ? "No sessions here yet. Use Claude Code, Codex or Grok Build, and they show up by themselves." : "\(Format.plural(story.sessions, "session")) found. They are read on this Mac and stay here.")
                    } else { Text("Reading your sessions…") }
                }
                .font(.system(size: 14)).foregroundStyle(.white.opacity(0.6)).contentTransition(.opacity).padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 640)
            .position(x: size.width / 2, y: size.height * 0.695)
            .transition(Drift(still: still))
        } else {
            VStack(alignment: .leading, spacing: 14) {
                Text(title.0).font(.system(size: 46, weight: .bold)).tracking(-1.3).lineSpacing(-2)
                Text(title.1).font(.system(size: 17)).lineSpacing(3).foregroundStyle(.white.opacity(0.75))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: min(360, size.width * 0.32), alignment: .leading)
            .position(x: size.width * 0.07 + min(360, size.width * 0.32) / 2, y: size.height * 0.45)
            .id(step)
            .transition(Drift(still: still))
        }
    }
    private var title: (String, String) {
        switch step {
        case .hello: ("", "")
        case .found: ("This is you so far.", "Every number comes from your own sessions. Go on, pop one.")
        case .yours: ("Make it yours.", "Pick a look, and what stands in the menu bar while you work. You can change both later under Appearance.")
        case .card: ("Nice to meet you.", "Your card, made on this Mac from your own sessions. The rest is waiting inside.")
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 7) {
                Spacer()
                if menuBar != .off {
                    Image(nsImage: Bowl.image(menuBar == .limit ? 0.64 : 0.5)).renderingMode(.template)
                    Text(menuBar == .limit ? "64%" : Format.money(app.pace.today)).font(.system(size: 13, weight: .medium)).monospacedDigit().contentTransition(.numericText())
                }
                Image(systemName: "wifi").padding(.leading, 9)
                Text(Date.now.formatted(date: .omitted, time: .shortened)).font(.system(size: 13, weight: .medium)).padding(.leading, 5)
            }
            .padding(.horizontal, 14).frame(height: 32)
            .background(.black.opacity(0.4), in: .rect(cornerRadius: 10, style: .continuous))
            .animation(.smooth(duration: 0.3), value: menuBar)
            .accessibilityHidden(true)
            Segments("In the menu bar", selection: $menuBar, options: MenuBar.allCases.map { ($0, $0.title) })
            HStack(spacing: 14) { ForEach(Appearance.allCases) { LookOption(look: $0, chosen: $look) } }
        }
        .padding(26)
        .fixedSize()
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 28, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.16)) }
        .position(x: stage.x, y: size.height * 0.58)
    }

    private func cardStage(_ story: Story) -> some View {
        TiltCard { EddyCard(story: story, turned: $0) }.position(x: stage.x, y: size.height * 0.48)
    }

    private var controls: some View {
        let last = step == steps.last
        return ZStack {
            HStack {
                Spacer()
                if !last { Button("Skip") { finish() }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.6)).padding(10).contentShape(.rect).keyboardShortcut(.cancelAction) }
            }
            .padding(.horizontal, 18).frame(maxHeight: .infinity, alignment: .top).padding(.top, 8)
            if ready {
                HStack(spacing: 14) {
                    Button(last ? "Start Exploring" : step == .hello ? "Dive In" : "Continue", action: next).buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                    if step == .card, let story { Button("Save Image") { save(story) }.buttonStyle(.plain).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.8)).padding(10).contentShape(.rect) }
                }
                .fixedSize()
                .frame(maxWidth: .infinity, alignment: step == .hello ? .center : .leading)
                .padding(.leading, step == .hello ? 0 : size.width * 0.07)
                .position(x: size.width / 2, y: size.height * (step == .hello ? 0.86 : 0.68))
                .transition(Drift(still: still))
            }
            HStack(spacing: 7) {
                ForEach(steps, id: \.self) { s in Capsule().fill(.white.opacity(s == step ? 0.9 : 0.25)).frame(width: s == step ? 20 : 7, height: 7) }
            }
            .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 26)
            .opacity(ready ? 1 : 0)
            .accessibilityElement().accessibilityLabel("Step \((steps.firstIndex(of: step) ?? 0) + 1) of \(steps.count)")
        }
    }

    private func save(_ story: Story) {
        let r = ImageRenderer(content: EddyCard(story: story, turned: 40).padding(40).background(Color(red: 0.03, green: 0.07, blue: 0.18)).environment(\.colorScheme, .dark))
        r.scale = 3
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "My Eddy card.png"
        guard let image = r.cgImage, panel.runModal() == .OK, let url = panel.url else { return }
        do { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url) } catch { NSAlert(error: error).runModal() }
    }
}

/// Comes in out of focus from below and leaves upward.
private struct Drift: Transition {
    let still: Bool
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.opacity(phase.isIdentity ? 1 : 0).blur(radius: phase.isIdentity || still ? 0 : 14).offset(y: still ? 0 : phase.value * -34)
    }
}

/// What the welcome tells about someone, worked out from everything on record.
struct Story: Sendable {
    struct Fact: Identifiable, Sendable { let value: String, caption: String; var id: String { caption } }
    var sessions = 0, since = Date.now, facts: [Fact] = [], favorite = "", project = "", streak = 0, prompts = 0

    init(_ entries: [Entry]) {
        sessions = Set(entries.map(\.session)).count
        guard let first = entries.first?.time else { return }
        since = first
        let all = Analytics.totals(entries), saved = all.uncachedCost - all.cost
        favorite = Analytics.rank(entries.filter { !$0.model.isEmpty }, by: \.model).max { $0.totals.requests < $1.totals.requests }.map { Pricing.displayName($0.id) } ?? ""
        project = Analytics.rank(entries, by: \.project).max { $0.totals.cost < $1.totals.cost }?.id ?? ""
        streak = Analytics.streaks(Analytics.daily(entries)).longest
        prompts = all.turns
        facts = [Fact(value: Format.money(all.cost), caption: "of inference at API prices")]
        facts.append(Fact(value: sessions.formatted(), caption: sessions == 1 ? "session" : "sessions"))
        if !favorite.isEmpty { facts.append(Fact(value: favorite, caption: "answers you most")) }
        if !project.isEmpty { facts.append(Fact(value: project, caption: "got the most work")) }
        if streak > 1 { facts.append(Fact(value: "\(streak) days", caption: "your longest streak")) }
        if saved > 1 { facts.append(Fact(value: Format.money(saved), caption: "saved by caching")) }
    }
}

/// Leans toward the pointer, like a card held in the hand.
private struct TiltCard<Card: View>: View {
    @ViewBuilder let card: (Double) -> Card
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lean = CGSize.zero
    @State private var dealt = false
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { line in card(still ? 40 : line.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 36000) * 9) }
            .overlay {
                // Light that slides over the card as it leans.
                LinearGradient(colors: [.clear, .white.opacity(0.16), .clear], startPoint: UnitPoint(x: 0.1 + lean.width, y: 0), endPoint: UnitPoint(x: 0.7 + lean.width, y: 1))
                    .clipShape(.rect(cornerRadius: 26, style: .continuous)).allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.45), radius: 34, x: -lean.width * 26, y: 24)
            .rotation3DEffect(.degrees(lean.width * 22 + (dealt || still ? 0 : -200)), axis: (0, 1, 0), perspective: 0.45)
            .rotation3DEffect(.degrees(-lean.height * 18), axis: (1, 0, 0), perspective: 0.45)
            .scaleEffect(dealt || still ? 1 : 0.4)
            .onContinuousHover { phase in
                guard !still else { return }
                withAnimation(.smooth(duration: 0.35)) { if case .active(let p) = phase { lean = CGSize(width: p.x / EddyCard.size.width - 0.5, height: p.y / EddyCard.size.height - 0.5) } else { lean = .zero } }
            }
            .onAppear { withAnimation(.spring(duration: 1.1 / Motion.speed, bounce: 0.2)) { dealt = true } }
    }
}

struct EddyCard: View {
    static let size = CGSize(width: 318, height: 446)
    let story: Story, turned: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: Bowl.image(0.5)).renderingMode(.template).resizable().frame(width: 24, height: 24)
                Text("Eddy").font(.system(size: 19, weight: .bold))
            }
            Spacer()
            // The name of the account on this Mac. It goes nowhere.
            Text(NSFullUserName().isEmpty ? "Builder" : NSFullUserName()).font(.system(size: 31, weight: .bold)).tracking(-0.8).lineLimit(2).minimumScaleFactor(0.6)
            Text("Building with agents since \(story.since.formatted(.dateTime.month(.wide).year()))").font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.75)).padding(.top, 4)
            Rectangle().fill(.white.opacity(0.22)).frame(height: 1).padding(.vertical, 18)
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 14) {
                GridRow { stat(story.sessions.formatted(), "Sessions"); stat(story.prompts.formatted(), "Prompts") }
                GridRow { stat(story.favorite.isEmpty ? "–" : story.favorite, "Favorite model"); stat(Format.plural(max(1, story.streak), "day"), "Longest streak") }
            }
        }
        .padding(26)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .leading)
        .background {
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.46, blue: 0.98), Color(red: 0.07, green: 0.22, blue: 0.68), Color(red: 0.04, green: 0.1, blue: 0.36)], startPoint: .topTrailing, endPoint: .bottomLeading)
                Whirl(turned: turned)
                LinearGradient(colors: [.clear, Color(red: 0.03, green: 0.08, blue: 0.3).opacity(0.75)], startPoint: UnitPoint(x: 0.5, y: 0.35), endPoint: .bottom)
            }
        }
        .foregroundStyle(.white)
        .clipShape(.rect(cornerRadius: 26, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.1), .white.opacity(0.3)], startPoint: .topLeading, endPoint: .bottomTrailing)) }
        .accessibilityElement(children: .combine)
    }

    private func stat(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

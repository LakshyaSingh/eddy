import LimitViews
import SwiftUI
import EddyCore

/// The one place an analysis starts, the same on Skills and Coach. One run fills both and is saved, so this
/// shrinks to a line that says how fresh it is.
struct AnalyzeBar: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @State private var looking = false
    @State private var deleting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let run = studio.run { Running(run: run) } else if let report = studio.report { fresh(report) } else { Hero(look: { looking = true }) }
            if let problem = studio.problem ?? studio.shelfProblem { Notice(problem) { studio.problem = nil } }
        }
        .sheet(isPresented: $looking) { RequestSheet() }
        .confirmationDialog("Delete this report?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { if let id = studio.report?.id { studio.change { $0.reports.removeAll { $0.id == id } } } }
        } message: { Text("Skills it made stay.") }
    }

    private func fresh(_ report: Report) -> some View {
        let new = studio.newSince(report), ready = studio.status.state == .ready, older = report.version == nil
        return HStack(spacing: 10) {
            Image(systemName: new == 0 && !older ? "checkmark.circle.fill" : "sparkles").foregroundStyle(Theme.accent)
            Text("\(report.assistant.name) read \(Format.plural(report.prompts, "prompt")) \(report.made.formatted(.relative(presentation: .named)))")
            Text(older ? "Stronger skills are possible now" : new == 0 ? "Up to date" : "\(new.formatted()) new since").foregroundStyle(Theme.ink).fontWeight(.medium)
            Spacer(minLength: 0)
            if new > 0 || older {
                AIMenu()
                LiveButton(older ? "Build Them" : "Update", older ? "wand.and.sparkles" : "arrow.triangle.2.circlepath", older ? .wave : .spin) { ready ? studio.start(app) : (looking = true) }.buttonStyle(.glassProminent).disabled(studio.checking)
            }
            Menu {
                if new == 0, !older { Button("Analyze Again") { ready ? studio.start(app) : (looking = true) } }
                Button("What Gets Sent…") { looking = true }
                if studio.shelf.reports.count > 1 {
                    Menu("Earlier Reports") {
                        ForEach(studio.shelf.reports) { r in Button(r.made.formatted(date: .abbreviated, time: .shortened)) { studio.chosen = r.id } }
                    }
                }
                Divider()
                Button("Delete Report…", role: .destructive) { deleting = true }
            } label: { Image(systemName: "ellipsis").frame(width: 14, height: 16) }
                .menuStyle(.button).buttonStyle(.glass).menuIndicator(.hidden).fixedSize().accessibilityLabel("More")
        }
        .font(.system(size: 13)).foregroundStyle(Theme.quiet)
    }

    /// Before the first run: pick an AI, press one button.
    private struct Hero: View {
        @Environment(AppModel.self) private var app
        @Environment(Studio.self) private var studio
        let look: () -> Void

        var body: some View {
            let s = studio.status, ready = s.state == .ready
            VStack(spacing: 22) {
                Fan()
                VStack(spacing: 6) {
                    Text("Turn your habits into skills").font(.system(size: 28, weight: .bold)).tracking(-0.7).foregroundStyle(Theme.ink)
                    Text("An AI reads what you keep typing and builds skills that do it better.").font(.system(size: 15)).foregroundStyle(Theme.quiet)
                }
                HStack(spacing: 10) { ForEach(Assistant.allCases) { choice($0) } }
                if ready, s.models.count > 1 { HStack(spacing: 8) { ModelMenu(); if !studio.levels.isEmpty { EffortMenu() } } }
                if studio.checking && !ready { ProgressView().controlSize(.small).frame(height: 36) } else if ready {
                    LiveButton("Analyze", "sparkles", .twinkle, size: 15) { studio.start(app) }.buttonStyle(MainButton()).disabled(studio.shelfProblem != nil)
                } else { SetUp() }
                HStack(spacing: 5) {
                    Text(ready ? "Your prompts go to \(s.assistant.name), without the keys and passwords Eddy finds." : "You can also copy the request into any AI.")
                    Button("Details") { look() }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                }
                .font(.system(size: 12)).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .card(padding: 28)
        }

        private func choice(_ a: Assistant) -> some View {
            let on = studio.assistant == a, state = studio.statuses.first { $0.assistant == a }?.state
            return Button { withAnimation(.smooth(duration: 0.2)) { studio.assistant = a } } label: {
                VStack(spacing: 7) {
                    if let brand = Brand(a.name) { Image(nsImage: brand.image(26)).renderingMode(.template) }
                    Text(a.name).font(.system(size: 14, weight: .semibold))
                    Text(state == .ready ? "Ready" : state == nil ? " " : state == .missing ? "Not installed" : "Needs sign-in").font(.system(size: 11)).foregroundStyle(Theme.quiet)
                }
                .foregroundStyle(Theme.ink)
                .frame(width: 124).padding(.vertical, 14)
                .background(on ? Theme.accent.opacity(0.12) : Theme.ink.opacity(0.04), in: .rect(cornerRadius: 18, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 2) }
                .contentShape(.rect(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(on ? .isSelected : [])
        }
    }

    /// What you type, what it becomes and what you learn, as cards in a hand.
    private struct Fan: View {
        var body: some View {
            ZStack {
                card("text.quote", -1); card("lightbulb.fill", 1); card("wand.and.sparkles", 0)
            }
            .frame(height: 104)
            .accessibilityHidden(true)
        }
        private func card(_ symbol: String, _ side: Double) -> some View {
            Image(systemName: symbol).font(.system(size: 28, weight: .semibold)).foregroundStyle(side == 0 ? AnyShapeStyle(.white) : AnyShapeStyle(Theme.accent))
                .frame(width: 74, height: 92)
                .background { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card).overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(side == 0 ? AnyShapeStyle(Theme.accent.gradient) : AnyShapeStyle(Theme.accent.opacity(0.16))) } }
                .rotationEffect(.degrees(side * 12))
                .offset(x: side * 58, y: side == 0 ? -4 : 6)
                .emerge(x: 0.5, y: 0.5, .bottom, delay: 0.1 + abs(side) * 0.1, bounce: 0.35)
        }
    }
}

/// Which AI, which of its models and how hard it thinks, in one menu.
struct AIMenu: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        @Bindable var studio = studio
        let model = studio.status.models.first { $0.id == studio.model && !$0.id.isEmpty }?.name
        let effort = studio.levels.first { $0.id == studio.effort }?.name
        Menu {
            Picker("AI", selection: $studio.assistant) {
                ForEach(Assistant.allCases) { a in
                    if let brand = Brand(a.name) { Label { Text(a.name) } icon: { Image(nsImage: brand.image(14)) }.tag(a) } else { Text(a.name).tag(a) }
                }
            }
            .pickerStyle(.inline)
            if studio.status.state == .ready {
                Section("Model") { ModelChoices() }
                if !studio.levels.isEmpty { Section("Effort") { EffortChoices() } }
            }
        } label: {
            // Always full-strength ink: a gray label reads as a control that is switched off.
            HStack(spacing: 6) {
                if let brand = Brand(studio.assistant.name) { Image(nsImage: brand.image(14)).renderingMode(.template) }
                Text([model ?? studio.assistant.name, effort].compactMap(\.self).joined(separator: ", ")).fontWeight(.medium)
            }
            .foregroundStyle(Theme.ink)
        }
        .menuStyle(.button).buttonStyle(.glass).fixedSize()
        .accessibilityLabel("AI: \(studio.assistant.name), \(model ?? "default model"), \(effort ?? "default") effort")
    }
}

/// The models of the chosen AI. Many of them go into a menu for each family, such as Opus, with its versions inside.
private struct ModelChoices: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        let groups = studio.assistant.groups(studio.status.models)
        Toggle("Default", isOn: Binding { studio.model.isEmpty } set: { _ in studio.model = "" })
        ForEach(groups, id: \.name) { g in
            if g.name.isEmpty || g.models.count == 1 { choices(g.models) } else {
                Menu { choices(g.models) } label: {
                    Text(g.name)
                    // The chosen version is inside, so its family names it.
                    if let on = g.models.first(where: { $0.id == studio.model }) { Text(on.name) }
                }
            }
        }
    }
    private func choices(_ models: [Assistant.Model]) -> some View {
        ForEach(models) { m in Toggle(m.name, isOn: Binding { studio.model == m.id } set: { _ in studio.model = m.id }) }
    }
}

private struct EffortChoices: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        Toggle(studio.usualEffort.map { "Default (\($0.name))" } ?? "Default", isOn: Binding { studio.effort.isEmpty } set: { _ in studio.effort = "" })
        ForEach(studio.levels) { l in Toggle(l.name, isOn: Binding { studio.effort == l.id } set: { _ in studio.effort = l.id }) }
    }
}

private struct ModelMenu: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        let model = studio.status.models.first { $0.id == studio.model && !$0.id.isEmpty }?.name
        Menu { ModelChoices() } label: { Text(model ?? "Default model").fontWeight(.medium).foregroundStyle(Theme.ink) }
            .menuStyle(.button).buttonStyle(.glass).fixedSize()
            .accessibilityLabel("Model: \(model ?? "default")")
    }
}

private struct EffortMenu: View {
    @Environment(Studio.self) private var studio
    var body: some View {
        let level = studio.levels.first { $0.id == studio.effort }?.name
        Menu { EffortChoices() } label: { Text("\(level ?? "Default") effort").fontWeight(.medium).foregroundStyle(Theme.ink) }
            .menuStyle(.button).buttonStyle(.glass).fixedSize()
            .accessibilityLabel("Effort: \(level ?? "default")")
            .help("Higher effort thinks longer and uses more of your limits")
    }
}

/// What to do when the chosen AI cannot be used yet.
private struct SetUp: View {
    @Environment(Studio.self) private var studio
    @State private var switching = false
    var body: some View {
        let a = studio.assistant
        VStack(spacing: 10) {
            switch studio.status.state {
            case .needsAPI:
                Text("Claude needs API billing here, not a Claude plan.")
                Button("How to Switch") { switching = true }.buttonStyle(.glass).popover(isPresented: $switching) { APIBilling() }
            case .missing:
                Text("Its command-line tool is not on this Mac.")
                HStack { Link("How to Install", destination: URL(string: a.site)!); again }.buttonStyle(.glass)
            default:
                Text("Run this in Terminal to sign in:")
                HStack { CodeChip(text: a.signIn); again }.buttonStyle(.glass)
            }
        }
        .font(.system(size: 13)).foregroundStyle(Theme.ink)
    }
    private var again: some View { Button("Check Again") { Task { await studio.check() } } }
}

private struct APIBilling: View {
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle("Use API billing", "Requests are then charged to your Claude Console account, at API prices.")
            Text("Run this in Terminal and sign in to the Console:").foregroundStyle(Theme.ink)
            CodeChip(text: Assistant.claude.signIn)
            Text("This signs Claude Code out of your Claude plan, so your other Claude Code work is charged to the Console account too. To go back, run claude auth logout, then claude auth login.")
                .foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            Button("Check Again") { dismiss(); Task { await studio.check() } }.buttonStyle(.glass)
        }
        .font(.system(size: 13)).padding(20).frame(width: 340)
    }
}

/// While the AI works: what you keep saying comes together into something that does it for you.
private struct Running: View {
    @Environment(Studio.self) private var studio
    @Environment(\.accessibilityReduceMotion) private var still
    let run: Studio.Run
    var body: some View {
        VStack(spacing: 0) {
            if still { Glyph(name: "wand.and.sparkles", size: 96).padding(.vertical, 36) } else { Forge(lines: run.sample, broken: run.stopped).frame(height: 320) }
            VStack(spacing: 8) {
                Text(run.stopped ? "Stopped" : "Building your skills").contentTransition(.opacity).font(.system(size: 26, weight: .bold)).tracking(-0.6).foregroundStyle(Theme.ink)
                Text(run.stopped ? "Your skills are as they were." : "\(run.assistant.name) is reading \(Format.plural(run.prompts, "prompt")). You can leave this page.").contentTransition(.opacity).font(.system(size: 14)).foregroundStyle(Theme.quiet)
                HStack(spacing: 14) {
                    Text(run.began, style: .timer).monospacedDigit().foregroundStyle(Theme.quiet).accessibilityLabel("Time so far")
                    Button("Stop") { studio.stop(pause: still ? 0 : ForgeView.fall - 0.15) }.buttonStyle(.glass)
                }
                .opacity(run.stopped ? 0 : 1).disabled(run.stopped)
                .font(.system(size: 13)).padding(.top, 6)
            }
            .padding(.bottom, 26)
        }
        .frame(maxWidth: .infinity)
        .card(padding: 0)
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
    }
}

/// For anyone who wants to know: what is sent, which projects, and a copy to paste elsewhere.
private struct RequestSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    @State private var request: Analysis?
    @State private var full = false
    @State private var copied = false
    private var ready: Bool { studio.status.state == .ready }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What gets sent").font(.system(size: 24, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
            HStack(spacing: 12) {
                fact("text.quote", request.map { $0.prompts.formatted() } ?? "–", "prompts you typed")
                fact("key.slash.fill", request.map { $0.removed.formatted() } ?? "–", "private details removed")
                fact("folder", "\(studio.projects.filter { !studio.excluded.contains($0) }.count)", "of \(Format.plural(studio.projects.count, "project"))")
            }
            Text("Project, model and skill names and session costs go along. Replies and files stay on this Mac. Eddy removes keys, passwords, emails and phone numbers it recognizes, but can miss some.")
                .font(.system(size: 13)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
            Text("Projects").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
            ScrollView {
                Flow(spacing: 8) { ForEach(studio.projects, id: \.self) { chip($0) } }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: full ? 76 : 150)
            Button(full ? "Hide the text" : "Show the exact text") { withAnimation(Motion.settle) { full.toggle() } }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
            if full { LongText(text: (ready ? request?.text : request?.copy) ?? "").frame(height: 220).clipShape(.rect(cornerRadius: 14, style: .continuous)) }
            HStack {
                Button(copied ? "Copied" : "Copy Request") { if let request { copy(request.copy); copied = true } }.buttonStyle(.glass).disabled(request == nil)
                    .help("Paste it into any AI. The answer does not come back to Eddy.")
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 600)
        .escapes()
        .task(id: studio.excluded) {
            copied = false
            let made = await studio.request(app)
            if !Task.isCancelled { request = made }
        }
    }

    private func fact(_ symbol: String, _ figure: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent).frame(height: 20)
            Text(figure).font(.system(size: 26, weight: .bold)).tracking(-0.6).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText())
            Text(text).font(.system(size: 12)).foregroundStyle(Theme.quiet)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.ink.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
    private func chip(_ p: String) -> some View {
        let on = !studio.excluded.contains(p)
        return Button { if on { studio.excluded.insert(p) } else { studio.excluded.remove(p) } } label: {
            HStack(spacing: 5) { Image(systemName: on ? "checkmark" : "plus").font(.system(size: 10, weight: .bold)); Text(p).lineLimit(1) }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Theme.accent : Theme.quiet)
                .padding(.horizontal, 11).padding(.vertical, 6).background(on ? Theme.accent.opacity(0.13) : Theme.ink.opacity(0.05), in: .capsule)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

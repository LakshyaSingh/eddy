import LimitViews
import SwiftUI
import EddyCore

/// Asks where a skill should go: which agents, and every project or a single one. It opens showing how things are now,
/// so the same panel installs, changes and removes.
struct InstallPanel: View {
    @Environment(AppModel.self) private var app
    @Environment(Studio.self) private var studio
    @Environment(\.dismiss) private var dismiss
    let id: Skill.ID
    @State private var single: Bool
    @State private var project: String?
    @State private var chosen = Set(Agent.allCases)
    @State private var problem: String?

    /// Opens on the project when that is the only place it is in. Set here and not on appearing, so the window has the right size.
    init(skill: Skill) {
        id = skill.id
        let first = skill.spots.first?.project
        _single = State(initialValue: first != nil)
        _project = State(initialValue: first)
        let there = Set(Agent.allCases.filter { skill.isIn(Skill.Spot($0, project: first)) })
        _chosen = State(initialValue: there.isEmpty ? Set(Agent.allCases) : there)
    }

    private var skill: Skill? { studio.shelf.skills.first { $0.id == id } }
    private func spot(_ a: Agent) -> Skill.Spot { Skill.Spot(a, project: single ? project : nil) }
    private var now: Set<Agent> { Set(Agent.allCases.filter { skill?.isIn(spot($0)) == true }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Where should it work?").font(.system(size: 21, weight: .bold)).tracking(-0.4).foregroundStyle(Theme.ink)
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
            }
            Segments("Where", selection: $single, options: [(false, "All projects"), (true, "One project")])
            if single { ProjectPicker(chosen: $project) }
            HStack(spacing: 10) { ForEach(Agent.allCases) { tile($0) } }
            if let note { Text(note).font(.system(size: 12)).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true) }
            if let problem { Notice(problem) { self.problem = nil } }
            Button(action: apply) { Text(label).frame(maxWidth: .infinity) }
                .buttonStyle(MainButton()).disabled(chosen == now || single && project == nil)
            elsewhere
        }
        .padding(26)
        .frame(width: 440)
        .background(Theme.card)
        .escapes()
        .onChange(of: single) { choose() }
        .onChange(of: project) { choose() }
    }

    private var label: String { now.isEmpty ? "Install" : chosen.isEmpty ? "Uninstall" : chosen == now ? "Installed" : "Update" }

    /// Things about these agents that would otherwise surprise you.
    private var note: String? {
        if chosen.contains(.claude), !chosen.contains(.grok) { return "Grok Build also reads Claude Code’s skills, so it gets this one too." }
        if single, chosen.contains(.grok) { return "It becomes part of the project’s files. Grok Build uses it once you trust the folder there." }
        if single { return "It becomes part of the project’s files, so anyone you share the project with gets it too." }
        return nil
    }

    private func tile(_ a: Agent) -> some View {
        let on = chosen.contains(a)
        return Button { withAnimation(.smooth(duration: 0.2)) { if on { chosen.remove(a) } else { chosen.insert(a) } } } label: {
            VStack(spacing: 9) {
                AgentMark(agent: a, size: 26)
                Text(a.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity).frame(height: 88)
            .background(on ? Theme.accent.opacity(0.12) : Theme.ink.opacity(0.04), in: .rect(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(on ? Theme.accent : .clear, lineWidth: 2) }
            .overlay(alignment: .topTrailing) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 14, weight: .medium)).foregroundStyle(on ? Theme.accent : Theme.quiet.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace)).padding(8)
            }
            .contentShape(.rect(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(a.name).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Other places it is in, each with a way out.
    @ViewBuilder private var elsewhere: some View {
        let others = (skill?.spots ?? []).filter { $0.project != (single ? project : nil) }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Also installed").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.quiet)
                ForEach(others) { s in
                    HStack(spacing: 9) {
                        if let p = s.project { ProjectIcon(project: (p as NSString).lastPathComponent, size: 20) } else { Image(systemName: "laptopcomputer").frame(width: 20).foregroundStyle(Theme.quiet) }
                        Text("\(s.project.map { ($0 as NSString).lastPathComponent } ?? "All projects"), \(s.agent.name)").foregroundStyle(Theme.ink).lineLimit(1)
                        Spacer()
                        Button("Remove") { if let skill { problem = studio.set(skill, in: s, on: false) } }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                    }
                    .font(.system(size: 13))
                }
            }
        }
    }

    private func choose() { chosen = now.isEmpty ? Set(Agent.allCases) : now }

    private func apply() {
        problem = nil
        let before = now
        for a in Agent.allCases where chosen.contains(a) != before.contains(a) {
            guard let skill else { return }
            // One agent that refuses does not hold up the others.
            if let wrong = studio.set(skill, in: spot(a), on: chosen.contains(a)) { problem = wrong }
        }
        if problem == nil { dismiss() }
    }
}

/// Your projects with their icons, the ones used most first, or any other folder.
private struct ProjectPicker: View {
    @Environment(AppModel.self) private var app
    @Binding var chosen: String?
    /// Folders picked by hand.
    @State private var picked: [String] = []

    private var folders: [String] {
        let order = Dictionary(uniqueKeysWithValues: app.snapshot.projects.enumerated().map { ($1.id, $0) })
        let known = app.library.folders.sorted { (order[$0.key] ?? .max, $0.key) < (order[$1.key] ?? .max, $1.key) }
            .compactMap { $0.value.first { FileManager.default.fileExists(atPath: $0) } }
        return (picked + [chosen].compactMap(\.self).filter { !picked.contains($0) }).filter { !known.contains($0) } + known
    }

    var body: some View {
        let folders = folders
        return VStack(alignment: .leading, spacing: 10) {
            if folders.isEmpty { Text("Eddy knows no project folders yet.").font(.system(size: 13)).foregroundStyle(Theme.quiet) }
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 8) {
                    ForEach(folders, id: \.self) { f in
                        let name = (f as NSString).lastPathComponent, on = chosen == f
                        Button { withAnimation(.smooth(duration: 0.2)) { chosen = f } } label: {
                            VStack(spacing: 6) {
                                ProjectIcon(project: name, size: 40)
                                Text(name).font(.system(size: 11, weight: on ? .semibold : .medium)).foregroundStyle(on ? Theme.ink : Theme.quiet).lineLimit(1)
                            }
                            .padding(.vertical, 8).padding(.horizontal, 4).frame(maxWidth: .infinity)
                            .background(on ? Theme.accent.opacity(0.14) : .clear, in: .rect(cornerRadius: 14, style: .continuous))
                            .contentShape(.rect)
                        }
                        .buttonStyle(PressStyle()).help(f).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .frame(height: folders.isEmpty ? 0 : folders.count > 4 ? 176 : 84)
            Button("Another Folder…", action: pick).buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
        }
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the project’s main folder."
        panel.prompt = "Choose"
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        if !folders.contains(path) { picked.insert(path, at: 0) }
        chosen = path
    }
}

/// An agent's logo where the copy has them, or its dot.
struct AgentMark: View {
    let agent: Agent
    var size: CGFloat = 16
    var body: some View {
        if let brand = Brand(agent.name) { Image(nsImage: brand.image(size)).renderingMode(.template).foregroundStyle(Theme.ink) } else {
            Circle().fill(app).frame(width: size * 0.5, height: size * 0.5).frame(width: size, height: size)
        }
    }
    private var app: Color { agent == .claude ? Theme.shades("Claude")[0] : agent == .codex ? Theme.ink : Theme.shades("Grok")[0] }
}

/// Says where a skill is, or offers to put it somewhere. Both open the panel.
struct InstallButton: View {
    let skill: Skill
    @State private var asking = false
    var body: some View {
        let spots = skill.spots
        Group {
            if spots.isEmpty { LiveButton("Install", "arrow.down", .drop) { asking = true }.buttonStyle(MainButton(compact: true)).disabled(skill.problem != nil) } else {
                Button { asking = true } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.accent)
                        ForEach(Agent.allCases.filter { a in spots.contains { $0.agent == a } }) { AgentMark(agent: $0, size: 14) }
                        Text(place(spots)).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    .padding(.horizontal, 12).frame(height: 32).background(Theme.accent.opacity(0.12), in: .capsule).contentShape(.capsule)
                }
                .buttonStyle(PressStyle()).help("Change where it is installed")
                .accessibilityLabel("Installed. \(place(spots))")
            }
        }
        .sheet(isPresented: $asking) { InstallPanel(skill: skill) }
    }
    private func place(_ spots: [Skill.Spot]) -> String {
        let projects = Set(spots.compactMap(\.project))
        if spots.contains(where: { $0.project == nil }) { return projects.isEmpty ? "All projects" : "All projects and more" }
        return projects.count == 1 ? (projects.first! as NSString).lastPathComponent : "\(projects.count) projects"
    }
}

import Foundation

/// Groups working folders into projects by path alone. The app never opens the folders themselves,
/// so macOS has no reason to ask for access to Documents or Downloads.
struct ProjectMap {
    let home: String
    private let known: Set<String>
    private let containers: Set<String>

    /// - Parameters:
    ///   - starts: folders sessions were opened in.
    ///   - visited: every folder an agent worked from, including ones it changed into later.
    init(starts: some Sequence<String>, visited: some Sequence<String>, home: String = NSHomeDirectory()) {
        self.home = home
        let opened = Set(starts.compactMap { Self.clean($0, home: home) })
        let clean = opened.union(visited.compactMap { Self.clean($0, home: home) })
        // A folder that directly holds many folders you open sessions in ("~/Documents/Claude Code") is a shelf, not a project.
        var children: [String: Set<String>] = [:]
        for f in opened { children[(f as NSString).deletingLastPathComponent, default: []].insert(f) }
        var shelves: Set<String> = [home]
        for name in ["Documents", "Downloads", "Desktop", "Developer", "Projects", "Documents/GitHub"] { shelves.insert(home + "/" + name) }
        for (parent, kids) in children where kids.count >= 5 { shelves.insert(parent) }
        known = clean
        containers = shelves
    }

    /// Drops worktree and dependency subfolders; nil for temporary, hidden and system locations.
    private static func clean(_ path: String, home: String) -> String? {
        var p = path
        for marker in ["/.claude/worktrees/", "/node_modules/"] {
            if let r = p.range(of: marker) { p = String(p[..<r.lowerBound]) }
        }
        while p.count > 1, p.hasSuffix("/") { p.removeLast() }
        guard p == home || p.hasPrefix(home + "/") else { return nil }
        let relative = p.dropFirst(home.count)
        if relative.contains("/.") || relative.hasPrefix("/Library/") { return nil }
        return p
    }

    /// Whether a folder says nothing about which project was being worked on.
    func isVague(_ path: String?) -> Bool {
        guard let path, let p = Self.clean(path, home: home) else { return true }
        return containers.contains(p)
    }

    /// The folder a project's name comes from, or nil for shelves and anything outside a project.
    func folder(for path: String?) -> String? {
        guard let path, !isVague(path), let p = Self.clean(path, home: home), !p.hasPrefix(home + "/Documents/Codex/") else { return nil }
        return owner(of: p)
    }

    func project(for path: String?) -> String {
        guard let path, let p = Self.clean(path, home: home) else { return "Scratch" }
        if p == home { return "Home folder" }
        if p.hasPrefix(home + "/Documents/Codex/") { return "Codex chats" }
        return (owner(of: p) as NSString).lastPathComponent
    }

    private func owner(of p: String) -> String {
        // The outermost known folder that is not a shelf owns everything beneath it.
        var best = p
        var up = (p as NSString).deletingLastPathComponent
        while up.count > home.count, !containers.contains(up) {
            if known.contains(up) { best = up }
            up = (up as NSString).deletingLastPathComponent
        }
        return best
    }
}

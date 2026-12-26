import Foundation

/// Finds a project's own icon. Projects keep them in many places, so this looks for the file names that apps,
/// websites and extensions use and takes the most promising one.
public enum IconFinder {
    private static let skipped: Set<String> = ["node_modules", "pods", "deriveddata", "venv", "target", "out", "vendor", "carthage", "__pycache__"]
    private static let side: Set<String> = ["docs", "example", "examples", "test", "tests", "film", "launch-video", "video", "vscode-extension", "demo"]

    /// - Parameter most: how many files to look at before settling for the best so far.
    public static func find(in folder: URL, depth: Int = 4, most: Int = 6000) -> URL? {
        let fm = FileManager.default
        var best: (score: Int, url: URL)?, seen = 0
        var level = [folder]
        for d in 0...depth {
            var next: [URL] = []
            for at in level {
                for url in ((try? fm.contentsOfDirectory(at: at, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []).sorted(by: { $0.path < $1.path }) {
                    seen += 1
                    if seen > most { return best?.url }
                    let name = url.lastPathComponent.lowercased()
                    if let s = score(name) {
                        let away = url.deletingLastPathComponent().pathComponents.dropFirst(folder.pathComponents.count).contains { side.contains($0.lowercased()) }
                        let total = s - d * 4 - (away ? 25 : 0)
                        if total > best?.score ?? 0 { best = (total, url) }
                    } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true, !skipped.contains(name), !name.hasPrefix("build"), !name.hasPrefix("dist"), !name.hasSuffix(".app") {
                        next.append(url)
                    }
                }
            }
            level = next
        }
        return best?.url
    }

    static func score(_ name: String) -> Int? {
        let stem = (name as NSString).deletingPathExtension, plain = stem.contains("dark") || stem.contains("light") || stem.contains("tinted") ? 0 : 4
        // Drafts can lie next to the one that is used.
        let used = stem == "appicon" ? 3 : 0
        switch (name as NSString).pathExtension {
        case "icns": return 100 + plain + used
        case "appiconset": return 98 + plain + used
        case "icon": return 90 + plain + used
        case "png", "svg", "ico", "webp":
            if ["appicon", "app-icon", "icon-1024", "icon-512", "icon512", "icon-512x512"].contains(stem) { return 80 }
            if ["icon", "apple-touch-icon", "apple-icon", "icon128", "icon-192", "logo"].contains(stem) { return 70 }
            return stem == "favicon" ? 55 : nil
        default: return nil
        }
    }

    /// When an icon last changed. Some are folders of layers, so this looks at what is in them too.
    public static func changed(_ url: URL) -> Date? {
        let inside = (FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.contentModificationDateKey])?.allObjects as? [URL]) ?? []
        return ([url] + inside).compactMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }.max()
    }

    /// Folders macOS guards: looking inside makes it ask you first.
    public static func isGuarded(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        ["Documents", "Desktop", "Downloads", "Library/Mobile Documents"].contains { path.hasPrefix("\(home)/\($0)/") }
    }

    /// An installed app with the project's name.
    public static func app(named name: String, home: String = NSHomeDirectory()) -> URL? {
        ["/Applications", home + "/Applications"].map { URL(filePath: "\($0)/\(name).app") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}

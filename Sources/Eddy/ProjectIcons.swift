import SwiftUI
import EddyCore
import UniformTypeIdentifiers

/// Icons of your projects, found once and then kept as small pictures in Eddy's folder.
@MainActor @Observable
final class ProjectIcons {
    private(set) var images: [String: NSImage] = [:]
    private(set) var looking = false
    /// macOS asks before an app looks into Documents, Desktop or Downloads, so Eddy does so only after you press the button.
    private(set) var allowed = UserDefaults.standard.bool(forKey: "projectIcons")
    private var tried = Set(UserDefaults.standard.stringArray(forKey: "projectIconsTried") ?? [])
    /// Icons you picked yourself. They stay, whatever the project does.
    private var chosen = Set(UserDefaults.standard.stringArray(forKey: "projectIconsChosen") ?? [])
    private var loaded = false
    private var renewed = Date.distantPast

    private static var folder: URL { LogScanner.supportFolder.appending(path: "icons") }
    private static func file(_ project: String) -> URL {
        folder.appending(path: Data(project.utf8).map { String(format: "%02x", $0) }.joined().prefix(200) + ".png")
    }

    /// Whether some icons are waiting for your go-ahead.
    func shouldAsk(_ library: Library) -> Bool {
        !allowed && library.folders.contains { images[$0.key] == nil && $0.value.contains { IconFinder.isGuarded($0) } }
    }

    func allow(_ library: Library) async {
        allowed = true
        UserDefaults.standard.set(true, forKey: "projectIcons")
        tried = []
        await load(library)
    }

    /// Shows the saved icons, and looks for those of projects that are new.
    func load(_ library: Library) async {
        guard !looking, !library.entries.isEmpty else { return }
        let names = Set(library.entries.map(\.project)).union(library.folders.keys)
        if !loaded {
            loaded = true
            for name in names { if let i = NSImage(contentsOf: Self.file(name)) { images[name] = i } }
        }
        await renew(library)
        let missing = names.filter { images[$0] == nil && !tried.contains($0) }
        guard !missing.isEmpty else { return }
        looking = true
        let allowed = allowed, folders = library.folders
        var held = Set<String>()
        for name in missing.sorted() {
            let paths = folders[name] ?? [], open = paths.filter { allowed || !IconFinder.isGuarded($0) }
            if open.count < paths.count { held.insert(name) }
            guard let picture = await Task.detached(priority: .utility, operation: { Self.look(name, open) }).value else { continue }
            keep(picture, for: name)
        }
        tried.formUnion(missing.filter { !held.contains($0) })
        UserDefaults.standard.set(tried.sorted(), forKey: "projectIconsTried")
        looking = false
    }

    /// Once a day, icons that changed in their project since they were saved are read again.
    private func renew(_ library: Library) async {
        guard Date.now.timeIntervalSince(renewed) > 86400 else { return }
        renewed = .now
        looking = true
        defer { looking = false }
        for name in images.keys.sorted() where !chosen.contains(name) {
            let paths = (library.folders[name] ?? []).filter { allowed || !IconFinder.isGuarded($0) }, file = Self.file(name)
            let fresh = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let saved = IconFinder.changed(file), let found = paths.lazy.compactMap({ IconFinder.find(in: URL(filePath: $0)) }).first,
                      let edited = IconFinder.changed(found), edited > saved else { return nil }
                return Self.look(name, paths)
            }.value
            // It may have been picked or removed by hand in the meantime.
            if let fresh, images[name] != nil, !chosen.contains(name) { keep(fresh, for: name) }
        }
    }

    private nonisolated static func look(_ name: String, _ folders: [String]) -> CGImage? {
        let found = folders.lazy.compactMap { IconFinder.find(in: URL(filePath: $0)) }.first
        // The finished app looks better than its source layers.
        if found == nil || found!.pathExtension == "icon", let app = IconFinder.app(named: name) { return Picture.draw(NSWorkspace.shared.icon(forFile: app.path)) }
        return found.flatMap(Picture.read)
    }

    private func keep(_ picture: CGImage, for name: String) {
        withAnimation(Motion.settle) { images[name] = NSImage(cgImage: picture, size: NSSize(width: 64, height: 64)) }
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])?.write(to: Self.file(name), options: .atomic)
    }

    func choose(for name: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .icns, .application]
        panel.message = "Choose an image or an app for “\(name)”."
        panel.prompt = "Use as Icon"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let p = url.pathExtension == "app" ? Picture.draw(NSWorkspace.shared.icon(forFile: url.path)) : Picture.read(url) { keep(p, for: name); mark(name, true) }
    }

    private func mark(_ name: String, _ on: Bool) {
        if on { chosen.insert(name) } else { chosen.remove(name) }
        UserDefaults.standard.set(chosen.sorted(), forKey: "projectIconsChosen")
    }

    func remove(_ name: String) {
        withAnimation(Motion.settle) { images[name] = nil }
        try? FileManager.default.removeItem(at: Self.file(name))
        tried.insert(name)
        mark(name, false)
        UserDefaults.standard.set(tried.sorted(), forKey: "projectIconsTried")
    }
}

/// Turns any kind of icon file into one small square picture.
enum Picture {
    static let side = 192

    static func read(_ url: URL) -> CGImage? {
        switch url.pathExtension.lowercased() {
        case "icon": return layers(url)
        case "appiconset":
            let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            func size(_ u: URL) -> Int { (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }
            let best = files.filter { $0.pathExtension == "png" && !$0.lastPathComponent.lowercased().contains("dark") && !$0.lastPathComponent.lowercased().contains("tint") }.max { size($0) < size($1) }
            return best.flatMap { NSImage(contentsOf: $0) }.flatMap(draw)
        default: return NSImage(contentsOf: url).flatMap(draw)
        }
    }

    static func draw(_ image: NSImage) -> CGImage? {
        canvas { ctx in
            let s = image.size, scale = CGFloat(side) / max(s.width, s.height, 1), w = s.width * scale, h = s.height * scale
            image.draw(in: CGRect(x: (CGFloat(side) - w) / 2, y: (CGFloat(side) - h) / 2, width: w, height: h))
        }
    }

    private static func canvas(_ body: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        body(ctx)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// Icon Composer files hold layers and fills, not a finished picture. This stacks them without the glass effects.
    private static func layers(_ url: URL) -> CGImage? {
        guard let data = try? Data(contentsOf: url.appending(path: "icon.json")), let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let full = CGFloat(side), unit = full / 1024
        return canvas { ctx in
            let box = CGRect(x: 0, y: 0, width: full, height: full)
            ctx.addPath(Path(roundedRect: box, cornerRadius: full * 0.225, style: .continuous).cgPath)
            ctx.clip()
            fill(d["fill"] ?? base(d["fill-specializations"]), box, ctx, or: CGColor(gray: 0.95, alpha: 1))
            for group in (d["groups"] as? [[String: Any]] ?? []).reversed() {
                for layer in (group["layers"] as? [[String: Any]] ?? []).reversed() where layer["hidden"] as? Bool != true {
                    guard let name = layer["image-name"] as? String ?? base(layer["image-name-specializations"]) as? String,
                          let image = NSImage(contentsOf: url.appending(path: "Assets/" + name)) else { continue }
                    let spot = layer["position"] as? [String: Any], scale = (spot?["scale"] as? NSNumber)?.doubleValue ?? 1
                    let move = (spot?["translation-in-points"] as? [NSNumber])?.map(\.doubleValue) ?? [0, 0]
                    let pixels = image.representations.first.map { CGSize(width: max($0.pixelsWide, Int($0.size.width)), height: max($0.pixelsHigh, Int($0.size.height))) } ?? image.size
                    let w = pixels.width * scale * unit, h = pixels.height * scale * unit
                    var r = CGRect(x: (full - w) / 2 + move[0] * unit, y: (full - h) / 2 - (move.count > 1 ? move[1] : 0) * unit, width: w, height: h)
                    guard let cg = image.cgImage(forProposedRect: &r, context: nil, hints: nil) else { continue }
                    ctx.saveGState()
                    ctx.setAlpha((layer["opacity"] as? NSNumber)?.doubleValue ?? 1)
                    if let paint = layer["fill"] ?? base(layer["fill-specializations"]), !(paint is String) {
                        ctx.clip(to: r, mask: cg)
                        fill(paint, r, ctx, or: CGColor(gray: 1, alpha: 1))
                    } else { ctx.draw(cg, in: r) }
                    ctx.restoreGState()
                }
            }
        }
    }

    /// The value for the ordinary, light look.
    private static func base(_ v: Any?) -> Any? { (v as? [[String: Any]])?.first { $0["appearance"] == nil && $0["idiom"] == nil }?["value"] }

    private static func fill(_ v: Any?, _ r: CGRect, _ ctx: CGContext, or other: CGColor) {
        let d = v as? [String: Any]
        let colors = (d?["linear-gradient"] as? [String] ?? [d?["solid"], d?["automatic-gradient"]].compactMap { $0 as? String }).compactMap(color)
        if colors.count > 1, let g = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) {
            ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        } else {
            ctx.setFillColor(colors.first ?? other)
            ctx.fill(r)
        }
    }

    /// Such as `extended-srgb:0.15,0.17,0.14,1.0` or `gray:0.5,1.0`.
    private static func color(_ s: String) -> CGColor? {
        let v = s.split(separator: ":").last.map { $0.split(separator: ",").compactMap { Double($0) } } ?? []
        if v.count == 2 { return CGColor(gray: v[0], alpha: v[1]) }
        guard v.count == 4 else { return nil }
        return CGColor(srgbRed: v[0], green: v[1], blue: v[2], alpha: v[3])
    }
}

/// A project's icon, or its first letter on a plain tile.
struct ProjectIcon: View {
    @Environment(ProjectIcons.self) private var icons
    let project: String
    let size: CGFloat
    var body: some View {
        Group {
            if let image = icons.images[project] {
                Image(nsImage: image).resizable().interpolation(.high).clipShape(.rect(cornerRadius: size * 0.225, style: .continuous)).transition(.opacity)
            } else {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).fill(Theme.ink.opacity(0.07))
                    .overlay {
                        if let symbol { Image(systemName: symbol).font(.system(size: size * 0.42, weight: .medium)) } else {
                            Text(project.prefix(1).uppercased()).font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                        }
                    }
                    .foregroundStyle(Theme.quiet)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
    private var symbol: String? { ["Home folder": "house.fill", "Codex chats": "bubble.left.and.bubble.right.fill", "Scratch": "scribble"][project] }
}

/// Lets you give a project another icon.
struct IconMenu: View {
    @Environment(ProjectIcons.self) private var icons
    let project: String
    var body: some View {
        Button("Choose Icon…") { icons.choose(for: project) }
        if icons.images[project] != nil { Button("Remove Icon") { icons.remove(project) } }
    }
}

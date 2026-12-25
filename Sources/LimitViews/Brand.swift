import SwiftUI

/// Logos are trademarks, so none are part of this code. They come from an optional `logos.json` in the app, a list of
/// names from this enum and outlines on a 24-point square. Without it, no brand is recognized and dots are drawn.
public enum Brand: String, Hashable {
    case claude, openAI, google, xAI, cursor, meta, moonshot, zAI, deepSeek, aws

    public static let outlines: [String: String] = {
        guard let file = Bundle.main.url(forResource: "logos", withExtension: "json"), let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()

    private static let words: [(Brand, [String])] = [
        (.claude, ["claude", "opus", "sonnet", "haiku", "fable", "mythos"]), (.openAI, ["gpt", "codex", "openai", "chatgpt", "o1", "o3", "o4"]),
        (.google, ["gemini", "gemma"]), (.xAI, ["grok"]), (.cursor, ["composer", "cursor"]), (.meta, ["muse", "llama"]),
        (.moonshot, ["kimi"]), (.zAI, ["glm"]), (.deepSeek, ["deepseek"]), (.aws, ["aws", "nova"]),
    ]

    public init?(_ name: String) {
        let parts = Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        guard let hit = Self.words.first(where: { !parts.isDisjoint(with: $0.1) }), Self.outlines[hit.0.rawValue] != nil else { return nil }
        self = hit.0
    }

    @MainActor private static var drawn: [String: NSImage] = [:]
    /// Drawn from its outline, so it is sharp at any size.
    @MainActor public func image(_ size: CGFloat) -> NSImage {
        let key = "\(self) \(size)"
        if let done = Self.drawn[key] { return done }
        let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='\(size)' height='\(size)' viewBox='0 0 24 24'><path fill-rule='evenodd' d='\(Self.outlines[rawValue] ?? "")'/></svg>"
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage(size: NSSize(width: size, height: size))
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        Self.drawn[key] = image
        return image
    }

    /// For the widget, which macOS draws from saved pictures: enough pixels for any screen.
    @MainActor func picture(_ size: CGFloat) -> Image {
        let n = Int(size * 4), whole = CGRect(x: 0, y: 0, width: n, height: n)
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Image(nsImage: image(size)) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        image(size).draw(in: whole)
        NSGraphicsContext.restoreGraphicsState()
        return c.makeImage().map { Image(decorative: $0, scale: 4).renderingMode(.template) } ?? Image(nsImage: image(size))
    }
}

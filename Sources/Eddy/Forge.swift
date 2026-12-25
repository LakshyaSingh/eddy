import Accelerate
import SwiftUI

/// What you keep saying breaks into pieces, the pieces build the icon of a skill, and then they melt together into a solid
/// one. The melt is drawn in advance and the system's own animation process moves the layers, so this can run for minutes
/// without keeping Eddy busy.
struct Forge: NSViewRepresentable {
    let lines: [String]
    func makeNSView(context: Context) -> ForgeView { ForgeView(lines: lines) }
    func updateNSView(_ view: ForgeView, context: Context) {}
}

final class ForgeView: NSView {
    /// What is said in one round and the icon it builds.
    private struct Round { let symbol: String, lines: [String] }
    private let rounds: [Round]
    private var round = 0, next: Task<Void, Never>?, drawn = CGSize.zero

    // One round, in seconds.
    private static let count = 10, pace = 0.72, read = 1.35, flight = 0.95, spread = 0.35, melting = 0.8
    private static let built = Double(count - 1) * pace + read + spread + flight + 0.3
    private static let solid = built + melting, tile = solid + 0.12, leave = tile + 2.1, end = leave + 0.55
    /// The icon while it is being built, and the finished tile.
    private nonisolated static let side = 136.0, finished = 124.0

    init(lines: [String]) {
        rounds = Self.plan(lines.isEmpty ? ["…"] : lines)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        setAccessibilityHidden(true)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Prompts about the same thing build its icon: those about shipping make the paper plane. Others fill the empty places.
    private static func plan(_ lines: [String]) -> [Round] {
        var themes = Dictionary(grouping: lines) { symbol(for: $0, or: "") }
        let other = themes.removeValue(forKey: "") ?? []
        guard !themes.isEmpty else { return [Round(symbol: "wand.and.sparkles", lines: other)] }
        var used = 0
        return themes.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map { symbol, mine in
            var said = Array(mine.prefix(count))
            let missing = min(count - said.count, other.count)
            for i in 0..<missing { said.insert(other[(used + i) % other.count], at: min(said.count, i * 2 + 1)) }
            used += missing
            return Round(symbol: symbol, lines: said)
        }
    }

    override func layout() {
        super.layout()
        if abs(bounds.width - drawn.width) > 1 || abs(bounds.height - drawn.height) > 1 { play() }
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); if drawn != .zero { play() } }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { next?.cancel(); drawn = .zero } else { needsLayout = true }
    }

    private func play() {
        next?.cancel()
        guard let window, bounds.width > 300 else { return }
        drawn = bounds.size
        let now = rounds[round % rounds.count], scale = window.backingScaleFactor
        guard let icon = Self.picture(of: now.symbol, scale) else { return }
        next = Task { [weak self] in
            let melt = await Task.detached(priority: .userInitiated) { Melt(icon: icon, side: Self.side, scale: scale) }.value
            guard !Task.isCancelled, let self, let root = self.layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            root.sublayers?.forEach { $0.removeFromSuperlayer() }
            self.effectiveAppearance.performAsCurrentDrawingAppearance { self.build(now, melt, icon, in: root, from: CACurrentMediaTime(), scale) }
            CATransaction.commit()
            try? await Task.sleep(for: .seconds(Self.end + 0.1))
            guard !Task.isCancelled else { return }
            self.round += 1
            self.play()
        }
    }

    /// The symbol in white, as large as fits a square.
    private static func picture(of symbol: String, _ scale: CGFloat) -> CGImage? {
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 100, weight: .semibold).applying(.preferringMonochrome())) else { return nil }
        let n = Int(side * scale), fit = Double(n) / max(image.size.width, image.size.height)
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        image.draw(in: CGRect(x: (Double(n) - size.width) / 2, y: (Double(n) - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        // Colored afterwards, so what is cut out of a symbol stays cut out.
        c.setBlendMode(.sourceIn)
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: n, height: n))
        return c.makeImage()
    }

    private func build(_ now: Round, _ melt: Melt, _ icon: CGImage, in root: CALayer, from start: Double, _ scale: CGFloat) {
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), side = Self.side, half = side / 2
        let (built, solid, tile, leave, end) = (Self.built, Self.solid, Self.tile, Self.leave, Self.end)
        let accent = NSColor(Theme.accent), light = accent.blended(withFraction: 0.24, of: .white) ?? accent, ink = NSColor(Theme.ink)

        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [accent.withAlphaComponent(0.36).cgColor, accent.withAlphaComponent(0).cgColor]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.frame = CGRect(x: middle.x - 190, y: middle.y - 190, width: 380, height: 380)
        glow.add(keys("opacity", [0.08, 0.5, 0.75, 1, 0.75, 0.08], at: [0, built, solid, tile + 0.25, leave, end], start), forKey: nil)
        root.addSublayer(glow)

        // Everything that is built sits in here, so it leaves as one.
        let work = CALayer()
        work.frame = CGRect(x: middle.x - half, y: middle.y - half, width: side, height: side)
        work.add(keys("transform.scale", [1, 1, 0.82], at: [0, leave, end], start, .easeIn), forKey: nil)
        work.add(keys("transform.translation.y", [0, 0, 70], at: [0, leave, end], start, .easeIn), forKey: nil)
        work.add(keys("opacity", [1, 1, 0], at: [0, leave, end], start, .easeIn), forKey: nil)

        // A ring runs outward as the tile lands.
        let size = Self.finished, square = CGRect(x: (side - size) / 2, y: (side - size) / 2, width: size, height: size)
        let shape = Path(roundedRect: CGRect(origin: .zero, size: square.size), cornerRadius: size * 0.26, style: .continuous).cgPath
        let ring = CAShapeLayer()
        ring.frame = square
        ring.path = shape
        ring.fillColor = nil
        ring.strokeColor = accent.cgColor
        ring.lineWidth = 3
        ring.opacity = 0
        ring.add(keys("transform.scale", [1, 2.2], at: [tile + 0.08, tile + 0.95], start, .easeOut), forKey: nil)
        ring.add(keys("opacity", [0, 0.55, 0], at: [tile + 0.07, tile + 0.08, tile + 0.95], start), forKey: nil)
        work.addSublayer(ring)

        let whole = CAGradientLayer()
        whole.frame = square
        whole.colors = [accent.cgColor, light.cgColor]
        whole.startPoint = CGPoint(x: 0.5, y: 0)
        whole.endPoint = CGPoint(x: 0.5, y: 1)
        let outline = CAShapeLayer()
        outline.path = shape
        whole.mask = outline
        whole.opacity = 0
        whole.add(keys("opacity", [0, 1], at: [tile, tile + 0.1], start), forKey: nil)
        whole.add(keys("transform.scale", [0.62, 1.1, 0.97, 1], at: [tile, tile + 0.24, tile + 0.42, tile + 0.6], start, .easeInEaseOut), forKey: nil)
        work.addSublayer(whole)

        // The melt: one shape that goes from separate squares to the solid icon.
        let liquid = CAGradientLayer(), frame = CGRect(x: -Melt.edge, y: -Melt.edge, width: side + Melt.edge * 2, height: side + Melt.edge * 2)
        liquid.frame = frame
        liquid.colors = whole.colors
        liquid.startPoint = whole.startPoint
        liquid.endPoint = whole.endPoint
        let flow = CALayer()
        flow.frame = CGRect(origin: .zero, size: frame.size)
        flow.contents = melt.frames.last
        let film = CAKeyframeAnimation(keyPath: "contents")
        film.values = melt.frames
        film.calculationMode = .discrete
        film.beginTime = start + built
        film.duration = Self.melting
        film.fillMode = .both
        film.isRemovedOnCompletion = false
        flow.add(film, forKey: nil)
        liquid.mask = flow
        liquid.opacity = 0
        liquid.add(keys("opacity", [0, 1, 1, 0], at: [built, built + 0.02, tile + 0.04, tile + 0.1], start), forKey: nil)
        // It draws itself together a little, then swells as it turns solid.
        liquid.add(keys("transform.scale", [1, 0.93, 1.06, 1, 0.9], at: [built, built + 0.4, solid - 0.05, tile, tile + 0.1], start, .easeInEaseOut), forKey: nil)
        work.addSublayer(liquid)

        let mark = CALayer()
        mark.frame = CGRect(x: 0, y: 0, width: side, height: side)
        mark.contentsScale = scale
        mark.contents = icon
        mark.opacity = 0
        mark.add(keys("opacity", [0, 1], at: [tile, tile + 0.08], start), forKey: nil)
        mark.add(keys("transform.scale", [1, 0.45, 0.54, 0.5], at: [tile, tile + 0.26, tile + 0.44, tile + 0.6], start, .easeInEaseOut), forKey: nil)
        work.addSublayer(mark)

        // The sentences, in four rows on each side, never two at once in the same spot.
        let room = bounds.width / 2 - half - 28, rows = [0.82, 0.38, 0.62, 0.18]
        var letters: [[CGPoint]] = []
        for i in 0..<Self.count {
            let line = now.lines[(i + round / rounds.count * Self.count) % now.lines.count], left = i % 2 == 0
            func set(_ size: Double) -> NSAttributedString { NSAttributedString(string: line, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: ink]) }
            // A line too long for its side is set smaller before it is cut.
            var words = set([15.0, 18, 14, 16][(i * 3 + round) % 4])
            if words.size().width > room { words = set(13) }
            let natural = words.size(), width = min(ceil(natural.width) + 2, room), text = CATextLayer()
            text.string = words
            text.truncationMode = .end
            text.contentsScale = scale
            text.bounds = CGRect(x: 0, y: 0, width: width, height: ceil(natural.height))
            let slack = max(0, room - width), inset = slack * (0.25 + 0.5 * Double((i * 7 + round * 3) % 10) / 10)
            let at = CGPoint(x: left ? inset + width / 2 : bounds.width - inset - width / 2, y: bounds.height * rows[(i / 2) % 4] + (left ? 0 : 12))
            text.position = at
            text.opacity = 0
            let t = Double(i) * Self.pace, go = t + Self.read
            text.add(keys("opacity", [0, 0.95, 0.95, 0], at: [t, t + 0.4, go, go + Self.spread], start, .easeInEaseOut), forKey: nil)
            text.add(keys("transform.translation.y", [-8, 0], at: [t, t + 0.5], start, .easeOut), forKey: nil)
            root.addSublayer(text)
            letters.append((0..<12).map { CGPoint(x: at.x + width * ((Double($0) + 0.5) / 12 - 0.5), y: at.y) })
        }
        root.addSublayer(work)

        // From the bottom up, a little uneven, as if someone were stacking them.
        let order = melt.cells.map { ($0, $0.y + .random(in: -13...13)) }.sorted { $0.1 < $1.1 }.map(\.0)
        let block = melt.step - Melt.gap
        for (n, cell) in order.enumerated() {
            let i = min(Self.count - 1, n * Self.count / order.count), from = letters[i].randomElement()!
            let to = CGPoint(x: middle.x - half + cell.x, y: middle.y - half + cell.y)
            let go = Double(i) * Self.pace + Self.read + .random(in: 0...Self.spread), land = go + Self.flight
            let piece = CALayer()
            piece.bounds = CGRect(x: 0, y: 0, width: block, height: block)
            piece.cornerRadius = Melt.round
            piece.cornerCurve = .continuous
            piece.backgroundColor = (accent.blended(withFraction: 0.24 * cell.y / side, of: .white) ?? accent).cgColor
            piece.position = to
            piece.opacity = 0
            let path = CGMutablePath()
            path.move(to: from)
            path.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2 + .random(in: -44...44)))
            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.path = path
            fly.calculationMode = .paced
            fly.timingFunction = CAMediaTimingFunction(controlPoints: 0.6, 0, 0.25, 1)
            fly.beginTime = start + go
            fly.duration = Self.flight
            fly.fillMode = .both
            fly.isRemovedOnCompletion = false
            piece.add(fly, forKey: nil)
            piece.add(keys("opacity", [0, 1, 1, 0], at: [go, go + 0.15, built + 0.02, built + 0.04], start), forKey: nil)
            piece.add(keys("transform.scale", [0.3, 0.75, 0.75, 1.3, 1], at: [go, go + 0.25, land - 0.2, land, land + 0.24], start, .easeInEaseOut), forKey: nil)
            piece.add(keys("transform.rotation.z", [.random(in: -3...3), 0], at: [go, land - 0.05], start, .easeOut), forKey: nil)
            root.addSublayer(piece)
        }
    }

    /// Values at moments in seconds, holding the first before and the last after.
    private func keys(_ path: String, _ values: [Double], at times: [Double], _ start: Double, _ timing: CAMediaTimingFunctionName = .linear) -> CAAnimation {
        let a = CAKeyframeAnimation(keyPath: path), first = times[0], length = times.last! - first
        a.values = values
        a.keyTimes = times.map { NSNumber(value: ($0 - first) / length) }
        a.timingFunctions = Array(repeating: CAMediaTimingFunction(name: timing), count: values.count - 1)
        a.beginTime = start + first
        a.duration = length
        a.fillMode = .both
        a.isRemovedOnCompletion = false
        return a
    }
}

/// Splits an icon into squares, and draws how those squares melt into it: both are blurred and mixed, and whatever is
/// dense enough counts as solid, so neighbors flow together the way drops do.
private struct Melt: @unchecked Sendable {
    static let gap = 1.8, round = 2.2, edge = 12.0
    /// Middles of the squares, from the bottom left, in points.
    private(set) var cells: [CGPoint] = []
    private(set) var step = 9.0
    private(set) var frames: [CGImage] = []

    init(icon: CGImage, side: Double, scale: CGFloat) {
        let n = Int((side + Self.edge * 2) * scale), inner = CGRect(x: Self.edge * scale, y: Self.edge * scale, width: side * scale, height: side * scale)
        guard let target = Self.alpha(n, { $0.draw(icon, in: inner) }) else { return }

        // Fine enough to read as the icon, coarse enough to see the pieces.
        for size in [8.0, 7] {
            step = size
            let across = Int(side / size), margin = (side - Double(across) * size) / 2
            cells = (0..<across * across).compactMap { i in
                let x = margin + (Double(i % across) + 0.5) * size, y = margin + (Double(i / across) + 0.5) * size
                var sum = 0
                for a in 0..<5 {
                    for b in 0..<5 {
                        let px = Int((Self.edge + x + (Double(a) - 2) * size / 5) * scale), py = n - 1 - Int((Self.edge + y + (Double(b) - 2) * size / 5) * scale)
                        sum += Int(target[py * n + px])
                    }
                }
                return sum > 25 * 255 * 45 / 100 ? CGPoint(x: x, y: y) : nil
            }
            if cells.count >= 70 { break }
        }
        let block = step - Self.gap
        guard let squares = Self.alpha(n, { c in
            c.scaleBy(x: scale, y: scale)
            for p in cells {
                c.addPath(Path(roundedRect: CGRect(x: Self.edge + p.x - block / 2, y: Self.edge + p.y - block / 2, width: block, height: block), cornerRadius: Self.round, style: .continuous).cgPath)
            }
            c.fillPath()
        }) else { return }

        let count = 40
        frames = (0..<count).compactMap { f in
            let t = Double(f) / Double(count - 1), bump = sin(t * .pi), mix = t * t * (3 - 2 * t)
            let reach = bump * 4.5 * scale
            let a = Self.blur(squares, n, reach), b = Self.blur(target, n, reach)
            // Softer at both ends, where the edges are the real ones.
            let middle = 127 - 22 * bump, soft = 14 + 100 * (1 - bump)
            var pixels = [UInt8](repeating: 0, count: n * n * 4)
            for i in 0..<n * n where a[i] | b[i] != 0 {
                let v = Double(a[i]) * (1 - mix) + Double(b[i]) * mix
                let out = UInt8(max(0, min(1, (v - middle + soft) / (soft * 2))) * 255)
                pixels[i * 4] = out; pixels[i * 4 + 1] = out; pixels[i * 4 + 2] = out; pixels[i * 4 + 3] = out
            }
            guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
            return CGImage(width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    /// How opaque a drawing is, from the top left.
    private static func alpha(_ n: Int, _ draw: (CGContext) -> Void) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: n * n)
        let done = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            draw(c)
            return true
        }
        return done ? bytes : nil
    }

    /// Three box blurs are as good as a real one, and much faster.
    private static func blur(_ from: [UInt8], _ n: Int, _ reach: Double) -> [UInt8] {
        let width = UInt32(reach) | 1
        guard width >= 3 else { return from }
        var a = from, b = from
        for _ in 0..<3 {
            a.withUnsafeMutableBytes { x in
                b.withUnsafeMutableBytes { y in
                    var source = vImage_Buffer(data: x.baseAddress, height: vImagePixelCount(n), width: vImagePixelCount(n), rowBytes: n)
                    var out = vImage_Buffer(data: y.baseAddress, height: vImagePixelCount(n), width: vImagePixelCount(n), rowBytes: n)
                    vImageBoxConvolve_Planar8(&source, &out, nil, 0, 0, width, width, 0, vImage_Flags(kvImageEdgeExtend))
                }
            }
            swap(&a, &b)
        }
        return a
    }
}

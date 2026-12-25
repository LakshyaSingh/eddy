import Accelerate
import SwiftUI

/// What you keep saying breaks into pieces, the pieces build the icon of a skill, and then they melt together into a solid
/// one. The melt is drawn in advance and the system's own animation process moves the layers, so this can run for minutes
/// without keeping Eddy busy.
struct Forge: NSViewRepresentable {
    let lines: [String]
    /// Turns true when the work is stopped, and everything falls apart.
    var broken = false
    func makeNSView(context: Context) -> ForgeView { ForgeView(lines: lines) }
    func updateNSView(_ view: ForgeView, context: Context) { if broken { view.shatter() } }
}

final class ForgeView: NSView {
    /// What is said in one round and the icon it builds.
    private struct Round { let symbol: String, lines: [String] }
    private let rounds: [Round]
    private var round = 0, next: Task<Void, Never>?, drawn = CGSize.zero
    /// What is on screen, for when it breaks.
    private var pieces: [CALayer] = [], texts: [CATextLayer] = [], work = CALayer(), mark: CGImage?, began = 0.0, broken = false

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
        guard !broken else { return }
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
        (pieces, texts, mark, began) = ([], [], icon, start)
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), side = Self.side, half = side / 2
        let (built, solid, tile, leave, end) = (Self.built, Self.solid, Self.tile, Self.leave, Self.end)
        let accent = NSColor(Theme.accent), light = accent.blended(withFraction: 0.24, of: .white) ?? accent, ink = NSColor(cgColor: NSColor(Theme.ink).cgColor) ?? .labelColor

        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [accent.withAlphaComponent(0.36).cgColor, accent.withAlphaComponent(0).cgColor]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.frame = CGRect(x: middle.x - 190, y: middle.y - 190, width: 380, height: 380)
        glow.add(keys("opacity", [0.08, 0.5, 0.75, 1, 0.75, 0.08], at: [0, built, solid, tile + 0.25, leave, end], start), forKey: nil)
        root.addSublayer(glow)

        // Everything that is built sits in here, so it leaves as one.
        work = CALayer()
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
            texts.append(text)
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
            pieces.append(piece)
        }
    }

    // MARK: Falling apart

    /// From Stop until the last piece is gone, in seconds.
    static let fall = 1.4
    /// Everything draws together for this long before it breaks.
    private static let squeeze = 0.15

    /// Breaks whatever is on screen, just as it is at that moment: pieces in the air, a half-built icon or a finished one.
    /// The break runs outward from the middle, and the pieces are thrown up, tumble and fall as dust.
    func shatter() {
        guard !broken, let root = layer else { return }
        broken = true
        next?.cancel()
        let now = CACurrentMediaTime(), t = now - began, scale = window?.backingScaleFactor ?? 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // The pieces fall through the whole card, behind the words.
        root.masksToBounds = false

        var bits: [CALayer] = []
        if t < Self.tile {
            for piece in pieces {
                // A new layer each time: one that is taken out and put back at once can lose its new motion.
                let bit = CALayer()
                bit.bounds = piece.bounds
                bit.cornerRadius = piece.cornerRadius
                bit.cornerCurve = piece.cornerCurve
                bit.backgroundColor = piece.backgroundColor
                bit.position = piece.position
                if t < Self.built {
                    guard let p = piece.presentation(), p.opacity > 0.05 else { continue }
                    bit.position = p.position
                    bit.transform = p.transform
                }
                bits.append(bit)
            }
        } else {
            bits = tiles(scale)
        }
        let letters = texts.flatMap { self.letters(of: $0, scale) }
        root.sublayers?.forEach { $0.removeFromSuperlayer() }

        // A little below the middle, so most of it goes up first.
        let hit = CGPoint(x: bounds.midX, y: bounds.midY - 24)
        // As strong as there is something to break.
        let force = min(1, Double(bits.count) / 50)
        if force > 0.2 { effectiveAppearance.performAsCurrentDrawingAppearance { blast(at: hit, in: root, force, now) } }
        for l in letters { root.addSublayer(l); toss(l, from: hit, power: 0.4, now) }
        for b in bits { root.addSublayer(b); toss(b, from: hit, power: 1, now) }
    }

    /// The finished tile, cut into squares.
    private func tiles(_ scale: CGFloat) -> [CALayer] {
        guard let p = work.presentation(), p.opacity > 0.05, let mark else { return [] }
        let size = Self.finished, across = 14, n = Int(size * scale), step = size / Double(across)
        guard let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        c.scaleBy(x: scale, y: scale)
        c.addPath(Path(roundedRect: CGRect(x: 0, y: 0, width: size, height: size), cornerRadius: size * 0.26, style: .continuous).cgPath)
        c.clip()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor(Theme.accent), light = accent.blended(withFraction: 0.24, of: .white) ?? accent
            guard let shade = CGGradient(colorsSpace: nil, colors: [accent.cgColor, light.cgColor] as CFArray, locations: nil) else { return }
            c.drawLinearGradient(shade, start: .zero, end: CGPoint(x: 0, y: size), options: [])
        }
        c.draw(mark, in: CGRect(x: (size - Self.side / 2) / 2, y: (size - Self.side / 2) / 2, width: Self.side / 2, height: Self.side / 2))
        guard let whole = c.makeImage() else { return [] }
        let zoom = p.transform.m11, middle = CGPoint(x: p.position.x + p.transform.m41, y: p.position.y + p.transform.m42)
        return (0..<across * across).compactMap { i in
            let x = Double(i % across), y = Double(i / across), px = step * scale
            guard let part = whole.cropping(to: CGRect(x: x * px, y: Double(n) - (y + 1) * px, width: px, height: px)) else { return nil }
            let l = CALayer()
            l.contents = part
            l.bounds = CGRect(x: 0, y: 0, width: step, height: step)
            l.cornerRadius = 2
            l.masksToBounds = true
            l.position = CGPoint(x: middle.x + ((x + 0.5) * step - size / 2) * zoom, y: middle.y + ((y + 0.5) * step - size / 2) * zoom)
            l.transform = CATransform3DMakeScale(zoom, zoom, 1)
            return l
        }
    }

    /// A sentence that can be read right now, as single letters in the same places.
    private func letters(of text: CATextLayer, _ scale: CGFloat) -> [CALayer] {
        guard let p = text.presentation(), p.opacity > 0.05, let words = text.string as? NSAttributedString else { return [] }
        let line = CTLineCreateWithAttributedString(words), plain = words.string as NSString
        let left = p.position.x - text.bounds.width / 2, y = p.position.y + p.transform.m42
        var out: [CALayer] = [], i = 0
        while i < plain.length {
            let range = plain.rangeOfComposedCharacterSequence(at: i)
            i = NSMaxRange(range)
            let x = CTLineGetOffsetForStringIndex(line, range.location, nil), end = CTLineGetOffsetForStringIndex(line, i, nil)
            guard end <= text.bounds.width else { break }
            guard plain.substring(with: range) != " " else { continue }
            let l = CATextLayer()
            l.string = words.attributedSubstring(from: range)
            l.contentsScale = scale
            // Room on both sides, so no letter loses its edges while it turns.
            l.alignmentMode = .center
            l.bounds = CGRect(x: 0, y: 0, width: end - x + 6, height: text.bounds.height)
            l.position = CGPoint(x: left + (x + end) / 2, y: y)
            l.opacity = p.opacity
            out.append(l)
        }
        return out
    }

    /// The flash and the ring that go out from the break.
    private func blast(at hit: CGPoint, in root: CALayer, _ force: Double, _ now: Double) {
        let accent = NSColor(Theme.accent), go = Self.squeeze
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.colors = [accent.withAlphaComponent(0.4).cgColor, accent.withAlphaComponent(0).cgColor]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 1)
        glow.frame = CGRect(x: hit.x - 190, y: hit.y - 190, width: 380, height: 380)
        glow.opacity = 0
        glow.add(keys("opacity", [0.5 * force, force, 0], at: [0, go, go + 0.5], now, .easeOut), forKey: nil)
        glow.add(keys("transform.scale", [0.8, 0.7, 1.25], at: [0, go, go + 0.5], now, .easeOut), forKey: nil)
        root.addSublayer(glow)
        let ring = CAShapeLayer()
        ring.frame = CGRect(x: hit.x - 60, y: hit.y - 60, width: 120, height: 120)
        ring.path = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: 120, height: 120), transform: nil)
        ring.fillColor = nil
        ring.strokeColor = accent.cgColor
        ring.lineWidth = 2
        ring.opacity = 0
        ring.add(keys("transform.scale", [0.4, 1.4 + 1.5 * force], at: [go, go + 0.6], now, .easeOut), forKey: nil)
        ring.add(keys("opacity", [0, 0.5 * force, 0], at: [go - 0.01, go, go + 0.6], now), forKey: nil)
        root.addSublayer(ring)
    }

    /// Throws one piece away from the break: pulled in first, then out with a push, some drag and its own weight.
    private func toss(_ l: CALayer, from hit: CGPoint, power: Double, _ now: Double) {
        let at = l.position, dx = at.x - hit.x, dy = at.y - hit.y, far = max(1, hypot(dx, dy))
        // The break reaches what is farther away later.
        let go = Self.squeeze + min(0.24, far / 1900), steps = 24, long = Self.fall - go
        let push = power * (150 + 520 * exp(-far / 240)) * .random(in: 0.65...1.3), aim = atan2(dy, dx) + .random(in: -0.35...0.35)
        let vx = cos(aim) * push, vy = sin(aim) * push + power * .random(in: 90...310), drag = 1.2, weight = 1600.0
        let pull = min(9, far * 0.09), start = CGPoint(x: at.x - dx / far * pull, y: at.y - dy / far * pull)
        var places = [at, start, start], times = [0, Self.squeeze * 0.8, go]
        for i in 1...steps {
            let s = long * Double(i) / Double(steps), slow = (1 - exp(-drag * s)) / drag
            places.append(CGPoint(x: start.x + vx * slow, y: start.y + (vy + weight / drag) * slow - weight * s / drag))
            times.append(go + s)
        }
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = places.map { NSValue(point: $0) }
        move.keyTimes = times.map { NSNumber(value: $0 / Self.fall) }
        move.beginTime = now
        move.duration = Self.fall
        move.fillMode = .both
        move.isRemovedOnCompletion = false
        l.add(move, forKey: nil)

        let size = l.value(forKeyPath: "transform.scale") as? Double ?? 1, turned = l.value(forKeyPath: "transform.rotation.z") as? Double ?? 0, end = Self.fall
        let spin = Double.random(in: 2.5...7) * (vx < 0 ? 1 : -1) * (power < 1 ? 0.45 : 1)
        l.add(keys("transform.rotation.z", [turned, turned + spin], at: [go, end], now), forKey: nil)
        // Turning over as well makes it look like a flake and not a sticker.
        l.add(keys("transform.rotation.x", [0, .random(in: 3...8)], at: [go, end], now), forKey: nil)
        l.add(keys("transform.scale", [size, size, size * 0.4], at: [0, go + long * 0.25, end], now), forKey: nil)
        l.add(keys("opacity", [Double(l.opacity), Double(l.opacity), 0], at: [0, go + long * .random(in: 0.35...0.6), end - .random(in: 0...0.15)], now), forKey: nil)
        l.opacity = 0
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
            let t = Double(f) / Double(count - 1), bump = sin(t * .pi)
            // The icon takes over early, so the steps of the squares do not linger as a wavy edge.
            let q = min(1, t * 1.7), mix = q * q * (3 - 2 * q)
            let reach = bump * 5.5 * scale
            let a = Self.blur(squares, n, reach), b = Self.blur(target, n, reach)
            // The more it is blurred, the harder the cut, so the edge stays about a pixel wide throughout.
            let middle = 127 - 22 * bump, soft = min(127, 130 / max(reach, 0.01))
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

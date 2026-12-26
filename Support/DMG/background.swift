// Draws the picture behind the icons in the disk image window. Run it from the folder of the repository:
//   swift Support/DMG/background.swift && tiffutil -cathidpicheck /tmp/eddy-1.png /tmp/eddy-2.png -out Support/DMG/background.tiff
// A current runs from Eddy on the left into a whirl around Applications on the right. The icons sit at (190, 232) and
// (530, 232) in Finder's points; Finder remembers that in DS_Store.
import AppKit

let size = CGSize(width: 720, height: 480), eddy = CGPoint(x: 190, y: 232), folder = CGPoint(x: 530, y: 232)

struct Dice {
    var state: UInt64
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}

/// Which way the water runs at a point: out of Eddy, and round and round into the folder.
func current(_ p: CGPoint) -> CGVector {
    let a = CGVector(dx: p.x - eddy.x, dy: p.y - eddy.y), b = CGVector(dx: p.x - folder.x, dy: p.y - folder.y)
    let ra = max(20, hypot(a.dx, a.dy)), rb = max(20, hypot(b.dx, b.dy))
    let out = 1 / (ra * ra), pull = 1 / (rb * rb), turn = 2.7 / (rb * rb)
    let v = CGVector(dx: a.dx * out - b.dx * pull - b.dy * turn, dy: a.dy * out - b.dy * pull + b.dx * turn)
    let long = max(1e-9, hypot(v.dx, v.dy))
    return CGVector(dx: v.dx / long, dy: v.dy / long)
}

func draw(_ scale: CGFloat) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: 0, y: size.height)
    c.scaleBy(x: 1, y: -1)
    func color(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, a])! }
    func glow(_ at: CGPoint, _ reach: Double, _ inner: CGColor, _ outer: CGColor) {
        c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [inner, outer] as CFArray, locations: nil)!, startCenter: at, startRadius: 0, endCenter: at, endRadius: reach, options: [])
    }
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0.02, 0.05, 0.15), color(0.03, 0.12, 0.34), color(0.02, 0.06, 0.18)] as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
    glow(folder, 330, color(0.12, 0.42, 1, 0.75), color(0.12, 0.42, 1, 0))
    glow(eddy, 190, color(0.16, 0.45, 1, 0.5), color(0.16, 0.45, 1, 0))

    // Threads of light, carried by the current.
    var dice = Dice(state: 11)
    c.setBlendMode(.plusLighter)
    c.setLineJoin(.round)
    for i in 0..<1700 {
        let a = dice.next() * 2 * .pi, far = i % 3 == 0
        var p = far ? CGPoint(x: dice.next() * size.width, y: dice.next() * size.height) : CGPoint(x: eddy.x + cos(a) * 58, y: eddy.y + sin(a) * 58)
        let light = 0.03 + 0.34 * pow(dice.next(), 4), wide = 0.35 + 1.1 * pow(dice.next(), 2), skip = far ? 0 : Int(pow(dice.next(), 1.6) * 240), long = 90 + Int(dice.next() * 330)
        let steps = 8
        for k in 0..<(skip + long) / steps {
            // A stretch at a time, so its light and width can change along the way.
            var line = [p]
            for _ in 0..<steps { let v = current(line.last!); line.append(CGPoint(x: line.last!.x + v.dx * 1.6, y: line.last!.y + v.dy * 1.6)) }
            let next = line.last!
            guard hypot(next.x - folder.x, next.y - folder.y) > 60 else { break }
            if k * steps >= skip {
                let part = Double(k * steps - skip) / Double(long), near = max(exp(-hypot(p.x - folder.x, p.y - folder.y) / 150), 0.8 * exp(-hypot(p.x - eddy.x, p.y - eddy.y) / 110))
                c.setStrokeColor(color(0.36 + 0.5 * near, 0.66 + 0.28 * near, 1, light * (far ? sin(.pi * part) : min(1, part * 9) * (1 - part)) * 1.6 * (0.75 + 1.1 * near)))
                c.setLineWidth(wide * (0.4 + 0.9 * part))
                c.addLines(between: line); c.strokePath()
            }
            p = next
        }
    }
    // Spray caught in the light.
    for _ in 0..<150 {
        let a = dice.next() * 2 * .pi, r = 66 + 190 * pow(dice.next(), 1.7), s = 0.4 + 1.3 * pow(dice.next(), 3)
        let at = CGPoint(x: folder.x + cos(a) * r, y: folder.y + sin(a) * r)
        // None behind the words.
        if at.y < 110, at.x < 500 { continue }
        if at.y > 398, at.y < 432 { continue }
        c.setFillColor(color(0.85, 0.96, 1, 0.25 + 0.6 * dice.next()))
        c.fillEllipse(in: CGRect(x: at.x - s, y: at.y - s, width: 2 * s, height: 2 * s))
    }
    c.setBlendMode(.normal)
    c.saveGState()
    c.translateBy(x: 0, y: 66)
    c.scaleBy(x: 1, y: 0.34)
    glow(CGPoint(x: 360, y: 0), 210, color(0.02, 0.07, 0.22, 0.85), color(0.02, 0.07, 0.22, 0))
    c.restoreGState()
    // Calm, dark water in the eye of the whirl, so the folder stands out.
    glow(folder, 78, color(0.03, 0.14, 0.42, 0.75), color(0.03, 0.14, 0.42, 0))

    // Finder writes the names in black on a picture, so they get something light to stand on.
    for (x, w) in [(eddy.x, 62.0), (folder.x, 108.0)] {
        let pill = CGPath(roundedRect: CGRect(x: x - w / 2, y: eddy.y + 71, width: w, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -3 * scale), blur: 10 * scale, color: color(0, 0.04, 0.2, 0.5))
        c.addPath(pill); c.setFillColor(color(0.84, 0.93, 1)); c.fillPath()
        c.restoreGState()
    }

    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true)
    func text(_ s: String, _ y: Double, _ points: Double, _ weight: NSFont.Weight, _ alpha: Double, _ track: Double = 0) {
        let t = NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: points, weight: weight), .foregroundColor: NSColor(white: 1, alpha: alpha), .kern: track])
        t.draw(at: CGPoint(x: (size.width - t.size().width) / 2, y: y))
    }
    text("Drop Eddy in.", 34, 34, .bold, 1, -0.9)
    text("Drag it onto the Applications folder.", 78, 14, .regular, 0.75)
    text("If macOS stops the first launch, choose Open Anyway in System Settings › Privacy & Security.", 408, 11.5, .regular, 0.62)
    return c.makeImage()!
}

for scale in [1, 2] {
    try NSBitmapImageRep(cgImage: draw(CGFloat(scale))).representation(using: .png, properties: [:])!.write(to: URL(filePath: "/tmp/eddy-\(scale).png"))
}

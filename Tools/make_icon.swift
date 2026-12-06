// Generates Resources/AppIcon.icns. Usage: swift Tools/make_icon.swift
import AppKit

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}
func lerp(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
    a.blended(withFraction: t, of: b) ?? a
}

func draw(size S: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: S, pixelsHigh: S, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    let k = CGFloat(S) / 1024
    cg.scaleBy(x: k, y: k)

    // Body (squircle) with drop shadow
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let path = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    color(0x10131F).setFill()
    path.fill()
    cg.restoreGState()

    cg.saveGState()
    path.addClip()
    NSGradient(colors: [color(0x2E3354), color(0x0C0E1A)])!.draw(in: body, angle: -90)
    // soft glow behind gauge
    NSGradient(colors: [color(0x5B6CFF, 0.30), color(0x5B6CFF, 0)])!
        .draw(fromCenter: NSPoint(x: 512, y: 540), radius: 0, toCenter: NSPoint(x: 512, y: 540), radius: 420, options: [])
    cg.restoreGState()

    // Top highlight edge
    cg.saveGState()
    path.addClip()
    color(0xFFFFFF, 0.14).setStroke()
    let edge = NSBezierPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), xRadius: 183, yRadius: 183)
    edge.lineWidth = 3
    edge.stroke()
    cg.restoreGState()

    // Gauge
    let c = NSPoint(x: 512, y: 512), r: CGFloat = 270, lw: CGFloat = 58
    func arc(_ from: CGFloat, _ to: CGFloat, _ col: NSColor, round: Bool = false) {
        let p = NSBezierPath()
        p.appendArc(withCenter: c, radius: r, startAngle: from, endAngle: to, clockwise: true)
        p.lineWidth = lw
        p.lineCapStyle = round ? .round : .butt
        col.setStroke()
        p.stroke()
    }
    func cap(_ ang: CGFloat, _ col: NSColor) {
        let a = ang * .pi / 180
        let p = NSPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
        col.setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - lw / 2, y: p.y - lw / 2, width: lw, height: lw)).fill()
    }
    let start: CGFloat = 225, sweep: CGFloat = 270, progress: CGFloat = 0.72
    let track = color(0xFFFFFF, 0.10)
    arc(start, start - sweep, track, round: true)

    let c1 = color(0x2DD4FF), c2 = color(0x6C7BFF), c3 = color(0xB35CFF)
    func gcol(_ t: CGFloat) -> NSColor { t < 0.5 ? lerp(c1, c2, t * 2) : lerp(c2, c3, (t - 0.5) * 2) }
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 40, color: c2.withAlphaComponent(0.55).cgColor)
    let n = 120
    for i in 0..<n {
        let t0 = CGFloat(i) / CGFloat(n), t1 = CGFloat(i + 1) / CGFloat(n)
        arc(start - sweep * progress * t0, start - sweep * progress * t1 - 0.4, gcol((t0 + t1) / 2))
    }
    cap(start, c1)
    cap(start - sweep * progress, c3)
    cg.restoreGState()

    // Sparkline
    let pts: [(CGFloat, CGFloat)] = [(0, 0.30), (0.14, 0.48), (0.28, 0.28), (0.44, 0.74), (0.60, 0.42), (0.76, 0.60), (1, 0.88)]
    let x0: CGFloat = 512 - 165, w: CGFloat = 330, y0: CGFloat = 430, h: CGFloat = 190
    let line = NSBezierPath()
    for (i, p) in pts.enumerated() {
        let pt = NSPoint(x: x0 + w * p.0, y: y0 + h * p.1)
        i == 0 ? line.move(to: pt) : line.line(to: pt)
    }
    line.lineWidth = 24
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 36, color: c1.withAlphaComponent(0.8).cgColor)
    color(0xFFFFFF).setStroke()
    line.stroke()
    cg.restoreGState()
    let last = NSPoint(x: x0 + w, y: y0 + h * 0.88)
    c1.setFill()
    NSBezierPath(ovalIn: NSRect(x: last.x - 22, y: last.y - 22, width: 44, height: 44)).fill()
    color(0xFFFFFF).setFill()
    NSBezierPath(ovalIn: NSRect(x: last.x - 11, y: last.y - 11, width: 22, height: 22)).fill()

    NSGraphicsContext.current = nil
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = root.appendingPathComponent("Resources/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try draw(size: px).write(to: iconset.appendingPathComponent("icon_\(name).png"))
}
try draw(size: 1024).write(to: root.appendingPathComponent("Resources/icon_preview.png"))
print("iconset written")

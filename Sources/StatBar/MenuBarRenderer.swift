import AppKit

enum MenuBarRenderer {
    static func image(symbol: String?, lines: [String], graph: [Double]? = nil,
                      graphMax: Double = 100, color: NSColor = .systemBlue) -> NSImage {
        let font = lines.count > 1
            ? NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
            : NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let measureAttrs: [NSAttributedString.Key: Any] = [.font: font]
        let textW = lines.map { ($0 as NSString).size(withAttributes: measureAttrs).width }.max() ?? 0
        let symbolW: CGFloat = symbol == nil ? 0 : 17
        let graphW: CGFloat = graph == nil ? 0 : 32
        let gap: CGFloat = 4
        var w: CGFloat = 4 + textW
        if symbol != nil { w += symbolW }
        if graph != nil { w += graphW + gap }
        let height: CGFloat = 22
        let pad: CGFloat = 2

        let img = NSImage(size: NSSize(width: ceil(w), height: height), flipped: false) { _ in
            var x: CGFloat = pad
            if let symbol, let base = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let cfg = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
                    .applying(.init(paletteColors: [.labelColor]))
                if let s = base.withSymbolConfiguration(cfg) {
                    let sz = s.size
                    s.draw(in: NSRect(x: x, y: (height - sz.height) / 2, width: sz.width, height: sz.height))
                }
                x += symbolW
            }
            if let graph {
                let r = NSRect(x: x, y: 3, width: graphW, height: height - 6)
                NSColor.labelColor.withAlphaComponent(0.35).setStroke()
                let border = NSBezierPath(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
                border.lineWidth = 1
                border.stroke()
                let inner = r.insetBy(dx: 1, dy: 1)
                let n = Int(inner.width)
                let samples = Array(graph.suffix(n))
                color.setFill()
                for (i, v) in samples.enumerated() {
                    let frac = min(1, max(0, v / max(graphMax, 0.0001)))
                    let h = max(frac * inner.height, v > 0 ? 1 : 0)
                    let bx = inner.maxX - CGFloat(samples.count - i)
                    NSRect(x: bx, y: inner.minY, width: 1, height: h).fill()
                }
                x += graphW + gap
            }
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            if lines.count == 1 {
                let s = lines[0] as NSString
                let sz = s.size(withAttributes: attrs)
                s.draw(at: NSPoint(x: x, y: (height - sz.height) / 2), withAttributes: attrs)
            } else {
                let lh = font.boundingRectForFont.height - 1
                let total = lh * CGFloat(lines.count)
                var y = (height + total) / 2 - lh
                for l in lines {
                    (l as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
                    y -= lh
                }
            }
            return true
        }
        img.isTemplate = false
        return img
    }
}

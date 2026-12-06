import AppKit

enum MenuBarRenderer {
    static func image(symbol: String?, lines: [String], graph: [Double]? = nil,
                      graphMax: Double = 100, color: NSColor = .systemBlue) -> NSImage {
        let font = lines.count > 1
            ? NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
            : NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let measureAttrs: [NSAttributedString.Key: Any] = [.font: font]
        let textW = lines.map { ($0 as NSString).size(withAttributes: measureAttrs).width }.max() ?? 0
        let symbolW: CGFloat = symbol == nil ? 0 : 15
        let graphW: CGFloat = graph == nil ? 0 : 32
        let gap: CGFloat = 4
        var w: CGFloat = 3 + textW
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

    struct Column {
        var label: String
        var value: String
        var fraction: Double
        var color: NSColor
    }

    /// Compact multi-column item: small label on top, value below, thin usage bar underneath.
    static func columns(_ cols: [Column]) -> NSImage {
        let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
        let widths = cols.map { c in
            max((c.label as NSString).size(withAttributes: [.font: labelFont]).width,
                (c.value as NSString).size(withAttributes: [.font: valueFont]).width)
        }
        let gap: CGFloat = 7
        let total = widths.reduce(0, +) + gap * CGFloat(max(0, cols.count - 1)) + 4
        let height: CGFloat = 22
        let img = NSImage(size: NSSize(width: ceil(total), height: height), flipped: false) { _ in
            var x: CGFloat = 2
            for (i, c) in cols.enumerated() {
                let w = widths[i]
                let la: [NSAttributedString.Key: Any] = [.font: labelFont,
                    .foregroundColor: NSColor.labelColor.withAlphaComponent(0.65)]
                let va: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: NSColor.labelColor]
                let ls = (c.label as NSString).size(withAttributes: la)
                let vs = (c.value as NSString).size(withAttributes: va)
                (c.label as NSString).draw(at: NSPoint(x: x + (w - ls.width) / 2, y: 14.5), withAttributes: la)
                (c.value as NSString).draw(at: NSPoint(x: x + (w - vs.width) / 2, y: 3.3), withAttributes: va)
                let track = NSRect(x: x, y: 1, width: w, height: 2)
                NSColor.labelColor.withAlphaComponent(0.2).setFill()
                NSBezierPath(roundedRect: track, xRadius: 1, yRadius: 1).fill()
                c.color.setFill()
                let f = min(1, max(0, c.fraction))
                if f > 0 { NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: max(2, w * f), height: 2), xRadius: 1, yRadius: 1).fill() }
                x += w + gap
            }
            return true
        }
        img.isTemplate = false
        return img
    }
}

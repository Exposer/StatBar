import AppKit

enum MenuBarRenderer {
    private static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
    private static let largeFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    private static let labelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
    private static let symbolConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        .applying(.init(paletteColors: [.labelColor]))
    private static let height: CGFloat = 22
    private static let pad: CGFloat = 3
    private static let gap: CGFloat = 4
    private static let columnGap: CGFloat = 7
    private static let graphWidth: CGFloat = 32

    static func image(symbol: String?, lines: [String], graph: [Double]? = nil,
                      graphMax: Double = 100, color: NSColor = .systemBlue,
                      reservedText: String? = nil) -> NSImage {
        let font = lines.count > 1 ? smallFont : largeFont
        let measure: [NSAttributedString.Key: Any] = [.font: font]
        let measuredTextW = lines.map { ($0 as NSString).size(withAttributes: measure).width }.max() ?? 0
        let reservedTextW = reservedText.map { ($0 as NSString).size(withAttributes: measure).width } ?? 0
        let textW = max(measuredTextW, reservedTextW)
        let icon = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(symbolConfig)
        let iconW = icon.map { $0.size.width + gap } ?? 0
        let graphW = graph == nil ? 0 : graphWidth + gap
        let width = ceil(pad + iconW + graphW + textW + pad)

        let img = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            var x = pad
            if let icon {
                let sz = icon.size
                icon.draw(in: NSRect(x: x, y: (height - sz.height) / 2, width: sz.width, height: sz.height))
                x += sz.width + gap
            }
            if let graph {
                draw(graph, in: NSRect(x: x, y: 3, width: graphWidth, height: height - 6),
                     graphMax: graphMax, color: color)
                x += graphWidth + gap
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
        img.accessibilityDescription = lines.joined(separator: " ")
        img.isTemplate = false
        return img
    }

    /// One 1 px bar per sample, newest on the right, inside a thin border.
    private static func draw(_ graph: [Double], in rect: NSRect, graphMax: Double, color: NSColor) {
        NSColor.labelColor.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
        border.lineWidth = 1
        border.stroke()
        let inner = rect.insetBy(dx: 1, dy: 1)
        let samples = Array(graph.suffix(max(1, Int(inner.width))))
        color.setFill()
        for (i, v) in samples.enumerated() {
            let raw = graphMax > 0 ? v / graphMax : 0
            let frac = raw.isFinite ? min(1, max(0, raw)) : 0
            let h = max(frac * inner.height, v > 0 ? 1 : 0)
            NSRect(x: inner.maxX - CGFloat(samples.count - i), y: inner.minY, width: 1, height: h).fill()
        }
    }

    struct Column {
        var label: String
        var value: String
        var fraction: Double
        var color: NSColor
    }

    private static let percentWidth = ("100%" as NSString).size(withAttributes: [.font: valueFont]).width

    /// Compact multi-column item: small label on top, value below, thin usage bar underneath.
    static func columns(_ cols: [Column]) -> NSImage {
        let widths = cols.map { c in
            max((c.label as NSString).size(withAttributes: [.font: labelFont]).width,
                max((c.value as NSString).size(withAttributes: [.font: valueFont]).width, percentWidth))
        }
        let total = widths.reduce(0, +) + columnGap * CGFloat(max(0, cols.count - 1)) + pad * 2
        let img = NSImage(size: NSSize(width: ceil(total), height: height), flipped: false) { _ in
            let la: [NSAttributedString.Key: Any] = [.font: labelFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.65)]
            let va: [NSAttributedString.Key: Any] = [.font: valueFont, .foregroundColor: NSColor.labelColor]
            var x = pad
            for (i, c) in cols.enumerated() {
                let w = widths[i]
                let ls = (c.label as NSString).size(withAttributes: la)
                let vs = (c.value as NSString).size(withAttributes: va)
                (c.label as NSString).draw(at: NSPoint(x: x + (w - ls.width) / 2, y: 14.5), withAttributes: la)
                (c.value as NSString).draw(at: NSPoint(x: x + (w - vs.width) / 2, y: 3.3), withAttributes: va)
                let track = NSRect(x: x, y: 1, width: w, height: 2)
                NSColor.labelColor.withAlphaComponent(0.2).setFill()
                NSBezierPath(roundedRect: track, xRadius: 1, yRadius: 1).fill()
                c.color.setFill()
                let f = c.fraction.isFinite ? min(1, max(0, c.fraction)) : 0
                if f > 0 {
                    NSBezierPath(roundedRect: NSRect(x: x, y: 1, width: max(2, w * f), height: 2),
                                 xRadius: 1, yRadius: 1).fill()
                }
                x += w + columnGap
            }
            return true
        }
        img.accessibilityDescription = cols.map { "\($0.label) \($0.value)" }.joined(separator: ", ")
        img.isTemplate = false
        return img
    }
}

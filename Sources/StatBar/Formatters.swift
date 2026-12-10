import Foundation

enum Fmt {
    static func bytes(_ b: UInt64) -> String {
        // ByteCountFormatter renders 0 as "Zero KB"; every other reading is unit-prefixed.
        b == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .memory)
    }
    static func fileBytes(_ b: UInt64) -> String {
        b == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .file)
    }
    /// Picks the unit after rounding, so 999 960 B/s reads "1.0M" rather than a wider "1000.0K".
    private static func scaled(_ bps: Double) -> (value: Double, unit: Int) {
        var x = bps.isFinite ? max(0, bps) : 0, i = 0
        while i < 3, (i == 0 ? x.rounded() : (x * 10).rounded() / 10) >= 1000 { x /= 1000; i += 1 }
        return (x, i)
    }
    static func rate(_ bps: Double) -> String {
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        let (x, i) = scaled(bps)
        return i == 0 ? String(format: "%.0f %@", x, units[i]) : String(format: "%.1f %@", x, units[i])
    }
    /// Short form for the menu bar, e.g. "11.2K", "1.4M".
    static func compactRate(_ bps: Double) -> String {
        let units = ["B", "K", "M", "G"]
        let (x, i) = scaled(bps)
        return i == 0 ? String(format: "%.0fB", x) : String(format: "%.1f%@", x, units[i])
    }
    static func temp(_ c: Double) -> String {
        Prefs.fahrenheit ? String(format: "%.0f°F", c * 9 / 5 + 32) : String(format: "%.0f°C", c)
    }
    static func minutes(_ m: Int) -> String {
        let m = max(0, m)
        return "\(m / 60):" + String(format: "%02d", m % 60)
    }
}

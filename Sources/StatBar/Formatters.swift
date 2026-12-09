import Foundation

enum Fmt {
    static func bytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .memory)
    }
    static func fileBytes(_ b: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: b), countStyle: .file)
    }
    static func rate(_ bps: Double) -> String {
        let v = bps.isFinite ? max(0, bps) : 0
        let units = ["B/s", "KB/s", "MB/s", "GB/s"]
        var x = v, i = 0
        while x >= 1000, i < units.count - 1 { x /= 1000; i += 1 }
        return i == 0 ? String(format: "%.0f %@", x, units[i]) : String(format: "%.1f %@", x, units[i])
    }
    /// Short form for the menu bar, e.g. "11.2K", "1.4M".
    static func compactRate(_ bps: Double) -> String {
        let v = bps.isFinite ? max(0, bps) : 0
        if v >= 1e9 { return String(format: "%.1fG", v / 1e9) }
        if v >= 1e6 { return String(format: "%.1fM", v / 1e6) }
        if v >= 1e3 { return String(format: "%.1fK", v / 1e3) }
        return String(format: "%.0fB", v)
    }
    static func temp(_ c: Double) -> String {
        Prefs.fahrenheit ? String(format: "%.0f°F", c * 9 / 5 + 32) : String(format: "%.0f°C", c)
    }
    static func minutes(_ m: Int) -> String {
        let m = max(0, m)
        return "\(m / 60):" + String(format: "%02d", m % 60)
    }
}

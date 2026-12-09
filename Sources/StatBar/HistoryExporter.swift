import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
enum HistoryExporter {
    private struct Row {
        var time: Date
        var metric: String
        var value: Double
        var unit: String
    }

    static func export(_ monitor: Monitor) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        let nameFormatter = DateFormatter()
        nameFormatter.locale = Locale(identifier: "en_US_POSIX")
        nameFormatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "StatBar-History-\(nameFormatter.string(from: Date())).csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try csv(for: monitor).write(to: url, atomically: true, encoding: .utf8)
            } catch {
                let alert = NSAlert()
                alert.messageText = L10n.text("无法导出历史数据", "Failed to Export History")
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }

    private static func csv(for monitor: Monitor) -> String {
        var rows: [Row] = []
        func add(_ history: [HistorySample], _ metric: String, _ unit: String) {
            rows.append(contentsOf: history.filter { $0.value.isFinite }.map {
                Row(time: $0.time, metric: metric, value: $0.value, unit: unit)
            })
        }

        add(monitor.cpuHistory, "cpu.total", "percent")
        for (index, history) in monitor.cpuCoreHistory.enumerated() {
            add(history, "cpu.core_\(index + 1)", "percent")
        }
        add(monitor.gpuHistory, "gpu.utilization", "percent")
        add(monitor.memHistory, "memory.used", "percent")
        add(monitor.memoryPressureHistory, "memory.pressure", "level")
        add(monitor.diskReadHistory, "disk.read", "bytes_per_second")
        add(monitor.diskWriteHistory, "disk.write", "bytes_per_second")
        add(monitor.downHistory, "network.download", "bytes_per_second")
        add(monitor.upHistory, "network.upload", "bytes_per_second")
        add(monitor.batteryHistory, "battery.charge", "percent")
        for id in monitor.fanHistory.keys.sorted() {
            add(monitor.fanHistory[id] ?? [], "fan.\(id + 1)", "rpm")
        }

        rows.sort {
            if $0.time == $1.time { return $0.metric < $1.metric }
            return $0.time < $1.time
        }
        let formatter = ISO8601DateFormatter()
        let lines = ["timestamp,metric,value,unit"] + rows.map { row in
            [formatter.string(from: row.time), row.metric, String(row.value), row.unit]
                .map(escaped).joined(separator: ",")
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func escaped(_ field: String) -> String {
        "\"\(field.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

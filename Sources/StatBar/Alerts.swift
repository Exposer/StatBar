import Foundation
import UserNotifications

@MainActor
final class AlertManager {
    static let shared = AlertManager()

    private let center = UNUserNotificationCenter.current()
    private var cpuHighSince: Date?
    private var lastCPUEvaluation: Date?
    private var cpuAlertSent = false
    private var lowBatteryAlertSent = false
    private var highTemperatureAlertSent = false
    private var highThermalStateAlertSent = false
    private var previousMemoryPressure = 1

    func requestAuthorization() {
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func evaluate(cpuPercent: Double, memoryPressure: Int, battery: BatteryStats,
                  cpuTemperature: Double?, thermalState: ProcessInfo.ThermalState, now: Date = Date()) {
        guard Prefs.alertsEnabled else {
            reset()
            return
        }

        evaluateCPU(cpuPercent, now: now)
        evaluateMemoryPressure(memoryPressure)
        evaluateBattery(battery)
        evaluateTemperature(cpuTemperature)
        evaluateThermalState(thermalState)
    }

    private func evaluateCPU(_ percent: Double, now: Date) {
        let threshold = Double(Prefs.alertCPUThreshold)
        guard percent.isFinite else {
            cpuHighSince = nil
            lastCPUEvaluation = nil
            cpuAlertSent = false
            return
        }

        if percent >= threshold {
            if let last = lastCPUEvaluation,
               now.timeIntervalSince(last) > max(Prefs.interval * 3, 10) {
                // Don't count time while the app or computer was asleep as sustained load.
                cpuHighSince = now
            } else if cpuHighSince == nil {
                cpuHighSince = now
            }
            if !cpuAlertSent, let since = cpuHighSince,
               now.timeIntervalSince(since) >= Double(Prefs.alertCPUDuration) {
                notify(
                    title: L10n.text("CPU 持续高负载", "Sustained High CPU Usage"),
                    body: L10n.text(
                        "CPU 使用率已持续 \(Prefs.alertCPUDuration) 秒高于 \(Prefs.alertCPUThreshold)%（当前 \(Int(percent.rounded()))%）。",
                        "CPU usage has remained above \(Prefs.alertCPUThreshold)% for \(Prefs.alertCPUDuration) seconds (currently \(Int(percent.rounded()))%)."
                    )
                )
                cpuAlertSent = true
            }
        } else if percent < threshold - 5 {
            cpuHighSince = nil
            cpuAlertSent = false
        }
        lastCPUEvaluation = now
    }

    private func evaluateMemoryPressure(_ pressure: Int) {
        if pressure >= 4, previousMemoryPressure < 4 {
            notify(title: L10n.text("内存压力严重", "Critical Memory Pressure"),
                   body: L10n.text("macOS 报告内存压力处于严重状态。", "macOS reports that memory pressure is critical."))
        } else if pressure >= 2, previousMemoryPressure < 2 {
            notify(title: L10n.text("内存压力升高", "Memory Pressure Elevated"),
                   body: L10n.text("macOS 报告内存压力处于警告状态。", "macOS reports that memory pressure is elevated."))
        }
        previousMemoryPressure = pressure
    }

    private func evaluateBattery(_ battery: BatteryStats) {
        guard battery.present else {
            lowBatteryAlertSent = false
            return
        }
        if !battery.charging, !battery.onAC,
           battery.percent <= Prefs.alertBatteryThreshold, !lowBatteryAlertSent {
            notify(title: L10n.text("电量偏低", "Low Battery"),
                   body: L10n.text("电池剩余 \(battery.percent)%，请连接电源。", "Battery is at \(battery.percent)%. Connect to power."))
            lowBatteryAlertSent = true
        }
        if battery.percent > Prefs.alertBatteryThreshold + 5 {
            lowBatteryAlertSent = false
        }
    }

    private func evaluateTemperature(_ temperature: Double?) {
        guard let temperature, temperature.isFinite else { return }
        let threshold = Double(Prefs.alertTemperatureThreshold)
        if temperature >= threshold, !highTemperatureAlertSent {
            notify(title: L10n.text("CPU 温度偏高", "High CPU Temperature"),
                   body: L10n.text("CPU 温度达到 \(Int(temperature.rounded()))°C（阈值 \(Prefs.alertTemperatureThreshold)°C）。",
                                  "CPU temperature is \(Int(temperature.rounded()))°C (threshold: \(Prefs.alertTemperatureThreshold)°C)."))
            highTemperatureAlertSent = true
        } else if temperature < threshold - 3 {
            highTemperatureAlertSent = false
        }
    }

    private func evaluateThermalState(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .serious, .critical:
            if !highThermalStateAlertSent {
                let level = state == .critical ? L10n.text("危急", "Critical") : L10n.text("严重", "Serious")
                notify(
                    title: L10n.text("系统热状态 \(level)", "System Thermal State: \(level)"),
                    body: L10n.text("macOS 报告系统热状态为\(level)，可能会降低性能。",
                                    "macOS reports a \(level.lowercased()) thermal state; performance may be reduced.")
                )
                highThermalStateAlertSent = true
            }
        case .nominal, .fair:
            highThermalStateAlertSent = false
        @unknown default:
            break
        }
    }

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "StatBar-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        center.add(request) { _ in }
    }

    private func reset() {
        cpuHighSince = nil
        lastCPUEvaluation = nil
        cpuAlertSent = false
        lowBatteryAlertSent = false
        highTemperatureAlertSent = false
        highThermalStateAlertSent = false
        previousMemoryPressure = 1
    }
}

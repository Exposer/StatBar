import Foundation
import SwiftUI

enum Module: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, disk, network, battery, sensors, fans, clock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return L10n.text("内存", "Memory")
        case .disk: return L10n.text("磁盘", "Disk")
        case .network: return L10n.text("网络", "Network")
        case .battery: return L10n.text("电池", "Battery")
        case .sensors: return L10n.text("传感器", "Sensors")
        case .fans: return L10n.text("风扇", "Fans")
        case .clock: return L10n.text("时钟", "Clock")
        }
    }
    var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "display"
        case .memory: return "memorychip"
        case .disk: return "internaldrive"
        case .network: return "arrow.up.arrow.down"
        case .battery: return "battery.100"
        case .sensors: return "thermometer.medium"
        case .fans: return "fan"
        case .clock: return "clock"
        }
    }
    var key: String { "enabled.\(rawValue)" }
    var defaultEnabled: Bool {
        switch self {
        case .fans: return FanCollector.count > 0
        default: return true
        }
    }
    var isEnabled: Bool { UserDefaults.standard.bool(forKey: key) }
}

enum Prefs {
    static func register() {
        var d: [String: Any] = [
            "interval": 2.0, "fahrenheit": false, "showGraphs": true, "combineCore": true,
            "alertsEnabled": false, "alertCPUThreshold": 90, "alertCPUDuration": 30,
            "alertBatteryThreshold": 20, "alertTemperatureThreshold": 90,
            "networkInterface": "auto", "historyMinutes": 2, "diskVolumePath": "/",
            "appLanguage": AppLanguage.chinese.rawValue,
            "moduleOrder": Module.allCases.map(\.rawValue).joined(separator: ",")
        ]
        for m in Module.allCases { d[m.key] = m.defaultEnabled }
        UserDefaults.standard.register(defaults: d)
    }
    static var interval: Double { max(0.5, UserDefaults.standard.double(forKey: "interval")) }
    static var combineCore: Bool { UserDefaults.standard.bool(forKey: "combineCore") }
    static var showGraphs: Bool { UserDefaults.standard.bool(forKey: "showGraphs") }
    static var fahrenheit: Bool { UserDefaults.standard.bool(forKey: "fahrenheit") }
    static var networkInterface: String { UserDefaults.standard.string(forKey: "networkInterface") ?? "auto" }
    static var diskVolumePath: String { UserDefaults.standard.string(forKey: "diskVolumePath") ?? "/" }
    static var alertsEnabled: Bool { UserDefaults.standard.bool(forKey: "alertsEnabled") }
    static var alertCPUThreshold: Int { min(100, max(50, UserDefaults.standard.integer(forKey: "alertCPUThreshold"))) }
    static var alertCPUDuration: Int { min(120, max(10, UserDefaults.standard.integer(forKey: "alertCPUDuration"))) }
    static var alertBatteryThreshold: Int { min(50, max(5, UserDefaults.standard.integer(forKey: "alertBatteryThreshold"))) }
    static var alertTemperatureThreshold: Int { min(110, max(60, UserDefaults.standard.integer(forKey: "alertTemperatureThreshold"))) }
    static var moduleOrder: [Module] {
        let saved = (UserDefaults.standard.string(forKey: "moduleOrder") ?? "")
            .split(separator: ",").compactMap { Module(rawValue: String($0)) }
        var order: [Module] = []
        for module in saved where !order.contains(module) { order.append(module) }
        order.append(contentsOf: Module.allCases.filter { !order.contains($0) })
        return order
    }
    static func setModuleOrder(_ modules: [Module]) {
        UserDefaults.standard.set(modules.map(\.rawValue).joined(separator: ","), forKey: "moduleOrder")
    }
}

struct HistorySample {
    var time: Date
    var value: Double
}

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()
    static let historyRetention: TimeInterval = 15 * 60

    @Published var cpu = CPUStats()
    @Published var gpu = GPUStats()
    @Published var fans: [FanInfo] = []
    @Published var fanHistory: [Int: [HistorySample]] = [:]
    @Published var gpuHistory: [HistorySample] = []
    @Published var mem = MemStats()
    @Published var disk = DiskStats()
    @Published var net = NetStats()
    @Published var battery = BatteryStats()
    @Published var batteryHistory: [HistorySample] = []
    @Published var sensors = SensorStats()
    @Published var procs: [ProcInfo] = [] {
        // Sort once per fresh sample instead of on every SwiftUI body evaluation.
        didSet {
            topCPU = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(5))
            topMem = Array(procs.sorted { $0.rssBytes > $1.rssBytes }.prefix(5))
        }
    }
    @Published private(set) var topCPU: [ProcInfo] = []
    @Published private(set) var topMem: [ProcInfo] = []

    @Published var cpuHistory: [HistorySample] = []
    @Published var cpuCoreHistory: [[HistorySample]] = []
    @Published var memHistory: [HistorySample] = []
    @Published var memoryPressureHistory: [HistorySample] = []
    @Published var downHistory: [HistorySample] = []
    @Published var upHistory: [HistorySample] = []
    @Published var diskReadHistory: [HistorySample] = []
    @Published var diskWriteHistory: [HistorySample] = []

    /// Modules shown in the open popover (a combined item shows several); enables the more
    /// expensive collectors. The host alone is not enough: with GPU first in the combined item,
    /// the CPU and memory tabs would never get a process list.
    var openModules: Set<Module> = [] {
        didSet { if needsProcs, openModules != oldValue { refreshProcs() } }
    }
    private var needsProcs: Bool { openModules.contains(.cpu) || openModules.contains(.memory) }
    var onTick: (() -> Void)?

    private let cpuC = CPUCollector()
    private let diskC = DiskCollector()
    private let netC = NetCollector()
    private let sensorC = SensorCollector()
    private var timer: Timer?
    private var tickCount = 0
    private var lastNetworkInterface: String?
    private var procBusy = false
    private var sensorBusy = false


    func start() {
        timer?.invalidate()
        tick()
        let t = Timer(timeInterval: Prefs.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// One timestamp per tick, so all metrics sampled in the tick share it (and CSV rows merge cleanly).
    private func push(_ arr: inout [HistorySample], _ value: Double, at now: Date) {
        arr.append(HistorySample(time: now, value: value))
        let cutoff = now.addingTimeInterval(-Self.historyRetention)
        // Batch-trim in a single pass; removing samples one by one shifts the whole array each time.
        if let idx = arr.firstIndex(where: { $0.time >= cutoff }) {
            if idx > 0 { arr.removeFirst(idx) }
        } else {
            arr.removeAll(keepingCapacity: true)
        }
    }

    private func recordFanHistory(_ current: [FanInfo], at now: Date) {
        let cutoff = now.addingTimeInterval(-Self.historyRetention)
        var updated = fanHistory
        for id in Array(updated.keys) {
            guard var samples = updated[id] else { continue }
            samples.removeAll { $0.time < cutoff }
            if samples.isEmpty { updated.removeValue(forKey: id) } else { updated[id] = samples }
        }
        for fan in current {
            var samples = updated[fan.id] ?? []
            samples.append(HistorySample(time: now, value: fan.rpm))
            updated[fan.id] = samples
        }
        fanHistory = updated
    }

    private func recordCoreHistory(_ values: [Double], at now: Date) {
        guard !values.isEmpty else { return }
        let cutoff = now.addingTimeInterval(-Self.historyRetention)
        var histories = cpuCoreHistory.count == values.count
            ? cpuCoreHistory : Array(repeating: [], count: values.count)
        for index in values.indices {
            var samples = histories[index]
            samples.append(HistorySample(time: now, value: values[index]))
            samples.removeAll { $0.time < cutoff }
            histories[index] = samples
        }
        cpuCoreHistory = histories
    }

    private func tick() {
        tickCount += 1
        let now = Date()
        let enabled = Set(Module.allCases.filter(\.isEnabled))
        let open = openModules
        let alertsEnabled = Prefs.alertsEnabled
        let alertModules: Set<Module> = [.cpu, .memory, .battery, .sensors]
        func need(_ m: Module) -> Bool {
            enabled.contains(m) || open.contains(m) || (alertsEnabled && alertModules.contains(m))
        }

        if need(.cpu) {
            cpu = cpuC.sample()
            push(&cpuHistory, cpu.total, at: now)
            recordCoreHistory(cpu.perCore, at: now)
        }
        if need(.gpu) {
            gpu = GPUCollector.sample()
            gpu.tempC = sensors.gpu
            push(&gpuHistory, gpu.util, at: now)
        }
        if need(.fans) {
            fans = FanCollector.sample()
            recordFanHistory(fans, at: now)
        }
        if need(.memory) {
            mem = MemCollector.sample()
            push(&memHistory, mem.usedFraction * 100, at: now)
            push(&memoryPressureHistory, Double(mem.pressure), at: now)
        }
        if need(.disk) {
            disk = diskC.sample(volumePath: Prefs.diskVolumePath)
            push(&diskReadHistory, disk.readRate, at: now); push(&diskWriteHistory, disk.writeRate, at: now)
        }
        if need(.network) {
            let selection = Prefs.networkInterface
            if lastNetworkInterface != selection {
                lastNetworkInterface = selection
                downHistory.removeAll(keepingCapacity: true)
                upHistory.removeAll(keepingCapacity: true)
            }
            net = netC.sample(interface: selection)
            push(&downHistory, net.down, at: now); push(&upHistory, net.up, at: now)
        }
        if need(.battery) {
            battery = BatteryCollector.sample()
            if battery.present {
                push(&batteryHistory, Double(battery.percent), at: now)
            } else {
                batteryHistory.removeAll(keepingCapacity: true)
            }
        }
        // Not "while readings are empty": on a machine without HID thermal sensors that would
        // rescan on every tick forever. One immediate scan at startup is enough.
        if need(.sensors) || need(.gpu), tickCount % 2 == 0 || open.contains(.sensors) || tickCount == 1 {
            refreshSensors()
        }
        if needsProcs, tickCount % 2 == 0 { refreshProcs() }
        AlertManager.shared.evaluate(cpuPercent: cpu.total, memoryPressure: mem.pressure,
                                     battery: battery, cpuTemperature: sensors.cpu,
                                     thermalState: sensors.thermal)
        onTick?()
    }

    /// Sampling the HID sensors costs tens of milliseconds, so it runs off the main thread.
    private func refreshSensors() {
        guard !sensorBusy else { return }
        sensorBusy = true
        let collector = sensorC
        Task.detached(priority: .utility) { [weak self] in
            let s = collector.sample()
            await MainActor.run { [weak self] in
                guard let self else { return }
                sensors = s
                sensorBusy = false
            }
        }
    }

    private func refreshProcs() {
        guard !procBusy else { return }
        procBusy = true
        Task.detached(priority: .utility) { [weak self] in
            let p = ProcCollector.sample()
            await MainActor.run { [weak self] in
                guard let self else { return }
                procs = p
                procBusy = false
            }
        }
    }
}

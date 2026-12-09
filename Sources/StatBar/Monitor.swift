import Foundation
import SwiftUI

enum Module: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, disk, network, battery, sensors, fans, clock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .memory: return "内存"
        case .disk: return "磁盘"
        case .network: return "网络"
        case .battery: return "电池"
        case .sensors: return "传感器"
        case .fans: return "风扇"
        case .clock: return "时钟"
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
        var d: [String: Any] = ["interval": 2.0, "fahrenheit": false, "showGraphs": true, "combineCore": true]
        for m in Module.allCases { d[m.key] = m.defaultEnabled }
        UserDefaults.standard.register(defaults: d)
    }
    static var interval: Double { max(0.5, UserDefaults.standard.double(forKey: "interval")) }
    static var combineCore: Bool { UserDefaults.standard.bool(forKey: "combineCore") }
    static var showGraphs: Bool { UserDefaults.standard.bool(forKey: "showGraphs") }
    static var fahrenheit: Bool { UserDefaults.standard.bool(forKey: "fahrenheit") }
}

@MainActor
final class Monitor: ObservableObject {
    static let shared = Monitor()
    static let historyLength = 60

    @Published var cpu = CPUStats()
    @Published var gpu = GPUStats()
    @Published var fans: [FanInfo] = []
    @Published var gpuHistory: [Double] = []
    @Published var mem = MemStats()
    @Published var disk = DiskStats()
    @Published var net = NetStats()
    @Published var battery = BatteryStats()
    @Published var sensors = SensorStats()
    @Published var procs: [ProcInfo] = []

    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var downHistory: [Double] = []
    @Published var upHistory: [Double] = []
    @Published var diskReadHistory: [Double] = []
    @Published var diskWriteHistory: [Double] = []

    /// Module whose popover is currently open (enables the more expensive collectors).
    var openModule: Module? {
        didSet { if openModule == .cpu || openModule == .memory { refreshProcs() } }
    }
    var onTick: (() -> Void)?

    private let cpuC = CPUCollector()
    private let diskC = DiskCollector()
    private let netC = NetCollector()
    private let sensorC = SensorCollector()
    private var timer: Timer?
    private var tickCount = 0
    private var procBusy = false
    private var sensorBusy = false

    var topCPU: [ProcInfo] { Array(procs.sorted { $0.cpu > $1.cpu }.prefix(5)) }
    var topMem: [ProcInfo] { Array(procs.sorted { $0.rssBytes > $1.rssBytes }.prefix(5)) }

    func start() {
        timer?.invalidate()
        tick()
        let t = Timer(timeInterval: Prefs.interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func push(_ arr: inout [Double], _ v: Double) {
        arr.append(v)
        if arr.count > Self.historyLength { arr.removeFirst(arr.count - Self.historyLength) }
    }

    private func tick() {
        tickCount += 1
        let enabled = Set(Module.allCases.filter(\.isEnabled))
        let open = openModule
        func need(_ m: Module) -> Bool { enabled.contains(m) || open == m }

        if need(.cpu) { cpu = cpuC.sample(); push(&cpuHistory, cpu.total) }
        if need(.gpu) {
            gpu = GPUCollector.sample()
            gpu.tempC = sensors.gpu
            push(&gpuHistory, gpu.util)
        }
        if need(.fans) { fans = FanCollector.sample() }
        if need(.memory) { mem = MemCollector.sample(); push(&memHistory, mem.usedFraction * 100) }
        if need(.disk) {
            disk = diskC.sample()
            push(&diskReadHistory, disk.readRate); push(&diskWriteHistory, disk.writeRate)
        }
        if need(.network) {
            net = netC.sample()
            push(&downHistory, net.down); push(&upHistory, net.up)
        }
        if need(.battery) { battery = BatteryCollector.sample() }
        if need(.sensors) || need(.gpu), tickCount % 2 == 0 || open == .sensors || sensors.readings.isEmpty {
            refreshSensors()
        }
        if open == .cpu || open == .memory, tickCount % 2 == 0 { refreshProcs() }
        onTick?()
    }

    /// Sampling the HID sensors costs tens of milliseconds, so it runs off the main thread.
    private func refreshSensors() {
        guard !sensorBusy else { return }
        sensorBusy = true
        let collector = sensorC
        Task.detached(priority: .utility) {
            let s = collector.sample()
            await MainActor.run {
                let m = Monitor.shared
                m.sensors = s
                m.sensorBusy = false
            }
        }
    }

    private func refreshProcs() {
        guard !procBusy else { return }
        procBusy = true
        Task.detached(priority: .utility) {
            let p = ProcCollector.sample()
            await MainActor.run {
                Monitor.shared.procs = p
                Monitor.shared.procBusy = false
            }
        }
    }
}

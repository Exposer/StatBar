import Foundation
import IOKit
import IOKit.ps
import Darwin
import CSMC

// MARK: - Models

struct CPUStats {
    var total = 0.0, user = 0.0, system = 0.0
    var perCore: [Double] = []
    var load: [Double] = [0, 0, 0]
}

struct MemStats {
    var total: UInt64 = 0
    var used: UInt64 = 0
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0
    var free: UInt64 = 0
    var swapUsed: UInt64 = 0
    var swapTotal: UInt64 = 0
    var pressure = 1 // 1 normal, 2 warning, 4 critical
    var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

struct DiskVolume: Identifiable {
    var path: String
    var name: String
    var id: String { path }
}

struct DiskStats {
    var total: UInt64 = 0
    var free: UInt64 = 0
    var readRate = 0.0
    var writeRate = 0.0
    var name = "Macintosh HD"
    /// APFS reports available-for-important-usage (purgeable included), which can exceed the size.
    var used: UInt64 { total > free ? total - free : 0 }
    var usedFraction: Double { total == 0 ? 0 : Double(used) / Double(total) }
}

struct NetInterfaceCounters {
    var rx: UInt64 = 0
    var tx: UInt64 = 0
}

struct NetStats {
    var down = 0.0, up = 0.0
    var totalDown: UInt64 = 0, totalUp: UInt64 = 0
    var interfaceName = L10n.text("自动", "Automatic")
}

struct BatteryStats {
    var present = false
    var percent = 0
    var charging = false
    var onAC = false
    var minutesRemaining: Int?
    var cycles: Int?
    var tempC: Double?
    var health: Double?
    var watts: Double?
}

struct SensorReading: Identifiable {
    var id: String { name }
    var name: String
    var celsius: Double
}

struct SensorStats {
    var readings: [SensorReading] = []
    var cpu: Double? {
        let die = readings.filter { $0.name.lowercased().contains("tdie") }.map(\.celsius)
        if !die.isEmpty { return die.reduce(0, +) / Double(die.count) }
        // Intel Macs name the core sensors after the CPU itself.
        let cores = readings.filter { r in
            let n = r.name.lowercased()
            return n.contains("cpu") || n.contains("core") || n.contains("pacc") || n.contains("eacc")
        }.map(\.celsius)
        if !cores.isEmpty { return cores.reduce(0, +) / Double(cores.count) }
        return readings.map(\.celsius).max()
    }
    var thermal: ProcessInfo.ThermalState = .nominal
    var gpu: Double? {
        let v = readings.filter { $0.name.uppercased().contains("GPU") }.map(\.celsius)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }
}

struct ProcInfo: Identifiable {
    var id: Int
    var name: String
    var cpu: Double
    var rssBytes: UInt64
}

// MARK: - CPU

final class CPUCollector {
    private var prev: [[UInt32]] = []

    /// The first sample only yields a baseline, so take it up front instead of showing 0% once.
    init() { _ = sample() }

    func sample() -> CPUStats {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return CPUStats() }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let states = Int(CPU_STATE_MAX)
        guard states > 0, Int(infoCount) >= Int(count) * states else { return CPUStats() }
        var cur: [[UInt32]] = []
        for i in 0..<Int(count) {
            let b = i * states
            cur.append([UInt32(bitPattern: info[b + Int(CPU_STATE_USER)]),
                        UInt32(bitPattern: info[b + Int(CPU_STATE_SYSTEM)]),
                        UInt32(bitPattern: info[b + Int(CPU_STATE_IDLE)]),
                        UInt32(bitPattern: info[b + Int(CPU_STATE_NICE)])])
        }
        defer { prev = cur }
        guard prev.count == cur.count else { return CPUStats(perCore: Array(repeating: 0, count: cur.count)) }

        var s = CPUStats()
        var tu = 0.0, ts = 0.0, ti = 0.0
        for i in 0..<cur.count {
            let u = Double(cur[i][0] &- prev[i][0]) + Double(cur[i][3] &- prev[i][3])
            let sy = Double(cur[i][1] &- prev[i][1])
            let id = Double(cur[i][2] &- prev[i][2])
            let t = u + sy + id
            s.perCore.append(t > 0 ? (u + sy) / t * 100 : 0)
            tu += u; ts += sy; ti += id
        }
        let all = tu + ts + ti
        if all > 0 {
            s.user = tu / all * 100
            s.system = ts / all * 100
            s.total = s.user + s.system
        }
        var l = [Double](repeating: 0, count: 3)
        if getloadavg(&l, 3) == 3 { s.load = l }
        return s
    }
}

// MARK: - Memory

enum MemCollector {
    static func sample() -> MemStats {
        var m = MemStats()
        m.total = ProcessInfo.processInfo.physicalMemory
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if r == KERN_SUCCESS {
            let page = UInt64(getpagesize())
            let internalPages = UInt64(stats.internal_page_count)
            let appPages = internalPages > UInt64(stats.purgeable_count)
                ? internalPages - UInt64(stats.purgeable_count) : 0
            m.app = appPages * page
            m.wired = UInt64(stats.wire_count) * page
            m.compressed = UInt64(stats.compressor_page_count) * page
            m.cached = (UInt64(stats.external_page_count) + UInt64(stats.purgeable_count)) * page
            m.free = UInt64(stats.free_count) * page
            m.used = min(m.total, m.app + m.wired + m.compressed)
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.stride
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            m.swapUsed = swap.xsu_used
            m.swapTotal = swap.xsu_total
        }
        var level: Int32 = 1
        var lsize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &lsize, nil, 0) == 0 {
            m.pressure = Int(level)
        }
        return m
    }
}

// MARK: - Disk

final class DiskCollector {
    /// 每个存储驱动上一次的累计读写字节。按驱动分别求差:新出现的驱动只建立基线,
    /// 避免把它此前累计的字节当成这一次采样间隔里的流量。
    private var lastCounters: [UInt64: (r: UInt64, w: UInt64)] = [:]
    private var lastTime: Date?

    init() { _ = sample() }

    func sample(volumePath: String = "/") -> DiskStats {
        var d = DiskStats()
        let url = URL(fileURLWithPath: volumePath, isDirectory: true)
        d.name = volumePath == "/" ? d.name : url.lastPathComponent
        if let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeNameKey]) {
            d.total = UInt64(max(0, v.volumeTotalCapacity ?? 0))
            // Available-for-important-usage includes purgeable space and may even exceed the size;
            // fall back to the plain available capacity on volumes that do not report it.
            let available = v.volumeAvailableCapacityForImportantUsage ?? Int64(v.volumeAvailableCapacity ?? 0)
            d.free = min(d.total, UInt64(max(0, available)))
            d.name = v.volumeName ?? d.name
        }
        let now = Date()
        if let counters = Self.ioCounters() {
            var read: UInt64 = 0, write: UInt64 = 0
            for (id, c) in counters {
                // A newly seen driver only sets its baseline; a decrease means the counters restarted.
                guard let p = lastCounters[id], c.r >= p.r, c.w >= p.w else { continue }
                read &+= c.r - p.r
                write &+= c.w - p.w
            }
            if let t = lastTime {
                let dt = now.timeIntervalSince(t)
                if dt > 0 {
                    d.readRate = Double(read) / dt
                    d.writeRate = Double(write) / dt
                }
            }
            lastCounters = counters
            lastTime = now
        }
        return d
    }

    static func mountedVolumes() -> [DiskVolume] {
        let keys: Set<URLResourceKey> = [.volumeNameKey]
        let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            let path = url.standardizedFileURL.path
            guard !path.isEmpty else { return nil }
            let values = try? url.resourceValues(forKeys: keys)
            let fallback = path == "/" ? "Macintosh HD" : url.lastPathComponent
            return DiskVolume(path: path, name: values?.volumeName ?? fallback)
        }.sorted {
            if $0.path == "/" { return $1.path != "/" }
            if $1.path == "/" { return false }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// 按注册表项 ID 返回每个存储驱动的累计读写字节。枚举失败时返回 nil,调用方保留上一次基线。
    static func ioCounters() -> [UInt64: (r: UInt64, w: UInt64)]? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var out: [UInt64: (r: UInt64, w: UInt64)] = [:]
        var s = IOIteratorNext(it)
        while s != 0 {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(s, &id) == KERN_SUCCESS,
               let d = IORegistryEntryCreateCFProperty(s, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                out[id] = ((d["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0,
                           (d["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0)
            }
            IOObjectRelease(s)
            s = IOIteratorNext(it)
        }
        return out
    }
}

// MARK: - Network

final class NetCollector {
    /// Counters per interface from the previous sample. Deltas are taken per interface: summing
    /// first would add an interface's whole lifetime counter as a one-tick spike when it comes up
    /// (e.g. Wi-Fi reconnecting) and look like a counter reset when one goes down.
    private var lastCounters: [String: NetInterfaceCounters] = [:]
    private var lastTime: Date?
    private var totalDown: UInt64 = 0
    private var totalUp: UInt64 = 0
    private var activeSelection: String?

    init() { _ = sample(interface: "auto") }

    func sample(interface selection: String = "auto") -> NetStats {
        let available = Self.counters()
        let included = selection == "auto"
            ? available.filter { $0.key.hasPrefix("en") }
            : available.filter { $0.key == selection }

        var stats = NetStats()
        stats.interfaceName = selection == "auto" ? L10n.text("自动（en*）", "Automatic (en*)") : Self.interfaceTitle(selection)
        if activeSelection != selection {
            activeSelection = selection
            lastCounters = [:]
            lastTime = nil
            totalDown = 0
            totalUp = 0
        }

        let now = Date()
        var down: UInt64 = 0, up: UInt64 = 0
        for (name, c) in included {
            // A newly seen interface only sets its baseline; a decrease means the counters restarted.
            guard let p = lastCounters[name], c.rx >= p.rx, c.tx >= p.tx else { continue }
            down &+= c.rx - p.rx
            up &+= c.tx - p.tx
        }
        if let t = lastTime {
            let dt = now.timeIntervalSince(t)
            if dt > 0 {
                stats.down = Double(down) / dt
                stats.up = Double(up) / dt
            }
        }
        totalDown &+= down
        totalUp &+= up
        stats.totalDown = totalDown
        stats.totalUp = totalUp
        lastCounters = included
        lastTime = now
        return stats
    }

    static func availableInterfaces() -> [String] {
        counters().keys.filter { $0 != "lo0" }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func interfaceTitle(_ name: String) -> String {
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") {
            return L10n.text("\(name)（VPN）", "\(name) (VPN)")
        }
        if name.hasPrefix("en") { return L10n.text("\(name)（Wi-Fi/以太网）", "\(name) (Wi-Fi/Ethernet)") }
        return name
    }

    private static func counters() -> [String: NetInterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        var kr = sysctl(&mib, 6, &buf, &len, nil, 0)
        if kr != 0, len > buf.count {
            // The list can grow between the sizing call and this one; a failed call
            // reports the new required length, so retry once with it.
            buf = [UInt8](repeating: 0, count: len)
            kr = sysctl(&mib, 6, &buf, &len, nil, 0)
        }
        guard kr == 0 else { return [:] }
        let dataLength = min(len, buf.count)
        var result: [String: NetInterfaceCounters] = [:]
        buf.withUnsafeBytes { raw in
            var off = 0
            // Every routing message carries a 2-byte length and a type byte, but address
            // and neighbour messages are shorter than if_msghdr. Requiring a full
            // if_msghdr here would stop the walk at the first address message, which
            // follows lo0's entry, leaving no en* interface to measure.
            while off <= dataLength - 4 {
                let messageLength = Int(raw.loadUnaligned(fromByteOffset: off, as: UInt16.self))
                let messageType = Int32(raw.loadUnaligned(fromByteOffset: off + 3, as: UInt8.self))
                let remaining = dataLength - off
                guard messageLength >= 4, messageLength <= remaining else { break }
                if messageType == RTM_IFINFO2,
                   messageLength >= MemoryLayout<if_msghdr2>.size {
                    let message = raw.loadUnaligned(fromByteOffset: off, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(message.ifm_index), &name) != nil,
                       (message.ifm_flags & IFF_UP) != 0 {
                        let interface = String(cString: name)
                        var counters = result[interface] ?? NetInterfaceCounters()
                        counters.rx &+= message.ifm_data.ifi_ibytes
                        counters.tx &+= message.ifm_data.ifi_obytes
                        result[interface] = counters
                    }
                }
                off += messageLength
            }
        }
        return result
    }
}

// MARK: - Battery

enum BatteryCollector {
    static func sample() -> BatteryStats {
        var b = BatteryStats()
        guard let snapRef = IOPSCopyPowerSourcesInfo() else { return b }
        let snap = snapRef.takeRetainedValue()
        guard let listRef = IOPSCopyPowerSourcesList(snap) else { return b }
        let list = listRef.takeRetainedValue() as [CFTypeRef]
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(snap, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            b.present = true
            b.percent = min(100, max(0, d[kIOPSCurrentCapacityKey] as? Int ?? 0))
            b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
            b.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let key = b.charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            // -1 (and the odd 0xFFFFFFFF sentinel) means "still estimating".
            if let m = d[key] as? Int, m > 0, m <= 24 * 60 { b.minutesRemaining = m }
        }
        guard b.present else { return b }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            var cf: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &cf, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let p = cf?.takeRetainedValue() as? [String: Any] {
                if let cycles = (p["CycleCount"] as? NSNumber)?.intValue, cycles >= 0 { b.cycles = cycles }
                if let t = (p["Temperature"] as? NSNumber)?.doubleValue,
                   t.isFinite, t > 0, t < 15_000 { b.tempC = t / 100 }
                let design = (p["DesignCapacity"] as? NSNumber)?.doubleValue ?? 0
                let raw = (p["AppleRawMaxCapacity"] as? NSNumber)?.doubleValue
                    ?? (p["NominalChargeCapacity"] as? NSNumber)?.doubleValue ?? 0
                if design.isFinite, raw.isFinite, design > 0, raw > 0 { b.health = min(1, raw / design) }
                if let v = (p["Voltage"] as? NSNumber)?.doubleValue, v.isFinite, v > 0,
                   let a = (p["Amperage"] as? NSNumber)?.int64Value, a != 0 {
                    let watts = v * Double(a) / 1_000_000 // mV * mA -> W (signed: + charging)
                    if watts.isFinite { b.watts = watts }
                }
            }
        }
        return b
    }
}

// MARK: - Sensors (Apple silicon HID thermal sensors)

@_silgen_name("IOHIDEventSystemClientCreate")
private func _hidClientCreate(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
private func _hidSetMatching(_ client: AnyObject, _ matching: CFDictionary)
@_silgen_name("IOHIDEventSystemClientCopyServices")
private func _hidCopyServices(_ client: AnyObject) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyEvent")
private func _hidCopyEvent(_ service: AnyObject, _ type: Int64, _ options: Int32, _ timestamp: Int64) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDServiceClientCopyProperty")
private func _hidCopyProperty(_ service: AnyObject, _ key: CFString) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventGetFloatValue")
private func _hidEventFloat(_ event: AnyObject, _ field: Int32) -> Double

/// Reads the Apple temperature sensors through the private HID event system.
/// A full scan costs tens of milliseconds, so call it off the main thread.
final class SensorCollector: @unchecked Sendable {
    private let client: AnyObject?
    private let lock = NSLock()

    init() {
        client = _hidClientCreate(kCFAllocatorDefault)?.takeRetainedValue()
        if let c = client {
            let match: [String: Any] = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5]
            _hidSetMatching(c, match as CFDictionary)
        }
    }

    func sample() -> SensorStats {
        lock.lock()
        defer { lock.unlock() }
        var s = SensorStats()
        s.thermal = ProcessInfo.processInfo.thermalState
        guard let c = client, let arr = _hidCopyServices(c)?.takeRetainedValue() as? [AnyObject] else { return s }
        var counts: [String: Int] = [:]
        for svc in arr {
            guard let name = _hidCopyProperty(svc, "Product" as CFString)?.takeRetainedValue() as? String,
                  let ev = _hidCopyEvent(svc, 15, 0, 0)?.takeRetainedValue() else { continue }
            let t = _hidEventFloat(ev, 15 << 16)
            guard t > 0, t < 150 else { continue }
            let n = counts[name, default: 0] + 1
            counts[name] = n
            let label = n > 1 ? "\(name) \(n)" : name
            s.readings.append(SensorReading(name: label, celsius: t))
        }
        s.readings.sort { $0.name < $1.name }
        return s
    }
}

// MARK: - Processes

enum ProcCollector {
    static func sample() -> [ProcInfo] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        // ps follows the locale for the pcpu decimals; force "1.5" rather than "1,5".
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        // Decode lossily: one process with a non-UTF-8 name must not blank the whole list.
        let text = String(decoding: data, as: UTF8.self)
        var out: [ProcInfo] = []
        for line in text.split(separator: "\n") {
            let f = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard f.count == 4, let pid = Int(f[0]), let cpu = Double(f[1]), cpu.isFinite, cpu >= 0,
                  let rss = UInt64(f[2]), rss <= UInt64.max / 1024 else { continue }
            // comm is the full executable path; the lists and popovers only want the name.
            let path = String(f[3])
            let name = path.hasPrefix("/") ? (path as NSString).lastPathComponent : path
            out.append(ProcInfo(id: pid, name: name.isEmpty ? path : name, cpu: cpu, rssBytes: rss * 1024))
        }
        return out
    }
}

// MARK: - GPU

struct GPUStats {
    var name = "GPU"
    var util = 0.0
    var renderer: Double?
    var tiler: Double?
    var memUsed: UInt64?
    var available = false
    var tempC: Double?
}

enum GPUCollector {
    static func sample() -> GPUStats {
        var g = GPUStats()
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return g }
        defer { IOObjectRelease(it) }
        var s = IOIteratorNext(it)
        while s != 0 {
            let perf = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any]
            let model = IORegistryEntryCreateCFProperty(s, "model" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            var parentModel: String?
            if model == nil {
                var parent: io_registry_entry_t = 0
                if IORegistryEntryGetParentEntry(s, kIOServicePlane, &parent) == KERN_SUCCESS {
                    parentModel = IORegistryEntryCreateCFProperty(parent, "model" as CFString, kCFAllocatorDefault, 0)?
                        .takeRetainedValue() as? String
                    IOObjectRelease(parent)
                }
            }
            IOObjectRelease(s)
            s = IOIteratorNext(it)
            guard let perf else { continue }
            func num(_ k: String) -> Double? {
                guard let value = (perf[k] as? NSNumber)?.doubleValue, value.isFinite else { return nil }
                return value
            }
            guard let u = num("Device Utilization %") ?? num("GPU Activity(%)") else { continue }
            g.available = true
            g.util = min(100, max(0, u))
            g.renderer = num("Renderer Utilization %").map { min(100, max(0, $0)) }
            g.tiler = num("Tiler Utilization %").map { min(100, max(0, $0)) }
            if let m = num("In use system memory"), m >= 0, m < Double(UInt64.max) {
                g.memUsed = UInt64(m)
            }
            if let model { g.name = model } else if let parentModel { g.name = parentModel }
            // Release every remaining iterator entry before stopping at the first usable GPU.
            while s != 0 {
                IOObjectRelease(s)
                s = IOIteratorNext(it)
            }
            break
        }
        return g
    }
}

// MARK: - Fans (SMC)

struct FanInfo: Identifiable {
    var id: Int
    var rpm: Double
    var min: Double
    var max: Double
    var fraction: Double { max > min ? Swift.min(1, Swift.max(0, (rpm - min) / (max - min))) : 0 }
}

enum FanCollector {
    private static func read(_ key: String) -> Double? {
        var ok: Int32 = 0
        let v = smc_read_number(key, &ok)
        return ok == 1 && v.isFinite && v >= 0 ? v : nil
    }
    static let count: Int = Int(read("FNum") ?? 0)
    static func sample() -> [FanInfo] {
        (0..<count).compactMap { i in
            guard let rpm = read("F\(i)Ac") else { return nil }
            return FanInfo(id: i, rpm: rpm, min: read("F\(i)Mn") ?? 0, max: read("F\(i)Mx") ?? 0)
        }
    }
}

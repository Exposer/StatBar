import SwiftUI
import Charts

struct HistoryChart: View {
    let values: [HistorySample]
    var color: Color = .blue
    var maxY: Double?
    @AppStorage("historyMinutes") private var historyMinutes = 2

    var body: some View {
        let minutes = min(15, max(1, historyMinutes))
        let now = Date()
        let start = now.addingTimeInterval(TimeInterval(-minutes * 60))
        let visible = Self.downsampled(values.filter { $0.time >= start && $0.value.isFinite })
        let finiteTop = max(visible.map(\.value).max() ?? 1, 1)
        let top = maxY.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? finiteTop
        Chart {
            ForEach(visible.indices, id: \.self) { i in
                let point = visible[i]
                AreaMark(x: .value("time", point.time), y: .value("value", point.value))
                    .foregroundStyle(color.opacity(0.25))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("time", point.time), y: .value("value", point.value))
                    .foregroundStyle(color)
                    .interpolationMethod(.monotone)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: start...now)
        .chartYScale(domain: 0...top)
        .frame(height: 60)
    }

    /// Cap the number of chart marks (15 minutes at a 1-second interval is 900 samples × 2 marks).
    /// Each bucket keeps its min and max, emitted in time order, so spikes survive downsampling.
    private static func downsampled(_ samples: [HistorySample]) -> [HistorySample] {
        let limit = 240
        guard samples.count > limit else { return samples }
        let perBucket = (samples.count + limit / 2 - 1) / (limit / 2)
        var out: [HistorySample] = []
        out.reserveCapacity(limit + 1)
        var start = 0
        while start < samples.count {
            let slice = samples[start..<min(start + perBucket, samples.count)]
            if let lo = slice.min(by: { $0.value < $1.value }),
               let hi = slice.max(by: { $0.value < $1.value }) {
                if lo.time == hi.time {
                    out.append(lo)
                } else if lo.time < hi.time {
                    out.append(lo); out.append(hi)
                } else {
                    out.append(hi); out.append(lo)
                }
            }
            start += perBucket
        }
        if let last = samples.last, out.last?.time != last.time { out.append(last) }
        return out
    }
}

struct Row: View {
    let label: String
    let value: String
    @Environment(\.locale) private var locale
    var body: some View {
        HStack { Text(L10n.text(label, using: locale)).foregroundStyle(.secondary); Spacer(); Text(value).monospacedDigit() }
            .font(.callout)
    }
}

struct Bar: View {
    let fraction: Double
    var color: Color = .blue
    private var clamped: Double { fraction.isFinite ? min(1, max(0, fraction)) : 0 }
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color).frame(width: g.size.width * clamped)
            }
        }
        .frame(height: 6)
    }
}

struct SectionTitle: View {
    let text: String
    @Environment(\.locale) private var locale
    var body: some View { Text(L10n.text(text, using: locale)).font(.caption).foregroundStyle(.secondary).padding(.top, 4) }
}

struct ProcList: View {
    let procs: [ProcInfo]
    let showMem: Bool
    var body: some View {
        ForEach(procs) { p in
            HStack {
                Text(p.name).lineLimit(1)
                Spacer()
                Text(showMem ? Fmt.bytes(p.rssBytes) : String(format: "%.1f%%", p.cpu)).monospacedDigit()
            }.font(.callout)
        }
    }
}

struct CoreHistoryChart: View {
    let histories: [[HistorySample]]
    @State private var selectedCore = 0
    @Environment(\.locale) private var locale

    @ViewBuilder var body: some View {
        if !histories.isEmpty {
            let core = min(max(selectedCore, 0), histories.count - 1)
            Picker(selection: Binding(
                get: { core },
                set: { selectedCore = $0 }
            )) {
                ForEach(histories.indices, id: \.self) { index in
                    Text(L10n.text("核心 \(index + 1)", "Core \(index + 1)", using: locale)).tag(index)
                }
            } label: {
                Text(L10n.text("核心", "Core", using: locale))
            }
            .pickerStyle(.menu)
            HistoryChart(values: histories[core], color: .blue, maxY: 100)
        }
    }
}

struct ModuleDetailView: View {
    let module: Module
    var group: [Module] = []
    var maxDetailHeight: CGFloat = 640
    @State private var selected: Module?
    @AppStorage("diskVolumePath") private var diskVolumePath = "/"
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.chinese.rawValue
    @State private var diskVolumes: [DiskVolume] = []
    @EnvironmentObject var m: Monitor
    private var current: Module { selected ?? module }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if group.count > 1 {
                    Picker("", selection: Binding(get: { current }, set: { selected = $0 })) {
                        ForEach(group) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).labelsHidden()
                } else {
                    Label(module.title, systemImage: module.symbol).font(.headline)
                    Spacer()
                }
                Button { SettingsWindow.show() } label: { Image(systemName: "gearshape") }
                    .buttonStyle(.borderless)
            }
            Divider()
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: maxDetailHeight)
        }
        .padding(14)
        .frame(width: 320)
        .environment(\.locale, AppLanguage(rawValue: appLanguage)?.locale ?? .current)
    }

    @ViewBuilder private var content: some View {
        switch current {
        case .cpu: cpuView
        case .gpu: gpuView
        case .fans: fanView
        case .memory: memView
        case .disk: diskView
        case .network: netView
        case .battery: batteryView
        case .sensors: sensorView
        case .clock: ClockView()
        }
    }

    private var cpuView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(String(format: "%.1f%%", m.cpu.total)).font(.system(size: 28, weight: .semibold)).monospacedDigit()
            HistoryChart(values: m.cpuHistory, color: .blue, maxY: 100)
            Row(label: "用户", value: String(format: "%.1f%%", m.cpu.user))
            Row(label: "系统", value: String(format: "%.1f%%", m.cpu.system))
            Row(label: "空闲", value: String(format: "%.1f%%", max(0, 100 - m.cpu.total)))
            Row(label: "平均负载", value: m.cpu.load.map { String(format: "%.2f", $0) }.joined(separator: "  "))
            SectionTitle(text: "各核心")
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(m.cpu.perCore.enumerated()), id: \.offset) { _, v in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(.quaternary)
                        RoundedRectangle(cornerRadius: 2).fill(.blue).frame(height: max(2, 36 * v / 100))
                    }.frame(height: 36)
                }
            }
            if !m.cpuCoreHistory.isEmpty {
                SectionTitle(text: "单核心历史")
                CoreHistoryChart(histories: m.cpuCoreHistory)
            }
            SectionTitle(text: "占用最高的进程")
            ProcList(procs: m.topCPU, showMem: false)
        }
    }

    private var gpuView: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !m.gpu.available {
                Text(L10n.text("未读取到 GPU 数据", "No GPU data available")).foregroundStyle(.secondary)
            } else {
                Text(m.gpu.name).font(.callout.weight(.medium))
                Text(String(format: "%.0f%%", m.gpu.util)).font(.system(size: 28, weight: .semibold)).monospacedDigit()
                HistoryChart(values: m.gpuHistory, color: .purple, maxY: 100)
                if let r = m.gpu.renderer { Row(label: "渲染器", value: String(format: "%.0f%%", r)) }
                if let t = m.gpu.tiler { Row(label: "Tiler", value: String(format: "%.0f%%", t)) }
                if let u = m.gpu.memUsed { Row(label: "显存占用", value: Fmt.bytes(u)) }
                if let t = m.gpu.tempC { Row(label: "温度", value: Fmt.temp(t)) }
            }
        }
    }

    private var fanView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.fans.isEmpty {
                Text(L10n.text("此设备没有风扇或无法读取", "No fans detected or readings unavailable")).foregroundStyle(.secondary)
            } else {
                ForEach(m.fans) { f in
                    VStack(alignment: .leading, spacing: 4) {
                        Row(label: L10n.text("风扇 \(f.id + 1)", "Fan \(f.id + 1)"), value: String(format: "%.0f RPM", f.rpm))
                        Bar(fraction: f.fraction, color: .teal)
                        SectionTitle(text: "转速历史")
                        HistoryChart(values: m.fanHistory[f.id] ?? [], color: .teal, maxY: f.max)
                        Row(label: "范围", value: String(format: "%.0f – %.0f RPM", f.min, f.max))
                    }
                }
            }
        }
    }

    private var memView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Fmt.bytes(m.mem.used)) / \(Fmt.bytes(m.mem.total))").font(.title3.weight(.semibold)).monospacedDigit()
            HistoryChart(values: m.memHistory, color: pressureColor, maxY: 100)
            SectionTitle(text: "内存压力历史")
            HistoryChart(values: m.memoryPressureHistory, color: pressureColor, maxY: 4)
            HStack {
                Text(L10n.text("内存压力", "Memory Pressure")).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(pressureColor).frame(width: 9, height: 9)
                Text(m.mem.pressure >= 4 ? L10n.text("严重", "Critical") : m.mem.pressure >= 2 ? L10n.text("警告", "Warning") : L10n.text("正常", "Normal"))
            }.font(.callout)
            Row(label: "App 内存", value: Fmt.bytes(m.mem.app))
            Row(label: "联动内存", value: Fmt.bytes(m.mem.wired))
            Row(label: "已压缩", value: Fmt.bytes(m.mem.compressed))
            Row(label: "缓存文件", value: Fmt.bytes(m.mem.cached))
            Row(label: "交换", value: "\(Fmt.bytes(m.mem.swapUsed)) / \(Fmt.bytes(m.mem.swapTotal))")
            SectionTitle(text: "占用最高的进程")
            ProcList(procs: m.topMem, showMem: true)
        }
    }

    private var pressureColor: Color { m.mem.pressure >= 4 ? .red : m.mem.pressure >= 2 ? .orange : .green }

    private var diskView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(selection: $diskVolumePath) {
                if !diskVolumes.contains(where: { $0.path == diskVolumePath }) {
                    let name = URL(fileURLWithPath: diskVolumePath).lastPathComponent
                    let fallback = diskVolumePath == "/" ? L10n.text("启动卷宗", "Startup Volume")
                        : L10n.text("\(name)（未挂载）", "\(name) (Not Mounted)")
                    Text(fallback).tag(diskVolumePath)
                }
                ForEach(diskVolumes) { volume in
                    Text("\(volume.name) — \(volume.path)").tag(volume.path)
                }
            } label: {
                Text(L10n.text("卷宗", "Volume"))
            }
            .pickerStyle(.menu)
            Text(L10n.text("容量对应所选卷宗；读写速率统计整个设备。", "Capacity is for the selected volume; read/write rates are device-wide."))
                .font(.caption).foregroundStyle(.secondary)
            Text(m.disk.name).font(.callout.weight(.medium))
            Bar(fraction: m.disk.usedFraction, color: m.disk.usedFraction > 0.9 ? .red : .blue)
            Row(label: "已用", value: Fmt.fileBytes(m.disk.used))
            Row(label: "可用", value: Fmt.fileBytes(m.disk.free))
            Row(label: "总容量", value: Fmt.fileBytes(m.disk.total))
            SectionTitle(text: "\(L10n.text("读取", "Read")) \(Fmt.rate(m.disk.readRate))")
            HistoryChart(values: m.diskReadHistory, color: .green)
            SectionTitle(text: "\(L10n.text("写入", "Write")) \(Fmt.rate(m.disk.writeRate))")
            HistoryChart(values: m.diskWriteHistory, color: .orange)
        }
        .task { diskVolumes = DiskCollector.mountedVolumes() }
    }

    private var netView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Row(label: "接口", value: m.net.interfaceName)
            SectionTitle(text: "\(L10n.text("下载", "Download")) \(Fmt.rate(m.net.down))")
            HistoryChart(values: m.downHistory, color: .green)
            SectionTitle(text: "\(L10n.text("上传", "Upload")) \(Fmt.rate(m.net.up))")
            HistoryChart(values: m.upHistory, color: .red)
            Row(label: "当前选择已下载", value: Fmt.fileBytes(m.net.totalDown))
            Row(label: "当前选择已上传", value: Fmt.fileBytes(m.net.totalUp))
        }
    }

    private var batteryView: some View {
        let b = m.battery
        return VStack(alignment: .leading, spacing: 6) {
            if !b.present {
                Text(L10n.text("未检测到电池（使用电源适配器）", "No battery detected (using power adapter)")).foregroundStyle(.secondary)
            } else {
                Text("\(b.percent)%").font(.system(size: 28, weight: .semibold)).monospacedDigit()
                Bar(fraction: Double(b.percent) / 100, color: b.percent <= 20 && !b.charging ? .red : .green)
                SectionTitle(text: "电量历史")
                HistoryChart(values: m.batteryHistory,
                             color: b.percent <= 20 && !b.charging ? .red : .green, maxY: 100)
                Row(label: "状态", value: b.charging ? L10n.text("充电中", "Charging") : b.onAC ? L10n.text("已接通电源", "On AC Power") : L10n.text("使用电池", "On Battery"))
                if let t = b.minutesRemaining { Row(label: b.charging ? "充满还需" : "剩余时间", value: Fmt.minutes(t)) }
                if let w = b.watts { Row(label: "功率", value: String(format: "%.1f W", w)) }
                if let h = b.health { Row(label: "健康度", value: String(format: "%.0f%%", h * 100)) }
                if let c = b.cycles { Row(label: "循环次数", value: "\(c)") }
                if let t = b.tempC { Row(label: "电池温度", value: Fmt.temp(t)) }
            }
        }
    }

    private var sensorView: some View {
        VStack(alignment: .leading, spacing: 4) {
            Row(label: "热状态", value: thermalText)
            if m.sensors.readings.isEmpty {
                Text(L10n.text("未读取到传感器数据", "No sensor data available")).foregroundStyle(.secondary).font(.callout)
            } else {
                VStack(spacing: 4) {
                    ForEach(m.sensors.readings) { r in Row(label: r.name, value: Fmt.temp(r.celsius)) }
                }
            }
        }
    }

    private var thermalText: String {
        switch m.sensors.thermal {
        case .nominal: return L10n.text("正常", "Normal")
        case .fair: return L10n.text("轻微", "Fair")
        case .serious: return L10n.text("严重", "Serious")
        case .critical: return L10n.text("危急", "Critical")
        @unknown default: return L10n.text("未知", "Unknown")
        }
    }
}

struct ClockView: View {
    @State private var date = Date()
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.chinese.rawValue
    private static let zones = ["Asia/Shanghai", "Asia/Tokyo", "Europe/London", "America/New_York", "America/Los_Angeles"]
    /// DateFormatter creation is expensive, so keep one per zone instead of one per row per second.
    private static let formatters: [String: DateFormatter] = {
        var out: [String: DateFormatter] = [:]
        for z in zones {
            let f = DateFormatter()
            f.timeZone = TimeZone(identifier: z)
            f.dateFormat = "MM-dd HH:mm:ss"
            out[z] = f
        }
        return out
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            DatePicker("", selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical).labelsHidden()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                VStack(spacing: 4) {
                    ForEach(Self.zones, id: \.self) { z in
                        Row(label: Self.zoneTitle(z), value: Self.formatters[z]?.string(from: ctx.date) ?? "–")
                    }
                }
            }
        }
        .environment(\.locale, AppLanguage(rawValue: appLanguage)?.locale ?? .current)
    }

    private static func zoneTitle(_ zone: String) -> String {
        switch zone {
        case "Asia/Shanghai": return L10n.text("上海", "Shanghai")
        case "Asia/Tokyo": return L10n.text("东京", "Tokyo")
        case "Europe/London": return L10n.text("伦敦", "London")
        case "America/New_York": return L10n.text("纽约", "New York")
        case "America/Los_Angeles": return L10n.text("洛杉矶", "Los Angeles")
        default: return (zone.split(separator: "/").last.map(String.init) ?? zone).replacingOccurrences(of: "_", with: " ")
        }
    }
}

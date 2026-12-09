import SwiftUI
import AppKit
import ServiceManagement

struct ModuleToggle: View {
    let module: Module
    @AppStorage private var on: Bool
    init(_ m: Module) { module = m; _on = AppStorage(wrappedValue: m.defaultEnabled, m.key) }
    var body: some View { Toggle(isOn: $on) { Label(module.title, systemImage: module.symbol) } }
}

struct SettingsView: View {
    @AppStorage("interval") private var interval = 2.0
    @AppStorage("historyMinutes") private var historyMinutes = 2
    @AppStorage("fahrenheit") private var fahrenheit = false
    @AppStorage("showGraphs") private var showGraphs = true
    @AppStorage("combineCore") private var combineCore = true
    @AppStorage("networkInterface") private var networkInterface = "auto"
    @State private var availableNetworkInterfaces: [String] = []
    @State private var moduleOrder = Prefs.moduleOrder
    @AppStorage("alertsEnabled") private var alertsEnabled = false
    @AppStorage("alertCPUThreshold") private var cpuThreshold = 90
    @AppStorage("alertCPUDuration") private var cpuAlertDuration = 30
    @AppStorage("alertBatteryThreshold") private var batteryThreshold = 20
    @AppStorage("alertTemperatureThreshold") private var temperatureThreshold = 90
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("菜单栏模块") {
                Text("列表从上到下对应菜单栏从左到右，可用箭头调整。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(moduleOrder) { module in
                    HStack {
                        ModuleToggle(module)
                        Spacer(minLength: 6)
                        Button { moveModule(module, by: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                            .disabled(moduleOrder.first == module)
                            .help("在菜单栏中向左移动")
                            .accessibilityLabel("向左移动 \(module.title)")
                        Button { moveModule(module, by: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                            .disabled(moduleOrder.last == module)
                            .help("在菜单栏中向右移动")
                            .accessibilityLabel("向右移动 \(module.title)")
                    }
                }
            }
            Section("通用") {
                Picker("刷新间隔", selection: $interval) {
                    Text("1 秒").tag(1.0); Text("2 秒").tag(2.0); Text("5 秒").tag(5.0)
                }
                Picker("历史图表范围", selection: $historyMinutes) {
                    Text("1 分钟").tag(1); Text("2 分钟").tag(2)
                    Text("5 分钟").tag(5); Text("15 分钟").tag(15)
                }
                Toggle("合并 CPU / GPU / 内存为一项", isOn: $combineCore)
                Toggle("菜单栏显示迷你图（关闭可节省空间）", isOn: $showGraphs)
                Toggle("使用华氏度", isOn: $fahrenheit)
                Toggle("登录时启动", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in
                        do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
            }
            Section("数据导出") {
                Button("导出当前历史数据 CSV…") { HistoryExporter.export(Monitor.shared) }
                Text("导出当前内存中保留的历史样本（最多 15 分钟）；未采集的模块不会包含数据。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("网络") {
                Picker("接口", selection: $networkInterface) {
                    Text("自动（汇总活动 en* 网卡）").tag("auto")
                    if networkInterface != "auto", !availableNetworkInterfaces.contains(networkInterface) {
                        Text("\(NetCollector.interfaceTitle(networkInterface))（未连接）").tag(networkInterface)
                    }
                    ForEach(availableNetworkInterfaces, id: \.self) { name in
                        Text(NetCollector.interfaceTitle(name)).tag(name)
                    }
                }
                Text("自动模式汇总活动的 Wi-Fi/以太网；可选择 VPN 或其他单个接口，避免重复统计隧道流量。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .task { availableNetworkInterfaces = NetCollector.availableInterfaces() }
            Section("状态提醒") {
                Toggle("启用系统通知", isOn: $alertsEnabled)
                    .onChange(of: alertsEnabled) { _, enabled in
                        if enabled { AlertManager.shared.requestAuthorization() }
                    }
                if alertsEnabled {
                    Text("首次启用时请允许 StatBar 发送通知；若曾拒绝，可在系统设置的通知中开启。")
                        .font(.caption).foregroundStyle(.secondary)
                    Stepper("CPU 持续高于 \(cpuThreshold)%", value: $cpuThreshold, in: 50...100, step: 5)
                    Picker("CPU 提醒延迟", selection: $cpuAlertDuration) {
                        Text("10 秒").tag(10)
                        Text("30 秒").tag(30)
                        Text("60 秒").tag(60)
                        Text("120 秒").tag(120)
                    }
                    Stepper("电量低于或等于 \(batteryThreshold)%", value: $batteryThreshold, in: 5...50, step: 5)
                    Stepper("温度达到 \(temperatureThreshold)°C", value: $temperatureThreshold, in: 60...110, step: 5)
                    Text("内存压力进入警告或严重状态时提醒；温度阈值按摄氏度判断。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 360, height: 700)
    }

    private func moveModule(_ module: Module, by offset: Int) {
        guard let index = moduleOrder.firstIndex(of: module) else { return }
        let destination = index + offset
        guard moduleOrder.indices.contains(destination) else { return }
        moduleOrder.swapAt(index, destination)
        Prefs.setModuleOrder(moduleOrder)
    }
}

@MainActor
enum SettingsWindow {
    private static var window: NSWindow?
    static func show() {
        // A fresh view on every open, so the login-item switch shows the current status.
        let content = NSHostingController(rootView: SettingsView())
        if let w = window {
            w.contentViewController = content
        } else {
            let w = NSWindow(contentViewController: content)
            w.title = "StatBar 设置"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}

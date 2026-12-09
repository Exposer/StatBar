import SwiftUI
import AppKit
import ServiceManagement

struct ModuleToggle: View {
    let module: Module
    @AppStorage private var on: Bool
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.chinese.rawValue
    init(_ m: Module) { module = m; _on = AppStorage(wrappedValue: m.defaultEnabled, m.key) }
    var body: some View {
        Toggle(isOn: $on) { Label(module.title, systemImage: module.symbol) }
            .environment(\.locale, AppLanguage(rawValue: appLanguage)?.locale ?? .current)
    }
}

struct SettingsView: View {
    @AppStorage("interval") private var interval = 2.0
    @AppStorage("historyMinutes") private var historyMinutes = 2
    @AppStorage("fahrenheit") private var fahrenheit = false
    @AppStorage("showGraphs") private var showGraphs = true
    @AppStorage("combineCore") private var combineCore = true
    @AppStorage("networkInterface") private var networkInterface = "auto"
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.chinese.rawValue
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
            Section {
                Text(L10n.text("列表从上到下对应菜单栏从左到右，可用箭头调整。", "The list order matches the menu bar from left to right; use the arrows to reorder."))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(moduleOrder) { module in
                    HStack {
                        ModuleToggle(module)
                        Spacer(minLength: 6)
                        Button { moveModule(module, by: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                            .disabled(moduleOrder.first == module)
                            .help(L10n.text("在菜单栏中向左移动", "Move left in the menu bar"))
                            .accessibilityLabel(L10n.text("向左移动 \(module.title)", "Move \(module.title) left"))
                        Button { moveModule(module, by: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.borderless)
                            .disabled(moduleOrder.last == module)
                            .help(L10n.text("在菜单栏中向右移动", "Move right in the menu bar"))
                            .accessibilityLabel(L10n.text("向右移动 \(module.title)", "Move \(module.title) right"))
                    }
                }
            } header: {
                Text(L10n.text("菜单栏模块", "Menu Bar Modules"))
            }
            Section {
                Picker(selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language.rawValue)
                    }
                } label: {
                    Text(L10n.text("界面语言", "App Language"))
                }
                Picker(selection: $interval) {
                    Text(L10n.text("1 秒", "1 second")).tag(1.0)
                    Text(L10n.text("2 秒", "2 seconds")).tag(2.0)
                    Text(L10n.text("5 秒", "5 seconds")).tag(5.0)
                } label: {
                    Text(L10n.text("刷新间隔", "Refresh Interval"))
                }
                Picker(selection: $historyMinutes) {
                    Text(L10n.text("1 分钟", "1 minute")).tag(1)
                    Text(L10n.text("2 分钟", "2 minutes")).tag(2)
                    Text(L10n.text("5 分钟", "5 minutes")).tag(5)
                    Text(L10n.text("15 分钟", "15 minutes")).tag(15)
                } label: {
                    Text(L10n.text("历史图表范围", "Chart History Range"))
                }
                Toggle(L10n.text("合并 CPU / GPU / 内存为一项", "Combine CPU / GPU / Memory into one item"), isOn: $combineCore)
                Toggle(L10n.text("菜单栏显示迷你图（关闭可节省空间）", "Show menu bar mini-graphs (off saves space)"), isOn: $showGraphs)
                Toggle(L10n.text("使用华氏度", "Use Fahrenheit"), isOn: $fahrenheit)
                Toggle(L10n.text("登录时启动", "Launch at Login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in
                        do { if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
            } header: {
                Text(L10n.text("通用", "General"))
            }
            Section {
                Button(L10n.text("导出当前历史数据 CSV…", "Export Current History as CSV…")) { HistoryExporter.export(Monitor.shared) }
                Text(L10n.text("导出当前内存中保留的历史样本（最多 15 分钟）；未采集的模块不会包含数据。", "Export retained history samples (up to 15 minutes). Modules not currently sampled are omitted."))
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text(L10n.text("数据导出", "Data Export"))
            }
            Section {
                Picker(selection: $networkInterface) {
                    Text(L10n.text("自动（汇总活动 en* 网卡）", "Automatic (aggregate active en* interfaces)")).tag("auto")
                    if networkInterface != "auto", !availableNetworkInterfaces.contains(networkInterface) {
                        Text(L10n.text("\(NetCollector.interfaceTitle(networkInterface))（未连接）", "\(NetCollector.interfaceTitle(networkInterface)) (Disconnected)"))
                            .tag(networkInterface)
                    }
                    ForEach(availableNetworkInterfaces, id: \.self) { name in
                        Text(NetCollector.interfaceTitle(name)).tag(name)
                    }
                } label: {
                    Text(L10n.text("接口", "Interface"))
                }
                Text(L10n.text("自动模式汇总活动的 Wi-Fi/以太网；可选择 VPN 或其他单个接口，避免重复统计隧道流量。", "Automatic mode aggregates active Wi-Fi/Ethernet interfaces. Select a VPN or other interface to avoid counting tunneled traffic twice."))
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text(L10n.text("网络", "Network"))
            }
            .task { availableNetworkInterfaces = NetCollector.availableInterfaces() }
            Section {
                Toggle(isOn: $alertsEnabled) {
                    Text(L10n.text("启用系统通知", "Enable System Notifications"))
                }
                .onChange(of: alertsEnabled) { _, enabled in
                    if enabled { AlertManager.shared.requestAuthorization() }
                }
                if alertsEnabled {
                    Text(L10n.text("首次启用时请允许 StatBar 发送通知；若曾拒绝，可在系统设置的通知中开启。", "Allow StatBar to send notifications when prompted. If denied, enable them in System Settings."))
                        .font(.caption).foregroundStyle(.secondary)
                    Stepper(value: $cpuThreshold, in: 50...100, step: 5) {
                        Text(L10n.text("CPU 持续高于 \(cpuThreshold)%", "CPU stays above \(cpuThreshold)%"))
                    }
                    Picker(selection: $cpuAlertDuration) {
                        Text(L10n.text("10 秒", "10 seconds")).tag(10)
                        Text(L10n.text("30 秒", "30 seconds")).tag(30)
                        Text(L10n.text("60 秒", "60 seconds")).tag(60)
                        Text(L10n.text("120 秒", "120 seconds")).tag(120)
                    } label: {
                        Text(L10n.text("CPU 提醒延迟", "CPU Alert Delay"))
                    }
                    Stepper(value: $batteryThreshold, in: 5...50, step: 5) {
                        Text(L10n.text("电量低于或等于 \(batteryThreshold)%", "Battery at or below \(batteryThreshold)%"))
                    }
                    Stepper(value: $temperatureThreshold, in: 60...110, step: 5) {
                        Text(L10n.text("温度达到 \(temperatureThreshold)°C", "Temperature reaches \(temperatureThreshold)°C"))
                    }
                    Text(L10n.text("内存压力进入警告或严重状态时提醒；温度阈值按摄氏度判断。", "Alerts also cover elevated memory pressure and serious system thermal state. Temperature thresholds use Celsius."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.text("状态提醒", "Alerts"))
            }
        }
        .onChange(of: appLanguage) { _, _ in SettingsWindow.updateTitle() }
        .formStyle(.grouped)
        .frame(width: 420, height: 700)
        .environment(\.locale, AppLanguage(rawValue: appLanguage)?.locale ?? .current)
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
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        updateTitle()
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    static func updateTitle() {
        window?.title = L10n.text("StatBar 设置", "StatBar Settings")
    }
}

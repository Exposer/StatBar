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
    @AppStorage("fahrenheit") private var fahrenheit = false
    @AppStorage("showGraphs") private var showGraphs = true
    @AppStorage("combineCore") private var combineCore = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section("菜单栏模块") {
                ForEach(Module.allCases) { ModuleToggle($0) }
            }
            Section("通用") {
                Picker("刷新间隔", selection: $interval) {
                    Text("1 秒").tag(1.0); Text("2 秒").tag(2.0); Text("5 秒").tag(5.0)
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
        }
        .formStyle(.grouped)
        .frame(width: 360, height: 460)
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

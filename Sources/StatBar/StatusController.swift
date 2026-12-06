import AppKit
import SwiftUI

@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    private var items: [Module: NSStatusItem] = [:]
    private var popover: NSPopover?
    private var shownModule: Module?
    private let monitor = Monitor.shared
    private var lastSignature = ""
    static let coreModules: [Module] = [.cpu, .gpu, .memory]

    /// Enabled core modules merged into one item when the option is on.
    private func coreGroup(_ enabled: [Module]) -> [Module] {
        let core = enabled.filter { Self.coreModules.contains($0) }
        return Prefs.combineCore && core.count >= 2 ? core : []
    }

    /// Modules that get their own status item.
    private func hosts(_ enabled: [Module]) -> [Module] {
        let g = coreGroup(enabled)
        guard let first = g.first else { return enabled }
        return enabled.filter { !g.contains($0) || $0 == first }
    }

    func group(for host: Module) -> [Module] {
        let g = coreGroup(Module.allCases.filter(\.isEnabled))
        return g.first == host ? g : [host]
    }

    func reconcile() {
        let enabled = Module.allCases.filter(\.isEnabled)
        let sig = enabled.map(\.rawValue).joined(separator: ",") + (Prefs.combineCore ? "|C" : "")
        guard sig != lastSignature else { return }
        lastSignature = sig
        closePopover()
        for (_, it) in items { NSStatusBar.system.removeStatusItem(it) }
        items = [:]
        // Later-created items appear further left, so create in reverse for natural order.
        for m in hosts(enabled).reversed() {
            let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            it.button?.target = self
            it.button?.action = #selector(clicked(_:))
            it.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            it.button?.tag = Module.allCases.firstIndex(of: m) ?? 0
            items[m] = it
        }
        refresh()
    }

    func refresh() {
        for (m, it) in items { it.button?.image = render(m) }
    }

    private func g(_ h: [Double]) -> [Double]? { Prefs.showGraphs ? h : nil }

    private func render(_ m: Module) -> NSImage {
        let grp = group(for: m)
        if grp.count > 1 {
            return MenuBarRenderer.columns(grp.map { mod in
                switch mod {
                case .cpu:
                    return .init(label: "CPU", value: String(format: "%.0f%%", monitor.cpu.total),
                                 fraction: monitor.cpu.total / 100, color: .systemBlue)
                case .gpu:
                    return .init(label: "GPU", value: monitor.gpu.available ? String(format: "%.0f%%", monitor.gpu.util) : "–",
                                 fraction: monitor.gpu.util / 100, color: .systemPurple)
                default:
                    let c: NSColor = monitor.mem.pressure >= 4 ? .systemRed : monitor.mem.pressure >= 2 ? .systemOrange : .systemGreen
                    return .init(label: "MEM", value: String(format: "%.0f%%", monitor.mem.usedFraction * 100),
                                 fraction: monitor.mem.usedFraction, color: c)
                }
            })
        }
        switch m {
        case .cpu:
            return MenuBarRenderer.image(symbol: nil, lines: ["CPU", String(format: "%.0f%%", monitor.cpu.total)],
                                         graph: g(monitor.cpuHistory), color: .systemBlue)
        case .gpu:
            return MenuBarRenderer.image(symbol: nil, lines: ["GPU", monitor.gpu.available ? String(format: "%.0f%%", monitor.gpu.util) : "–"],
                                         graph: g(monitor.gpuHistory), color: .systemPurple)
        case .fans:
            let rpm = monitor.fans.map(\.rpm).max()
            return MenuBarRenderer.image(symbol: "fan", lines: [rpm.map { String(format: "%.0f RPM", $0) } ?? "–"])
        case .memory:
            let c: NSColor = monitor.mem.pressure >= 4 ? .systemRed : monitor.mem.pressure >= 2 ? .systemOrange : .systemGreen
            return MenuBarRenderer.image(symbol: nil, lines: ["MEM", String(format: "%.0f%%", monitor.mem.usedFraction * 100)],
                                         graph: g(monitor.memHistory), color: c)
        case .disk:
            return MenuBarRenderer.image(symbol: "internaldrive", lines: [Fmt.fileBytes(monitor.disk.free)])
        case .network:
            return MenuBarRenderer.image(symbol: nil, lines: ["↓" + Fmt.compactRate(monitor.net.down), "↑" + Fmt.compactRate(monitor.net.up)])
        case .battery:
            let b = monitor.battery
            guard b.present else { return MenuBarRenderer.image(symbol: "powerplug", lines: ["AC"]) }
            let sym = b.charging ? "battery.100.bolt" : b.percent > 85 ? "battery.100"
                : b.percent > 60 ? "battery.75" : b.percent > 35 ? "battery.50" : b.percent > 10 ? "battery.25" : "battery.0"
            return MenuBarRenderer.image(symbol: sym, lines: ["\(b.percent)%"])
        case .sensors:
            let t = monitor.sensors.cpu.map { Fmt.temp($0) } ?? "–"
            return MenuBarRenderer.image(symbol: "thermometer.medium", lines: [t])
        case .clock:
            let f = DateFormatter(); f.dateFormat = "EEE HH:mm"
            return MenuBarRenderer.image(symbol: nil, lines: [f.string(from: Date())])
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let m = Module.allCases[sender.tag]
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu(for: m)
        } else {
            togglePopover(m, button: sender)
        }
    }

    private func togglePopover(_ m: Module, button: NSStatusBarButton) {
        if shownModule == m { closePopover(); return }
        closePopover()
        let p = NSPopover()
        p.behavior = .transient
        p.delegate = self
        p.contentViewController = NSHostingController(
            rootView: ModuleDetailView(module: m, group: group(for: m)).environmentObject(monitor))
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = p
        shownModule = m
        monitor.openModule = m
    }

    private func closePopover() {
        popover?.close()
        popover = nil
        shownModule = nil
        monitor.openModule = nil
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        shownModule = nil
        monitor.openModule = nil
    }

    private func showMenu(for m: Module) {
        guard let it = items[m] else { return }
        let menu = NSMenu()
        let s = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        s.target = self
        let a = NSMenuItem(title: "打开活动监视器", action: #selector(openActivityMonitor), keyEquivalent: "")
        a.target = self
        let q = NSMenuItem(title: "退出 StatBar", action: #selector(quit), keyEquivalent: "q")
        q.target = self
        [s, a, .separator(), q].forEach(menu.addItem)
        it.menu = menu
        it.button?.performClick(nil)
        it.menu = nil
    }

    @objc func openSettings() { SettingsWindow.show() }
    @objc private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

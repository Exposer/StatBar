import AppKit
import SwiftUI

@MainActor
final class StatusController: NSObject, NSPopoverDelegate {
    private var items: [Module: NSStatusItem] = [:]
    private var fallback: NSStatusItem?
    private var popover: NSPopover?
    private var shownModule: Module?
    private let monitor = Monitor.shared
    private var lastSignature = ""
    /// Rendered-content signature per module; an item is only redrawn when its signature
    /// changes, so static readouts skip the NSImage creation and text layout every tick.
    private var rendered: [Module: String] = [:]
    /// Modules merged into one status item, kept in sync with the preferences.
    private var grouped: [Module: [Module]] = [:]
    static let coreModules: [Module] = [.cpu, .gpu, .memory]

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE HH:mm"
        return f
    }()

    func group(for host: Module) -> [Module] { grouped[host] ?? [host] }

    func reconcile() {
        let enabled = Prefs.moduleOrder.filter(\.isEnabled)
        let sig = enabled.map(\.rawValue).joined(separator: ",") + (Prefs.combineCore ? "|C" : "")
        guard sig != lastSignature else {
            // Non-structural preferences (language, graphs, units) can change without
            // rebuilding the items; refresh picks them up through the signatures.
            refresh()
            return
        }
        lastSignature = sig
        closePopover()
        for (_, it) in items { NSStatusBar.system.removeStatusItem(it) }
        items = [:]
        rendered = [:]
        if let f = fallback {
            NSStatusBar.system.removeStatusItem(f)
            fallback = nil
        }

        // Enabled core modules share one item when the option is on.
        let core = enabled.filter { Self.coreModules.contains($0) }
        let group = Prefs.combineCore && core.count >= 2 ? core : []
        grouped = group.isEmpty ? [:] : [group[0]: group]
        let hosts = group.isEmpty ? enabled : enabled.filter { !group.contains($0) || $0 == group[0] }

        // Later-created items appear further left, so create in reverse for natural order.
        for m in hosts.reversed() { items[m] = makeItem(m) }

        // With no module enabled there would be no way back to the settings window.
        if items.isEmpty {
            let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            it.button?.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "StatBar")
            it.button?.target = self
            it.button?.action = #selector(openSettings)
            fallback = it
        }
        refresh()
    }

    private func makeItem(_ m: Module) -> NSStatusItem {
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        it.button?.target = self
        it.button?.action = #selector(clicked(_:))
        it.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        it.button?.tag = Module.allCases.firstIndex(of: m) ?? 0
        return it
    }

    func refresh() {
        for (m, it) in items {
            let sig = signature(m)
            guard rendered[m] != sig else { continue }
            rendered[m] = sig
            it.button?.image = render(m)
        }
    }

    /// Cheap description of everything render() would draw for a module. Graph windows are
    /// included because a tick shifts the window even when the values themselves are stable.
    private func signature(_ m: Module) -> String {
        let lang = L10n.language.rawValue
        let grp = group(for: m)
        if grp.count > 1 {
            return grp.map { mod -> String in
                switch mod {
                case .cpu: return String(format: "%.0f", monitor.cpu.total)
                case .gpu: return monitor.gpu.available ? String(format: "%.0f", monitor.gpu.util) : "–"
                default: return String(format: "%.0f.%d", monitor.mem.usedFraction * 100, monitor.mem.pressure)
                }
            }.joined(separator: "|") + "|G\(lang)"
        }
        switch m {
        case .cpu: return "cpu|" + cpuText() + graphSig(monitor.cpuHistory)
        case .gpu: return "gpu|" + gpuText() + graphSig(monitor.gpuHistory)
        case .fans: return "fans|" + fanText()
        case .memory: return "mem|" + memText() + "|\(monitor.mem.pressure)" + graphSig(monitor.memHistory) + "|\(lang)"
        case .disk: return "disk|" + Fmt.fileBytes(monitor.disk.free)
        case .network: return "net|↓" + Fmt.compactRate(monitor.net.down) + "|↑" + Fmt.compactRate(monitor.net.up)
        case .battery: return "bat\(monitor.battery.present)|\(monitor.battery.percent)|\(monitor.battery.charging)"
        case .sensors: return "sen|" + sensorText()
        case .clock:
            Self.clockFormatter.locale = L10n.locale
            return "clk|\(L10n.locale.identifier)|\(Self.clockFormatter.string(from: Date()))"
        }
    }

    /// Strings shared by signature() and render() so a redraw happens exactly when the
    /// drawn output changes (including unit conversions such as Fahrenheit).
    private func cpuText() -> String { String(format: "%.0f%%", monitor.cpu.total) }
    private func gpuText() -> String { monitor.gpu.available ? String(format: "%.0f%%", monitor.gpu.util) : "–" }
    private func memText() -> String { String(format: "%.0f%%", monitor.mem.usedFraction * 100) }
    private func fanText() -> String {
        monitor.fans.map(\.rpm).max().map { String(format: "%.0f RPM", $0) } ?? "–"
    }
    private func sensorText() -> String { monitor.sensors.cpu.map { Fmt.temp($0) } ?? "–" }

    private func graphSig(_ history: [HistorySample]) -> String {
        Prefs.showGraphs ? history.suffix(30).map(\.value).description : ""
    }

    private func g(_ history: [HistorySample]) -> [Double]? {
        // 30 samples match the 30 px inner graph width in MenuBarRenderer.draw.
        Prefs.showGraphs ? history.suffix(30).map(\.value) : nil
    }

    private func render(_ m: Module) -> NSImage {
        let grp = group(for: m)
        if grp.count > 1 {
            return MenuBarRenderer.columns(grp.map { mod in
                switch mod {
                case .cpu:
                    return .init(label: "CPU", value: cpuText(),
                                 fraction: monitor.cpu.total / 100, color: .systemBlue)
                case .gpu:
                    return .init(label: "GPU", value: gpuText(),
                                 fraction: monitor.gpu.util / 100, color: .systemPurple)
                default:
                    let c: NSColor = monitor.mem.pressure >= 4 ? .systemRed : monitor.mem.pressure >= 2 ? .systemOrange : .systemGreen
                    return .init(label: L10n.text("内存", "RAM"), value: memText(),
                                 fraction: monitor.mem.usedFraction, color: c)
                }
            })
        }
        switch m {
        case .cpu:
            return MenuBarRenderer.image(symbol: nil, lines: ["CPU", cpuText()],
                                         graph: g(monitor.cpuHistory), color: .systemBlue, reservedText: "100%")
        case .gpu:
            return MenuBarRenderer.image(symbol: nil, lines: ["GPU", gpuText()],
                                         graph: g(monitor.gpuHistory), color: .systemPurple, reservedText: "100%")
        case .fans:
            return MenuBarRenderer.image(symbol: "fan", lines: [fanText()],
                                         reservedText: "99999 RPM")
        case .memory:
            let c: NSColor = monitor.mem.pressure >= 4 ? .systemRed : monitor.mem.pressure >= 2 ? .systemOrange : .systemGreen
            return MenuBarRenderer.image(symbol: nil, lines: [L10n.text("内存", "RAM"), memText()],
                                         graph: g(monitor.memHistory), color: c, reservedText: "100%")
        case .disk:
            return MenuBarRenderer.image(symbol: "internaldrive", lines: [Fmt.fileBytes(monitor.disk.free)],
                                         reservedText: "999.9 TB")
        case .network:
            return MenuBarRenderer.image(symbol: nil, lines: ["↓" + Fmt.compactRate(monitor.net.down), "↑" + Fmt.compactRate(monitor.net.up)],
                                         reservedText: "↓999.9G")
        case .battery:
            let b = monitor.battery
            guard b.present else { return MenuBarRenderer.image(symbol: "powerplug", lines: ["AC"], reservedText: "100%") }
            let sym = b.charging ? "battery.100.bolt" : b.percent > 85 ? "battery.100"
                : b.percent > 60 ? "battery.75" : b.percent > 35 ? "battery.50" : b.percent > 10 ? "battery.25" : "battery.0"
            return MenuBarRenderer.image(symbol: sym, lines: ["\(b.percent)%"], reservedText: "100%")
        case .sensors:
            return MenuBarRenderer.image(symbol: "thermometer.medium", lines: [sensorText()],
                                         reservedText: Prefs.fahrenheit ? "999°F" : "999°C")
        case .clock:
            Self.clockFormatter.locale = L10n.locale
            return MenuBarRenderer.image(symbol: nil, lines: [Self.clockFormatter.string(from: Date())])
        }
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        guard Module.allCases.indices.contains(sender.tag) else { return }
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
        let visibleHeight = button.window?.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? 800
        let maxDetailHeight = max(160, visibleHeight - 96)
        p.contentViewController = NSHostingController(
            rootView: ModuleDetailView(module: m, group: group(for: m), maxDetailHeight: maxDetailHeight)
                .environmentObject(monitor))
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover = p
        shownModule = m
        monitor.openModules = Set(group(for: m))
    }

    private func closePopover() {
        popover?.close()
        popover = nil
        shownModule = nil
        monitor.openModules = []
    }

    func popoverDidClose(_ notification: Notification) {
        // A stale popover's close callback can arrive after a new popover has opened;
        // only clear state when the closing popover is the current one.
        guard (notification.object as? NSPopover) === popover else { return }
        popover = nil
        shownModule = nil
        monitor.openModules = []
    }

    private func showMenu(for m: Module) {
        guard let it = items[m] else { return }
        let menu = NSMenu()
        let s = NSMenuItem(title: L10n.text("设置…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        s.target = self
        let a = NSMenuItem(title: L10n.text("打开活动监视器", "Open Activity Monitor"), action: #selector(openActivityMonitor), keyEquivalent: "")
        a.target = self
        let q = NSMenuItem(title: L10n.text("退出 StatBar", "Quit StatBar"), action: #selector(quit), keyEquivalent: "q")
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

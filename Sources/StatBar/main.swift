import AppKit
import ServiceManagement

// CLI helpers: StatBar --login-status | --enable-login | --disable-login
let loginFlags = ["--login-status", "--enable-login", "--disable-login"]
if let flag = CommandLine.arguments.dropFirst().first, loginFlags.contains(flag) {
    var failed = false
    do {
        if flag == "--enable-login" { try SMAppService.mainApp.register() }
        if flag == "--disable-login" { try SMAppService.mainApp.unregister() }
    } catch { failed = true; print("error: \(error.localizedDescription)") }
    switch SMAppService.mainApp.status {
    case .enabled: print("enabled")
    case .requiresApproval: print("requiresApproval")
    case .notRegistered: print("notRegistered")
    case .notFound: print("notFound")
    @unknown default: print("unknown")
    }
    exit(failed ? 1 : 0)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = StatusController()
    private var lastInterval = 0.0

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        lastInterval = Prefs.interval
        let monitor = Monitor.shared
        monitor.onTick = { [weak self] in self?.controller.refresh() }
        controller.reconcile()
        monitor.start()

        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.preferencesChanged()
            }
        }
        if Module.allCases.allSatisfy({ !$0.isEnabled }) { SettingsWindow.show() }
    }

    private func preferencesChanged() {
        controller.reconcile()
        let interval = Prefs.interval
        guard interval != lastInterval else { return }
        lastInterval = interval
        Monitor.shared.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.show()
        return true
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

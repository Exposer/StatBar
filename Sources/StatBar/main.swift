import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = StatusController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Prefs.register()
        let monitor = Monitor.shared
        monitor.onTick = { [weak self] in self?.controller.refresh() }
        controller.reconcile()
        monitor.start()

        var lastInterval = Prefs.interval
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.controller.reconcile()
                if Prefs.interval != lastInterval { lastInterval = Prefs.interval; Monitor.shared.start() }
            }
        }
        if Module.allCases.allSatisfy({ !$0.isEnabled }) { SettingsWindow.show() }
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

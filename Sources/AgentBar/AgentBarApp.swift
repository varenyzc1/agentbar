import AgentBarCore
import AppKit
import SwiftUI

@main
struct AgentBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(model: appDelegate.model)
                .frame(
                    minWidth: SettingsView.minimumSize.width, idealWidth: SettingsView.initialSize.width,
                    minHeight: SettingsView.minimumSize.height, idealHeight: SettingsView.initialSize.height
                )
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var model = AgentBarModel()
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        // Ensure only one instance runs at a time.
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        if running.count > 1 {
            NSApp.terminate(nil)
            return
        }
        menuBar = MenuBarController(model: model)
    }
}

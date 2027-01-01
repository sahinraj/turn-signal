import AppKit
import SwiftUI

@main
struct TurnSignalMenuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The app lives in the menu bar and opens its own windows. This scene is here for the standard menus, which
        // copy and paste in text fields depend on.
        SwiftUI.Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.windows.show(.general) }.keyboardShortcut(",")
                }
                CommandGroup(replacing: .newItem) {}
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) lazy var windows = Windows(model: model)
    private var menuBar: MenuBar?
    private var isShuttingDown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would send everything twice.
        let copies = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
        if let other = copies.first(where: { $0 != .current }) {
            other.activate()
            exit(0)
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.isShuttingDown = true } }

        menuBar = MenuBar(model: model, windows: windows)
        model.start()
        if !model.settings.finishedSetup { windows.showSetup() }
    }

    /// Opening the app again from Finder or Spotlight shows its window, since there's no Dock icon to click.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if model.settings.finishedSetup { windows.show(.general) } else { windows.showSetup() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { model.stop(byPerson: !isShuttingDown) }
}

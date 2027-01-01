import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case general, tools, alerts, privacy, sounds, teams, history, health

    static let settings: [Page] = [.general, .tools, .alerts, .privacy, .sounds, .teams]
    static let activity: [Page] = [.history, .health]

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .tools: "Tools"
        case .alerts: "Alerts"
        case .privacy: "Privacy"
        case .sounds: "Sounds"
        case .teams: "Teams"
        case .history: "History"
        case .health: "Health"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .tools: "terminal"
        case .alerts: "bell.badge"
        case .privacy: "hand.raised"
        case .sounds: "speaker.wave.2"
        case .teams: "iphone.radiowaves.left.and.right"
        case .history: "clock"
        case .health: "stethoscope"
        }
    }
}

/// Which page the main window shows.
@MainActor @Observable
final class Navigation {
    var page: Page? = .general
}

/// Opens the app's two windows. While one is open the app has a Dock icon, so it can be found with Command-Tab.
@MainActor
final class Windows: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let navigation = Navigation()
    private var main: NSWindow?
    private var setup: NSWindow?

    init(model: AppModel) { self.model = model }

    func show(_ page: Page) {
        navigation.page = page
        model.checkHealth()
        let window =
            main
            ?? make(
                MainView(model: model, navigation: navigation, runSetup: { [weak self] in self?.showSetup() }),
                title: "Turn Signal", size: NSSize(width: 820, height: 600), canResize: true)
        main = window
        bringForward(window)
    }

    func showSetup() {
        let window =
            setup
            ?? make(
                SetupView(model: model, finish: { [weak self] in self?.setup?.close() }), title: "Welcome to Turn Signal",
                size: NSSize(width: 560, height: 600), canResize: false)
        setup = window
        bringForward(window)
    }

    private func make(_ view: some View, title: String, size: NSSize, canResize: Bool) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = []
        // Without this the pages' titles and toolbar buttons never reach the window.
        host.sceneBridgingOptions = canResize ? [.title, .toolbars] : []
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        if canResize {
            window.styleMask.insert(.resizable)
            window.contentMinSize = NSSize(width: 720, height: 480)
            window.toolbarStyle = .unified
        } else {
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
        }
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        if canResize { window.setFrameAutosaveName("main") }
        return window
    }

    private func bringForward(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === setup { setup = nil }
        let isOtherOpen = [main, setup].contains { $0 != nil && $0 !== closing && $0?.isVisible == true }
        if !isOtherOpen { NSApp.setActivationPolicy(.accessory) }
    }
}

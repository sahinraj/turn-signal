import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case general, tools, alerts, privacy, sounds, teams, history, health

    static let settings: [Page] = [.general, .tools, .alerts, .privacy, .sounds, .teams]
    static let activity: [Page] = [.history, .health]

    var id: Self { self }

    var title: LocalizedStringResource {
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

    var subtitle: LocalizedStringKey {
        switch self {
        case .general: "How the app opens and stays up to date"
        case .tools: "Which agents report here"
        case .alerts: "When your phone hears about it"
        case .privacy: "What a message gives away"
        case .sounds: "What you hear at the Mac"
        case .teams: "Where messages go"
        case .history: "Every alert, and why it was or wasn't sent"
        case .health: "What works, and what to fix"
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
    private(set) var main: NSWindow?
    private(set) var setup: NSWindow?

    init(model: AppModel) { self.model = model }

    func show(_ page: Page) {
        navigation.page = page
        model.checkHealth()
        let window =
            main
            ?? Self.make(
                MainView(model: model, navigation: navigation, runSetup: { [weak self] in self?.showSetup() }),
                title: "Turn Signal", size: NSSize(width: 820, height: 600), canResize: true)
        main = window
        // The first page's title doesn't get from the view to the window by itself.
        window.title = String(localized: page.title)
        bringForward(window)
    }

    func showSetup() {
        let window =
            setup
            ?? Self.make(
                SetupView(model: model, finish: { [weak self] in self?.setup?.close() }), title: "Welcome to Turn Signal",
                size: SetupView.size, canResize: false)
        setup = window
        bringForward(window)
    }

    static func make(_ view: some View, title: String, size: NSSize, canResize: Bool) -> NSWindow {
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
        window.center()
        if canResize { window.setFrameAutosaveName("main") }
        return window
    }

    private func bringForward(_ window: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === setup { setup = nil }
        let isOtherOpen = [main, setup].contains { $0 != nil && $0 !== closing && $0?.isVisible == true }
        if !isOtherOpen { NSApp.setActivationPolicy(.accessory) }
    }
}

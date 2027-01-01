import AppKit
import Observation
import SwiftUI

/// The icon in the menu bar and the panel under it.
///
/// This is AppKit because the panel is a set of separate glass cards with nothing around them, and the system's own
/// menu bar window always draws a background.
@MainActor
final class MenuBar: NSObject, NSWindowDelegate {
    private let model: AppModel
    private let windows: Windows
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: Panel
    private var closedAt = Date.distantPast
    private var shownCount = 0
    private var lit = 3
    private var blinking: Task<Void, Never>?

    init(model: AppModel, windows: Windows) {
        (self.model, self.windows) = (model, windows)
        panel = Panel()
        super.init()

        let root = PanelView(
            model: model, close: { [weak self] in self?.close() },
            show: { [weak self] page in
                self?.close()
                self?.windows.show(page)
            })
        panel.show(root)
        panel.delegate = self
        panel.escape = { [weak self] in self?.close() }

        item.button?.target = self
        item.button?.action = #selector(pressed)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        follow()
    }

    // MARK: Icon

    /// Draws the icon, and again each time something it used changes.
    private func follow() {
        withObservationTracking {
            draw()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.follow() }
        }
    }

    private func draw() {
        let count = model.waiting.count
        if count > shownCount { blink() }
        shownCount = count
        let state: Mark.State =
            if count > 0 { .needsYou(lit: lit) } else if model.hasProblem { .problem }
            else if model.pausedUntil != nil { .paused } else { .idle }
        item.button?.image = Mark.image(state)
        item.button?.title = count > 0 && model.settings.showCount ? " \(count)" : ""
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        item.button?.setAccessibilityLabel(words(count))
        item.button?.toolTip = words(count)
    }

    private func words(_ count: Int) -> String {
        switch count {
        case 0 where model.hasProblem: "Turn Signal, something needs fixing"
        case 0 where model.pausedUntil != nil: "Turn Signal, paused"
        case 0: "Turn Signal, nobody is waiting"
        case 1: "Turn Signal, 1 agent needs you"
        default: "Turn Signal, \(count) agents need you"
        }
    }

    /// Lights the chevrons one after another, twice, and then leaves them lit.
    private func blink() {
        blinking?.cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return lit = 3 }
        blinking = Task { [weak self] in
            for frame in [0, 1, 2, 3, 3, 0, 1, 2, 3] {
                guard !Task.isCancelled, let self else { return }
                lit = frame
                if shownCount > 0 { item.button?.image = Mark.image(.needsYou(lit: frame)) }
                try? await Task.sleep(for: .milliseconds(140))
            }
        }
    }

    // MARK: Panel

    @objc private func pressed() {
        if NSApp.currentEvent?.type == .rightMouseDown { return showMenu() }
        // The click that closes the panel also lands here, a moment after the panel lost focus.
        if panel.isVisible || Date().timeIntervalSince(closedAt) < 0.25 { return close() }
        model.refresh()
        panel.layoutIfNeeded()
        place()
        panel.makeKeyAndOrderFront(nil)
        item.button?.highlight(true)
    }

    private func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        item.button?.highlight(false)
        closedAt = Date()
    }

    /// Under the icon, and never past the edge of the screen it's on.
    private func place() {
        guard let button = item.button, let bar = button.window, let screen = bar.screen ?? NSScreen.main else { return }
        let icon = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let room = screen.visibleFrame.insetBy(dx: 8, dy: 0)
        let x = min(max(icon.midX - size.width / 2, room.minX), room.maxX - size.width)
        panel.setFrameOrigin(NSPoint(x: x, y: icon.minY - size.height - 2))
    }

    func windowDidResize(_ notification: Notification) { if panel.isVisible { place() } }
    func windowDidResignKey(_ notification: Notification) { close() }

    private func showMenu() {
        close()
        let menu = NSMenu()
        if model.pausedUntil != nil {
            menu.addItem(row("Turn alerts back on", #selector(resume)))
        } else {
            menu.addItem(row("Pause for 1 hour", #selector(pause)))
            menu.addItem(row("Pause until tomorrow", #selector(pauseUntilTomorrow)))
        }
        menu.addItem(.separator())
        menu.addItem(row("Settings…", #selector(settings), key: ","))
        menu.addItem(row("Quit Turn Signal", #selector(quit), key: "q"))
        guard let button = item.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 4), in: button)
    }

    private func row(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let row = NSMenuItem(title: title, action: action, keyEquivalent: key)
        row.target = self
        return row
    }

    @objc private func resume() { model.resume() }
    @objc private func pause() { model.pauseForAnHour() }
    @objc private func pauseUntilTomorrow() { model.pauseUntilTomorrow() }
    @objc private func settings() { windows.show(.general) }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// A clear window that can take the keyboard without bringing the whole app forward.
final class Panel: NSPanel {
    var escape: () -> Void = {}

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: PanelView.width, height: 200),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        // The glass brings its own shadow. A window shadow would outline the gaps between the cards.
        hasShadow = false
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow
        hidesOnDeactivate = false
        setAccessibilityTitle("Turn Signal")
    }

    /// The panel takes the size of what's in it, and follows when that changes.
    func show(_ view: some View) {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }

    override var canBecomeKey: Bool { true }
    /// The Escape key.
    override func cancelOperation(_ sender: Any?) { escape() }
}

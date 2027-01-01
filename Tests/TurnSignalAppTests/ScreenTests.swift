import AppKit
import SwiftUI
import Testing
import TurnSignalCore

@testable import TurnSignalApp

/// Opens the app's real windows with made-up sessions, in light and dark.
///
/// With SCREENS set to a folder, each window is also photographed on the screen, kept as a picture, and read back: a
/// picture that's blank, or that misses a word it should show, fails. It has to be a photo of the screen, because
/// glass is drawn by the window server and doesn't exist inside the app.
@MainActor @Suite(.serialized)
struct ScreenTests {
    private let home = FileManager.default.temporaryDirectory.appending(path: "ts-screens-\(UUID().uuidString)")
    private let screens = ProcessInfo.processInfo.environment["SCREENS"].map { URL(filePath: $0) }

    @Test(arguments: [false, true])
    func everyScreenDraws(dark: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try await runApp()
        let isSolid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        #expect(screens == nil || !isSolid, "Reduce Transparency hides the glass")
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let desktop = Desktop()
        desktop.orderFrontRegardless()
        defer { desktop.close() }

        let busy = try await busyModel()
        #expect(busy.waiting.map(\.id.tool) == [.claudeCode, .codex])
        try await panel(
            busy, "panel", dark,
            [
                "2 agents need you", "Longest wait", "Claude Code", "Permission", "weather-kit", "Codex", "Question", "map-tiles",
                "Messages you in", "Antigravity", "running", "Copilot", "finished", "Clear finished", "Pause 1 hour", "History",
                "Settings",
            ])
        try await pages(busy, dark)

        let quiet = quietModel()
        for _ in 0..<100 where !quiet.hasProblem { try await Task.sleep(for: .milliseconds(20)) }
        try await panel(quiet, "panel-quiet", dark, ["Nobody is waiting", "No agents running", "One thing to fix", "Pause 1 hour"])
        try await setup(busy, dark)
        try await icons(dark)
        if let screens { try Photo.sheet(of: screens, to: screens.appending(path: "../all-screens.png").standardizedFileURL) }
    }

    @Test func everyIconHasASize() {
        for state in Self.iconStates {
            #expect(Mark.image(state).isTemplate)
            #expect(Mark.image(state).tiffRepresentation != nil)
        }
    }

    // MARK: Windows

    private func panel(_ model: AppModel, _ name: String, _ dark: Bool, _ words: [String]) async throws {
        let panel = Panel()
        panel.show(PanelView(model: model, close: {}, show: { _ in }))
        panel.makeKeyAndOrderFront(nil)
        try await Task.sleep(for: .milliseconds(200))
        panel.center()
        try await check(panel, name, dark, words)
        panel.close()
    }

    private func pages(_ model: AppModel, _ dark: Bool) async throws {
        let windows = Windows(model: model)
        let sidebar = ["Pause 1 hour", "General", "Tools", "Alerts", "Privacy", "Sounds", "Teams", "History", "Health"]
        let words: [Page: [String]] = [
            .general: ["General How the app opens", "Open at login", "Show how many are waiting", "Check now"],
            .tools: ["Tools Which agents report here", "Connected", "Disconnect", "Questions and permission prompts"],
            .alerts: ["Alerts When your phone hears about it", "Send alerts", "Count me as away after", "Follow me"],
            .privacy: ["Privacy What a message gives away", "Only which tool", "On your phone", "Full file paths"],
            .sounds: ["Sounds What you hear at the Mac", "When an agent needs you", "Signal, rising", "Volume"],
            .teams: ["Teams Where messages go", "Saved", "Send a test", "How to make one"],
            .history: ["History Every alert", "Today", "Yesterday", "Sent", "You got there first", "Too old to send", "All tools"],
            .health: ["Health What works", "Everything works", "Checked at", "Copy report", "Helper", "Microsoft Teams"],
        ]
        for page in Page.allCases {
            windows.show(page)
            let window = try #require(windows.main)
            window.setContentSize(NSSize(width: 820, height: 600))
            window.center()
            try await check(window, page.rawValue, dark, sidebar + (words[page] ?? []))
        }
        windows.main?.close()
    }

    private func setup(_ model: AppModel, _ dark: Bool) async throws {
        let words: [SetupView.Step: [String]] = [
            .welcome: ["Walk away from your agents", "All your tools in one place", "Private from the start", "Continue"],
            .tools: ["Connect your tools", "Claude Code", "Codex", "Antigravity", "Copilot", "See the lines", "Back", "Continue"],
            .address: ["Add your Teams address", "How to make one", "More options", "Back"],
            .test: ["Try it", "Send a test", "Open Turn Signal at login", "Done"],
        ]
        for step in SetupView.Step.allCases {
            let window = Windows.make(
                SetupView(model: model, step: step, finish: {}), title: "Welcome", size: SetupView.size, canResize: false)
            window.makeKeyAndOrderFront(nil)
            try await check(window, "setup-\(step.rawValue + 1)", dark, words[step] ?? [])
            window.close()
        }
    }

    private static let iconStates: [Mark.State] = [.idle, .needsYou(lit: 3), .paused, .problem]

    private func icons(_ dark: Bool) async throws {
        let strip = HStack(spacing: 28) {
            ForEach(Self.iconStates.indices, id: \.self) { Image(nsImage: Mark.image(Self.iconStates[$0])) }
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        .frame(width: 320, height: 28)
        .background(.bar)
        let window = NSWindow(contentViewController: NSHostingController(rootView: strip))
        window.styleMask = .borderless
        window.center()
        window.orderFrontRegardless()
        try await check(window, "menu-bar", dark, [])
        window.close()
    }

    // MARK: Looking

    private func check(_ window: NSWindow, _ name: String, _ dark: Bool, _ words: [String]) async throws {
        if screens != nil { await comeForward(with: window) }
        try await Task.sleep(for: .milliseconds(1000))
        #expect(window.frame.width > 100 && window.frame.height > 20)
        guard let screens else { return }
        let name = "\(name)-\(dark ? "dark" : "light")"
        try FileManager.default.createDirectory(at: screens, withIntermediateDirectories: true)
        let photo = try Photo(of: window, to: screens.appending(path: "\(name).png"))
        let mostly = photo.shareOfCommonestColor
        #expect(mostly < 0.985, "\(name) is nearly all one color")
        #expect(window.isKeyWindow || !window.canBecomeKey, "\(name) was photographed as a window in the background")
        let text = try photo.text()
        // The desktop behind is colorful, so a plain gray window isn't letting any of it through.
        if let color = photo.color(x: 185, y: 560) {
            #expect((color.max() ?? 0) - (color.min() ?? 0) > 0.02, "\(name) should be glass, and it's gray")
        }
        print("Picture \(name): \(photo.size), key \(window.isKeyWindow), \(Int(mostly * 100))% one color")
        text.forEach { print("   \($0)") }
        // Small type measures well under its real contrast, since its edges blend with what's behind. Save is switched off.
        let faint = text.filter { $0.contrast < 2.8 && $0.words.count > 3 && $0.words != "Save" }
        #expect(faint.isEmpty, "\(name) has text that's hard to read: \(faint)")
        let all = Photo.letters(text.map(\.words).joined())
        let missing = words.filter { !all.contains(Photo.letters($0)) }
        #expect(missing.isEmpty, "\(name) doesn't show \(missing)")
    }

    /// macOS lets an app take the front only when the one in front steps back, and doesn't always agree the first time.
    private func comeForward(with window: NSWindow) async {
        for _ in 0..<20 where !NSApp.isActive || (window.canBecomeKey && !window.isKeyWindow) {
            let front = NSWorkspace.shared.frontmostApplication
            if front != .current { front?.hide() }
            NSApp.activate(ignoringOtherApps: true)
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            if window.canBecomeKey { window.makeKeyAndOrderFront(nil) }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }

    /// Windows only behave like themselves in a running app. Starting it from the run loop, and not from a task, leaves
    /// the main actor free for the tests.
    private func runApp() async throws {
        let app = NSApplication.shared
        guard !app.isRunning else { return }
        app.setActivationPolicy(.regular)
        RunLoop.main.perform { MainActor.assumeIsolated { NSApplication.shared.run() } }
        for _ in 0..<200 where !app.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(app.isRunning)
    }

    // MARK: Made-up data

    private struct Secrets: SecretStore {
        func read(_ name: String) throws -> String? { nil }
        func write(_ value: String, as name: String) throws {}
        func remove(_ name: String) throws {}
    }

    /// Takes every message and sends nothing anywhere.
    private struct Nowhere: Destination {
        let name = "Nowhere"
        func send(_ text: String) async -> DeliveryResult { .delivered }
    }

    private func model(in folder: String, destination: (any Destination)?) -> AppModel {
        let home = home.appending(path: folder)
        let helper = home.appending(path: "helper")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try? Data("#!/bin/sh\n".utf8).write(to: helper)
        return AppModel(
            folder: .standard(home: home),
            locations: Locations(
                home: home, managedFolder: home.appending(path: "managed"), codexPolicyFiles: [], applicationFolders: [],
                commandFolders: []),
            secrets: Secrets(), helper: helper, destination: destination, presence: PresenceMonitor(always: Presence()))
    }

    private func quietModel() -> AppModel {
        let model = model(in: "quiet", destination: nil)
        model.installHelper()
        return model
    }

    private func busyModel() async throws -> AppModel {
        let home = home.appending(path: "busy")
        for name in [".claude", ".codex", ".gemini/antigravity", ".copilot"] {
            try FileManager.default.createDirectory(at: home.appending(path: name), withIntermediateDirectories: true)
        }
        let folder = Folder.standard(home: home)
        var settings = AppSettings()
        (settings.needsYouSound, settings.finishedSound) = (SoundPlayer.none, SoundPlayer.none)
        settings.shortTaskSeconds = 60
        settings.quietHours.isOn = false
        try Saved(folder: folder).save(settings)

        let now = Date()
        let events: [(Tool, SignalKind, String, String, TimeInterval)] = [
            (.claudeCode, .finished, "h", "star-chart", 75 * 3600), (.copilot, .needsYou(.permission), "g", "recipe-box", 74 * 3600),
            (.copilot, .ended, "g", "recipe-box", 73 * 3600), (.codex, .finished, "f", "tide-table", 24 * 3600),
            (.claudeCode, .started, "e", "bird-song", 3000), (.claudeCode, .finished, "e", "bird-song", 2980),
            (.codex, .needsYou(.question), "f", "tide-table", 2000), (.codex, .resumed, "f", "tide-table", 1990),
            (.codex, .ended, "f", "tide-table", 1900), (.copilot, .started, "d", "recipe-box", 900),
            (.copilot, .finished, "d", "recipe-box", 620), (.claudeCode, .started, "b", "weather-kit", 400),
            (.claudeCode, .needsYou(.permission), "b", "weather-kit", 250), (.codex, .started, "a", "map-tiles", 200),
            (.antigravity, .finished, "i", "star-chart", 1500), (.claudeCode, .started, "c", "paint-box", 90),
            (.codex, .needsYou(.question), "a", "map-tiles", 2),
        ]
        for (tool, kind, session, name, ago) in events.sorted(by: { $0.4 > $1.4 }) {
            #expect(kind != .started || Adapters.adapter(for: tool).abilities.started,
                "\(tool) never says when it starts, so don't show it")
            try Spool(folder: folder).add(
                Signal(tool: tool, kind: kind, session: session, folder: name, date: now.addingTimeInterval(-ago)))
        }
        let model = model(in: "busy", destination: Nowhere())
        Tool.allCases.forEach(model.connect)
        model.refresh()
        for _ in 0..<100 where model.waiting.count < 2 || model.checks.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        (model.settings.needsYouSound, model.settings.finishedSound) = ("signal-up", "signal-down")
        #expect(model.problem == nil)
        return model
    }
}

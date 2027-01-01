import AppKit
import SwiftUI
import Testing
import TurnSignalCore

@testable import TurnSignalApp

/// Opens every screen with made-up sessions and draws it. With SCREENS set to a folder, the pictures are kept there.
@MainActor @Suite(.serialized)
struct ScreenTests {
    private final class Secrets: SecretStore, @unchecked Sendable {
        func read(_ name: String) throws -> String? { nil }
        func write(_ value: String, as name: String) throws {}
        func remove(_ name: String) throws {}
    }

    private let home = FileManager.default.temporaryDirectory.appending(path: "ts-screens-\(UUID().uuidString)")

    private func model() async throws -> AppModel {
        for name in [".claude", ".codex", ".copilot"] {
            try FileManager.default.createDirectory(at: home.appending(path: name), withIntermediateDirectories: true)
        }
        let folder = Folder.standard(home: home)
        let spool = Spool(folder: folder)
        let now = Date()
        let events: [(Tool, SignalKind, String, String, Double)] = [
            (.copilot, .started, "d", "recipe-box", 500), (.copilot, .finished, "d", "recipe-box", 300),
            (.antigravity, .started, "c", "star-chart", 90),
            (.claudeCode, .started, "b", "weather-kit", 400), (.claudeCode, .needsYou(.question), "b", "weather-kit", 250),
            (.codex, .started, "a", "map-tiles", 200), (.codex, .needsYou(.permission), "a", "map-tiles", 60),
        ]
        for (tool, kind, session, name, ago) in events {
            try spool.add(
                Signal(tool: tool, kind: kind, session: session, turn: nil, folder: name, date: now.addingTimeInterval(-ago)))
        }
        let model = AppModel(
            folder: folder,
            locations: Locations(
                home: home, managedFolder: home.appending(path: "managed"), codexPolicyFiles: [], applicationFolders: [],
                commandFolders: []), secrets: Secrets())
        model.settings.needsYouSound = SoundPlayer.none
        model.settings.finishedSound = SoundPlayer.none
        model.refresh()
        model.checkHealth()
        for _ in 0..<100 where model.waiting.count < 2 { try await Task.sleep(for: .milliseconds(20)) }
        return model
    }

    private func draw(_ view: some View, _ name: String, size: NSSize?, dark: Bool) async throws {
        let host = NSHostingController(rootView: view)
        let window = NSWindow(contentViewController: host)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        if let size { window.setContentSize(size) }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(900))
        let content = try #require(window.contentView)
        #expect(content.bounds.width > 100 && content.bounds.height > 100)
        let picture = try #require(content.bitmapImageRepForCachingDisplay(in: content.bounds))
        content.cacheDisplay(in: content.bounds, to: picture)
        if let folder = ProcessInfo.processInfo.environment["SCREENS"] {
            let file = URL(filePath: folder).appending(path: "\(name)-\(dark ? "dark" : "light").png")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try picture.representation(using: .png, properties: [:])?.write(to: file)
        }
        window.close()
    }

    @Test(arguments: [false, true])
    func everyScreenDraws(dark: Bool) async throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let model = try await model()
        #expect(model.waiting.map(\.id.tool) == [.claudeCode, .codex])
        try await draw(PanelView(model: model, close: {}, show: { _ in }), "panel", size: nil, dark: dark)
        for page in Page.allCases {
            let navigation = Navigation()
            navigation.page = page
            try await draw(
                MainView(model: model, navigation: navigation, runSetup: {}), page.rawValue,
                size: NSSize(width: 820, height: 600), dark: dark)
        }
        try await draw(SetupView(model: model, finish: {}), "setup", size: nil, dark: dark)
    }

    @Test func everyIconHasASize() {
        for state in [Mark.State.idle, .needsYou(lit: 3), .paused, .problem] {
            #expect(Mark.image(state).isTemplate)
            #expect(Mark.image(state).tiffRepresentation != nil)
        }
    }
}

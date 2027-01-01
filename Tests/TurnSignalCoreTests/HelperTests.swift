import Foundation
import Testing

@testable import TurnSignalCore

/// Runs the real helper as a separate process, through the same shell line a tool would use.
@Suite(.serialized) struct HelperTests {
    static let helper: URL = {
        var places = CommandLine.arguments.map { URL(filePath: $0) }
        #if canImport(Darwin)
            places += Bundle.allBundles.map(\.bundleURL)
        #endif
        places.append(URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../.build/debug/x").standardizedFileURL)
        for var place in places {
            while place.path.count > 1 {
                place.deleteLastPathComponent()
                let file = place.appending(path: "turnsignal-hook")
                if FileManager.default.isExecutableFile(atPath: file.path) { return file }
            }
        }
        fatalError("Build turnsignal-hook first")
    }()

    func run(_ command: String, home: TemporaryHome, input: String) throws -> (status: Int32, output: String, seconds: Double) {
        let process = Process(), pipe = Pipe(), output = Pipe()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", command]
        process.environment = ["HOME": home.url.path, "PATH": "/usr/bin:/bin"]
        process.standardInput = pipe
        process.standardOutput = output
        process.standardError = output
        let began = Date()
        try process.run()
        try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        let seconds = Date().timeIntervalSince(began)
        return (process.terminationStatus, String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), seconds)
    }

    func command(_ tool: Tool, _ event: String, _ home: TemporaryHome) -> String {
        let plan = home.manager.plan(for: tool)
        return plan.command(for: plan.hooks.first { $0.event == event }!)
    }

    @Test func recordsQuietlyAndQuickly() throws {
        let home = TemporaryHome()
        try HelperInstaller(folder: home.folder, source: Self.helper).install()
        let result = try run(command(.claudeCode, "Stop", home), home: home, input: #"{"session_id":"s","cwd":"/a/b"}"#)
        #expect(result.status == 0 && result.output.isEmpty)
        #expect(result.seconds < 1)
        let signals = Spool(folder: home.folder).pending()
        #expect(signals.map(\.signal.kind) == [.finished])
        #expect(signals.first?.signal.process == getpid())
        let file = home.folder.path("events/\(signals[0].name)").path
        #expect(try FileManager.default.attributesOfItem(atPath: file)[.posixPermissions] as? NSNumber == 0o600)
    }

    @Test func antigravityGetsAnEmptyObject() throws {
        let home = TemporaryHome()
        try HelperInstaller(folder: home.folder, source: Self.helper).install()
        for input in [#"{"conversationId":"a"}"#, #"{"fullyIdle":false}"#, "garbage"] {
            let result = try run(command(.antigravity, "Stop", home), home: home, input: input)
            #expect(result.status == 0 && result.output == "{}\n")
        }
    }

    @Test func aMissingHelperIsNoError() throws {
        let home = TemporaryHome()
        let result = try run(command(.codex, "Stop", home), home: home, input: "{}")
        #expect(result.status == 0 && result.output.isEmpty)
    }

    @Test func toolCallsCostNothingUnlessWaiting() throws {
        let home = TemporaryHome()
        try HelperInstaller(folder: home.folder, source: Self.helper).install()
        let after = command(.codex, "PostToolUse", home), input = #"{"session_id":"s"}"#
        #expect(try run(after, home: home, input: input).status == 0)
        #expect(Spool(folder: home.folder).pending().isEmpty)
        _ = try run(command(.codex, "PermissionRequest", home), home: home, input: input)
        _ = try run(after, home: home, input: input)
        #expect(Spool(folder: home.folder).pending().map(\.signal.kind) == [.needsYou(.permission), .resumed])
        _ = try run(after, home: home, input: input)
        #expect(Spool(folder: home.folder).pending().count == 2)
    }

    @Test func givesUpAfterASecond() throws {
        let home = TemporaryHome()
        try HelperInstaller(folder: home.folder, source: Self.helper).install()
        // Input that never ends, from a tool that hangs.
        let line = command(.codex, "Stop", home)
        let result = try run("sleep 4 | { s=$(date +%s); \(line); echo $? $(($(date +%s) - s)); }", home: home, input: "")
        #expect(["0 1\n", "0 2\n"].contains(result.output))
        #expect(Spool(folder: home.folder).pending().isEmpty)
    }

    @Test func aFullOrReadOnlyDiskIsNoError() throws {
        let home = TemporaryHome()
        try HelperInstaller(folder: home.folder, source: Self.helper).install()
        home.write("a file where a folder should be", to: ".turnsignal/events")
        #expect(try run(command(.codex, "Stop", home), home: home, input: "{}").status == 0)
    }
}

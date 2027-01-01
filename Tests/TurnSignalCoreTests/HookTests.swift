import Foundation
import Testing

@testable import TurnSignalCore

/// A settings file with hooks, odd spacing, unicode and number formats that a rewrite would change.
let busyClaude = """
    {
    \t"model": "x",   "price": 1.50, "emoji": "caf\\u00e9 \u{1F600}",
      "hooks": {
        "Stop": [ { "hooks": [ { "type": "command", "command": "say done" } ] } ],
        "PreToolUse": [
          {"matcher": "Bash", "hooks": [{"type": "command", "command": "./check.sh", "timeout": 3}]}
        ]
      },
      "permissions": {"allow": ["Bash(ls:*)"]}
    }

    """

@Suite struct HookTests {
    let files: [Tool: String] = [
        .claudeCode: ".claude/settings.json", .codex: ".codex/hooks.json", .antigravity: ".gemini/config/hooks.json",
        .copilot: ".copilot/hooks/turnsignal.json",
    ]

    func object(_ text: String?) throws -> NSDictionary {
        let data = Data(try #require(text).utf8)
        return try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    @Test(arguments: Tool.allCases) func connectsAndLeavesNothingBehind(_ tool: Tool) throws {
        let home = TemporaryHome(), manager = home.manager, file = files[tool]!
        try manager.connect(tool)
        #expect(manager.state(of: tool) == .connected)
        let first = home.read(file)
        _ = try object(first)
        try manager.connect(tool)
        #expect(home.read(file) == first)
        try manager.disconnect(tool)
        #expect(!home.exists(file))
    }

    @Test(arguments: [Tool.claudeCode, .codex]) func otherHooksComeBackByteForByte(_ tool: Tool) throws {
        let home = TemporaryHome(), manager = home.manager, file = files[tool]!
        home.write(busyClaude, to: file)
        try manager.connect(tool)
        let connected = try #require(home.read(file))
        #expect(connected.contains("say done") && connected.contains("./check.sh") && connected.contains("1.50"))
        #expect(connected.contains("turnsignal-hook"))
        #expect(manager.state(of: tool) == .connected)
        try manager.disconnect(tool)
        #expect(home.read(file) == busyClaude)
    }

    @Test func laterEditsSurviveDisconnecting() throws {
        let home = TemporaryHome(), manager = home.manager, file = files[.claudeCode]!
        home.write(busyClaude, to: file)
        try manager.connect(.claudeCode)
        let edited = home.read(file)!.replacingOccurrences(of: "\"model\": \"x\"", with: "\"model\": \"y\"")
        home.write(edited, to: file)
        #expect(manager.state(of: .claudeCode) == .connected)
        try manager.disconnect(.claudeCode)
        let wanted = busyClaude.replacingOccurrences(of: "\"model\": \"x\"", with: "\"model\": \"y\"")
        #expect(try object(home.read(file)) == object(wanted))
        #expect(!home.read(file)!.contains("turnsignal"))
    }

    @Test func aDroppedHookIsNoticedAndRepaired() throws {
        let home = TemporaryHome(), manager = home.manager, file = files[.claudeCode]!
        home.write(busyClaude, to: file)
        try manager.connect(.claudeCode)
        home.write(home.read(file)!.replacingOccurrences(of: "Notification", with: "Notification2"), to: file)
        // The tool renamed an event, or someone did. What's left of ours isn't what it should be.
        try manager.connect(.claudeCode)
        #expect(manager.state(of: .claudeCode) == .connected)
        #expect(!home.read(file)!.contains("Notification2"))
        home.write(busyClaude, to: file)
        #expect(manager.state(of: .claudeCode) == .notConnected)
    }

    @Test func aBrokenFileIsLeftAlone() throws {
        let home = TemporaryHome(), manager = home.manager, file = files[.codex]!
        let broken = "{\n  \"hooks\": {\n    oops\n  }\n}\n"
        home.write(broken, to: file)
        #expect(manager.state(of: .codex) == .unreadable(file: home.url.appending(path: file), line: 3))
        #expect(throws: HookError.self) { try manager.connect(.codex) }
        #expect(home.read(file) == broken)
    }

    @Test func antigravityKeepsOtherEntries() throws {
        let home = TemporaryHome(), manager = home.manager, file = files[.antigravity]!
        let other = #"{"lint": {"Stop": [{"type": "command", "command": "lint"}]}}"#
        home.write(other, to: file)
        try manager.connect(.antigravity)
        let all = try object(home.read(file))
        #expect(all["lint"] != nil && all["turnsignal"] != nil)
        try manager.disconnect(.antigravity)
        #expect(home.read(file) == other)
    }

    @Test func linksAndPermissionsStay() throws {
        let home = TemporaryHome(), manager = home.manager
        home.write(busyClaude, to: "dotfiles/claude.json")
        home.write("", to: ".claude/x")
        let link = home.url.appending(path: ".claude/settings.json"), target = home.url.appending(path: "dotfiles/claude.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
        try manager.connect(.claudeCode)
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
        #expect(home.read("dotfiles/claude.json")!.contains("turnsignal-hook"))
        #expect((try FileManager.default.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber) == 0o640)
        try manager.disconnect(.claudeCode)
        #expect(home.read("dotfiles/claude.json") == busyClaude)
    }

    @Test func policiesAreReportedNotChanged() {
        let home = TemporaryHome(), manager = home.manager
        home.write(#"{"allowManagedHooksOnly": true}"#, to: "managed/ClaudeCode/managed-settings.json")
        home.write("allow_managed_hooks_only = true # by IT\n", to: "etc/codex/requirements.toml")
        home.write("[features]\nhooks = false\n", to: ".codex/config.toml")
        #expect(manager.blocks(for: .claudeCode) == [.policy(home.url.appending(path: "managed/ClaudeCode/managed-settings.json"))])
        #expect(manager.blocks(for: .codex).count == 2)
        #expect(manager.blocks(for: .copilot).isEmpty)
    }

    /// Codex ties its trust to the exact text of a hook, so a change here makes people trust it again.
    @Test func theCodexCommandNeverChanges() {
        let plan = TemporaryHome().manager.plan(for: .codex)
        #expect(plan.command(for: plan.hooks[1]) == #"[ ! -x "$HOME/.turnsignal/bin/turnsignal-hook" ] || "$HOME/.turnsignal/bin/turnsignal-hook" codex PermissionRequest $PPID"#)
    }
}

@Suite struct AdapterTests {
    struct Case: Sendable, CustomTestStringConvertible {
        var tool: Tool, event: String, json: String, kind: SignalKind?
        var testDescription: String { "\(tool) \(event) \(json)" }
    }
    static let cases: [Case] = [
        .init(tool: .claudeCode, event: "Notification", json: #"{"notification_type":"permission_prompt"}"#, kind: .needsYou(.permission)),
        .init(tool: .claudeCode, event: "Notification", json: #"{"notification_type":"idle_prompt"}"#, kind: nil),
        .init(tool: .claudeCode, event: "PreToolUse", json: #"{"tool_name":"AskUserQuestion"}"#, kind: .needsYou(.question)),
        .init(tool: .claudeCode, event: "PreToolUse", json: #"{"tool_name":"Bash"}"#, kind: nil),
        .init(tool: .claudeCode, event: "PostToolUse", json: "{}", kind: .resumed),
        .init(tool: .claudeCode, event: "PostToolUse", json: #"{"agent_id":"sub"}"#, kind: nil),
        .init(tool: .claudeCode, event: "Stop", json: "{}", kind: .finished),
        .init(tool: .claudeCode, event: "SubagentStop", json: "{}", kind: nil),
        .init(tool: .claudeCode, event: "StopFailure", json: "{}", kind: .failed),
        .init(tool: .codex, event: "PermissionRequest", json: "{}", kind: .needsYou(.permission)),
        .init(tool: .codex, event: "PreToolUse", json: #"{"tool_name":"request_user_input"}"#, kind: .needsYou(.question)),
        .init(tool: .codex, event: "Stop", json: "not json", kind: .finished),
        .init(tool: .codex, event: "Interrupt", json: "{}", kind: .interrupted),
        .init(tool: .antigravity, event: "Stop", json: #"{"conversationId":"a","fullyIdle":true}"#, kind: .finished),
        .init(tool: .antigravity, event: "Stop", json: #"{"conversationId":"a","fullyIdle":false}"#, kind: nil),
        .init(tool: .antigravity, event: "Stop", json: #"{"conversationId":"b","rootConversationId":"a"}"#, kind: nil),
        .init(tool: .antigravity, event: "Stop", json: #"{"terminationReason":"ERROR"}"#, kind: .failed),
        .init(tool: .antigravity, event: "PreToolUse", json: "{}", kind: .needsYou(.question)),
        .init(tool: .copilot, event: "notification", json: #"{"notification_type":"elicitation_dialog"}"#, kind: .needsYou(.question)),
        .init(tool: .copilot, event: "notification", json: #"{"notification_type":"shell_completed"}"#, kind: nil),
        .init(tool: .copilot, event: "sessionEnd", json: #"{"reason":"error"}"#, kind: .failed),
        .init(tool: .copilot, event: "sessionEnd", json: #"{"reason":"complete"}"#, kind: .ended),
        .init(tool: .copilot, event: "agentStop", json: "{}", kind: .finished),
        .init(tool: .copilot, event: "errorOccurred", json: #"{"recoverable":true}"#, kind: nil),
    ]

    @Test(arguments: cases) func readsEachEvent(_ example: Case) {
        let adapter = Adapters.adapter(for: example.tool)
        let signal = adapter.signal(event: example.event, payload: Payload(Data(example.json.utf8)), context: .init(date: start))
        #expect(signal?.kind == example.kind)
    }

    @Test func onlyTheFolderNameIsKept() throws {
        let json = #"{"session_id":"s","cwd":"/Users/me/work/map-tiles","prompt":"PRIVATE","last_assistant_message":"PRIVATE","transcript_path":"/PRIVATE"}"#
        for tool in Tool.allCases {
            for event in ["Stop", "agentStop", "UserPromptSubmit"] {
                guard let signal = Adapters.adapter(for: tool).signal(event: event, payload: Payload(Data(json.utf8)), context: .init(date: start)) else { continue }
                let text = String(decoding: try JSONEncoder().encode(signal), as: UTF8.self)
                #expect(!text.contains("PRIVATE") && !text.contains("/Users") && !text.contains("work"))
                #expect(signal.folder == "map-tiles")
            }
        }
    }
}

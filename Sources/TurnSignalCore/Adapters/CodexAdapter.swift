import Foundation

/// Codex, in the terminal and the app. Hooks: https://learn.chatgpt.com/docs/hooks.md
public struct CodexAdapter: ToolAdapter {
    public let tool = Tool.codex
    public let abilities = Abilities(
        finished: true, question: true, permission: true, failed: false, started: true,
        note: "Codex asks you to trust new hooks once. Open Codex, type /hooks, and trust the Turn Signal entries.")

    public init() {}

    public func signal(event: String, payload: Payload, context: HookContext) -> Signal? {
        let kind: SignalKind
        switch event {
        case "UserPromptSubmit": kind = .started
        case "PermissionRequest": kind = .needsYou(.permission)
        case "PreToolUse":
            guard payload.string("tool_name") == "request_user_input" else { return nil }
            kind = .needsYou(.question)
        case "PostToolUse":
            guard payload.string("agent_id") == nil else { return nil }
            kind = .resumed
        case "Stop": kind = .finished
        case "Interrupt": kind = .interrupted
        default: return nil
        }
        return make(kind, payload, context, session: payload.string("session_id"), turn: payload.string("turn_id"))
    }

    public func plan(in locations: Locations) -> HookPlan {
        HookPlan(
            tool: tool, file: locations.codexFolder.appending(path: "hooks.json"), layout: .sharedEvents,
            hooks: [
                Hook("UserPromptSubmit"),
                Hook("PermissionRequest"),
                Hook("PreToolUse", matcher: "^request_user_input$"),
                Hook("PostToolUse", onlyWhileWaiting: true),
                Hook("Stop", isLast: true),
                Hook("Interrupt", isLast: true),
            ], runsInBackground: true, timeoutKey: "timeout")
    }

    public func blocks(in locations: Locations) -> [HookBlock] {
        var found: [HookBlock] = []
        for file in locations.codexPolicyFiles where TOMLFlags(at: file).isSet("allow_managed_hooks_only", to: "true") {
            found.append(.policy(file))
        }
        let own = locations.codexFolder.appending(path: "config.toml")
        let flags = TOMLFlags(at: own)
        if flags.isSet("features.hooks", to: "false") { found.append(.turnedOff(own)) }
        return found
    }
}

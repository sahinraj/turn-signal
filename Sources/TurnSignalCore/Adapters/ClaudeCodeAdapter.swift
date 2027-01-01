import Foundation

/// Claude Code. Hooks: https://code.claude.com/docs/en/hooks
public struct ClaudeCodeAdapter: ToolAdapter {
    public let tool = Tool.claudeCode
    public let abilities = Abilities(finished: true, question: true, permission: true, failed: true, started: true)

    public init() {}

    static let notices = "permission_prompt|elicitation_dialog|elicitation_url_dialog|agent_needs_input"

    public func signal(event: String, payload: Payload, context: HookContext) -> Signal? {
        let session = payload.string("session_id")
        func signal(_ kind: SignalKind) -> Signal { make(kind, payload, context, session: session) }
        switch event {
        case "UserPromptSubmit": return signal(.started)
        case "PreToolUse": return payload.string("tool_name") == "AskUserQuestion" ? signal(.needsYou(.question)) : nil
        case "Notification":
            switch payload.string("notification_type") {
            case "permission_prompt": return signal(.needsYou(.permission))
            case "elicitation_dialog", "elicitation_url_dialog": return signal(.needsYou(.question))
            case "agent_needs_input": return signal(.needsYou(.attention))
            default: return nil
            }
        case "PostToolUse":
            // A subagent can keep working while another one waits for a person. Only the main agent going on counts.
            return payload.string("agent_id") == nil ? signal(.resumed) : nil
        case "Stop": return signal(.finished)
        case "StopFailure": return signal(.failed)
        case "SessionEnd": return signal(.ended)
        default: return nil
        }
    }

    public func plan(in locations: Locations) -> HookPlan {
        var hooks = [
            Hook("UserPromptSubmit"),
            Hook("PreToolUse", matcher: "AskUserQuestion"),
            Hook("Notification", matcher: Self.notices),
            Hook("PostToolUse", onlyWhileWaiting: true),
            Hook("Stop", isLast: true),
            Hook("SessionEnd", isLast: true),
        ]
        // Versions before this event ignore the whole settings file when it names one they don't know.
        if let version = locations.toolVersion(.claudeCode), version >= Self.stopFailureVersion {
            hooks.append(Hook("StopFailure", isLast: true))
        }
        return HookPlan(
            tool: tool, file: locations.claudeFolder.appending(path: "settings.json"), layout: .sharedEvents,
            hooks: hooks, runsInBackground: true, timeoutKey: "timeout")
    }

    static let stopFailureVersion = ToolVersion(2, 1, 78)

    public func blocks(in locations: Locations) -> [HookBlock] {
        var found: [HookBlock] = []
        let managed = locations.managedFolder.appending(path: "ClaudeCode/managed-settings.json")
        let own = locations.claudeFolder.appending(path: "settings.json")
        if let policy = JSONFile.object(at: managed) {
            if policy["allowManagedHooksOnly"] as? Bool == true || policy["disableAllHooks"] as? Bool == true {
                found.append(.policy(managed))
            }
        }
        if JSONFile.object(at: own)?["disableAllHooks"] as? Bool == true { found.append(.turnedOff(own)) }
        return found
    }
}

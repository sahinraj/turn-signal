import Foundation

/// GitHub Copilot CLI, and Copilot in VS Code, which reads the same folder.
/// Hooks: https://docs.github.com/en/copilot/reference/hooks-configuration
public struct CopilotAdapter: ToolAdapter {
    public let tool = Tool.copilot
    public let abilities = Abilities(
        finished: true, question: true, permission: true, failed: true, started: true,
        note: "Full alerts in Copilot CLI. VS Code reports finished, and its support for the rest is still in preview. "
            + "Copilot for Xcode has no hooks, so it can't report anything.")

    public init() {}

    public func signal(event: String, payload: Payload, context: HookContext) -> Signal? {
        let kind: SignalKind
        switch event {
        case "userPromptSubmitted": kind = .started
        case "notification":
            switch payload.string("notification_type") {
            case "permission_prompt": kind = .needsYou(.permission)
            case "elicitation_dialog": kind = .needsYou(.question)
            default: return nil
            }
        case "postToolUse": kind = .resumed
        case "agentStop": kind = .finished
        case "errorOccurred":
            // Copilot retries most errors itself.
            guard payload.bool("recoverable") == false else { return nil }
            kind = .failed
        // Copilot also calls an error it gives up on "recoverable". The reason it ended is what tells.
        case "sessionEnd": kind = payload.string("reason") == "error" ? .failed : .ended
        default: return nil
        }
        return make(kind, payload, context, session: payload.string("sessionId", "session_id"))
    }

    public func plan(in locations: Locations) -> HookPlan {
        HookPlan(
            tool: tool, file: locations.copilotFolder.appending(path: "hooks/turnsignal.json"), layout: .ownFile,
            hooks: [
                Hook("userPromptSubmitted"),
                Hook("notification", matcher: "permission_prompt|elicitation_dialog"),
                Hook("postToolUse", onlyWhileWaiting: true),
                Hook("agentStop"),
                Hook("errorOccurred"),
                Hook("sessionEnd"),
            ], runsInBackground: false, timeoutKey: "timeoutSec")
    }

    public func blocks(in locations: Locations) -> [HookBlock] { [] }
}

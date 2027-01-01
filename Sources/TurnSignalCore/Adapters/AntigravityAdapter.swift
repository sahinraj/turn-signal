import Foundation

/// Google Antigravity: the app, the IDE and the command line share one file.
/// Hooks: https://antigravity.google/docs/hooks
public struct AntigravityAdapter: ToolAdapter {
    public let tool = Tool.antigravity
    public let abilities = Abilities(
        finished: true, question: true, permission: false, failed: true, started: false,
        note: "Antigravity has no hook for permission prompts, so those can't reach you.")
    /// An empty object lets Antigravity carry on as it would have.
    public let reply = "{}"

    public init() {}

    public func signal(event: String, payload: Payload, context: HookContext) -> Signal? {
        let session = payload.string("conversationId")
        // A helper agent finishing isn't the person's task finishing.
        if let root = payload.string("rootConversationId"), let session, root != session { return nil }
        let kind: SignalKind
        switch event {
        case "PreToolUse": kind = .needsYou(.question)
        case "PostToolUse": kind = .resumed
        case "Stop":
            // Work still going in the background means it isn't over.
            if payload.bool("fullyIdle") == false { return nil }
            switch payload.string("terminationReason") {
            case "ERROR": kind = .failed
            case "USER_CANCELED": kind = .interrupted
            default: kind = .finished
            }
        default: return nil
        }
        return make(kind, payload, context, session: session)
    }

    public func plan(in locations: Locations) -> HookPlan {
        HookPlan(
            tool: tool, file: locations.geminiFolder.appending(path: "config/hooks.json"), layout: .namedEntry,
            hooks: [
                Hook("PreToolUse", matcher: "ask_question"),
                Hook("PostToolUse", matcher: "ask_question"),
                Hook("Stop"),
            ], runsInBackground: false, timeoutKey: "timeout")
    }

    public func blocks(in locations: Locations) -> [HookBlock] { [] }
}

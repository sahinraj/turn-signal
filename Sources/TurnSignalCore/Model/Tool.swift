/// A coding agent the app can listen to.
public enum Tool: String, Codable, CaseIterable, Sendable, Hashable {
    case claudeCode = "claude-code"
    case codex
    case antigravity
    case copilot

    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .copilot: "Copilot"
        }
    }
}

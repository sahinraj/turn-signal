import Foundation

/// Why an agent is waiting.
public enum WaitReason: String, Codable, Sendable {
    case permission
    case question
    case attention

    public var label: String {
        switch self {
        case .permission: "permission"
        case .question: "question"
        case .attention: "attention"
        }
    }
}

/// What happened in a session.
public enum SignalKind: Codable, Sendable, Equatable {
    /// A turn began.
    case started
    /// The agent is waiting for a person.
    case needsYou(WaitReason)
    /// The agent went on after waiting.
    case resumed
    /// The turn ended.
    case finished
    /// The turn ended on an error.
    case failed
    /// The person stopped the turn.
    case interrupted
    /// The session closed.
    case ended
}

/// Where the session runs, so the app can bring it forward.
public struct Host: Codable, Sendable, Equatable {
    /// The app that owns the terminal or window, such as `com.apple.Terminal`.
    public var bundleIdentifier: String?
    /// The id the terminal gives its own tab or window.
    public var terminalSession: String?

    public init(bundleIdentifier: String? = nil, terminalSession: String? = nil) {
        self.bundleIdentifier = bundleIdentifier
        self.terminalSession = terminalSession
    }
}

/// One thing a tool reported.
///
/// This is everything the helper keeps. There is no field for a prompt, an answer, a command or a path,
/// so none of them can reach a file or a message.
public struct Signal: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var tool: Tool
    public var kind: SignalKind
    public var session: String
    /// The tool's own id for the turn, used to drop repeats.
    public var turn: String?
    /// The last part of the working folder. Shown on the Mac, and sent only if the person asks for it.
    public var folder: String?
    public var date: Date
    public var host: Host
    /// The agent's process, if the helper was told.
    public var process: Int32?

    public init(
        id: UUID = UUID(), tool: Tool, kind: SignalKind, session: String, turn: String? = nil,
        folder: String? = nil, date: Date, host: Host = Host(), process: Int32? = nil
    ) {
        self.id = id
        self.tool = tool
        self.kind = kind
        self.session = session
        self.turn = turn
        self.folder = folder
        self.date = date
        self.host = host
        self.process = process
    }
}

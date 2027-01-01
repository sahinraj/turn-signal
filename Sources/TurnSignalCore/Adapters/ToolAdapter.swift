import Foundation

/// A hook the app adds to a tool's own settings.
public struct Hook: Sendable, Equatable {
    /// The tool's name for the event.
    public var event: String
    public var matcher: String?
    /// The event runs for every tool call, so the shell only starts the helper when the tool is waiting.
    public var onlyWhileWaiting: Bool
    /// The tool may quit right after this event, and would take a background hook with it. So it waits for the helper,
    /// which takes a few thousandths of a second and gives up after one second.
    public var isLast: Bool

    public init(_ event: String, matcher: String? = nil, onlyWhileWaiting: Bool = false, isLast: Bool = false) {
        self.event = event
        self.matcher = matcher
        self.onlyWhileWaiting = onlyWhileWaiting
        self.isLast = isLast
    }
}

/// What a tool can tell us. Shown in the app, so nobody waits for an alert that can't come.
public struct Abilities: Sendable, Equatable {
    public var finished: Bool
    public var question: Bool
    public var permission: Bool
    public var failed: Bool
    /// Reports when a turn starts, which "running" and "skip short tasks" need.
    public var started: Bool
    public var note: String?
}

/// Everything the app knows about one tool. To add a tool, add a case to ``Tool`` and one of these.
public protocol ToolAdapter: Sendable {
    var tool: Tool { get }
    var abilities: Abilities { get }
    /// Turns one hook call into a signal, or nil if it's nothing a person needs to hear about.
    func signal(event: String, payload: Payload, context: HookContext) -> Signal?
    /// What the helper prints. Most tools want nothing.
    var reply: String { get }
    /// The hook file and the entries to put in it.
    func plan(in locations: Locations) -> HookPlan
    /// Reasons the tool's owner or the company has turned hooks off.
    func blocks(in locations: Locations) -> [HookBlock]
}

extension ToolAdapter {
    public var reply: String { "" }
}

public enum Adapters {
    public static let all: [any ToolAdapter] = [
        ClaudeCodeAdapter(), CodexAdapter(), AntigravityAdapter(), CopilotAdapter(),
    ]

    public static func adapter(for tool: Tool) -> any ToolAdapter {
        // Every case has an adapter; the tests check it.
        all.first { $0.tool == tool }!
    }
}

/// What the helper knows besides the payload.
public struct HookContext: Sendable {
    public var date: Date
    public var host: Host
    public var process: Int32?

    public init(date: Date, host: Host = Host(), process: Int32? = nil) {
        self.date = date
        self.host = host
        self.process = process
    }
}

/// The JSON a tool hands to its hook, read field by field.
public struct Payload {
    private let fields: [String: Any]

    public init(_ data: Data) {
        fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    public func string(_ names: String...) -> String? {
        for name in names { if let value = fields[name] as? String, !value.isEmpty { return value } }
        return nil
    }

    public func bool(_ name: String) -> Bool? { fields[name] as? Bool }

    /// The last part of the working folder, and nothing above it.
    public var folder: String? {
        guard let path = string("cwd") else { return nil }
        let name = (path as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? nil : String(name.prefix(80))
    }
}

extension ToolAdapter {
    func make(_ kind: SignalKind, _ payload: Payload, _ context: HookContext, session: String?, turn: String? = nil)
        -> Signal
    {
        Signal(
            tool: tool, kind: kind, session: session ?? "unknown", turn: turn, folder: payload.folder,
            date: context.date, host: context.host, process: context.process)
    }
}

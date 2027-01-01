import Foundation

/// What the helper does when a tool calls it. Kept here so the tests can run it without a process.
public struct HookCall {
    public var folder: Folder
    public var now: Date

    public init(folder: Folder, now: Date) {
        self.folder = folder
        self.now = now
    }

    /// Records the signal and returns what to print, and whether the app should be woken.
    public func run(arguments: [String], input: Data, environment: [String: String]) -> (reply: String, signal: Signal?) {
        guard arguments.count >= 2, let tool = Tool(rawValue: arguments[0]) else { return ("", nil) }
        let adapter = Adapters.adapter(for: tool)
        let context = HookContext(
            date: now, host: Self.host(from: environment),
            process: arguments.count > 2 ? Int32(arguments[2]) : nil)
        guard let signal = adapter.signal(event: arguments[1], payload: Payload(input), context: context) else {
            return (adapter.reply, nil)
        }
        WaitingMarks(folder: folder).update(for: signal)
        try? Spool(folder: folder).add(signal)
        return (adapter.reply, signal)
    }

    static func host(from environment: [String: String]) -> Host {
        Host(
            bundleIdentifier: environment["__CFBundleIdentifier"],
            terminalSession: environment["ITERM_SESSION_ID"] ?? environment["TERM_SESSION_ID"])
    }

    /// Whether a signal is worth opening the app for, if it's closed.
    public func shouldOpenApp(for signal: Signal) -> Bool {
        switch signal.kind {
        case .needsYou, .finished, .failed: break
        default: return false
        }
        // The app writes this when the person quits it, or when they turn the setting off.
        if folder.exists("stay-closed") { return false }
        guard let text = folder.read("app.pid").map({ String(decoding: $0, as: UTF8.self) }),
            let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return true }
        return !ProcessCheck.isRunning(pid)
    }
}

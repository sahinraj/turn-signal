import Foundation

/// One line on the Health page.
public struct HealthCheck: Sendable, Equatable, Identifiable {
    public enum Status: String, Sendable { case good, note, problem }

    /// What the button next to the line does.
    public enum Fix: Sendable, Equatable {
        case installHelper
        case connect(Tool)
        case repair(Tool)
        case showFile(URL)
        case setAddress
        case openLoginItems
    }

    public var id: String
    public var title: String
    public var status: Status
    public var detail: String
    public var fix: Fix?
}

/// What the app found out about itself. Gathering it and judging it are separate so the judging can be tested.
public struct HealthFacts: Sendable {
    public struct ToolFacts: Sendable {
        public var state: HookState
        public var blocks: [HookBlock]
        public var lastHeard: Date?

        public init(state: HookState, blocks: [HookBlock] = [], lastHeard: Date? = nil) {
            (self.state, self.blocks, self.lastHeard) = (state, blocks, lastHeard)
        }
    }

    public enum LoginItem: Sendable { case on, off, needsApproval }

    public var helperIsCurrent: Bool
    public var tools: [Tool: ToolFacts]
    public var hasAddress: Bool
    public var refusal: Int?
    public var queued: Int
    public var oldestQueued: Date?
    public var lastDelivery: Date?
    public var lastFailure: Date?
    public var loginItem: LoginItem

    public init(
        helperIsCurrent: Bool, tools: [Tool: ToolFacts], hasAddress: Bool, outbox: Outbox, loginItem: LoginItem
    ) {
        self.helperIsCurrent = helperIsCurrent
        self.tools = tools
        self.hasAddress = hasAddress
        refusal = outbox.refusal
        queued = outbox.count
        oldestQueued = outbox.oldest
        lastDelivery = outbox.lastDelivery
        lastFailure = outbox.lastFailure
        self.loginItem = loginItem
    }
}

public enum Health {
    public static func checks(_ facts: HealthFacts, now: Date) -> [HealthCheck] {
        [helper(facts)]
            + Tool.allCases.compactMap { tool in facts.tools[tool].map { check(tool, $0, now: now) } }
            + [teams(facts, now: now), queue(facts, now: now), loginItem(facts)]
    }

    /// "One thing to fix"
    public static func summary(_ checks: [HealthCheck]) -> String {
        switch checks.count(where: { $0.status == .problem }) {
        case 0: "Everything works"
        case 1: "One thing to fix"
        case let count: "\(count) things to fix"
        }
    }

    /// Plain text to paste into a bug report. It's built from the same lines, which never hold an address, a folder
    /// name or a session id; file paths are left out here.
    public static func report(_ facts: HealthFacts, system: String, now: Date) -> String {
        let lines = checks(facts, now: now).map { check in
            "[\(check.status.rawValue)] \(check.title): \(check.detail)"
        }
        return (["Turn Signal \(TurnSignal.version), \(system)"] + lines).joined(separator: "\n") + "\n"
    }

    // MARK: Lines

    private static func helper(_ facts: HealthFacts) -> HealthCheck {
        facts.helperIsCurrent
            ? HealthCheck(id: "helper", title: "Helper", status: .good, detail: "Installed and up to date")
            : HealthCheck(
                id: "helper", title: "Helper", status: .problem,
                detail: "The small program your tools call is missing or out of date", fix: .installHelper)
    }

    private static func check(_ tool: Tool, _ facts: HealthFacts.ToolFacts, now: Date) -> HealthCheck {
        var check = HealthCheck(id: tool.rawValue, title: tool.displayName, status: .good, detail: "")
        switch facts.state {
        case .notFound:
            (check.status, check.detail) = (.note, "Not found on this Mac")
            return check
        case .notConnected:
            (check.status, check.detail, check.fix) = (.note, "Found, not connected", .connect(tool))
            return check
        case .needsRepair:
            (check.status, check.fix) = (.problem, .repair(tool))
            check.detail = "Some of its hooks are gone or changed, probably after an update"
            return check
        case .unreadable(let file, let line):
            (check.status, check.fix) = (.problem, .showFile(file))
            check.detail = "Its settings file has a mistake on line \(line), so it was left alone"
            return check
        case .connected: break
        }
        switch facts.blocks.first {
        case .policy:
            check.status = .problem
            check.detail = "Whoever manages this Mac allows only their own hooks. They'd have to allow this one"
            return check
        case .turnedOff(let file):
            (check.status, check.fix) = (.problem, .showFile(file))
            check.detail = "Hooks are turned off in its settings"
            return check
        case nil: break
        }
        if let heard = facts.lastHeard {
            check.detail = "Last heard from \(ago(heard, now))"
        } else {
            check.status = .note
            check.detail = tool == .codex
                ? "Connected. In Codex, type /hooks and trust Turn Signal once, then run anything"
                : "Connected, and hasn't reported anything yet. Start a new session to try it"
        }
        return check
    }

    private static func teams(_ facts: HealthFacts, now: Date) -> HealthCheck {
        var check = HealthCheck(id: "teams", title: "Microsoft Teams", status: .good, detail: "")
        if !facts.hasAddress {
            (check.status, check.detail, check.fix) = (.problem, "No address yet, so nothing reaches your phone", .setAddress)
        } else if let status = facts.refusal {
            (check.status, check.fix) = (.problem, .setAddress)
            check.detail = "Teams turned the address down (\(status)). Make a new one in Workflows and paste it here"
        } else if let failure = facts.lastFailure, failure > facts.lastDelivery ?? .distantPast {
            (check.status, check.detail) = (.note, "Couldn't be reached \(ago(failure, now)). Trying again by itself")
        } else if let sent = facts.lastDelivery {
            check.detail = "Last message accepted \(ago(sent, now))"
        } else {
            (check.status, check.detail) = (.note, "Nothing sent yet. Send a test to check your phone")
        }
        return check
    }

    private static func queue(_ facts: HealthFacts, now: Date) -> HealthCheck {
        guard facts.queued > 0, let oldest = facts.oldestQueued else {
            return HealthCheck(id: "queue", title: "Waiting to be sent", status: .good, detail: "Nothing")
        }
        let words = facts.queued == 1 ? "1 message, since" : "\(facts.queued) messages, the oldest from"
        return HealthCheck(id: "queue", title: "Waiting to be sent", status: .note, detail: "\(words) \(ago(oldest, now))")
    }

    private static func loginItem(_ facts: HealthFacts) -> HealthCheck {
        var check = HealthCheck(id: "login", title: "Open at login", status: .good, detail: "On")
        switch facts.loginItem {
        case .on: break
        case .off: check.detail = "Off"; check.status = .note
        case .needsApproval:
            (check.status, check.fix) = (.problem, .openLoginItems)
            check.detail = "macOS is waiting for you to allow it in Login Items"
        }
        return check
    }

    public static func ago(_ date: Date, _ now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        return switch seconds {
        case ..<60: "just now"
        case ..<3600: "\(seconds / 60) min ago"
        case ..<86_400: "\(seconds / 3600) h ago"
        case ..<172_800: "yesterday"
        default: "\(seconds / 86_400) days ago"
        }
    }
}

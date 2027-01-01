import Foundation

/// One conversation in one tool, and where it stands.
public struct Session: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable { case running, waiting, finished, failed }

    public struct Key: Codable, Sendable, Hashable {
        public var tool: Tool
        public var session: String
    }

    public var id: Key { Key(tool: tool, session: session) }
    public var tool: Tool
    public var session: String
    public var status: Status
    public var reason: WaitReason?
    public var folder: String?
    /// When it got its current status.
    public var since: Date
    /// When the turn began, for tools that say so.
    public var turnStarted: Date?
    public var host = Host()
    public var process: Int32?

    /// The date of the last signal, so a late one can't undo a newer one.
    var lastSignal: Date
    var lastTurn: String?
    /// The process was seen running well after it reported, so its end means something.
    var processConfirmed = false
    /// An alert that hasn't gone out yet.
    var pending: PendingAlert?
    /// When the last message about the current wait went out.
    var lastAlert: Date?
    var reminders = 0
}

struct PendingAlert: Codable, Sendable, Equatable {
    var entry: UUID
    var event: AlertEvent
    /// Don't send before this.
    var due: Date
}

public enum AlertEvent: String, Codable, Sendable, CaseIterable { case needsYou, finished, failed }

/// A line in the history.
public struct HistoryEntry: Codable, Sendable, Equatable, Identifiable {
    public enum Outcome: String, Codable, Sendable {
        /// Waiting for the grace period, the end of a pause, or the network.
        case waiting
        case sent
        /// The person got there before the message did.
        case answered
        /// The turn was too short to mention.
        case shortTask
        /// The person was at the Mac, and only wants messages when away.
        case atTheMac
        /// Switched off in the tool's settings.
        case switchedOff
        /// Too old by the time it could go.
        case expired
    }

    public var id: UUID
    public var tool: Tool
    public var event: AlertEvent
    public var reason: WaitReason?
    public var folder: String?
    public var date: Date
    public var outcome: Outcome
}

/// A message on its way. The words are made when it's sent, so they fit what is still true.
public struct Alert: Codable, Sendable, Equatable, Identifiable {
    public enum Purpose: String, Codable, Sendable { case news, reminder, test }

    public struct Item: Codable, Sendable, Equatable {
        public var entry: UUID
        public var key: Session.Key
        public var event: AlertEvent
        public var reason: WaitReason?
        public var folder: String?

        public init(entry: UUID, key: Session.Key, event: AlertEvent, reason: WaitReason? = nil, folder: String? = nil) {
            (self.entry, self.key, self.event, self.reason, self.folder) = (entry, key, event, reason, folder)
        }
    }

    public var id: UUID
    public var purpose: Purpose
    public var items: [Item]
    public var created: Date

    public init(id: UUID = UUID(), purpose: Purpose, items: [Item], created: Date) {
        (self.id, self.purpose, self.items, self.created) = (id, purpose, items, created)
    }
}

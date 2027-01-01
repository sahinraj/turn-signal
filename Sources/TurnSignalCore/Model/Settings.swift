import Foundation

/// How much a message says.
public enum Detail: String, Codable, Sendable, CaseIterable {
    case toolOnly
    case reason
    case reasonAndFolder
}

public enum SendRule: String, Codable, Sendable, CaseIterable {
    case always
    case whenAway
}

public struct ToolSettings: Codable, Sendable, Equatable {
    public var needsYou = true
    public var finished = true
    public var failed = true
    public init() {}
}

/// A daily window in which alerts are held.
public struct QuietHours: Codable, Sendable, Equatable {
    public var isOn = false
    /// Minutes after midnight.
    public var start = 22 * 60
    public var end = 7 * 60
    /// Weekdays the window starts on, 1 for Sunday to 7 for Saturday.
    public var days: Set<Int> = Set(1...7)
    public init() {}

    public func contains(_ date: Date, calendar: Calendar) -> Bool {
        guard isOn, start != end else { return false }
        let parts = calendar.dateComponents([.hour, .minute, .weekday], from: date)
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        let today = parts.weekday ?? 1
        if start < end { return days.contains(today) && minute >= start && minute < end }
        // The window crosses midnight, so the early part belongs to the day before.
        if minute >= start { return days.contains(today) }
        return minute < end && days.contains(today == 1 ? 7 : today - 1)
    }
}

public struct Settings: Codable, Sendable, Equatable {
    public var tools: [String: ToolSettings] = Dictionary(
        uniqueKeysWithValues: Tool.allCases.map { ($0.rawValue, ToolSettings()) })
    public var sendRule = SendRule.always
    /// Minutes without input that count as away.
    public var awayAfterMinutes = 5
    /// Seconds to wait before sending while the person is at the Mac.
    public var graceSeconds = 20
    public var followMe = true
    /// Minutes between reminders. Zero turns them off.
    public var reminderMinutes = 10
    public var reminderLimit = 3
    /// Alerts this close together become one message. Zero turns grouping off.
    public var groupSeconds = 15
    /// Turns shorter than this don't say "finished". Zero alerts for all of them.
    public var shortTaskSeconds = 60
    public var quietHours = QuietHours()
    public var detail = Detail.toolOnly
    public var openWhenNeeded = true
    public var showCount = true
    public var needsYouSound = "signal-up"
    public var finishedSound = "signal-down"
    public var soundVolume = 0.8
    public var checkForUpdates = false
    public var finishedSetup = false

    public init() {}

    public func settings(for tool: Tool) -> ToolSettings { tools[tool.rawValue] ?? ToolSettings() }
}

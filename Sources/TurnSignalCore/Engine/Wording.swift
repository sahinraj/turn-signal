import Foundation

/// Turns an alert into the one line people read on their phone.
public enum Wording {
    public static func text(for alert: Alert, detail: Detail) -> String {
        if alert.purpose == .test { return "Test from Turn Signal. If your phone rang, you're set." }
        let items = alert.items
        let needs = items.filter { $0.event == .needsYou }
        let others = items.filter { $0.event != .needsYou }
        if needs.isEmpty { return sentence(others, detail) }
        let first = alert.purpose == .reminder ? reminder(needs, detail) : sentence(needs, detail)
        guard !others.isEmpty else { return first }
        return "\(first). \(others.count) \(others.count == 1 ? "other" : "others") \(verb(others))"
    }

    /// What a message would look like, for the settings.
    public static func example(_ detail: Detail) -> String {
        let key = Session.Key(tool: .codex, session: "")
        let item = Alert.Item(entry: UUID(), key: key, event: .needsYou, reason: .permission, folder: "weather-kit")
        return text(for: Alert(purpose: .news, items: [item], created: .distantPast), detail: detail)
    }

    private static func reminder(_ items: [Alert.Item], _ detail: Detail) -> String {
        items.count == 1
            ? one(items[0], detail, verb: "still needs you")
            : "\(items.count) agents still need you: \(names(items))"
    }

    private static func sentence(_ items: [Alert.Item], _ detail: Detail) -> String {
        if items.count == 1 { return one(items[0], detail, verb: verb(items)) }
        return "\(items.count) agents \(verb(items)): \(names(items))"
    }

    private static func one(_ item: Alert.Item, _ detail: Detail, verb: String) -> String {
        var text = "\(item.key.tool.displayName) \(verb)"
        if detail != .toolOnly, let reason = item.reason, reason != .attention { text += ": \(reason.label)" }
        if detail == .reasonAndFolder, let folder = item.folder { text += " in \(clean(folder))" }
        return text
    }

    private static func verb(_ items: [Alert.Item]) -> String {
        let events = Set(items.map(\.event))
        if events == [.needsYou] { return items.count == 1 ? "needs you" : "need you" }
        if events == [.failed] { return "stopped on an error" }
        return events.contains(.failed) ? "finished or stopped" : "finished"
    }

    /// "Codex, Claude Code (2)"
    private static func names(_ items: [Alert.Item]) -> String {
        Tool.allCases.compactMap { tool in
            let count = items.count { $0.key.tool == tool }
            return count == 0 ? nil : count == 1 ? tool.displayName : "\(tool.displayName) (\(count))"
        }.joined(separator: ", ")
    }

    /// A folder can be named anything, and chat apps read some characters as formatting or links.
    static func clean(_ name: String) -> String {
        String(name.filter { $0.isLetter || $0.isNumber || " ._-".contains($0) }.prefix(40))
    }
}

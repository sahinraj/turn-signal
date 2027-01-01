import Foundation

/// The hook file for one tool, and what goes in it.
public struct HookPlan: Sendable, Equatable {
    public enum Layout: Sendable {
        /// `{"hooks": {"Event": [{"matcher", "hooks": [...]}]}}`, shared with the person's own hooks.
        case sharedEvents
        /// `{"turnsignal": {"Event": [...]}}`, one named entry among others.
        case namedEntry
        /// A file that is only ours.
        case ownFile
    }

    public var tool: Tool
    public var file: URL
    public var layout: Layout
    public var hooks: [Hook]
    /// The tool can run the hook without waiting for it.
    public var runsInBackground: Bool
    public var timeoutKey: String

    static let entryName = "turnsignal"
    /// Present in every command the app writes, and how it finds them again.
    static let marker = "turnsignal-hook"

    /// Seconds. The helper gives up after one, and Codex allows three at most for some events.
    static let timeout = 3

    /// The shell line a tool runs.
    ///
    /// It does nothing if the helper is gone, so deleting the app never leaves a tool with an error. It must not change
    /// between versions: Codex ties its trust to the exact text.
    func command(for hook: Hook) -> String {
        let helper = "\"$HOME/.turnsignal/bin/\(Self.marker)\""
        let run = "\(helper) \(tool.rawValue) \(hook.event) $PPID"
        if hook.onlyWhileWaiting {
            return "[ ! -d \"$HOME/.turnsignal/waiting/\(tool.rawValue)\" ] || \(run)"
        }
        return "[ ! -x \(helper) ] || \(run)"
    }

    func handler(for hook: Hook) -> JSONValue {
        var members: [JSONValue.Member] = [
            .init("type", .string("command")), .init("command", .string(command(for: hook))),
        ]
        if runsInBackground, !hook.isLast { members.append(.init("async", .bool(true))) }
        members.append(.init(timeoutKey, .int(Self.timeout)))
        return .object(members)
    }

    /// One entry in an event's list.
    func entry(for hook: Hook) -> JSONValue {
        switch layout {
        case .sharedEvents: return group(hook)
        case .namedEntry:
            // Antigravity only wraps tool events in a matcher group.
            return hook.matcher == nil ? handler(for: hook) : group(hook)
        case .ownFile:
            guard case .object(var members) = handler(for: hook) else { return .null }
            if let matcher = hook.matcher { members.insert(.init("matcher", .string(matcher)), at: 0) }
            return .object(members)
        }
    }

    private func group(_ hook: Hook) -> JSONValue {
        var members: [JSONValue.Member] = []
        if let matcher = hook.matcher { members.append(.init("matcher", .string(matcher))) }
        members.append(.init("hooks", .array([handler(for: hook)])))
        return .object(members)
    }

    /// Every event with its list, for the layouts that are written whole.
    var allEvents: JSONValue {
        .object(hooks.map { .init($0.event, .array([entry(for: $0)])) })
    }

    // MARK: Editing a file

    /// The file with our entries in it, and everything else as it was.
    func adding(to original: [UInt8]?) throws(JSONSyntaxError) -> [UInt8] {
        if layout == .ownFile {
            let whole = JSONValue.object([.init("version", .int(1)), .init("hooks", allEvents)])
            return Array((whole.text(indent: "  ", level: 0) + "\n").utf8)
        }
        var text = try JSONText(Self.contents(original))
        guard text.root.isObject else { throw JSONSyntaxError(line: 1) }
        try remove(from: &text)
        switch layout {
        case .namedEntry:
            try text.insert(Self.entryName, allEvents, at: [])
        default:
            if text.root.member("hooks") == nil { try text.insert("hooks", .object([]), at: []) }
            guard let hooksNode = text.root.member("hooks"), hooksNode.isObject else {
                throw JSONSyntaxError(line: text.line(of: text.root.member("hooks")?.start ?? 0))
            }
            for hook in hooks {
                let path: [JSONText.Step] = [.key("hooks"), .key(hook.event)]
                if let list = text.node(at: path) {
                    guard list.elements != nil else { throw JSONSyntaxError(line: text.line(of: list.start)) }
                    try text.append(entry(for: hook), at: path)
                } else {
                    try text.insert(hook.event, .array([entry(for: hook)]), at: [.key("hooks")])
                }
            }
        }
        return text.bytes
    }

    /// The file without our entries. Nil means nothing is left, so the file can go.
    func removing(from current: [UInt8]) throws(JSONSyntaxError) -> [UInt8]? {
        if layout == .ownFile { return nil }
        var text = try JSONText(Self.contents(current))
        try remove(from: &text)
        return text.root.isEmpty ? nil : text.bytes
    }

    private static func contents(_ bytes: [UInt8]?) -> [UInt8] {
        // A new or blank file counts as an empty one.
        guard let bytes, bytes.contains(where: { ![0x20, 0x09, 0x0A, 0x0D].contains($0) }) else { return Array("{}\n".utf8) }
        return bytes
    }

    private func remove(from text: inout JSONText) throws(JSONSyntaxError) {
        if layout == .namedEntry {
            try text.remove(at: [.key(Self.entryName)])
            return
        }
        guard case .object(let events)? = text.root.member("hooks")?.content else { return }
        var removedAny = false
        for event in events.map(\.key) {
            let list: [JSONText.Step] = [.key("hooks"), .key(event)]
            var index = 0
            var removedHere = false
            while let group = text.node(at: list + [.index(index)]) {
                let handlers = group.member("hooks")?.elements ?? []
                let ours = handlers.indices.filter { handlers[$0].member("command")?.string?.contains(Self.marker) == true }
                if ours.isEmpty {
                    index += 1
                    continue
                }
                removedHere = true
                if ours.count == handlers.count {
                    try text.remove(at: list + [.index(index)])
                } else {
                    // Someone put their own hook in our group. Theirs stays.
                    for position in ours.reversed() {
                        try text.remove(at: list + [.index(index), .key("hooks"), .index(position)])
                    }
                    index += 1
                }
            }
            if removedHere {
                removedAny = true
                if text.node(at: list)?.isEmpty == true { try text.remove(at: list) }
            }
        }
        if removedAny, text.root.member("hooks")?.isEmpty == true { try text.remove(at: [.key("hooks")]) }
    }

    /// The commands of ours that a file holds.
    func installedCommands(in bytes: [UInt8]) throws(JSONSyntaxError) -> [String] {
        let text = try JSONText(Self.contents(bytes))
        var found: [String] = []
        func walk(_ node: JSONText.Node) {
            switch node.content {
            case .object(let members): members.forEach { walk($0.value) }
            case .array(let nodes): nodes.forEach(walk)
            case .string(let value): if value.contains(Self.marker) { found.append(value) }
            case .other: break
            }
        }
        walk(text.root)
        return found
    }
}

extension JSONText {
    func line(of position: Int) -> Int { 1 + bytes[..<position].reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) } }
}

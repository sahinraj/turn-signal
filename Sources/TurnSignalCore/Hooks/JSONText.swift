import Foundation

/// A JSON value that keeps its keys in order.
public indirect enum JSONValue: Equatable, Sendable {
    case object([Member])
    case array([JSONValue])
    case string(String)
    case int(Int)
    case bool(Bool)
    case null

    public struct Member: Equatable, Sendable {
        public var key: String
        public var value: JSONValue
        public init(_ key: String, _ value: JSONValue) {
            self.key = key
            self.value = value
        }
    }

    func text(indent: String, level: Int) -> String {
        let inner = String(repeating: indent, count: level + 1)
        let outer = String(repeating: indent, count: level)
        switch self {
        case .object(let members):
            if members.isEmpty { return "{}" }
            let lines = members.map { "\(inner)\(Self.quoted($0.key)): \($0.value.text(indent: indent, level: level + 1))" }
            return "{\n\(lines.joined(separator: ",\n"))\n\(outer)}"
        case .array(let values):
            if values.isEmpty { return "[]" }
            let lines = values.map { inner + $0.text(indent: indent, level: level + 1) }
            return "[\n\(lines.joined(separator: ",\n"))\n\(outer)]"
        case .string(let value): return Self.quoted(value)
        case .int(let value): return String(value)
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        }
    }

    static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case let s where s.value < 0x20: out += String(format: "\\u%04x", Int(s.value))
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}

public struct JSONSyntaxError: Error, Equatable, Sendable {
    public var line: Int
}

/// A JSON file edited in place.
///
/// Reading a settings file and writing it back would reorder keys and lose the person's layout. This finds where
/// each value sits in the text, and changes only the characters it has to.
struct JSONText {
    private(set) var bytes: [UInt8]
    private(set) var root: Node

    indirect enum Content {
        case object([(key: String, start: Int, value: Node)])
        case array([Node])
        case string(String)
        case other
    }

    struct Node {
        var start: Int
        var end: Int
        var content: Content

        func member(_ key: String) -> Node? {
            guard case .object(let members) = content else { return nil }
            // The last one wins, as it does in the tools' own parsers.
            return members.last { $0.key == key }?.value
        }
        var elements: [Node]? {
            if case .array(let nodes) = content { return nodes }
            return nil
        }
        var string: String? {
            if case .string(let text) = content { return text }
            return nil
        }
        var isObject: Bool {
            if case .object = content { return true }
            return false
        }
        var isEmpty: Bool {
            switch content {
            case .object(let members): members.isEmpty
            case .array(let nodes): nodes.isEmpty
            default: false
            }
        }
    }

    enum Step {
        case key(String)
        case index(Int)
    }

    init(_ bytes: [UInt8]) throws(JSONSyntaxError) {
        var parser = JSONParser(bytes: bytes)
        self.bytes = bytes
        root = try parser.document()
    }

    var text: String { String(decoding: bytes, as: UTF8.self) }

    func node(at path: [Step]) -> Node? {
        var node = root
        for step in path {
            switch step {
            case .key(let key):
                guard let next = node.member(key) else { return nil }
                node = next
            case .index(let index):
                guard let all = node.elements, all.indices.contains(index) else { return nil }
                node = all[index]
            }
        }
        return node
    }

    // MARK: Editing

    /// Adds a member to the object at `path`, after the ones that are there.
    mutating func insert(_ key: String, _ value: JSONValue, at path: [Step]) throws(JSONSyntaxError) {
        guard let node = node(at: path), case .object(let members) = node.content else { return }
        let (unit, level) = layout(of: node, firstChild: members.first?.start)
        let line = JSONValue.quoted(key) + ": " + value.text(indent: unit, level: level + 1)
        try add(line, to: node, lastChildEnd: members.last?.value.end, unit: unit, level: level)
    }

    /// Adds an element to the end of the array at `path`.
    mutating func append(_ value: JSONValue, at path: [Step]) throws(JSONSyntaxError) {
        guard let node = node(at: path), case .array(let nodes) = node.content else { return }
        let (unit, level) = layout(of: node, firstChild: nodes.first?.start)
        try add(value.text(indent: unit, level: level + 1), to: node, lastChildEnd: nodes.last?.end, unit: unit, level: level)
    }

    /// Removes the member or element at `path`, with its comma and the space that came with it.
    mutating func remove(at path: [Step]) throws(JSONSyntaxError) {
        guard let last = path.last, let parent = node(at: Array(path.dropLast())) else { return }
        let spans: [(start: Int, end: Int)]
        let position: Int
        switch (parent.content, last) {
        case (.object(let members), .key(let key)):
            guard let found = members.lastIndex(where: { $0.key == key }) else { return }
            spans = members.map { ($0.start, $0.value.end) }
            position = found
        case (.array(let nodes), .index(let index)):
            guard nodes.indices.contains(index) else { return }
            spans = nodes.map { ($0.start, $0.end) }
            position = index
        default: return
        }
        let range: Range<Int>
        if spans.count == 1 {
            range = (parent.start + 1)..<(parent.end - 1)
        } else if position == 0 {
            range = spans[0].start..<spans[1].start
        } else {
            range = spans[position - 1].end..<spans[position].end
        }
        try replace(range, with: [])
    }

    private mutating func add(_ line: String, to node: Node, lastChildEnd: Int?, unit: String, level: Int)
        throws(JSONSyntaxError)
    {
        let inner = String(repeating: unit, count: level + 1)
        if let end = lastChildEnd {
            try replace(end..<end, with: Array(",\n\(inner)\(line)".utf8))
        } else {
            let outer = String(repeating: unit, count: level)
            try replace((node.start + 1)..<(node.end - 1), with: Array("\n\(inner)\(line)\n\(outer)".utf8))
        }
    }

    private mutating func replace(_ range: Range<Int>, with new: [UInt8]) throws(JSONSyntaxError) {
        bytes.replaceSubrange(range, with: new)
        var parser = JSONParser(bytes: bytes)
        root = try parser.document()
    }

    /// The file's own indent, and how deep a container sits.
    private func layout(of node: Node, firstChild: Int?) -> (unit: String, level: Int) {
        let unit = indentUnit()
        if let firstChild, let lead = leadingSpace(at: firstChild) {
            return (unit, max(0, lead.count / max(1, unit.count) - 1))
        }
        return (unit, (leadingSpace(at: node.start, anywhereOnLine: true)?.count ?? 0) / max(1, unit.count))
    }

    private func indentUnit() -> String {
        if case .object(let members) = root.content, let first = members.first, let lead = leadingSpace(at: first.start),
            !lead.isEmpty
        {
            return lead
        }
        return "  "
    }

    /// The space at the start of the line that holds `position`, or nil if something else comes before it there.
    private func leadingSpace(at position: Int, anywhereOnLine: Bool = false) -> String? {
        var start = position
        while start > 0, bytes[start - 1] != 0x0A { start -= 1 }
        if start == 0, !anywhereOnLine { return nil }
        var end = start
        while end < position, bytes[end] == 0x20 || bytes[end] == 0x09 { end += 1 }
        if end != position, !anywhereOnLine { return nil }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }
}

private struct JSONParser {
    let bytes: [UInt8]
    var position = 0
    var depth = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func document() throws(JSONSyntaxError) -> JSONText.Node {
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }
        skipSpace()
        let node = try value()
        skipSpace()
        if position != bytes.count { throw failure() }
        return node
    }

    private func failure() -> JSONSyntaxError {
        JSONSyntaxError(line: 1 + bytes[..<min(position, bytes.count)].reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) })
    }

    private var current: UInt8? { position < bytes.count ? bytes[position] : nil }

    private mutating func skipSpace() {
        while let byte = current, byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D { position += 1 }
    }

    private mutating func expect(_ byte: UInt8) throws(JSONSyntaxError) {
        guard current == byte else { throw failure() }
        position += 1
    }

    private mutating func value() throws(JSONSyntaxError) -> JSONText.Node {
        depth += 1
        defer { depth -= 1 }
        guard depth < 200 else { throw failure() }
        let start = position
        switch current {
        case UInt8(ascii: "{"):
            position += 1
            var members: [(key: String, start: Int, value: JSONText.Node)] = []
            skipSpace()
            if current != UInt8(ascii: "}") {
                while true {
                    skipSpace()
                    let keyStart = position
                    let key = try string()
                    skipSpace()
                    try expect(UInt8(ascii: ":"))
                    skipSpace()
                    members.append((key, keyStart, try value()))
                    skipSpace()
                    if current == UInt8(ascii: ",") { position += 1 } else { break }
                }
            }
            try expect(UInt8(ascii: "}"))
            return .init(start: start, end: position, content: .object(members))
        case UInt8(ascii: "["):
            position += 1
            var nodes: [JSONText.Node] = []
            skipSpace()
            if current != UInt8(ascii: "]") {
                while true {
                    skipSpace()
                    nodes.append(try value())
                    skipSpace()
                    if current == UInt8(ascii: ",") { position += 1 } else { break }
                }
            }
            try expect(UInt8(ascii: "]"))
            return .init(start: start, end: position, content: .array(nodes))
        case UInt8(ascii: "\""):
            let text = try string()
            return .init(start: start, end: position, content: .string(text))
        default:
            while let byte = current, !",]} \t\r\n".utf8.contains(byte) { position += 1 }
            let word = String(decoding: bytes[start..<position], as: UTF8.self)
            let isNumber = word.range(
                of: #"^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil
            guard isNumber || word == "true" || word == "false" || word == "null" else {
                position = start
                throw failure()
            }
            return .init(start: start, end: position, content: .other)
        }
    }

    private mutating func string() throws(JSONSyntaxError) -> String {
        let start = position
        try expect(UInt8(ascii: "\""))
        while let byte = current, byte != UInt8(ascii: "\"") {
            guard byte >= 0x20 else { throw failure() }
            position += byte == UInt8(ascii: "\\") ? 2 : 1
        }
        guard position < bytes.count else {
            position = start
            throw failure()
        }
        position += 1
        let raw = Data(bytes[start..<position])
        guard let text = try? JSONSerialization.jsonObject(with: raw, options: .fragmentsAllowed) as? String else {
            position = start
            throw failure()
        }
        return text
    }
}

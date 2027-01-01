import Foundation

public enum HookState: Sendable, Equatable {
    case notFound
    case notConnected
    case connected
    /// Some of our hooks are missing or out of date.
    case needsRepair
    /// The file isn't valid JSON, so the app won't touch it.
    case unreadable(file: URL, line: Int)
}

public enum HookError: Error, Equatable {
    case unreadable(file: URL, line: Int)
    /// Another program changed the file while the app was working on it.
    case changedMeanwhile(URL)
    case helperMissing(URL)
}

/// Adds the app's hooks to each tool and takes them out again.
public struct HookManager: Sendable {
    public var locations: Locations
    public var store: Folder

    public init(locations: Locations, store: Folder) {
        self.locations = locations
        self.store = store
    }

    public func plan(for tool: Tool) -> HookPlan { Adapters.adapter(for: tool).plan(in: locations) }

    public func blocks(for tool: Tool) -> [HookBlock] { Adapters.adapter(for: tool).blocks(in: locations) }

    public func state(of tool: Tool) -> HookState {
        let plan = plan(for: tool)
        let file = plan.file.resolvingSymlinksInPath()
        guard let bytes = Self.read(file) else { return locations.hasTool(tool) ? .notConnected : .notFound }
        do {
            let found = try plan.installedCommands(in: bytes)
            if found.isEmpty { return locations.hasTool(tool) ? .notConnected : .notFound }
            return try plan.adding(to: bytes) == bytes || found.sorted() == plan.hooks.map(plan.command).sorted()
                ? .connected : .needsRepair
        } catch {
            return .unreadable(file: plan.file, line: error.line)
        }
    }

    /// What connecting would add, to show before it happens.
    public func preview(of tool: Tool) -> String {
        let plan = plan(for: tool)
        return plan.allEvents.text(indent: "  ", level: 0)
    }

    /// Connects a tool, or repairs its hooks.
    public func connect(_ tool: Tool) throws {
        let plan = plan(for: tool)
        let file = plan.file.resolvingSymlinksInPath()
        let current = Self.read(file)
        do {
            let clean = try current.flatMap { try plan.removing(from: $0) }
            let old = record(for: tool)
            let untouched = current.map { old?.written == Self.fingerprint($0) } ?? false
            if !untouched {
                // Keep what the file is without us. When none of our hooks are in it, that's the file byte for byte.
                let hasOurs = try current.map { try !plan.installedCommands(in: $0).isEmpty } ?? false
                try backUp(hasOurs ? clean : current, for: tool)
            }
            let new = try plan.adding(to: current)
            if new != current { try write(new, to: file, replacing: current) }
            var record = untouched ? old! : Record(existed: current != nil, written: "")
            record.written = Self.fingerprint(new)
            try store.write(JSONEncoder().encode(record), to: recordName(tool))
        } catch let error as JSONSyntaxError {
            throw HookError.unreadable(file: plan.file, line: error.line)
        }
    }

    /// Takes the hooks out. If nobody changed the file since, it goes back to exactly what it was.
    public func disconnect(_ tool: Tool) throws {
        let plan = plan(for: tool)
        let file = plan.file.resolvingSymlinksInPath()
        defer { store.remove(recordName(tool)) }
        guard let current = Self.read(file) else { return }
        if let record = record(for: tool), record.written == Self.fingerprint(current) {
            if !record.existed {
                try FileManager.default.removeItem(at: file)
                return
            }
            if let original = store.read(backupName(tool)) {
                try write(Array(original), to: file, replacing: current)
                return
            }
        }
        do {
            guard try !plan.installedCommands(in: current).isEmpty else { return }
            if let rest = try plan.removing(from: current) {
                try write(rest, to: file, replacing: current)
            } else if record(for: tool)?.existed == false || plan.layout == .ownFile {
                try FileManager.default.removeItem(at: file)
            } else {
                try write(Array("{}\n".utf8), to: file, replacing: current)
            }
        } catch let error as JSONSyntaxError {
            throw HookError.unreadable(file: plan.file, line: error.line)
        }
    }

    // MARK: Files

    struct Record: Codable {
        var existed: Bool
        /// A fingerprint of the file as the app left it.
        var written: String
    }

    private func recordName(_ tool: Tool) -> String { "installs/\(tool.rawValue).json" }
    private func backupName(_ tool: Tool) -> String { "backups/\(tool.rawValue).original" }

    private func record(for tool: Tool) -> Record? {
        store.read(recordName(tool)).flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }

    /// Hook files can hold keys of the person's own, so backups are readable only by them.
    private func backUp(_ bytes: [UInt8]?, for tool: Tool) throws {
        guard let bytes else { return store.remove(backupName(tool)) }
        try store.write(Data(bytes), to: backupName(tool))
    }

    private static func read(_ file: URL) -> [UInt8]? { (try? Data(contentsOf: file)).map(Array.init) }

    private func write(_ bytes: [UInt8], to file: URL, replacing expected: [UInt8]?) throws {
        guard Self.read(file) == expected else { throw HookError.changedMeanwhile(file) }
        let files = FileManager.default
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let mode = (try? files.attributesOfItem(atPath: file.path))?[.posixPermissions] as? NSNumber
        try AtomicFile.write(Data(bytes), to: file, mode: mode?.uint16Value ?? 0o600)
    }

    static func fingerprint(_ bytes: [UInt8]) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01b3 }
        return "\(bytes.count)-" + String(hash, radix: 16)
    }
}

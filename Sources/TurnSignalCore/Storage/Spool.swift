import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// The hand-over from the helper to the app: one small file per signal, so nothing is lost if the app is closed.
public struct Spool: Sendable {
    public var folder: Folder
    /// Past this many files the helper stops adding, in case the app is gone for weeks.
    static let limit = 2_000

    public init(folder: Folder) { self.folder = folder }

    public func add(_ signal: Signal) throws {
        let stamp = String(format: "%015.0f", signal.date.timeIntervalSince1970 * 1000)
        if names().count >= Self.limit { return }
        try folder.write(Self.encoder.encode(signal), to: "events/\(stamp)-\(signal.id.uuidString).json")
    }

    /// Reads what's waiting, oldest first. A file that can't be read is dropped.
    public func pending() -> [(name: String, signal: Signal)] {
        names().sorted().compactMap { name in
            guard let data = folder.read("events/\(name)") else { return nil }
            guard let signal = try? Self.decoder.decode(Signal.self, from: data) else {
                folder.remove("events/\(name)")
                return nil
            }
            return (name, signal)
        }
    }

    /// Call once the signal is saved elsewhere.
    public func remove(_ name: String) { folder.remove("events/\(name)") }

    private func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path("events").path)) ?? [])
            .filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }()
    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()
}

/// Notes which sessions wait, as empty files the shell can check without starting the helper.
public struct WaitingMarks: Sendable {
    public var folder: Folder

    public init(folder: Folder) { self.folder = folder }

    public func update(for signal: Signal) {
        let tool = "waiting/\(signal.tool.rawValue)"
        let mark = "\(tool)/\(HookManager.fingerprint(Array(signal.session.utf8)))"
        switch signal.kind {
        case .needsYou: try? folder.write(Data(), to: mark)
        default:
            folder.remove(mark)
            // Only succeeds when it's empty, which is the point.
            rmdir(folder.path(tool).path)
        }
    }
}

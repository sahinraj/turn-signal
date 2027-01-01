import Foundation

/// Settings and state on disk.
public struct Saved: Sendable {
    public var folder: Folder
    public init(folder: Folder) { self.folder = folder }

    struct StateFile: Codable {
        var engine: Engine.State
        var outbox: Outbox
    }

    /// Keys the file doesn't have, or that no longer make sense, get their usual value. One bad key never loses the rest.
    public func settings() -> Settings {
        guard let data = folder.read("settings.json"),
            let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return Settings() }
        var good = Self.object(Settings())
        for (key, value) in saved where good[key] != nil {
            var attempt = good
            attempt[key] = Self.overlay(value, on: good[key]!)
            if Self.decode(attempt) != nil { good = attempt }
        }
        return Self.decode(good) ?? Settings()
    }

    public func save(_ settings: Settings) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try folder.write(encoder.encode(settings), to: "settings.json")
    }

    func state() -> StateFile? {
        folder.read("state.json").flatMap { try? Spool.decoder.decode(StateFile.self, from: $0) }
    }

    func save(_ state: StateFile) throws { try folder.write(Spool.encoder.encode(state), to: "state.json") }

    private static func object(_ settings: Settings) -> [String: Any] {
        (try! JSONSerialization.jsonObject(with: JSONEncoder().encode(settings))) as! [String: Any]
    }

    private static func decode(_ object: [String: Any]) -> Settings? {
        (try? JSONSerialization.data(withJSONObject: object)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
    }

    private static func overlay(_ value: Any, on usual: Any) -> Any {
        guard let value = value as? [String: Any], let usual = usual as? [String: Any] else { return value }
        return usual.merging(value) { old, new in overlay(new, on: old) }
    }
}

import Foundation

/// Keeps a copy of the helper at a path that never changes, so moving or updating the app doesn't break any hook.
public struct HelperInstaller: Sendable {
    public var folder: Folder
    /// The helper inside the app.
    public var source: URL

    static let name = "bin/\(HookPlan.marker)"

    public init(folder: Folder, source: URL) {
        self.folder = folder
        self.source = source
    }

    public var isCurrent: Bool {
        guard let installed = folder.read(Self.name), let wanted = try? Data(contentsOf: source) else { return false }
        return installed == wanted && FileManager.default.isExecutableFile(atPath: folder.path(Self.name).path)
    }

    public func install() throws {
        guard let data = try? Data(contentsOf: source) else { throw HookError.helperMissing(source) }
        try folder.makeFolder(folder.path("bin"))
        try AtomicFile.write(data, to: folder.path(Self.name), mode: 0o755)
    }
}

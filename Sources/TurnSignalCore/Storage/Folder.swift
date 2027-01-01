import Foundation

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

enum AtomicFile {
    /// Writes beside the target and renames, so a reader never sees half a file.
    static func write(_ data: Data, to url: URL, mode: UInt16) throws {
        let temporary = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent).\(UUID().uuidString)")
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL, mode_t(mode))
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            // The process mask can take bits away from open, so set them again.
            fchmod(descriptor, mode_t(mode))
            try handle.write(contentsOf: data)
            try handle.close()
            guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            unlink(temporary.path)
            throw error
        }
    }
}

/// The app's own folder, `~/.turnsignal`, readable only by its owner.
public struct Folder: Sendable {
    public var url: URL

    public init(_ url: URL) { self.url = url }

    public static func standard(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Folder {
        Folder(home.appending(path: ".turnsignal"))
    }

    public func path(_ name: String) -> URL { url.appending(path: name) }

    public func read(_ name: String) -> Data? { try? Data(contentsOf: path(name)) }

    public func write(_ data: Data, to name: String) throws {
        let target = path(name)
        try makeFolder(target.deletingLastPathComponent())
        try AtomicFile.write(data, to: target, mode: 0o600)
    }

    public func remove(_ name: String) { try? FileManager.default.removeItem(at: path(name)) }

    public func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: path(name).path) }

    func makeFolder(_ folder: URL) throws {
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}

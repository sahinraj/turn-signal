import Foundation

/// Where things are on this Mac. Tests point it at a temporary folder.
public struct Locations: Sendable {
    public var home: URL
    /// Folders a person moved with an environment variable such as `CODEX_HOME`.
    public var overrides: [Tool: URL]
    /// Where a company's settings live.
    public var managedFolder: URL
    public var codexPolicyFiles: [URL]
    public var applicationFolders: [URL]
    public var commandFolders: [URL]

    public init(
        home: URL, overrides: [Tool: URL] = [:], managedFolder: URL, codexPolicyFiles: [URL],
        applicationFolders: [URL], commandFolders: [URL]
    ) {
        self.home = home
        self.overrides = overrides
        self.managedFolder = managedFolder
        self.codexPolicyFiles = codexPolicyFiles
        self.applicationFolders = applicationFolders
        self.commandFolders = commandFolders
    }

    public static func thisMac(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Locations {
        Locations(
            home: home,
            managedFolder: URL(filePath: "/Library/Application Support"),
            codexPolicyFiles: [URL(filePath: "/etc/codex/requirements.toml")],
            applicationFolders: [URL(filePath: "/Applications"), home.appending(path: "Applications")],
            commandFolders: [
                home.appending(path: ".local/bin"), URL(filePath: "/opt/homebrew/bin"), URL(filePath: "/usr/local/bin"),
                home.appending(path: ".npm-global/bin"), home.appending(path: ".bun/bin"),
            ])
    }

    public var claudeFolder: URL { overrides[.claudeCode] ?? home.appending(path: ".claude") }
    public var codexFolder: URL { overrides[.codex] ?? home.appending(path: ".codex") }
    public var geminiFolder: URL { overrides[.antigravity] ?? home.appending(path: ".gemini") }
    public var copilotFolder: URL { overrides[.copilot] ?? home.appending(path: ".copilot") }

    /// Whether the tool seems to be on this Mac.
    public func hasTool(_ tool: Tool) -> Bool {
        let commands: [String]
        let apps: [String]
        let folders: [URL]
        switch tool {
        case .claudeCode: (commands, apps, folders) = (["claude"], [], [claudeFolder])
        case .codex: (commands, apps, folders) = (["codex"], ["Codex.app"], [codexFolder])
        case .antigravity:
            (commands, apps, folders) = (["agy"], ["Antigravity.app"], [geminiFolder.appending(path: "antigravity")])
        case .copilot: (commands, apps, folders) = (["copilot"], [], [copilotFolder])
        }
        let files = FileManager.default
        return folders.contains { files.fileExists(atPath: $0.path) }
            || commands.contains { command(named: $0) != nil }
            || apps.contains { app in
                applicationFolders.contains { files.fileExists(atPath: $0.appending(path: app).path) }
            }
    }

    func command(named name: String) -> URL? {
        commandFolders.map { $0.appending(path: name) }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// The tool's version, read from where it's installed. The tool itself isn't run.
    func toolVersion(_ tool: Tool) -> ToolVersion? {
        guard tool == .claudeCode, let link = command(named: "claude") else { return nil }
        let real = link.resolvingSymlinksInPath()
        if let version = ToolVersion(real.lastPathComponent) { return version }
        let package = real.deletingLastPathComponent().appending(path: "package.json")
        return (JSONFile.object(at: package)?["version"] as? String).flatMap(ToolVersion.init)
    }
}

public struct ToolVersion: Comparable, Sendable {
    public var parts: [Int]

    public init(_ parts: Int...) { self.parts = parts }

    public init?(_ text: String) {
        let numbers = text.split(separator: ".").map { Int($0) }
        guard numbers.count == 3, !numbers.contains(nil) else { return nil }
        parts = numbers.compactMap { $0 }
    }

    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
}

enum JSONFile {
    static func object(at url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}

/// Reads single `key = value` lines from a TOML file, which is all the app needs to know if hooks are allowed.
struct TOMLFlags {
    private var values: [String: String] = [:]

    init(at url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        var section = ""
        for line in text.split(whereSeparator: \.isNewline) {
            let line = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") {
                section = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")) + "."
            } else if let equals = line.firstIndex(of: "=") {
                let key = line[..<equals].trimmingCharacters(in: .whitespaces)
                values[section + key] = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            }
        }
    }

    func isSet(_ key: String, to value: String) -> Bool { values[key] == value }
}

/// A reason hooks don't run that isn't the app's to change.
public enum HookBlock: Sendable, Equatable {
    /// A file from whoever manages the Mac allows only their own hooks.
    case policy(URL)
    /// The person turned hooks off in the tool's settings.
    case turnedOff(URL)
}

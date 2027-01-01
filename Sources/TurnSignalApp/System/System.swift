import AppKit
import Network
import Security
import ServiceManagement
import TurnSignalCore

/// Keeps the address in the login keychain, on this Mac only.
struct KeychainStore: SecretStore {
    struct Failure: Error { var status: OSStatus }

    private func query(_ name: String) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: TurnSignal.bundleIdentifier, kSecAttrAccount: name,
            kSecAttrSynchronizable: false,
        ]
    }

    func read(_ name: String) throws -> String? {
        var query = query(name)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Failure(status: status) }
        return String(data: data, encoding: .utf8)
    }

    func write(_ value: String, as name: String) throws {
        let data = [kSecValueData: Data(value.utf8)] as [CFString: Any]
        var status = SecItemUpdate(query(name) as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            var new = query(name).merging(data) { $1 }
            new[kSecAttrLabel] = "Turn Signal"
            new[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func remove(_ name: String) throws {
        let status = SecItemDelete(query(name) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}

/// Calls back when something is added to a folder.
@MainActor
final class FolderWatcher {
    private let source: any DispatchSourceFileSystemObject

    init?(_ folder: URL, changed: @escaping @MainActor () -> Void) {
        let descriptor = Darwin.open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { changed() } }
        source.setCancelHandler { close(descriptor) }
        source.activate()
    }

    func stop() { source.cancel() }
}

/// Knows whether the person is at the Mac, and says so when that changes.
@MainActor
final class PresenceMonitor {
    var changed: () -> Void = {}
    private var isLocked = false
    private var isAsleep = false
    private let fixed: Presence?

    var current: Presence {
        if let fixed { return fixed }
        // Every kind of input. There's no named case for it, but it's what the header documents.
        let anyInput = CGEventType(rawValue: ~0)
        let idle = anyInput.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) } ?? 0
        return Presence(isLocked: isLocked, isAsleep: isAsleep, idleSeconds: idle)
    }

    /// Tests pass what to report, whatever the Mac they run on is doing.
    init(always fixed: Presence? = nil) {
        self.fixed = fixed
        let locks = DistributedNotificationCenter.default()
        observe(locks, "com.apple.screenIsLocked") { $0.isLocked = true }
        observe(locks, "com.apple.screenIsUnlocked") { $0.isLocked = false }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { $0.isAsleep = true }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { $0.isAsleep = false }
        observe(workspace, NSWorkspace.didWakeNotification.rawValue) { $0.isAsleep = false }
        // Another account is in front.
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { $0.isLocked = true }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { $0.isLocked = false }
    }

    private func observe(
        _ center: NotificationCenter, _ name: String, _ change: @escaping @MainActor (PresenceMonitor) -> Void
    ) {
        center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                change(self)
                self.changed()
            }
        }
    }
}

/// Says when the network is back.
@MainActor
final class NetworkMonitor {
    var returned: () -> Void = {}
    private let monitor = NWPathMonitor()
    private var isUp = true

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            MainActor.assumeIsolated {
                guard let self else { return }
                if up, !self.isUp { self.returned() }
                self.isUp = up
            }
        }
        monitor.start(queue: .main)
    }
}

@MainActor
final class SoundPlayer {
    static let none = "none"
    /// The app's own two, then whatever macOS has.
    static let choices =
        [Choice(name: "signal-up", title: "Signal, rising"), Choice(name: "signal-down", title: "Signal, falling")]
        + systemSounds.map { Choice(name: $0, title: $0) }

    struct Choice: Identifiable {
        var name: String
        var title: String
        var id: String { name }
    }

    private static let systemSounds: [String] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Library/Sounds")) ?? []
        return files.map { ($0 as NSString).deletingPathExtension }.sorted()
    }()

    private var playing: NSSound?

    func play(_ event: AlertEvent, _ settings: AppSettings) {
        let name = event == .needsYou ? settings.needsYouSound : settings.finishedSound
        guard name != Self.none, let sound = NSSound(named: name)?.copy() as? NSSound else { return }
        sound.volume = Float(settings.soundVolume)
        playing?.stop()
        playing = sound
        sound.play()
    }
}

@MainActor
enum LoginItem {
    static var state: HealthFacts.LoginItem {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    static func set(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else if SMAppService.mainApp.status != .notRegistered {
            try SMAppService.mainApp.unregister()
        }
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

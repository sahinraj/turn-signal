import AppKit
import Observation
import TurnSignalCore

// SwiftUI has a Settings of its own.
typealias AppSettings = TurnSignalCore.Settings

/// What the menu bar, the panel and the windows show, and everything a person can do in them.
///
/// The rules live in the core. This type feeds them what happens on the Mac and passes on what comes out.
@MainActor @Observable
final class AppModel {
    private(set) var waiting: [Session] = []
    private(set) var running: [Session] = []
    private(set) var done: [Session] = []
    private(set) var history: [HistoryEntry] = []
    private(set) var messageDates: [Session.Key: Date] = [:]
    private(set) var pausedUntil: Date?
    private(set) var isQuiet = false
    private(set) var outbox = Outbox()

    private(set) var hookStates: [Tool: HookState] = [:]
    private(set) var checks: [HealthCheck] = []
    private(set) var lastChecked: Date?
    private(set) var hasAddress = false
    private(set) var isOpenAtLogin = false
    private(set) var newVersion: String?
    /// Something the person asked for didn't work.
    var problem: String?

    var settings: AppSettings {
        didSet { if settings != oldValue { settingsChanged() } }
    }

    var hasProblem: Bool { checks.contains { $0.status == .problem } }

    @ObservationIgnored private let folder: Folder
    @ObservationIgnored private let center: Center
    @ObservationIgnored private let hooks: HookManager
    @ObservationIgnored private let helper: HelperInstaller
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let presence: PresenceMonitor
    @ObservationIgnored private let network = NetworkMonitor()
    @ObservationIgnored private let sounds = SoundPlayer()
    @ObservationIgnored private var watcher: FolderWatcher?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var isRefreshing = false
    @ObservationIgnored private var refreshAgain = false
    @ObservationIgnored private var lastHeard: [String: Date] = [:]

    private static let addressName = "teams-address"

    init(
        folder: Folder = .standard(), locations: Locations = .thisMac(), secrets: any SecretStore = KeychainStore(),
        helper source: URL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/turnsignal-hook"),
        destination: (any Destination)? = nil, presence: PresenceMonitor = PresenceMonitor()
    ) {
        self.folder = folder
        self.secrets = secrets
        self.presence = presence
        let address = try? secrets.read(Self.addressName)
        let destination = destination ?? address.flatMap { try? TeamsDestination(address: $0) }
        center = Center(folder: folder, destination: destination)
        hooks = HookManager(locations: locations, store: folder)
        helper = HelperInstaller(folder: folder, source: source)
        hasAddress = destination != nil
        settings = Saved(folder: folder).settings()
    }

    // MARK: Starting and stopping

    func start() {
        try? folder.write(Data("\(ProcessInfo.processInfo.processIdentifier)\n".utf8), to: "app.pid")
        writeStayClosed(!settings.openWhenNeeded)
        try? FileManager.default.createDirectory(at: folder.path("events"), withIntermediateDirectories: true)
        // An update of the app brings a new helper. The path stays the same, so no hook has to change.
        if Tool.allCases.contains(where: { [.connected, .needsRepair].contains(hooks.state(of: $0)) }), !helper.isCurrent {
            try? helper.install()
        }
        watcher = FolderWatcher(folder.path("events")) { [weak self] in self?.refresh() }
        presence.changed = { [weak self] in self?.refresh() }
        network.returned = { [weak self] in
            guard let self else { return }
            Task {
                await self.center.networkReturned(now: Date())
                self.refresh()
            }
        }
        refresh()
        checkHealth()
        if settings.checkForUpdates { Task { await checkForUpdates() } }
    }

    /// Quitting on purpose means the helper leaves the app closed. A restart of the Mac doesn't.
    func stop(byPerson: Bool) {
        folder.remove("app.pid")
        writeStayClosed(byPerson || !settings.openWhenNeeded)
    }

    private func writeStayClosed(_ closed: Bool) {
        if closed { try? folder.write(Data(), to: "stay-closed") } else { folder.remove("stay-closed") }
    }

    // MARK: The loop

    /// Takes in what happened and sends what's due. Safe to call at any time and as often as you like.
    func refresh() {
        guard !isRefreshing else { return refreshAgain = true }
        isRefreshing = true
        timer?.cancel()
        Task {
            var next: Date?
            repeat {
                refreshAgain = false
                let update = await center.update(now: Date(), presence: presence.current)
                update.sounds.forEach { sounds.play($0, settings) }
                await show()
                next = update.next
            } while refreshAgain
            isRefreshing = false
            schedule(next)
            deliver()
        }
    }

    private func show() async {
        let snapshot = await center.snapshot(now: Date(), presence: presence.current)
        if waiting != snapshot.waiting { waiting = snapshot.waiting }
        if running != snapshot.running { running = snapshot.running }
        if done != snapshot.done { done = snapshot.done }
        if history != snapshot.history { history = snapshot.history }
        if messageDates != snapshot.messageDates { messageDates = snapshot.messageDates }
        if pausedUntil != snapshot.pausedUntil { pausedUntil = snapshot.pausedUntil }
        if isQuiet != snapshot.isQuiet { isQuiet = snapshot.isQuiet }
        let wasRefused = outbox.refusal
        if outbox != snapshot.outbox { outbox = snapshot.outbox }
        if lastHeard != snapshot.lastHeard {
            lastHeard = snapshot.lastHeard
            checkHealth()
        } else if wasRefused != outbox.refusal {
            checkHealth()
        }
    }

    private func schedule(_ next: Date?) {
        // Idle time has no notification, so while someone is waited for, look at least twice a minute.
        let look = waiting.isEmpty ? nil : Date().addingTimeInterval(30)
        guard let date = [next, look].compactMap({ $0 }).min() else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.2, date.timeIntervalSinceNow)))
            if !Task.isCancelled { self?.refresh() }
        }
    }

    private func deliver() {
        Task {
            // Only a message that was tried can change when to look again. Anything else would go round in circles.
            if await center.deliver() { refresh() }
        }
    }

    private func settingsChanged() {
        writeStayClosed(!settings.openWhenNeeded)
        saving?.cancel()
        saving = Task {
            // A dragged slider changes many times a second.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            do { try await center.change(settings) } catch { problem = "Your settings couldn't be saved. Is the disk full?" }
            refresh()
        }
    }

    // MARK: Sessions

    /// Brings forward the app the session runs in. Which tab it is stays up to the person.
    func open(_ session: Session) {
        guard let id = session.host.bundleIdentifier,
            let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    func canOpen(_ session: Session) -> Bool { session.host.bundleIdentifier != nil }

    func dismiss(_ session: Session) { perform { $0.dismiss(session.id) } }
    func clearDone() { perform { $0.clearDone() } }
    func clearHistory() { perform { $0.clearHistory() } }
    func pause(until date: Date) { perform { $0.pause(until: date) } }
    func resume() { perform { $0.resume() } }

    func pauseForAnHour() { pause(until: Date().addingTimeInterval(3600)) }

    func pauseUntilTomorrow() {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
        pause(until: calendar.date(bySettingHour: 8, minute: 0, second: 0, of: tomorrow) ?? tomorrow)
    }

    private func perform(_ action: @escaping @Sendable (inout Engine) -> Void) {
        Task {
            await center.perform(action)
            refresh()
        }
    }

    // MARK: Tools

    func preview(of tool: Tool) -> String { hooks.preview(of: tool) }
    func hookFile(of tool: Tool) -> URL { hooks.plan(for: tool).file }

    func connect(_ tool: Tool) {
        attempt {
            if !helper.isCurrent { try helper.install() }
            try hooks.connect(tool)
        }
    }

    func disconnect(_ tool: Tool) { attempt { try hooks.disconnect(tool) } }

    func installHelper() { attempt { try helper.install() } }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = Self.words(for: error) }
        checkHealth()
    }

    private static func words(for error: any Error) -> String {
        switch error as? HookError {
        case .unreadable(let file, let line):
            "\(file.lastPathComponent) has a mistake on line \(line), so nothing was changed. Fix it and try again."
        case .changedMeanwhile(let file):
            "\(file.lastPathComponent) was changed by another program just now, so nothing was written. Try again."
        case .helperMissing:
            "Part of the app is missing. Download or build it again."
        case nil:
            "The file couldn't be written: \(error.localizedDescription)"
        }
    }

    // MARK: Teams

    /// Returns what's wrong with the address, or nil once it's saved.
    func setAddress(_ text: String) -> String? {
        let destination: TeamsDestination
        do { destination = try TeamsDestination(address: text) } catch {
            return switch error {
            case .empty: "Paste the address first."
            case .notAnAddress: "That isn't a web address."
            case .notSecure: "The address has to start with https."
            case .unknownHost: "That isn't an address from the Workflows app in Teams."
            case .cutOff: "The end of the address is missing. Use the copy button in Workflows."
            }
        }
        do {
            try secrets.write(text.trimmingCharacters(in: .whitespacesAndNewlines), as: Self.addressName)
        } catch { return "The Keychain didn't accept it. Unlock your login keychain and try again." }
        use(destination)
        return nil
    }

    func removeAddress() {
        try? secrets.remove(Self.addressName)
        use(nil)
    }

    private func use(_ destination: TeamsDestination?) {
        hasAddress = destination != nil
        Task {
            await center.use(destination, now: Date())
            refresh()
            checkHealth()
        }
    }

    func sendTest() {
        Task {
            await center.sendTest(now: Date())
            refresh()
        }
    }

    // MARK: Health

    func checkHealth() {
        isOpenAtLogin = LoginItem.state == .on
        Task {
            let facts = await healthFacts()
            hookStates = facts.tools.mapValues(\.state)
            checks = Health.checks(facts, now: Date())
            lastChecked = Date()
        }
    }

    func copyReport() {
        Task {
            let version = ProcessInfo.processInfo.operatingSystemVersion
            let report = Health.report(
                await healthFacts(), system: "macOS \(version.majorVersion).\(version.minorVersion)", now: Date())
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(report, forType: .string)
        }
    }

    private func healthFacts() async -> HealthFacts {
        let (tools, helperIsCurrent) = await Self.inspect(hooks, helper, lastHeard)
        return HealthFacts(
            helperIsCurrent: helperIsCurrent, tools: tools, hasAddress: hasAddress, outbox: outbox,
            loginItem: LoginItem.state)
    }

    /// Reads a handful of files, so it stays off the main thread.
    private nonisolated static func inspect(_ hooks: HookManager, _ helper: HelperInstaller, _ heard: [String: Date]) async
        -> ([Tool: HealthFacts.ToolFacts], Bool)
    {
        let tools = Tool.allCases.map { tool in
            (tool, HealthFacts.ToolFacts(
                state: hooks.state(of: tool), blocks: hooks.blocks(for: tool), lastHeard: heard[tool.rawValue]))
        }
        return (Dictionary(uniqueKeysWithValues: tools), helper.isCurrent)
    }

    // MARK: The app itself

    func setOpenAtLogin(_ on: Bool) {
        do { try LoginItem.set(on) } catch { problem = "macOS didn't accept that: \(error.localizedDescription)" }
        checkHealth()
    }

    /// Returns what to tell the person who pressed the button.
    @discardableResult
    func checkForUpdates() async -> String {
        var request = URLRequest(url: UpdateCheck.feed)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return "Couldn't check just now." }
        newVersion = UpdateCheck.newerVersion(in: data)
        return newVersion.map { "Version \($0) is out." } ?? "You have the newest version."
    }

    func playSound(_ event: AlertEvent) { sounds.play(event, settings) }

    /// Takes out every hook, the address, the login item and the app's own folder, then quits.
    func removeEverything() {
        var left: [String] = []
        for tool in Tool.allCases {
            do { try hooks.disconnect(tool) } catch { left.append(tool.displayName) }
        }
        guard left.isEmpty else {
            problem = "The hooks for \(left.formatted()) couldn't be taken out, so nothing else was removed. See Health."
            return checkHealth()
        }
        try? secrets.remove(Self.addressName)
        try? LoginItem.set(false)
        watcher?.stop()
        timer?.cancel()
        saving?.cancel()
        try? FileManager.default.removeItem(at: folder.url)
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        // Leaves without the usual goodbye, which would write into the folder again.
        exit(0)
    }
}

import Foundation

/// Joins the parts: reads what the helper wrote, asks the engine, and sends what comes out.
///
/// The app calls ``update(now:presence:)`` when the events folder changes, when the person leaves or returns, when the
/// network comes back, and at the date it returned last time.
public actor Center {
    public private(set) var engine: Engine
    public private(set) var outbox: Outbox
    private let spool: Spool
    private let saved: Saved
    private var destination: (any Destination)?
    private let isRunning: @Sendable (Int32) -> Bool

    public init(
        folder: Folder, destination: (any Destination)?, calendar: Calendar = .current,
        isRunning: @escaping @Sendable (Int32) -> Bool = ProcessCheck.isRunning
    ) {
        saved = Saved(folder: folder)
        spool = Spool(folder: folder)
        let state = saved.state()
        engine = Engine(state: state?.engine ?? .init(), settings: saved.settings(), calendar: calendar)
        outbox = state?.outbox ?? Outbox()
        outbox.recover()
        self.destination = destination
        self.isRunning = isRunning
    }

    public struct Update: Sendable {
        public var sounds: [AlertEvent] = []
        /// When to call again if nothing else happens.
        public var next: Date?
    }

    public func update(now: Date, presence: Presence) -> Update {
        var update = Update()
        var effects: [Effect] = []
        let signals = spool.pending()
        for (_, signal) in signals { effects += engine.handle(signal, now: now, presence: presence) }
        effects += engine.tick(now: now, presence: presence, isRunning: isRunning)
        for effect in effects {
            switch effect {
            case .send(let alert): outbox.add(alert, now: now)
            case .sound(let event): if !update.sounds.contains(event) { update.sounds.append(event) }
            }
        }
        // The files go only once what they said is saved. If saving fails, they're read again next time.
        if save() { signals.forEach { spool.remove($0.name) } }
        update.next = [engine.nextCheck(after: now, presence: presence), outbox.nextCheck()].compactMap { $0 }.min()
        return update
    }

    /// What the windows show, taken in one go so the parts fit together.
    public struct Snapshot: Sendable {
        public var waiting: [Session]
        public var running: [Session]
        public var done: [Session]
        /// Newest first.
        public var history: [HistoryEntry]
        public var pausedUntil: Date?
        public var isQuiet: Bool
        public var lastHeard: [String: Date]
        /// When each waiting session's message goes out, if nothing holds it.
        public var messageDates: [Session.Key: Date]
        public var outbox: Outbox
    }

    public func snapshot(now: Date, presence: Presence) -> Snapshot {
        let dates = engine.waiting.compactMap { session in
            engine.messageDate(for: session.id, now: now, presence: presence).map { (session.id, $0) }
        }
        return Snapshot(
            waiting: engine.waiting, running: engine.running, done: engine.done,
            history: engine.state.history.sorted { $0.date > $1.date },
            pausedUntil: engine.isPaused(at: now) ? engine.state.pausedUntil : nil, isQuiet: engine.isQuiet(at: now),
            lastHeard: engine.state.lastHeard, messageDates: Dictionary(uniqueKeysWithValues: dates), outbox: outbox)
    }

    /// Sends what is ready, one message at a time. Returns whether it tried to send anything.
    @discardableResult
    public func deliver(clock: @Sendable () -> Date = { Date() }) async -> Bool {
        guard let destination else { return false }
        var tried = false
        while true {
            let now = clock()
            let (alert, dropped) = outbox.next(now: now) { engine.stillTrue($0, now: now) }
            for old in dropped {
                engine.mark(old, now.timeIntervalSince(old.created) < Engine.newsAge ? .answered : .expired)
            }
            save()
            guard let alert else { return tried }
            tried = true
            let result = await destination.send(Wording.text(for: alert, detail: engine.settings.detail))
            if outbox.finish(alert.id, result, now: clock()) { engine.mark(alert, .sent) }
            save()
            if result != .delivered { return true }
        }
    }

    public func sendTest(now: Date) {
        outbox.add(Alert(purpose: .test, items: [], created: now), now: now)
        save()
    }

    public func use(_ destination: (any Destination)?, now: Date) {
        self.destination = destination
        outbox.addressChanged(now)
        save()
    }

    public func networkReturned(now: Date) { outbox.retryNow(now) }

    public func change(_ settings: Settings) throws {
        try saved.save(settings)
        engine.settings = settings
    }

    public func perform(_ action: @Sendable (inout Engine) -> Void) {
        action(&engine)
        save()
    }

    @discardableResult
    private func save() -> Bool { (try? saved.save(.init(engine: engine.state, outbox: outbox))) != nil }
}

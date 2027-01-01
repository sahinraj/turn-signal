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

    /// Sends what is ready, one message at a time. Returns when there's nothing more to do now.
    public func deliver(clock: @Sendable () -> Date = { Date() }) async {
        guard let destination else { return }
        while true {
            let now = clock()
            let (alert, dropped) = outbox.next(now: now) { engine.stillTrue($0, now: now) }
            for old in dropped {
                engine.mark(old, now.timeIntervalSince(old.created) < Engine.newsAge ? .answered : .expired)
            }
            save()
            guard let alert else { return }
            let result = await destination.send(Wording.text(for: alert, detail: engine.settings.detail))
            if outbox.finish(alert.id, result, now: clock()) { engine.mark(alert, .sent) }
            save()
            if result != .delivered { return }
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

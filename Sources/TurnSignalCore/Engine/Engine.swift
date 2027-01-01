import Foundation

/// What the app should do next.
public enum Effect: Sendable, Equatable {
    case send(Alert)
    case sound(AlertEvent)
}

/// Decides what deserves the person's attention, and when.
///
/// It has no clock, no timers and no files: everything it needs comes in, and everything it decides comes out. That is
/// what makes the rules testable.
public struct Engine: Sendable {
    public internal(set) var state: State
    public var settings: Settings
    public var calendar: Calendar

    /// What has to survive a restart.
    public struct State: Codable, Sendable, Equatable {
        public internal(set) var sessions: [Session] = []
        public internal(set) var history: [HistoryEntry] = []
        public internal(set) var pausedUntil: Date?
        /// When each tool last reported anything.
        public internal(set) var lastHeard: [String: Date] = [:]
        var lastSend: Date?
        var wasAway = false

        public init() {}
    }

    /// A signal older than this changes the list but isn't news.
    static let newsAge: TimeInterval = 2 * 3600
    static let heldAge: TimeInterval = 12 * 3600
    static let repeatWindow: TimeInterval = 3
    static let historyLimit = 500
    static let historyAge: TimeInterval = 30 * 86_400

    public init(state: State = State(), settings: Settings = Settings(), calendar: Calendar = .current) {
        (self.state, self.settings, self.calendar) = (state, settings, calendar)
    }

    // MARK: What the person sees

    /// Longest wait first.
    public var waiting: [Session] { state.sessions.filter { $0.status == .waiting }.sorted { $0.since < $1.since } }
    public var running: [Session] { state.sessions.filter { $0.status == .running }.sorted { $0.since < $1.since } }
    /// Newest first.
    public var done: [Session] {
        state.sessions.filter { $0.status == .finished || $0.status == .failed }.sorted { $0.since > $1.since }
    }

    /// When the message about a waiting session goes out, if it hasn't yet and nothing holds it.
    public func messageDate(for key: Session.Key, now: Date, presence: Presence) -> Date? {
        guard maySend(now: now, away: presence.isAway(after: settings.awayAfterMinutes)) else { return nil }
        return index(of: key).flatMap { state.sessions[$0].pending?.due }
    }

    public func isPaused(at now: Date) -> Bool { state.pausedUntil.map { $0 > now } ?? false }

    public func isQuiet(at now: Date) -> Bool {
        isPaused(at: now) || settings.quietHours.contains(now, calendar: calendar)
    }

    // MARK: What the person does

    /// `Date.distantFuture` pauses until it's turned back on.
    public mutating func pause(until date: Date) { state.pausedUntil = date }
    public mutating func resume() { state.pausedUntil = nil }

    /// Takes one session off the list. If the agent is still there, its next report brings it back.
    public mutating func dismiss(_ key: Session.Key) {
        guard let index = index(of: key) else { return }
        settle(index, as: .answered)
        state.sessions.remove(at: index)
    }

    public mutating func clearDone() {
        for session in done { dismiss(session.id) }
    }

    public mutating func clearHistory() { state.history.removeAll { $0.outcome != .waiting } }

    // MARK: Signals

    public mutating func handle(_ signal: Signal, now: Date, presence: Presence) -> [Effect] {
        state.lastHeard[signal.tool.rawValue] = max(signal.date, state.lastHeard[signal.tool.rawValue] ?? .distantPast)
        let key = Session.Key(tool: signal.tool, session: signal.session)
        let known = index(of: key)
        if let known, signal.date < state.sessions[known].lastSignal { return [] }

        switch signal.kind {
        case .ended, .interrupted:
            guard let known else { return [] }
            state.sessions[known].lastSignal = signal.date
            if [.waiting, .running].contains(state.sessions[known].status) {
                settle(known, as: .answered)
                state.sessions.remove(at: known)
            }
            return []
        case .resumed:
            guard let known, state.sessions[known].status == .waiting else { return [] }
            settle(known, as: .answered)
            change(known, to: .running, signal)
            return []
        case .started:
            let index = known ?? add(signal)
            settle(index, as: .answered)
            change(index, to: .running, signal)
            state.sessions[index].turnStarted = signal.date
            return []
        case .needsYou(let reason):
            let index = known ?? add(signal)
            if state.sessions[index].status == .waiting {
                // Some tools say it twice, once for the question and once for the prompt. The first one counts.
                state.sessions[index].lastSignal = signal.date
                if state.sessions[index].reason == .attention { state.sessions[index].reason = reason }
                return []
            }
            settle(index, as: .answered)
            change(index, to: .waiting, signal)
            state.sessions[index].reason = reason
            return announce(index, .needsYou, now: now, presence: presence)
        case .finished, .failed:
            let event: AlertEvent = signal.kind == .failed ? .failed : .finished
            let index = known ?? add(signal)
            let session = state.sessions[index]
            if known != nil, session.status == .finished || session.status == .failed {
                let sameTurn = signal.turn != nil && signal.turn == session.lastTurn
                if sameTurn || signal.date.timeIntervalSince(session.since) < Self.repeatWindow { return [] }
            }
            settle(index, as: .answered)
            let started = state.sessions[index].turnStarted
            change(index, to: event == .failed ? .failed : .finished, signal)
            state.sessions[index].lastTurn = signal.turn
            state.sessions[index].turnStarted = nil
            let short = event == .finished && settings.shortTaskSeconds > 0
                && started.map { signal.date.timeIntervalSince($0) < Double(settings.shortTaskSeconds) } ?? false
            if short {
                record(index, event, .shortTask)
                return []
            }
            return announce(index, event, now: now, presence: presence)
        }
    }

    // MARK: Time

    /// Call this after signals, when the person leaves or comes back, and at ``nextCheck(after:presence:)``.
    public mutating func tick(now: Date, presence: Presence, isRunning: (Int32) -> Bool = { _ in true }) -> [Effect] {
        if let until = state.pausedUntil, until <= now { state.pausedUntil = nil }
        dropDeadSessions(now: now, isRunning: isRunning)
        trimHistory(now: now)

        let away = presence.isAway(after: settings.awayAfterMinutes)
        let justLeft = away && !state.wasAway
        state.wasAway = away
        if justLeft, settings.followMe {
            // Nobody is there to answer in the grace period any more.
            for index in state.sessions.indices where state.sessions[index].pending?.event == .needsYou {
                state.sessions[index].pending?.due = now
            }
        }

        if settings.sendRule == .whenAway, !away, !isQuiet(at: now) {
            // They're at the Mac, so "finished" isn't news. A waiting agent is kept for when they leave.
            for index in state.sessions.indices {
                guard let pending = state.sessions[index].pending, pending.due <= now else { continue }
                if pending.event != .needsYou || !settings.followMe { settle(index, as: .atTheMac) }
            }
        }
        for index in state.sessions.indices {
            guard let pending = state.sessions[index].pending else { continue }
            if now.timeIntervalSince(state.sessions[index].since) > Self.heldAge, pending.event != .needsYou {
                settle(index, as: .expired)
            }
        }

        guard maySend(now: now, away: away) else { return [] }
        if settings.groupSeconds > 0, let last = state.lastSend,
            now < last.addingTimeInterval(Double(settings.groupSeconds)), now >= last
        {
            return []
        }

        var items: [Alert.Item] = []
        for index in state.sessions.indices {
            guard let pending = state.sessions[index].pending, pending.due <= now else { continue }
            items.append(item(index, pending.entry, pending.event))
            state.sessions[index].pending = nil
            state.sessions[index].lastAlert = now
        }
        if !items.isEmpty {
            items.sort { Self.order($0.event) < Self.order($1.event) }
            state.lastSend = now
            return batches(items).map { .send(Alert(purpose: .news, items: $0, created: now)) }
        }

        let late = state.sessions.indices.filter { reminderDate(state.sessions[$0]).map { $0 <= now } ?? false }
        guard !late.isEmpty else { return [] }
        for index in late {
            state.sessions[index].reminders += 1
            state.sessions[index].lastAlert = now
            items.append(item(index, UUID(), .needsYou))
        }
        state.lastSend = now
        return batches(items).map { .send(Alert(purpose: .reminder, items: $0, created: now)) }
    }

    /// When the app has to call ``tick(now:presence:isRunning:)`` again, if nothing else happens first.
    public func nextCheck(after now: Date, presence: Presence) -> Date? {
        var dates: [Date] = []
        let away = presence.isAway(after: settings.awayAfterMinutes)
        if let until = state.pausedUntil, until != .distantFuture { dates.append(until) }
        let pending = state.sessions.compactMap(\.pending?.due)
        let reminders = state.sessions.compactMap(reminderDate)
        if maySend(now: now, away: away) {
            let earliest = settings.groupSeconds > 0
                ? state.lastSend?.addingTimeInterval(Double(settings.groupSeconds)) ?? now : now
            dates += (pending + reminders).map { max($0, earliest) }
        } else if !(pending + reminders).isEmpty {
            // Held by quiet hours or because they're at the Mac. Look again each minute.
            dates.append(now.addingTimeInterval(60))
        }
        if state.sessions.contains(where: { [.waiting, .running].contains($0.status) && $0.process != nil }) {
            dates.append(now.addingTimeInterval(30))
        }
        return dates.min().map { max($0, now.addingTimeInterval(0.5)) }
    }

    // MARK: Delivery

    /// What is left of an alert by the time it can go. Nil means there's no point any more.
    public func stillTrue(_ alert: Alert, now: Date) -> Alert? {
        if alert.purpose == .test { return alert }
        var alert = alert
        guard now.timeIntervalSince(alert.created) < Self.newsAge else { return nil }
        alert.items = alert.items.filter { item in
            guard item.event == .needsYou else { return true }
            guard let index = index(of: item.key) else { return false }
            return state.sessions[index].status == .waiting
        }
        return alert.items.isEmpty ? nil : alert
    }

    public mutating func mark(_ alert: Alert, _ outcome: HistoryEntry.Outcome) {
        let entries = Set(alert.items.map(\.entry))
        for index in state.history.indices where entries.contains(state.history[index].id) {
            // "Answered" is the better story if both are true.
            if state.history[index].outcome == .waiting { state.history[index].outcome = outcome }
        }
    }

    // MARK: Helpers

    private func maySend(now: Date, away: Bool) -> Bool {
        !isQuiet(at: now) && (settings.sendRule == .always || away)
    }

    private func index(of key: Session.Key) -> Int? { state.sessions.firstIndex { $0.id == key } }

    private mutating func add(_ signal: Signal) -> Int {
        state.sessions.append(
            Session(
                tool: signal.tool, session: signal.session, status: .running, folder: signal.folder, since: signal.date,
                host: signal.host, process: signal.process, lastSignal: signal.date))
        return state.sessions.count - 1
    }

    private mutating func change(_ index: Int, to status: Session.Status, _ signal: Signal) {
        var session = state.sessions[index]
        session.status = status
        session.since = signal.date
        session.lastSignal = signal.date
        session.reason = nil
        session.reminders = 0
        session.lastAlert = nil
        session.folder = signal.folder ?? session.folder
        if signal.host != Host() { session.host = signal.host }
        if let process = signal.process, process != session.process {
            session.process = process
            session.processConfirmed = false
        }
        state.sessions[index] = session
    }

    private mutating func announce(_ index: Int, _ event: AlertEvent, now: Date, presence: Presence) -> [Effect] {
        let session = state.sessions[index]
        let tool = settings.settings(for: session.tool)
        let isOn = switch event {
        case .needsYou: tool.needsYou
        case .finished: tool.finished
        case .failed: tool.failed
        }
        guard isOn else {
            record(index, event, .switchedOff)
            return []
        }
        guard now.timeIntervalSince(session.since) < Self.newsAge else {
            record(index, event, .expired)
            return []
        }
        let entry = record(index, event, .waiting)
        let away = presence.isAway(after: settings.awayAfterMinutes)
        let due = away ? now : max(now, session.since.addingTimeInterval(Double(settings.graceSeconds)))
        state.sessions[index].pending = PendingAlert(entry: entry, event: event, due: due)
        return isQuiet(at: now) ? [] : [.sound(event)]
    }

    @discardableResult
    private mutating func record(_ index: Int, _ event: AlertEvent, _ outcome: HistoryEntry.Outcome) -> UUID {
        let session = state.sessions[index]
        let entry = HistoryEntry(
            id: UUID(), tool: session.tool, event: event, reason: session.reason, folder: session.folder,
            date: session.since, outcome: outcome)
        state.history.append(entry)
        return entry.id
    }

    /// Ends an alert that hasn't gone out.
    private mutating func settle(_ index: Int, as outcome: HistoryEntry.Outcome) {
        guard let pending = state.sessions[index].pending else { return }
        state.sessions[index].pending = nil
        if let entry = state.history.firstIndex(where: { $0.id == pending.entry }) {
            state.history[entry].outcome = outcome
        }
    }

    private func item(_ index: Int, _ entry: UUID, _ event: AlertEvent) -> Alert.Item {
        let session = state.sessions[index]
        return Alert.Item(entry: entry, key: session.id, event: event, reason: session.reason, folder: session.folder)
    }

    private func batches(_ items: [Alert.Item]) -> [[Alert.Item]] {
        settings.groupSeconds > 0 ? [items] : items.map { [$0] }
    }

    private static func order(_ event: AlertEvent) -> Int { AlertEvent.allCases.firstIndex(of: event)! }

    private func reminderDate(_ session: Session) -> Date? {
        guard settings.reminderMinutes > 0, session.status == .waiting, session.pending == nil,
            session.reminders < settings.reminderLimit, let last = session.lastAlert
        else { return nil }
        return last.addingTimeInterval(Double(settings.reminderMinutes) * 60)
    }

    private mutating func dropDeadSessions(now: Date, isRunning: (Int32) -> Bool) {
        for index in state.sessions.indices.reversed() {
            let session = state.sessions[index]
            let age = now.timeIntervalSince(session.lastSignal)
            switch session.status {
            case .finished, .failed:
                if age > 86_400, session.pending == nil { state.sessions.remove(at: index) }
            case .waiting, .running:
                if let process = session.process, age > 10 {
                    if isRunning(process) {
                        state.sessions[index].processConfirmed = true
                        continue
                    } else if session.processConfirmed {
                        settle(index, as: .answered)
                        state.sessions.remove(at: index)
                        continue
                    }
                }
                // Nothing for a day: the tool went away without saying so.
                if age > 86_400 {
                    settle(index, as: .expired)
                    state.sessions.remove(at: index)
                }
            }
        }
    }

    private mutating func trimHistory(now: Date) {
        state.history.removeAll { now.timeIntervalSince($0.date) > Self.historyAge }
        if state.history.count > Self.historyLimit { state.history.removeFirst(state.history.count - Self.historyLimit) }
    }
}

import Foundation

/// Alerts on their way out. It survives a crash, backs off, and stops at an address that's gone.
public struct Outbox: Codable, Sendable, Equatable {
    struct Letter: Codable, Sendable, Equatable {
        var alert: Alert
        var attempts = 0
        var notBefore: Date
        var isSending = false
    }

    var letters: [Letter] = []
    var sent: [Date] = []
    /// Set when the address was refused. Nothing goes until there's a new one.
    public internal(set) var refusal: Int?
    public internal(set) var lastDelivery: Date?
    public internal(set) var lastFailure: Date?

    /// Our own ceiling, a little under what Teams allows.
    static let limit = (count: 20, seconds: 300.0)
    static let delays = [5.0, 15, 60, 300]

    public init() {}

    public var count: Int { letters.count }
    public var oldest: Date? { letters.map(\.alert.created).min() }

    public mutating func add(_ alert: Alert, now: Date) { letters.append(Letter(alert: alert, notBefore: now)) }

    /// Call after a restart. A letter that was being sent may have arrived, so it gets one more try and no more.
    public mutating func recover() {
        letters.removeAll { $0.isSending && $0.attempts > 1 }
        for index in letters.indices { letters[index].isSending = false }
    }

    /// Tries everything again at once, for when the network returns.
    public mutating func retryNow(_ now: Date) {
        for index in letters.indices where !letters[index].isSending { letters[index].notBefore = now }
    }

    public mutating func addressChanged(_ now: Date) {
        refusal = nil
        retryNow(now)
    }

    /// The next alert to send, marked as being sent. What piled up becomes one message.
    mutating func next(now: Date, filter: (Alert) -> Alert?) -> (alert: Alert?, dropped: [Alert]) {
        var dropped: [Alert] = []
        letters = letters.compactMap { letter in
            guard !letter.isSending else { return letter }
            var letter = letter
            guard let alert = filter(letter.alert) else {
                dropped.append(letter.alert)
                return nil
            }
            letter.alert = alert
            return letter
        }
        sent.removeAll { now.timeIntervalSince($0) > Self.limit.seconds }
        guard refusal == nil, !letters.contains(where: \.isSending), sent.count < Self.limit.count,
            let first = letters.firstIndex(where: { $0.notBefore <= now })
        else { return (nil, dropped) }

        if letters[first].alert.purpose != .test {
            let others = letters.indices.filter { $0 != first && letters[$0].alert.purpose != .test }
            for index in others {
                let known = Set(letters[first].alert.items.map(\.key))
                letters[first].alert.items += letters[index].alert.items.filter { $0.event != .needsYou || !known.contains($0.key) }
                if letters[index].alert.purpose == .news { letters[first].alert.purpose = .news }
            }
            letters[first].isSending = true
            letters[first].attempts += 1
            let alert = letters[first].alert
            for index in others.reversed() { letters.remove(at: index) }
            return (alert, dropped)
        }
        letters[first].isSending = true
        letters[first].attempts += 1
        return (letters[first].alert, dropped)
    }

    /// Returns true once the alert is delivered.
    mutating func finish(_ id: UUID, _ result: DeliveryResult, now: Date) -> Bool {
        guard let index = letters.firstIndex(where: { $0.alert.id == id }) else { return false }
        switch result {
        case .delivered:
            letters.remove(at: index)
            sent.append(now)
            lastDelivery = now
            return true
        case .tryLater(let seconds):
            let step = Self.delays[min(letters[index].attempts, Self.delays.count) - 1]
            letters[index].isSending = false
            letters[index].notBefore = now.addingTimeInterval(min(max(seconds ?? 0, step), 3600))
            lastFailure = now
        case .refused(let status):
            letters[index].isSending = false
            refusal = status
            lastFailure = now
        }
        return false
    }

    /// When there's something to try again.
    func nextCheck() -> Date? {
        guard refusal == nil, !letters.isEmpty, !letters.contains(where: \.isSending) else { return nil }
        let free = sent.count >= Self.limit.count ? sent[0].addingTimeInterval(Self.limit.seconds + 1) : .distantPast
        return letters.map(\.notBefore).min().map { max($0, free) }
    }
}

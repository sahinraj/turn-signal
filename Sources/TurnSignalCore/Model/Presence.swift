/// Whether the person is at the Mac.
public struct Presence: Sendable, Equatable {
    public var isLocked: Bool
    public var isAsleep: Bool
    public var idleSeconds: Double

    public init(isLocked: Bool = false, isAsleep: Bool = false, idleSeconds: Double = 0) {
        self.isLocked = isLocked
        self.isAsleep = isAsleep
        self.idleSeconds = idleSeconds
    }

    public func isAway(after minutes: Int) -> Bool {
        isLocked || isAsleep || idleSeconds >= Double(minutes) * 60
    }
}

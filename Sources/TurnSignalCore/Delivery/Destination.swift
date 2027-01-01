import Foundation

public enum DeliveryResult: Sendable, Equatable {
    case delivered
    /// Worth another try, no sooner than this many seconds if the other side said so.
    case tryLater(after: Double?)
    /// The address is wrong, expired or not allowed. Trying again won't help.
    case refused(status: Int)
}

/// Somewhere an alert can go. To add one, write a type like ``TeamsDestination``.
public protocol Destination: Sendable {
    var name: String { get }
    func send(_ text: String) async -> DeliveryResult
}

/// Keeps the address, which works like a password. The app uses the Keychain.
public protocol SecretStore: Sendable {
    func read(_ name: String) throws -> String?
    func write(_ value: String, as name: String) throws
    func remove(_ name: String) throws
}

import Foundation

@testable import TurnSignalCore

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

/// A throwaway home folder.
final class TemporaryHome {
    let url: URL
    var folder: Folder { .standard(home: url) }
    var manager: HookManager { HookManager(locations: locations, store: folder) }
    var locations: Locations {
        Locations(
            home: url, managedFolder: url.appending(path: "managed"),
            codexPolicyFiles: [url.appending(path: "etc/codex/requirements.toml")], applicationFolders: [],
            commandFolders: [])
    }

    init() {
        url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "ts-\(UUID().uuidString)")
        try! FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ text: String, to path: String) {
        let file = url.appending(path: path)
        try! FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try! Data(text.utf8).write(to: file)
    }
    func read(_ path: String) -> String? { try? String(contentsOf: url.appending(path: path), encoding: .utf8) }
    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url.appending(path: path).path) }
}

let start = Date(timeIntervalSince1970: 1_800_000_000)
let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()
let atTheMac = Presence()
let away = Presence(isLocked: true)

/// The engine with a clock that moves only when told.
struct Scene {
    var engine: Engine
    var now = start
    var presence = atTheMac
    var sent: [Alert] = []
    var sounds: [AlertEvent] = []

    init(_ change: (inout Settings) -> Void = { _ in }) {
        var settings = Settings()
        change(&settings)
        engine = Engine(settings: settings, calendar: utc)
    }

    var messages: [String] { sent.map { Wording.text(for: $0, detail: engine.settings.detail) } }

    mutating func happens(_ kind: SignalKind, _ tool: Tool = .codex, session: String = "a", turn: String? = nil, ago: Double = 0) {
        let signal = Signal(tool: tool, kind: kind, session: session, turn: turn, folder: "map-tiles", date: now.addingTimeInterval(-ago))
        take(engine.handle(signal, now: now, presence: presence))
        take(engine.tick(now: now, presence: presence))
    }

    /// Moves on by checking only when the engine asks to, the way the app does.
    mutating func wait(_ seconds: Double) {
        let end = now.addingTimeInterval(seconds)
        while let next = engine.nextCheck(after: now, presence: presence), next <= end {
            now = next
            take(engine.tick(now: now, presence: presence))
        }
        now = end
        take(engine.tick(now: now, presence: presence))
    }

    mutating func person(_ new: Presence) {
        presence = new
        take(engine.tick(now: now, presence: presence))
    }

    private mutating func take(_ effects: [Effect]) {
        for effect in effects {
            switch effect {
            case .send(let alert): sent.append(alert)
            case .sound(let event): sounds.append(event)
            }
        }
    }
}

/// A tiny web server on this machine that stands in for Teams.
final class StandIn: @unchecked Sendable {
    struct Answer { var status = 202, headers = [String: String](), drop = false }
    private let socketDescriptor: Int32
    private let lock = NSLock()
    private var answers: [Answer]
    private var received: [String] = []
    private var isStopped = false
    private let closed = DispatchSemaphore(value: 0)
    let port: UInt16
    var url: URL { URL(string: "http://127.0.0.1:\(port)/hook?sig=made-up")! }
    var bodies: [String] { lock.withLock { received } }

    init(_ answers: [Answer] = []) {
        self.answers = answers
        #if canImport(Darwin)
            let stream = SOCK_STREAM
        #else
            let stream = Int32(SOCK_STREAM.rawValue)
        #endif
        let listener = socket(AF_INET, stream, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                precondition(bind(listener, raw, length) == 0 && listen(listener, 16) == 0)
                getsockname(listener, raw, &length)
            }
        }
        socketDescriptor = listener
        port = UInt16(bigEndian: address.sin_port)
        Thread.detachNewThread { [self] in
            while true {
                let client = accept(listener, nil, nil)
                if client >= 0, !lock.withLock({ isStopped }) {
                    serve(client)
                    continue
                }
                if client >= 0 { close(client) }
                break
            }
            // Only this thread closes it. Closed from elsewhere, its number could go to the next test's server while this
            // one still listens on it.
            close(listener)
            closed.signal()
        }
    }

    func stop() {
        lock.withLock { isStopped = true }
        shutdown(socketDescriptor, Int32(SHUT_RDWR))
        knock()
        closed.wait()
    }

    /// Shutting down doesn't wake the listening thread on macOS. A visitor does.
    private func knock() {
        #if canImport(Darwin)
            let visitor = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            address.sin_port = port.bigEndian
            _ = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(visitor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            close(visitor)
        #endif
    }

    private func serve(_ client: Int32) {
        defer { close(client) }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = recv(client, &buffer, buffer.count, 0)
            if count <= 0 { return }
            data.append(contentsOf: buffer[..<count])
            guard let split = data.range(of: Data("\r\n\r\n".utf8)) else { continue }
            let head = String(decoding: data[..<split.lowerBound], as: UTF8.self).lowercased()
            let size = head.split(separator: "\r\n").first { $0.hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            if data.count - split.upperBound < size { continue }
            let answer = lock.withLock {
                received.append(String(decoding: data[split.upperBound...], as: UTF8.self))
                return answers.isEmpty ? Answer() : answers.removeFirst()
            }
            if answer.drop { return }
            let headers = answer.headers.map { "\($0): \($1)\r\n" }.joined()
            let reply = "HTTP/1.1 \(answer.status) X\r\nContent-Length: 0\r\nConnection: close\r\n\(headers)\r\n"
            _ = reply.withCString { send(client, $0, strlen($0), 0) }
            return
        }
    }
}

actor Recorder: Destination {
    nonisolated let name = "Recorder"
    private(set) var texts: [String] = []
    var results: [DeliveryResult]
    init(_ results: [DeliveryResult] = []) { self.results = results }
    func send(_ text: String) async -> DeliveryResult {
        texts.append(text)
        return results.isEmpty ? .delivered : results.removeFirst()
    }
}

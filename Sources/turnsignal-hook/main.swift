import Foundation
import TurnSignalCore

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

// A tool calls this from its hooks:
//
//     turnsignal-hook <tool> <event> [process id]   with the event's JSON on standard input
//
// It writes one small file and leaves. It never uses the network, never fails the tool, and never takes more than a
// second.

if CommandLine.arguments.dropFirst().first == "--version" {
    print(TurnSignal.version)
    exit(0)
}

signal(SIGPIPE, SIG_IGN)
signal(SIGALRM) { _ in _exit(0) }
alarm(1)

/// Reads standard input up to a limit. Anything past it isn't needed, but it's read so the tool isn't cut off.
func readInput(limit: Int = 4_000_000) -> Data {
    guard isatty(0) == 0 else { return Data() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 65_536)
    while true {
        let count = read(0, &buffer, buffer.count)
        if count <= 0 { break }
        if data.count < limit { data.append(contentsOf: buffer[..<count]) }
    }
    return data
}

let environment = ProcessInfo.processInfo.environment
let home = URL(filePath: environment["HOME"] ?? NSHomeDirectory())
let call = HookCall(folder: .standard(home: home), now: Date())
let result = call.run(arguments: Array(CommandLine.arguments.dropFirst()), input: readInput(), environment: environment)
if !result.reply.isEmpty { print(result.reply) }

#if os(macOS)
    if let sent = result.signal, call.shouldOpenApp(for: sent) {
        // Opens the app in the background, without waiting for it.
        let arguments = ["/usr/bin/open", "-g", "-b", TurnSignal.bundleIdentifier]
        var pointers: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        for stream in [0, 1, 2] as [Int32] {
            posix_spawn_file_actions_addopen(&actions, stream, "/dev/null", O_RDWR, 0)
        }
        var variables: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        var pid: pid_t = 0
        posix_spawn(&pid, arguments[0], &actions, nil, &pointers, &variables)
    }
#endif
exit(0)

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif

public enum ProcessCheck {
    public static func isRunning(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }
}

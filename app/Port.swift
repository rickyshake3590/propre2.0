// Which port the timer server uses, and whether ProPre2.0 is already open. The usual port is 3000. When another program
// has it, the next free one is used. Two copies of ProPre2.0 never run at once: they would write to the same slides.
import AppKit
import Darwin

enum Port {
    static let usual = Int(ProcessInfo.processInfo.environment["PROPRE_PORT"] ?? "") ?? 3000
    static let all = usual..<(usual + 20)

    /// Something answers there. Asked with a plain connection, because not every program speaks HTTP.
    static func isBusy(_ port: Int) -> Bool {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        defer { Darwin.close(s) }
        _ = fcntl(s, F_SETFL, O_NONBLOCK)
        var to = sockaddr_in()
        to.sin_family = sa_family_t(AF_INET)
        to.sin_port = in_port_t(UInt16(port)).bigEndian
        to.sin_addr.s_addr = inet_addr("127.0.0.1")
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let r = withUnsafePointer(to: &to) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, size) } }
        if r == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var p = pollfd(fd: s, events: Int16(POLLOUT), revents: 0)
        guard poll(&p, 1, 500) > 0 else { return true }   // no answer at all: not free
        var problem: Int32 = 0, n = socklen_t(MemoryLayout<Int32>.size)
        getsockopt(s, SOL_SOCKET, SO_ERROR, &problem, &n)
        return problem == 0
    }

    // MARK: ProPre2.0 is already open

    /// Written while the app is open, next to the slides: "process id, version"
    private static func mark(_ support: URL) -> URL { support.appendingPathComponent("open") }
    static func opened(in support: URL) { try? "\(getpid()) \(DevLog.version)".write(to: mark(support), atomically: true, encoding: .utf8) }
    static func closed(in support: URL) { try? FileManager.default.removeItem(at: mark(support)) }

    /// The copy that is open with these slides, if there is one
    static func other(in support: URL) -> NSRunningApplication? {
        if let text = try? String(contentsOf: mark(support), encoding: .utf8), let pid = Int32(text.split(separator: " ").first ?? ""),
           let app = sameApp(pid) { return app }
        // Before 2.8 there was no such file. Those versions only used the usual port.
        guard isBusy(usual), let server = Int32(run("/usr/sbin/lsof", "-nP", "-t", "-iTCP:\(usual)", "-sTCP:LISTEN").split(separator: "\n").first ?? ""),
              let parent = Int32(run("/bin/ps", "-o", "ppid=", "-p", "\(server)").trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        return sameApp(parent)
    }
    private static func sameApp(_ pid: Int32) -> NSRunningApplication? {
        guard pid != getpid(), let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
              app.bundleIdentifier == Bundle.main.bundleIdentifier else { return nil }
        return app
    }
    static func version(of app: NSRunningApplication) -> String {
        app.bundleURL.flatMap { NSDictionary(contentsOf: $0.appendingPathComponent("Contents/Info.plist")) }?["CFBundleShortVersionString"] as? String ?? "?"
    }

    /// The name of the program that has a port, for the log
    static func program(on port: Int) -> String {
        let lines = run("/usr/sbin/lsof", "-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fc").split(separator: "\n")
        return lines.first { $0.hasPrefix("c") }.map { String($0.dropFirst()) } ?? "another program"
    }

    private static func run(_ program: String, _ arguments: String...) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = arguments
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}

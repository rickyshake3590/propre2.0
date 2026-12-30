// The log for developers (Settings > Logs, js/logs.js). The app, the timer server and the output window all add lines to
// one file, logs/app.log, next to the timers. It stays on this Mac. Older ones are kept as app-1.log to app-4.log.
import AppKit
import Darwin

final class DevLog {
    static let shared = DevLog()
    private(set) var handle: FileHandle?
    private(set) var folder = FileManager.default.temporaryDirectory
    private var file: URL { folder.appendingPathComponent("app.log") }
    private var mark: URL { folder.appendingPathComponent("running") }   // there while the app is open
    private let started = Date()
    private var why = "Quit"
    private(set) var told = false   // another program or macOS asked the app to close, so it must not wait for an answer
    private var timers: [DispatchSourceTimer] = []
    private var signals: [DispatchSourceSignal] = []
    private var lastBeat = DispatchTime.now().uptimeNanoseconds
    private var lastCPU: [Int32: (UInt64, UInt64)] = [:]
    /// The parts of the app that are running, for their memory
    var parts: () -> [(String, Int32)] = { [] }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    // MARK: Writing

    func write(_ text: String, _ level: String = "INFO", from: String = "app") {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        let head = Self.stamp.string(from: Date()) + "  " + level.padding(toLength: 5, withPad: " ", startingAt: 0)
            + "  " + from.padding(toLength: 9, withPad: " ", startingAt: 0) + "  "
        try? handle?.write(contentsOf: Data((head + line + "\n").utf8))
    }

    func open(in support: URL) throws {
        let files = FileManager.default
        folder = support.appendingPathComponent("logs")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        if size() > 2_000_000 { rotate() }
        // Every part of the app writes at the end of the file, so no line lands on top of another
        let fd = Darwin.open(file.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)

        write("———— ProPre2.0 \(Self.version) opened, macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(Self.model) ————")
        if let last = try? String(contentsOf: mark, encoding: .utf8) {
            write("Last time the app did not close normally. It was \(last). It crashed, was forced to quit, or the Mac lost power.", "ERROR")
        }
        try? "version \(Self.version), opened \(Self.stamp.string(from: started))".write(to: mark, atomically: true, encoding: .utf8)
        watch()
    }

    /// Why the app is about to close, for the last line
    func closing(because reason: String) { why = reason }
    func close() {
        write("ProPre2.0 closed. Reason: \(why)")
        try? FileManager.default.removeItem(at: mark)
    }

    private func size() -> Int { ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int) ?? 0 }
    private func rotate() {
        let files = FileManager.default
        let old = { (n: Int) in self.folder.appendingPathComponent("app-\(n).log") }
        try? files.removeItem(at: old(4))
        for n in stride(from: 3, through: 1, by: -1) { try? files.moveItem(at: old(n), to: old(n + 1)) }
        // Copied and then emptied, because the other parts of the app may have it open
        try? files.copyItem(at: file, to: old(1))
        truncate(file.path, 0)
    }

    // MARK: Watching

    private func watch() {
        // Another program, or a shutdown, asks the app to close
        for (number, name) in [(SIGTERM, "asked by another program or by macOS"), (SIGINT, "stopped in Terminal")] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { self.why = name; self.told = true; NSApp.terminate(nil) }
            source.resume()
            signals.append(source)
        }
        NSSetUncaughtExceptionHandler { error in
            DevLog.shared.write("Crash: \(error.name.rawValue): \(error.reason ?? "")", "ERROR")
        }
        // The main thread should pass here twice a second. When it is late, the window was frozen.
        every(0.5, .main) {
            let now = DispatchTime.now().uptimeNanoseconds
            let late = Double(now - self.lastBeat) / 1e9 - 0.5
            self.lastBeat = now
            if late > 1 { self.write(String(format: "The app window was frozen for %.1f s", late), "WARN") }
        }
        every(60, .global(qos: .utility)) {
            let use = self.usage().map { "\($0.name) \($0.memory) MB, \($0.cpu)%" }.joined(separator: "; ")
            self.write("Memory and processor: \(use)")
            if self.size() > 20_000_000 { self.rotate() }
        }
    }
    private func every(_ seconds: Double, _ queue: DispatchQueue, _ work: @escaping () -> Void) {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + seconds, repeating: seconds)
        timer.setEventHandler(handler: work)
        timer.resume()
        timers.append(timer)
    }

    private let useLock = NSLock()
    /// Memory in MB, and the part of one processor core used since the last time this was asked
    func usage() -> [(name: String, memory: Int, cpu: Int)] {
        useLock.lock(); defer { useLock.unlock() }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return ([("App", getpid())] + parts()).compactMap { name, pid in
            var info = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &info) { p in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            guard ok == 0 else { return nil }
            let used = (info.ri_user_time + info.ri_system_time) * UInt64(base.numer) / UInt64(base.denom)
            let now = DispatchTime.now().uptimeNanoseconds
            var cpu = 0
            if let (u, t) = lastCPU[pid], now > t, used >= u { cpu = Int((Double(used - u) / Double(now - t) * 100).rounded()) }
            lastCPU[pid] = (used, now)
            return (name, Int(info.ri_phys_footprint / 1_048_576), cpu)
        }
    }

    private static let model: String = {
        var n = 0
        sysctlbyname("hw.model", nil, &n, nil, 0)
        var text = [CChar](repeating: 0, count: max(n, 1))
        sysctlbyname("hw.model", &text, &n, nil, 0)
        return String(cString: text)
    }()

    // MARK: Reading

    /// The lines after a place in the file. The first time, only the last part.
    private func read(after: Int?) -> [String: Any] {
        let end = size()
        var from = after ?? max(0, end - 400_000)
        let restart = from > end
        if restart { from = 0 }
        if end - from > 400_000 { from = end - 400_000 }
        guard let f = try? FileHandle(forReadingFrom: file) else { return ["text": "", "next": 0, "restart": true] }
        defer { try? f.close() }
        try? f.seek(toOffset: UInt64(from))
        var data = (try? f.read(upToCount: end - from)) ?? Data()
        // Only whole lines
        if from > 0, after == nil || from != after, let n = data.firstIndex(of: 10) { from += n - data.startIndex + 1; data = data[(n + 1)...] }
        if let n = data.lastIndex(of: 10) { data = data[data.startIndex...n] } else { data = Data() }
        return ["text": String(decoding: data, as: UTF8.self), "next": from + data.count, "restart": restart]
    }

    private static let reports = [FileManager.default.homeDirectoryForCurrentUser.path, ""].flatMap {
        ["\($0)/Library/Logs/DiagnosticReports", "\($0)/Library/Logs/DiagnosticReports/Retired"]
    }.map { URL(fileURLWithPath: $0) }

    /// The reports that macOS writes when a part of this app crashes or hangs, newest first
    private func crashFiles() -> [URL] {
        let found = Self.reports.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] }
            .filter { f in ["ProPre2.0", "propre-output"].contains { f.lastPathComponent.hasPrefix($0 + "-") || f.lastPathComponent.hasPrefix($0 + "_") } }
        let day = { (f: URL) in (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        return Array(found.map { ($0, day($0)) }.sorted { $0.1 > $1.1 }.map(\.0).prefix(20))
    }

    private func crash(_ file: URL) -> (info: [String: Any], text: String) {
        let raw = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        let cut = raw.firstIndex(of: "\n") ?? raw.endIndex
        let json = { (s: Substring) in (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }
        let head = json(raw[..<cut]), body = json(raw[cut...])
        let part = file.lastPathComponent.hasPrefix("propre-output") ? "Output window" : "App"
        guard !body.isEmpty else {
            return (["file": file.lastPathComponent, "part": part, "when": "", "version": "", "reason": "Report of another kind"], String(raw.prefix(20_000)))
        }
        let exception = body["exception"] as? [String: Any] ?? [:], end = body["termination"] as? [String: Any] ?? [:]
        let said = (body["asi"] as? [String: [String]] ?? [:]).values.flatMap { $0 }
        let reason = end["indicator"] as? String ?? exception["type"] as? String ?? "Unknown"
        let when = String((head["timestamp"] as? String ?? "").prefix(19)), version = head["app_version"] as? String ?? "?"
        // A copy in another place, such as one made for a test, is not the app that is open now
        let path = body["procPath"] as? String ?? ""
        let other = !path.isEmpty && !path.contains("/Applications/") && !path.contains("/Desktop/") && !Bundle.main.bundlePath.hasPrefix((path as NSString).deletingLastPathComponent)

        let images = body["usedImages"] as? [[String: Any]] ?? []
        func lines(_ frames: [[String: Any]]) -> String {
            frames.prefix(40).enumerated().map { i, f in
                let image = (f["imageIndex"] as? Int).flatMap { images.indices.contains($0) ? images[$0]["name"] as? String : nil } ?? "?"
                let place = (f["sourceFile"] as? String).map { " (\($0):\(f["sourceLine"] as? Int ?? 0))" } ?? ""
                return "\(i)  \(image)  \(f["symbol"] as? String ?? "+\(f["imageOffset"] as? Int ?? 0)")\(place)"
            }.joined(separator: "\n")
        }
        var text = "\(part) \(version)\n\(when)\n\(path)\n\nReason: \(reason)\nType: \(exception["type"] as? String ?? "?") \(exception["signal"] as? String ?? "")\n"
        if let sub = exception["subtype"] as? String { text += "Detail: \(sub)\n" }
        if !said.isEmpty { text += "Message: \(said.joined(separator: "\n"))\n" }
        if let frames = body["lastExceptionBacktrace"] as? [[String: Any]] { text += "\nWhere it went wrong:\n\(lines(frames))\n" }
        if let n = body["faultingThread"] as? Int, let threads = body["threads"] as? [[String: Any]], threads.indices.contains(n) {
            text += "\nThread that crashed (\(n)):\n\(lines(threads[n]["frames"] as? [[String: Any]] ?? []))\n"
        }
        return (["file": file.lastPathComponent, "part": part, "when": when, "version": version, "reason": reason, "other": other], text)
    }

    /// Everything in one text, to send to whoever repairs the app
    private func report(_ extra: String) -> String {
        var text = "ProPre2.0 report, \(Self.stamp.string(from: Date()))\nVersion \(Self.version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(Self.model)\n"
        text += usage().map { "\($0.name): \($0.memory) MB, \($0.cpu)% of a core" }.joined(separator: "\n") + "\n\(extra)\n"
        let crashes = crashFiles().prefix(10).map { crash($0).text }
        text += "\n======== Crash reports: \(crashes.count) ========\n\n" + crashes.joined(separator: "\n--------\n\n")
        for name in ["app-1.log", "app.log"] {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { continue }
            text += "\n======== \(name) ========\n\n" + String(decoding: data.suffix(3_000_000), as: UTF8.self)
        }
        return text
    }

    /// A request from js/logs.js. Read outside the main thread, so a long log never holds up the window.
    func answer(_ request: [String: Any], _ reply: @escaping (Any?, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var result: Any? = NSNull(), problem: String?
            switch request["what"] as? String {
            case "read": result = self.read(after: (request["after"] as? NSNumber)?.intValue)
            case "info":
                result = ["version": Self.version, "open": Date().timeIntervalSince(self.started), "crashes": self.crashFiles().map { self.crash($0).info },
                          "use": self.usage().map { ["name": $0.name, "memory": $0.memory, "cpu": $0.cpu] }]
            case "use": result = self.usage().map { ["name": $0.name, "memory": $0.memory, "cpu": $0.cpu] }
            case "crash":
                if let file = self.crashFiles().first(where: { $0.lastPathComponent == request["file"] as? String }) { result = self.crash(file).text }
                else { problem = "That report is not there any more." }
            case "report": result = self.report(request["extra"] as? String ?? "")
            case "folder": DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([self.file]) }
            default: problem = "Unknown request"
            }
            DispatchQueue.main.async { reply(problem == nil ? result : nil, problem) }
        }
    }
}

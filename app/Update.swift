import AppKit
import CryptoKit
import Security

/// Asks GitHub if there is a newer version, and can put it in the place of this one. Nothing is installed unless it was
/// asked for in the dashboard (js/update.js): "Update now", or "Install when I quit".
/// A version is offered once it is published as a release of the repository in Info.plist (ProPreUpdateRepo), with a tag
/// such as v2.13. make_update.command makes the two files for it: the installer (.dmg) for new Macs, and a .update file.
/// That file is a signature of 64 bytes and then a zip of the app. Only the key that belongs to ProPreUpdateKey can make
/// the signature, so a file from anybody else, or a damaged one, is never opened.
final class Update {
    enum State: String { case unknown, current, available, unpublished, failed }
    enum After { case nothing, open, stayClosed }
    struct Problem: LocalizedError { let errorDescription: String?; init(_ text: String) { errorDescription = text } }

    let version = Update.info("CFBundleShortVersionString")
    private let repo = Update.info("ProPreUpdateRepo")
    private let feed = Update.info("ProPreUpdateFeed")   // only in test copies: another place to look
    private let support: URL
    private let log: (String) -> Void
    private var state = State.unknown
    private var latest = ""
    private var notes = ""          // what is new in it, as written in the release
    private var download: URL?      // for the web browser
    private var package: URL?       // the .update file
    private var task: URLSessionDownloadTask?
    private var waiting: [(String?) -> Void] = []
    private var fresh: (version: String, app: URL)?   // downloaded and checked
    private var after = After.nothing
    var whenQuitting = false        // "Install when I quit"
    /// How the last update went, told once to the dashboard
    private(set) var result: [String: Any]?

    init(support: URL, log: @escaping (String) -> Void) { self.support = support; self.log = log }
    private static func info(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }

    var answer: [String: Any] {
        ["version": version, "state": state.rawValue, "latest": latest, "auto": package != nil && canReplace, "notes": state == .available ? notes : Update.mine(version), "ready": fresh?.version == latest && !latest.isEmpty]
    }

    // MARK: Looking

    func check(_ done: @escaping () -> Void) {
        guard let url = URL(string: feed.isEmpty ? "https://api.github.com/repos/\(repo)/releases/latest" : feed + "latest") else { state = .failed; return done() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ProPre2.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let release = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            DispatchQueue.main.async {
                self.read(status, release)
                done()
            }
        }.resume()
    }

    private func read(_ status: Int, _ release: [String: Any]?) {
        if status == 404 { state = .unpublished; return }
        guard status == 200, let release = release, let tag = release["tag_name"] as? String, let number = Update.numbers(tag) else {
            state = .failed
            return
        }
        latest = number.map(String.init).joined(separator: ".")
        state = Update.isNewer(number, than: Update.numbers(version) ?? []) ? .available : .current
        notes = String((release["body"] as? String ?? "").prefix(20_000))
        let files = (release["assets"] as? [[String: Any]] ?? []).compactMap { $0["browser_download_url"] as? String }
        let file = files.first { $0.lowercased().hasSuffix(".dmg") } ?? files.first { $0.lowercased().hasSuffix(".pkg") }
        download = [file, release["html_url"] as? String].compactMap { $0 }.compactMap(trusted).first
        package = files.first { $0.lowercased().hasSuffix(".update") }.flatMap(trusted)
    }

    /// Only files of this repository on GitHub are ever used
    private func trusted(_ text: String) -> URL? {
        if !feed.isEmpty { return text.hasPrefix(feed) ? URL(string: text) : nil }
        guard let url = URL(string: text), url.scheme == "https", url.host == "github.com", url.user == nil,
              !repo.isEmpty, url.path.lowercased().hasPrefix("/\(repo.lowercased())/releases/"), !url.path.contains("..") else { return nil }
        return url
    }

    /// What is new in this version: its part of CHANGELOG.md, which is inside the app
    private static func mine(_ version: String) -> String {
        guard let url = Bundle.main.url(forResource: "CHANGELOG", withExtension: "md"), let all = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        guard let part = all.components(separatedBy: "\n## ").first(where: { $0.hasPrefix(version + " ") || $0.hasPrefix(version + "\n") }) else { return "" }
        return part.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
    }

    func openDownload() -> Bool {
        guard state == .available, let url = download else { return false }
        return NSWorkspace.shared.open(url)
    }

    // MARK: Downloading and checking. The app that is open is not touched.

    var progress: Double { task?.progress.fractionCompleted ?? 0 }
    private var folder: URL { support.appendingPathComponent("update") }

    /// Answers with what went wrong, or nothing when the new version is ready
    func prepare(_ done: @escaping (String?) -> Void) {
        if let fresh = fresh, fresh.version == latest { return done(nil) }
        guard state == .available, let url = package else { return done("Check for updates again.") }
        waiting.append(done)
        guard task == nil else { return }   // already on its way
        let wanted = latest
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForRequest = 30      // seconds without any data
        settings.timeoutIntervalForResource = 900
        let session = URLSession(configuration: settings)
        task = session.downloadTask(with: url) { file, response, error in
            let got = Result { try self.unpack(file, (response as? HTTPURLResponse)?.statusCode ?? 0, wanted) }
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self.task = nil
                var problem: String?
                switch got {
                case .success(let app):
                    self.fresh = (wanted, app)
                    self.log("Update \(wanted) is downloaded and checked.")
                case .failure(let error):
                    problem = (error as? Problem)?.errorDescription ?? "The update could not be unpacked. The disk may be full."
                    self.log("Update \(wanted) was not used: \(problem!) \(error is Problem ? "" : error.localizedDescription)")
                }
                let all = self.waiting
                self.waiting = []
                all.forEach { $0(problem) }
            }
        }
        task?.resume()
    }

    private func unpack(_ file: URL?, _ status: Int, _ wanted: String) throws -> URL {
        guard let file = file, status == 200 else { throw Problem("The download did not finish. Check the internet and try again.") }
        let size = (try file.resourceValues(forKeys: [.fileSizeKey])).fileSize ?? 0
        guard size > 64, size < 300_000_000 else { throw Problem("The download is damaged. Try again.") }
        let data = try Data(contentsOf: file)
        guard let raw = Data(base64Encoded: Update.info("ProPreUpdateKey")), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw),
              key.isValidSignature(data.prefix(64), for: data.dropFirst(64)) else {
            throw Problem("The download is damaged or is not from the maker of ProPre2.0, so it was not used.")
        }
        let files = FileManager.default
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let zip = folder.appendingPathComponent("new.zip")
        try data.dropFirst(64).write(to: zip)
        guard try Update.run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path], seconds: 60) else { throw Problem("The update could not be unpacked. The disk may be full.") }
        try? files.removeItem(at: zip)
        let app = folder.appendingPathComponent("ProPre2.0.app")
        try inspect(app, wanted)
        return app
    }

    /// The right app, newer, whole, and it starts on this Mac
    private func inspect(_ app: URL, _ wanted: String) throws {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) as? [String: Any] ?? [:]
        guard info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier, let its = info["CFBundleShortVersionString"] as? String,
              its == wanted, let number = Update.numbers(its), Update.isNewer(number, than: Update.numbers(version) ?? []) else {
            throw Problem("The download is not version \(wanted), so it was not used.")
        }
        let needs = Update.numbers(info["LSMinimumSystemVersion"] as? String ?? "") ?? [0], now = ProcessInfo.processInfo.operatingSystemVersion
        if Update.isNewer(needs, than: [now.majorVersion, now.minorVersion, now.patchVersion]) {
            throw Problem("Version \(wanted) needs macOS \(needs.map(String.init).joined(separator: ".")) or newer.")
        }
        var code: SecStaticCode?
        let strict = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code = code,
              SecStaticCodeCheckValidity(code, strict, nil) == errSecSuccess else { throw Problem("The download is damaged, so it was not used.") }
        // "--check" makes it start and close at once (main.swift)
        guard (try? Update.run(app.appendingPathComponent("Contents/MacOS/ProPre2.0").path, ["--check"], seconds: 30)) == true else {
            throw Problem("Version \(wanted) does not start on this Mac, so it was not used.")
        }
    }

    private static func run(_ program: String, _ arguments: [String], seconds: Double) throws -> Bool {
        let process = Process(), ended = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        if ended.wait(timeout: .now() + seconds) == .timedOut { process.terminate(); return false }
        return process.terminationReason == .exit && process.terminationStatus == 0
    }

    // MARK: Changing places

    private let here = Bundle.main.bundleURL
    /// Next to the app: first the new version, and after the change the old one
    private var beside: URL { here.deletingLastPathComponent().appendingPathComponent(".ProPre2.0-update.app") }
    private var note: URL { support.appendingPathComponent("update-result.json") }
    private var canReplace: Bool {
        here.pathExtension == "app" && !here.path.contains("/AppTranslocation/") && FileManager.default.isWritableFile(atPath: here.deletingLastPathComponent().path)
    }

    /// Copies the new version next to this one, so that a full disk is noticed before anything closes
    func place() throws {
        guard let fresh = fresh else { throw Problem("The update is not ready. Try again.") }
        guard canReplace else { throw Problem("ProPre2.0 may not be changed in this folder. Move it to Applications first.") }
        drop()
        do { try FileManager.default.copyItem(at: fresh.app, to: beside) } catch {
            drop()
            throw Problem("The update could not be put in place. The disk may be full.")
        }
    }
    /// Not now after all
    func drop() {
        after = .nothing
        try? FileManager.default.removeItem(at: beside)
    }
    /// The dashboard has asked everything, and the app closes now
    func leaving(update: Bool) {
        if update { after = .open; return }
        guard whenQuitting, state == .available, fresh?.version == latest else { return }
        do { try place(); after = .stayClosed } catch { log("The update was not installed: \(error.localizedDescription)") }
    }

    /// The last thing before the app is gone. The two change places in one step, so there is always a whole app there.
    func finish() {
        guard after != .nothing, let fresh = fresh else { return }
        let said = try? JSONSerialization.data(withJSONObject: ["to": fresh.version, "from": version, "opened": after == .open ? "by-update" : "by-hand"])
        try? said?.write(to: note, options: .atomic)
        let changed = renamex_np(beside.path, here.path, UInt32(RENAME_SWAP)) == 0
        log(changed ? "Updated from \(version) to \(fresh.version)." : "The update could not change places: \(String(cString: strerror(errno)))")
        if after == .open { openAgain(changed ? "open-and-watch" : "open") }
    }

    /// Opens the app when this one has gone. The new one removes the note when its dashboard is there. If that does not
    /// happen within a minute, the old one is put back and opened. "watch" is only that second part, for a new version that
    /// was installed at the last quit and is opened by hand.
    private func openAgain(_ job: String) {
        let script = """
        pid="$1" app="$2" beside="$3" note="$4" job="$5"; shift 5
        if [ "$job" != watch ]; then
          for i in $(seq 1 150); do kill -0 "$pid" 2>/dev/null || break; sleep 0.2; done
          open -n "$@" "$app"
          [ "$job" != open ] || exit 0
        fi
        for i in $(seq 1 120); do [ -e "$note" ] || exit 0; sleep 0.5; done
        real="$(cd "$app" && pwd -P)"
        stop() { ps -axo pid=,comm= | while read -r p c; do case "$c" in "$app/Contents/MacOS/ProPre2.0"|"$real/Contents/MacOS/ProPre2.0") kill "$1" "$p";; esac; done; }
        stop -TERM; sleep 3; stop -KILL; sleep 1
        [ -e "$note" ] && [ -d "$beside" ] || exit 0
        mv "$app" "$beside.bad" && mv "$beside" "$app" && rm -rf "$beside.bad"
        open -n "$@" "$app"
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Settings for a test copy go along. Normally there are none.
        let settings = ProcessInfo.processInfo.environment.filter { $0.key.hasPrefix("PROPRE_") }.flatMap { ["--env", "\($0.key)=\($0.value)"] }
        helper.arguments = ["-c", script, "sh", String(getpid()), here.path, beside.path, note.path, job] + settings
        do { try helper.run() } catch { log("ProPre2.0 could not open again: \(error.localizedDescription)") }
    }

    // MARK: Afterwards

    /// At the start: was this Mac just updated?
    func readNote() {
        guard let data = try? Data(contentsOf: note), let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: String], let to = said["to"] else { return }
        result = ["to": to, "worked": to == version]
        if to == version, said["opened"] == "by-hand", FileManager.default.fileExists(atPath: beside.path) { openAgain("watch") }
        log(to == version ? "This is the new version, updated from \(said["from"] ?? "?")." : "The update to \(to) did not work, so this is still \(version).")
    }
    /// The dashboard is there, so this version works. The old one goes to the Trash.
    func started() {
        let files = FileManager.default
        if result?["worked"] as? Bool == true, files.fileExists(atPath: beside.path) {
            let old = (NSDictionary(contentsOf: beside.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String) ?? "old"
            let named = support.appendingPathComponent("ProPre2.0 (\(old)).app")
            if (try? files.moveItem(at: beside, to: named)) != nil, (try? files.trashItem(at: named, resultingItemURL: nil)) == nil { try? files.removeItem(at: named) }
        }
        try? files.removeItem(at: note)
        if after == .nothing { try? files.removeItem(at: beside) }
        if fresh == nil, task == nil { try? files.removeItem(at: folder) }
    }
    func takeResult() -> [String: Any]? { defer { result = nil }; return result }

    /// "v2.10" becomes [2, 10]. Anything else is not a version.
    static func numbers(_ tag: String) -> [Int]? {
        let parts = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).components(separatedBy: ".")
        let numbers = parts.compactMap { $0.count < 7 && $0.allSatisfy { $0.isASCII && $0.isNumber } ? Int($0) : nil }
        return numbers.count == parts.count && parts.count <= 4 ? numbers : nil
    }

    static func isNewer(_ a: [Int], than b: [Int]) -> Bool {
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

// What the setup guide (js/setup.js) needs from the Mac: is the app in Applications, may it use the local network,
// and the right page of System Settings.
import AppKit
import Network

/// Finds out whether macOS lets this app use the local network. macOS has no direct question for that, so the app
/// announces itself and looks for its own announcement. The first time, that makes macOS ask the user.
final class NetworkCheck {
    private(set) var state = "unknown"      // unknown, asking, allowed or denied
    private var listener: NWListener?
    private var browser: NWBrowser?
    private let type = "_propre-check._tcp"
    private let name = UUID().uuidString

    func start() {
        guard state != "asking" else { return }
        stop()
        state = "asking"
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = false
        guard let listener = try? NWListener(using: parameters) else { state = "denied"; return }
        listener.service = NWListener.Service(name: name, type: type)
        listener.newConnectionHandler = { $0.cancel() }
        listener.start(queue: .main)
        self.listener = listener

        let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self = self else { return }
            let found = results.contains { if case .service(let name, _, _, _) = $0.endpoint { return name == self.name }; return false }
            if found { self.state = "allowed"; self.stop() }
        }
        browser.stateUpdateHandler = { [weak self] state in
            // Refused. It keeps looking, so turning it on in System Settings is noticed here
            guard let self = self, self.browser != nil else { return }
            switch state {
            case .waiting, .failed: self.state = "denied"
            default: break
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// Looks again, for after a change in System Settings
    func again() {
        if state == "asking" || state == "denied" { stop(); state = "unknown"; start() }
    }

    func stop() {
        browser?.cancel(); listener?.cancel()
        browser = nil; listener = nil
    }
}

enum Install {
    static let here = Bundle.main.bundleURL
    // The variable is for tests
    private static let folder = ProcessInfo.processInfo.environment["PROPRE_APPLICATIONS"] ?? "/Applications"
    static var inApplications: Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return here.path.hasPrefix(folder + "/") || here.path.hasPrefix(home + "/Applications/")
    }

    /// Copies the app into Applications. The copy is opened when this one has quit. An older one there goes to the Trash.
    static func moveToApplications() throws {
        let files = FileManager.default
        let target = URL(fileURLWithPath: folder).appendingPathComponent("ProPre2.0.app")
        let fresh = URL(fileURLWithPath: folder).appendingPathComponent(".ProPre2.0-\(UUID().uuidString).app")
        do {
            try files.copyItem(at: here, to: fresh)      // the whole copy first, so a full disk cannot leave half an app
            if files.fileExists(atPath: target.path) { try files.trashItem(at: target, resultingItemURL: nil) }
            try files.moveItem(at: fresh, to: target)
        } catch {
            try? files.removeItem(at: fresh)
            throw error
        }
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/sh")
        opener.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh",
                            String(ProcessInfo.processInfo.processIdentifier), target.path]
        try opener.run()
        NSApp.terminate(nil)
    }
}

// ProPre2.0 as a Mac app. Everything is inside it: the dashboard (index.html) in its own window, the timer server
// (server.pl, run by the Perl that comes with macOS) and the full screen output window (output-app).
// Timers are kept in ~/Library/Application Support/ProPre2.0, so replacing the app does not lose them.
// Built by make_desktop_app.command.
import AppKit
import UniformTypeIdentifiers
import WebKit

final class App: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply {
    private let port = ProcessInfo.processInfo.environment["PROPRE_PORT"] ?? "3000"
    // The screen used until one is chosen with the gear. If it is not connected, the first other screen is used.
    private let defaultScreen = "BMD HDMI"
    private var base: URL { URL(string: "http://127.0.0.1:\(port)")! }

    private let support: URL = {
        if let path = ProcessInfo.processInfo.environment["PROPRE_SUPPORT"] { return URL(fileURLWithPath: path) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ProPre2.0")
    }()
    private var timersFile: URL { support.appendingPathComponent("timers.json") }

    private var window: NSWindow!
    private var webView: WKWebView!
    private var server: Process?
    private var output: Process?
    private var log: FileHandle?
    private var link: Link?
    private let network = NetworkCheck()
    // There while a new Mac has not finished the setup guide
    private var setupMark: URL { support.appendingPathComponent("setup-not-finished") }
    private var quitting = false
    private var serverReady = false
    private var activity: NSObjectProtocol?

    // MARK: Starting

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Stops macOS slowing the timers down while another app is in front
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Running timers")
        buildMenu()
        buildWindow()
        do {
            try prepareFiles()
        } catch {
            return stop("ProPre2.0 could not open its folder", "\(support.path)\n\n\(error.localizedDescription)")
        }
        // Same as before: ProPre2.0 stops when the Mac goes to sleep
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                          queue: .main) { _ in NSApp.terminate(nil) }
        waitForFreePort(tries: 4)
    }

    private func prepareFiles() throws {
        let files = FileManager.default
        try files.createDirectory(at: support, withIntermediateDirectories: true)
        // First run: start with the timers that were in the project folder when the app was built
        if !files.fileExists(atPath: timersFile.path) { files.createFile(atPath: setupMark.path, contents: nil) }
        if !files.fileExists(atPath: timersFile.path),
           let starter = Bundle.main.url(forResource: "timers", withExtension: "json") {
            try files.copyItem(at: starter, to: timersFile)
        }
        let path = support.appendingPathComponent("server.log").path
        files.createFile(atPath: path, contents: nil)   // a new log for every launch
        log = FileHandle(forWritingAtPath: path)
    }

    private func ask(_ done: @escaping (Bool) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api/live"))
        request.timeoutInterval = 1
        URLSession.shared.dataTask(with: request) { _, response, _ in
            DispatchQueue.main.async { done(response != nil) }
        }.resume()
    }

    // A server left by an app that crashed closes itself within a second, so look more than once
    private func waitForFreePort(tries: Int) {
        ask { busy in
            if !busy {
                self.startServer()
                self.waitForServer(tries: 50)
            } else if tries > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.waitForFreePort(tries: tries - 1) }
            } else {
                self.stop("ProPre2.0 cannot start yet",
                          "Something else is already using port \(self.port). If ProPre2.0 was started another way, "
                          + "run stop_propre.command, then open this app again.")
            }
        }
    }

    private func waitForServer(tries: Int) {
        ask { ready in
            if ready {
                self.serverReady = true
                self.webView.load(URLRequest(url: self.base.appendingPathComponent("index.html")))
                self.startOutput()
                self.link = Link(server: self.base) { self.log?.write(Data(($0 + "\n").utf8)) }
            } else if tries > 1, self.server?.isRunning == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.waitForServer(tries: tries - 1) }
            } else {
                self.stop("The timer server did not start",
                          "Details are in \(self.support.appendingPathComponent("server.log").path)")
            }
        }
    }

    private func stop(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Quit")
        alert.runModal()
        NSApp.terminate(nil)
    }

    // MARK: The server and the output window

    private func launch(_ program: String, _ arguments: [String], ended: @escaping (Process) -> Void) -> Process? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.merging([
            "PROPRE_PORT": port,
            "PROPRE_DATA": timersFile.path,
            "PROPRE_OUTPUT_DATA": support.appendingPathComponent("output-settings.json").path,
            "PROPRE_LINK_DATA": support.appendingPathComponent("link.json").path,
            "PROPRE_PARENT": String(getpid()),   // both close by themselves if this app is gone
        ]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        if let log = log { process.standardOutput = log; process.standardError = log }
        process.terminationHandler = { process in DispatchQueue.main.async { ended(process) } }
        do { try process.run() } catch {
            log?.write(Data("Could not start \(program): \(error.localizedDescription)\n".utf8))
            return nil
        }
        return process
    }

    private func startServer() {
        guard let script = Bundle.main.path(forResource: "server", ofType: "pl") else { return }
        server = launch("/usr/bin/perl", [script]) { [weak self] _ in
            // The dashboard still has the running timers, so a restarted server catches up by itself
            guard let self = self, !self.quitting, self.serverReady else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if !self.quitting { self.startServer() } }
        }
    }

    private func startOutput() {
        let program = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/propre-output").path
        let page = base.appendingPathComponent("output.html").absoluteString
        output = launch(program, [page, defaultScreen]) { [weak self] process in
            guard let self = self, process === self.output else { return }
            self.output = nil
            // Closed by its own close button: leave it closed. Anything else: bring it straight back.
            let closedByHand = process.terminationReason == .exit && process.terminationStatus == 0
            if self.quitting || closedByHand { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if !self.quitting, self.output == nil { self.startOutput() }
            }
        }
    }

    @objc private func restartOutput() {
        guard serverReady else { return }
        let old = output
        output = nil
        old?.terminate()
        startOutput()
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        for process in [output, server] where process?.isRunning == true {
            process?.terminate()
            process?.waitUntilExit()
        }
    }

    // MARK: The dashboard window

    private func buildWindow() {
        let setup = WKWebViewConfiguration()
        setup.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "saveFile")
        setup.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "setup")
        webView = WKWebView(frame: .zero, configuration: setup)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "ProPre2.0"
        window.appearance = NSAppearance(named: .darkAqua)
        // The title bar takes the colour of the dashboard's header (--bg in index.html), so the two read as one
        window.backgroundColor = NSColor(red: 17 / 255, green: 18 / 255, blue: 20 / 255, alpha: 1)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 800, height: 560)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false   // closing hides it; the timers and output carry on
        window.contentView = webView
        window.center()
        window.setFrameAutosaveName("Dashboard")
        showDashboard()
    }

    @objc private func showDashboard() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !window.isVisible { showDashboard() }
        return true
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: The setup guide (js/setup.js)

    private func setup(_ request: [String: Any], _ reply: (Any?, String?) -> Void) {
        switch request["action"] as? String {
        case "status":
            return reply(["installed": Install.inApplications, "network": network.state,
                          "fresh": FileManager.default.fileExists(atPath: setupMark.path)], nil)
        case "zoom": window.zoom(nil)   // the header was double-clicked: fill the screen, or go back
        case "network": network.start()
        case "again": network.again()
        case "done":
            network.stop()
            try? FileManager.default.removeItem(at: setupMark)
        case "settings":
            let page = request["page"] as? String == "network"
                ? "com.apple.preference.security?Privacy_LocalNetwork" : "com.apple.Displays-Settings.extension"
            if let url = URL(string: "x-apple.systempreferences:" + page) { NSWorkspace.shared.open(url) }
        case "move":
            do { try Install.moveToApplications() } catch {
                return reply(nil, "ProPre2.0 could not be moved. Drag it into the Applications folder yourself. (\(error.localizedDescription))")
            }
        default: return reply(nil, "Unknown request")
        }
        reply(NSNull(), nil)
    }

    @objc private func openSetup() {
        showDashboard()
        webView.evaluateJavaScript("window.Setup && Setup.open()", completionHandler: nil)
    }

    // MARK: Timer bundles (js/bundle.js)

    /// Export: shows the Save window. Answers with the file's name, or nothing when it was cancelled.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        if message.name == "setup" {
            guard message.frameInfo.isMainFrame, let request = message.body as? [String: Any] else { return replyHandler(nil, "Unknown request") }
            return setup(request, replyHandler)
        }
        guard message.frameInfo.isMainFrame, let file = message.body as? [String: Any],
              let name = file["name"] as? String, let text = file["text"] as? String else {
            return replyHandler(nil, "Nothing to save")
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.isExtensionHidden = false
        panel.beginSheetModal(for: window) { answer in
            guard answer == .OK, let url = panel.url else { return replyHandler(NSNull(), nil) }
            do {
                try Data(text.utf8).write(to: url, options: .atomic)
                replyHandler(url.lastPathComponent, nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    /// Import: the page's file field needs this to show the Open window
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.message = "Choose a ProPre2.0 timer bundle"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "proprev2"), .json].compactMap { $0 }
        panel.beginSheetModal(for: window) { answer in completionHandler(answer == .OK ? panel.urls : nil) }
    }

    // MARK: Menu (also what makes Cmd+C, Cmd+V and Cmd+Q work)

    private func buildMenu() {
        let bar = NSMenu()
        func menu(_ title: String, _ items: [NSMenuItem]) {
            let top = NSMenuItem()
            let sub = NSMenu(title: title)
            items.forEach(sub.addItem)
            top.submenu = sub
            bar.addItem(top)
        }
        func item(_ title: String, _ action: Selector, _ key: String = "", target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            return item
        }
        menu("ProPre2.0", [
            item("About ProPre2.0", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Hide ProPre2.0", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item("Quit ProPre2.0", #selector(NSApplication.terminate(_:)), "q"),
        ])
        menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "Z"),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        menu("Output", [item("Restart Output Window", #selector(restartOutput), target: self)])
        menu("Window", [
            item("Dashboard", #selector(showDashboard), "1", target: self),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Help", [item("Setup Guide", #selector(openSetup), target: self)])
        NSApp.mainMenu = bar
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = App()
app.delegate = delegate
app.run()

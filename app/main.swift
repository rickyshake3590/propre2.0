// ProPre2.0 as a Mac app. Everything is inside it: the dashboard (index.html) in its own window, the timer server
// (server.pl, run by the Perl that comes with macOS) and the full screen output window (output-app).
// Timers are kept in ~/Library/Application Support/ProPre2.0, so replacing the app does not lose them.
// Built by make_desktop_app.command.
import AppKit
import UniformTypeIdentifiers
import WebKit

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply, NSMenuItemValidation {
    private var port = Port.usual   // another one when that is taken (Port.swift)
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
    private var link: Link?
    private let network = NetworkCheck()
    private lazy var update = Update(support: support) { DevLog.shared.write($0) }
    // There while a new Mac has not finished the setup guide
    private lazy var phoneName = PhoneName { DevLog.shared.write($0) }
    private var setupMark: URL { support.appendingPathComponent("setup-not-finished") }
    private var quitting = false
    private var serverReady = false
    private var pageReady = false
    private var waitingFiles: [URL] = []   // opened in the Finder before the dashboard was there
    private var activity: NSObjectProtocol?
    private var askFirst = false    // something is not saved, or a timer is running (js/quit.js)
    private var mayQuit = false
    private var byHand = false      // someone chose Quit or the red button, so it always asks
    private var asleep = false
    private var opened: (slides: Data, at: Date)?   // the slides as they were when the app was opened, or at the last ⌘S
    private var savedByHand = false
    private var pointer: Timer?
    // What the menu bar can do now and what it is called, from the dashboard (js/commands.js)
    private var menuCan: [String: Bool] = [:], menuTitles: [String: String] = [:], menuKeys: [String: String] = [:]
    private var putBack: [Int]?     // "Don't save" was chosen: their order then
    private var begun = false       // this copy uses the slides; not when another one is open
    private var carryOn = true      // for the first start of the server: go on after a crash or sleep
    /// What is on the big screen and running, written by server.pl. Still there at the start means it did not close normally.
    private var carryFile: URL { support.appendingPathComponent("carry-on.json") }

    // MARK: Starting

    func applicationDidFinishLaunching(_ notification: Notification) {
        // As long as the app is open the Mac and its screens stay awake: nobody touches the Mac during a long sermon, and
        // macOS would turn the screens off and then sleep. It also stops macOS slowing the timers down behind other apps.
        // Only choosing Sleep or closing the lid still puts the Mac to sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "ProPre2.0 is open")
        buildMenu()
        if let other = Port.other(in: support) { return alreadyOpen(other) }
        begin()
    }

    /// Two copies would write to the same slides, so there is only ever one
    private func alreadyOpen(_ other: NSRunningApplication) {
        let version = Port.version(of: other)
        if version != DevLog.version {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "ProPre2.0 is already open"
            alert.informativeText = "The one that is open is version \(version), and this is \(DevLog.version). Only one can be open at a time. "
                + "Closing it stops its timers and turns off the big screen until this one is open."
            alert.addButton(withTitle: "Close It and Use \(DevLog.version)")
            alert.addButton(withTitle: "Go to the Open One")
            if alert.runModal() == .alertFirstButtonReturn {
                other.terminate()   // it can still ask about unsaved changes
                return waitUntilClosed(other, tries: 300)
            }
        }
        show(other)
    }
    private func show(_ other: NSRunningApplication) {
        // Opening it again also brings back a window that was closed
        guard let url = other.bundleURL else { return NSApp.terminate(nil) }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
    private func waitUntilClosed(_ other: NSRunningApplication, tries: Int) {
        if other.isTerminated { return begin() }
        if tries == 0 { return show(other) }   // it is still waiting for an answer, or it was cancelled there
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.waitUntilClosed(other, tries: tries - 1) }
    }

    private func begin() {
        do {
            try prepareFiles()
        } catch {
            buildWindow()
            return stop("ProPre2.0 could not open its folder", "\(support.path)\n\n\(error.localizedDescription)")
        }
        begun = true
        Port.opened(in: support)
        update.readNote()
        buildWindow()
        // Same as before: ProPre2.0 stops when the Mac goes to sleep, without questions. Opened again within 2 hours, it goes on.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                                          queue: .main) { _ in
            DevLog.shared.closing(because: "the Mac went to sleep")
            self.asleep = true
            self.mayQuit = true
            NSApp.terminate(nil)
        }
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
            // ...and with the settings that belong to them
            if !files.fileExists(atPath: settingsFile.path), let settings = Bundle.main.url(forResource: "starter-settings", withExtension: "json") {
                try? files.copyItem(at: settings, to: settingsFile)
            }
        }
        try DevLog.shared.open(in: support)
        DevLog.shared.parts = { [weak self] in
            [("Server", self?.server), ("Output", self?.output)].compactMap { name, p in p.flatMap { $0.isRunning ? (name, $0.processIdentifier) : nil } }
        }
    }

    private func ask(_ done: @escaping (Bool) -> Void) {
        var request = URLRequest(url: base.appendingPathComponent("api/live"))
        request.timeoutInterval = 1
        URLSession.shared.dataTask(with: request) { _, response, _ in
            DispatchQueue.main.async { done(response != nil) }
        }.resume()
    }

    // A server left by an app that crashed closes itself within a second, so the usual port is tried more than once
    private func waitForFreePort(tries: Int) {
        if !Port.isBusy(port) {
            startServer()
            waitForServer(tries: 50)
        } else if tries > 1, port == Port.usual {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { self.waitForFreePort(tries: tries - 1) }
        } else {
            nextPort()
        }
    }
    private func nextPort() {
        guard port + 1 < Port.all.upperBound else {
            return stop("ProPre2.0 cannot start", "Every port from \(Port.usual) to \(port) is used by other programs. Restart the Mac, then open ProPre2.0 again.")
        }
        DevLog.shared.write("Port \(port) is used by \(Port.program(on: port)). Trying \(port + 1).", "WARN")
        port += 1
        waitForFreePort(tries: 1)
    }

    private func waitForServer(tries: Int) {
        ask { ready in
            if ready {
                self.serverReady = true
                self.webView.load(URLRequest(url: self.base.appendingPathComponent("index.html")))
                self.startOutput()
                self.link = Link(server: self.base) { DevLog.shared.write($0, from: "link") }
            } else if tries > 1, self.server?.isRunning == true {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.waitForServer(tries: tries - 1) }
            } else if self.server?.isRunning != true, Port.isBusy(self.port) {
                self.nextPort()   // another program took it at the same moment
            } else {
                self.stop("The timer server did not start",
                          "Details are in \(self.support.appendingPathComponent("logs/app.log").path)")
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
            "PROPRE_PORT": String(port),
            "PROPRE_DATA": timersFile.path,
            "PROPRE_OUTPUT_DATA": support.appendingPathComponent("output-settings.json").path,
            "PROPRE_LINK_DATA": support.appendingPathComponent("link.json").path,
            "PROPRE_LOG": "1",
            "PROPRE_CARRY": carryOn ? "1" : "0",
            "PROPRE_PARENT": String(getpid()),   // both close by themselves if this app is gone
        ]) { _, new in new }
        process.standardInput = FileHandle.nullDevice
        if let log = DevLog.shared.handle { process.standardOutput = log; process.standardError = log }
        process.terminationHandler = { process in DispatchQueue.main.async { ended(process) } }
        do { try process.run() } catch {
            DevLog.shared.write("Could not start \(program): \(error.localizedDescription)", "ERROR")
            return nil
        }
        return process
    }

    private func startServer() {
        guard let script = Bundle.main.path(forResource: "server", ofType: "pl") else { return }
        defer { carryOn = false }
        server = launch("/usr/bin/perl", [script]) { [weak self] process in
            // The dashboard still has the running timers, so a restarted server catches up by itself
            guard let self = self, !self.quitting else { return }
            DevLog.shared.write("The timer server stopped (\(process.why)).\(self.serverReady ? " Starting it again." : "")", "ERROR")
            guard self.serverReady else { return }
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
            if self.quitting { return }
            if closedByHand { DevLog.shared.write("The output window was closed.", "WARN"); return }
            DevLog.shared.write("The output window stopped (\(process.why)). Starting it again.", "ERROR")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                if !self.quitting, self.output == nil { self.startOutput() }
            }
        }
    }

    /// Mirror fills this screen (js/cover.js): the pointer goes away when the mouse has not moved for a moment
    private func covered(_ on: Bool) {
        pointer?.invalidate()
        if on {   // a phone can start it while another app is in front: the keys have to come here
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        pointer = !on ? nil : Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if NSApp.isActive, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) > 3 { NSCursor.setHiddenUntilMouseMoves(true) }
        }
    }

    @objc private func restartOutput() {
        guard serverReady else { return }
        DevLog.shared.write("Restart Output Window was chosen.")
        let old = output
        output = nil
        old?.terminate()
        startOutput()
    }

    /// Quit in the menu, ⌘Q, the red button and ⌘W all do the same: ask, and then close everything, the big screen too.
    @objc private func quitByHand() {
        byHand = true
        NSApp.terminate(nil)
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        quitByHand()
        return false
    }
    /// Quit in the Dock comes as a message from the Dock. Shutting down the Mac or an update comes from elsewhere, and is
    /// only held up when something would be lost.
    private static var fromDock: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == AEEventID(kAEQuitApplication),
              let pid = event.attributeDescriptor(forKeyword: AEKeyword(keySenderPIDAttr))?.int32Value else { return false }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.dock"
    }

    /// Asks about unsaved changes and a running timer first. The questions are in the dashboard, so this quit is called
    /// off, and the dashboard quits again after the answer.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let asked = byHand || Self.fromDock
        byHand = false
        if mayQuit || !(askFirst || asked) || !pageReady || DevLog.shared.told { return .terminateNow }
        showDashboard()
        var answered = false
        webView.evaluateJavaScript("QuitCheck.start(\(asked), \(sinceOpened)); true") { _, error in answered = error == nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard !answered else { return }
            DevLog.shared.write("The dashboard did not answer, so ProPre2.0 quits without asking.", "WARN")
            self.mayQuit = true
            NSApp.terminate(nil)
        }
        return .terminateCancel
    }

    /// For the question: when the app was opened, and whether the slides are different now
    private var sinceOpened: String {
        guard let opened = opened else { return "null" }
        let slides: (Data) -> NSDictionary? = { data in
            guard let all = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
            return ["timers": all["timers"] ?? [], "services": all["services"] ?? []]
        }
        guard let now = try? Data(contentsOf: timersFile), let a = slides(opened.slides), let b = slides(now) else { return "null" }
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "h:mm a"
        return "{at: '\(time.string(from: opened.at))', changed: \(!a.isEqual(b)), saved: \(savedByHand)}"
    }

    /// "Don't save": the slides go back to how they were when the app was opened. What they were just now stays beside them
    /// in timers.before-dont-save.json, in case it was a mistake.
    private func putSlidesBack(_ order: [Int]) {
        guard let opened = opened else { return }
        do {
            try Data(contentsOf: timersFile).write(to: support.appendingPathComponent("timers.before-dont-save.json"), options: .atomic)
            try opened.slides.write(to: timersFile, options: .atomic)
            if let data = try? Data(contentsOf: settingsFile), var kept = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] {
                kept["propre_control_order"] = "[" + order.map(String.init).joined(separator: ",") + "]"
                try JSONSerialization.data(withJSONObject: kept).write(to: settingsFile, options: .atomic)
            }
            DevLog.shared.write("Don't save was chosen, so the slides are as they were when ProPre2.0 was opened.")
        } catch {
            DevLog.shared.write("The slides could not be put back: \(error.localizedDescription)", "ERROR")
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        quitting = true
        phoneName.stop()
        for process in [output, server] where process?.isRunning == true {
            process?.terminate()
            process?.waitUntilExit()
        }
        guard begun else { return }
        if !asleep { try? FileManager.default.removeItem(at: carryFile) }
        if let order = putBack { putSlidesBack(order) }   // the server is closed, so nothing writes over it
        Port.closed(in: support)
        update.finish()
        DevLog.shared.close()
    }

    // MARK: The dashboard window

    private func buildWindow() {
        let setup = WKWebViewConfiguration()
        setup.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "saveFile")
        setup.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "setup")
        keepSettings(in: setup.userContentController)
        webView = WKWebView(frame: .zero, configuration: setup)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1400, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "ProPre2.0"
        window.appearance = NSAppearance(named: .darkAqua)
        TitleBar.prepare(window)
        window.minSize = NSSize(width: 800, height: 560)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.delegate = self   // the red button quits, after asking
        window.contentView = webView
        window.center()
        window.setFrameAutosaveName("Dashboard")
        showDashboard()
    }

    // What the dashboard remembers (the order of the slides, keys, the open tab, what is being typed) belongs to one port in a
    // web page. It is also kept in a file, and put back before the page starts, so another port changes nothing.
    private var settingsFile: URL { support.appendingPathComponent("dashboard.json") }
    private func keepSettings(in page: WKUserContentController) {
        page.removeAllUserScripts()
        guard let data = try? Data(contentsOf: settingsFile), (try? JSONSerialization.jsonObject(with: data)) is [String: String] else { return }
        page.addUserScript(WKUserScript(source: "window.keptSettings = \(String(decoding: data, as: UTF8.self));", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    private func saveSettings(_ values: Any?) {
        guard let values = values as? [String: String], let data = try? JSONSerialization.data(withJSONObject: values) else { return }
        do { try data.write(to: settingsFile, options: .atomic) } catch { return DevLog.shared.write("The dashboard's settings could not be kept: \(error.localizedDescription)", "WARN") }
        keepSettings(in: webView.configuration.userContentController)
    }

    @objc private func showDashboard() {
        guard begun else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if begun, !window.isVisible { showDashboard() }
        return true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DevLog.shared.write("Dashboard loaded")
        if !pageReady { update.started() }
        pageReady = true
        if opened == nil, let slides = try? Data(contentsOf: timersFile) { opened = (slides, Date()) }
        openWaitingFiles()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        DevLog.shared.write("The dashboard could not load: \(error.localizedDescription)", "ERROR")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        DevLog.shared.write("The dashboard page crashed or ran out of memory. Loading it again.", "ERROR")
        pageReady = false
        askFirst = false
        menuCan = [:]
        webView.reload()
    }

    // MARK: The setup guide (js/setup.js)

    private func setup(_ request: [String: Any], _ reply: @escaping (Any?, String?) -> Void) {
        switch request["action"] as? String {
        case "status":
            return reply(["installed": Install.inApplications, "network": network.state,
                          "fresh": FileManager.default.fileExists(atPath: setupMark.path)], nil)
        case "settings-changed": saveSettings(request["values"])
        case "menu":
            let state = request["state"] as? [String: Any]
            menuCan = state?["can"] as? [String: Bool] ?? [:]
            menuTitles = state?["titles"] as? [String: String] ?? [:]
            menuKeys = state?["keys"] as? [String: String] ?? [:]
        case "saved":
            if let slides = try? Data(contentsOf: timersFile) { opened = (slides, Date()); savedByHand = true }
        case "quit-check": askFirst = request["on"] as? Bool ?? false
        case "quit":
            mayQuit = true
            putBack = request["back"] as? [Int]
            update.leaving(update: request["update"] as? Bool ?? false)
            DispatchQueue.main.async { NSApp.terminate(nil) }
        case "cover": covered(request["on"] as? Bool ?? false)
        case "phone-name": phoneName.keep(request["name"] as? String ?? "")   // js/phone-remote.js
        case "zoom": window.zoom(nil)   // the header was double-clicked: fill the screen, or go back
        case "network": network.start()
        case "update":
            return update.check {
                DevLog.shared.write("Update check: \(self.update.answer)")
                reply(self.update.answer, nil)
            }
        case "update-get":
            if !update.openDownload() { return reply(nil, "The download could not be opened. Check for updates again.") }
        case "update-prepare":   // download and check; "now" also puts it next to the app
            let now = request["now"] as? Bool ?? false
            return update.prepare { problem in
                if let problem = problem { return reply(nil, problem) }
                if now { do { try self.update.place() } catch { return reply(nil, error.localizedDescription) } }
                reply(NSNull(), nil)
            }
        case "update-progress": return reply(update.progress, nil)
        case "update-drop": update.drop()
        case "update-when-quitting": update.whenQuitting = request["on"] as? Bool ?? false
        case "update-result": return reply(update.takeResult() ?? NSNull(), nil)
        case "log": return DevLog.shared.answer(request, reply)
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

    @objc private func openTour() {
        showDashboard()
        webView.evaluateJavaScript("if (document.getElementById('setup-guide').hidden) Tour.start()", completionHandler: nil)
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

    /// A .proprev2 file was double-clicked, or dropped on the app's icon. The dashboard asks before it changes anything.
    func application(_ application: NSApplication, open urls: [URL]) {
        waitingFiles += urls.filter(\.isFileURL)
        openWaitingFiles()
    }

    private func openWaitingFiles() {
        guard pageReady else { return }
        let files = waitingFiles
        waitingFiles = []
        if !files.isEmpty { showDashboard() }
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            let text = size < 900_000 ? (try? String(contentsOf: file, encoding: .utf8)) ?? "" : ""
            webView.callAsyncJavaScript("TimerFiles.open(name, text)", arguments: ["name": file.lastPathComponent, "text": text],
                                        in: nil, in: .page) { _ in }
        }
    }

    @objc private func importTimers() {
        showDashboard()
        let panel = bundlePanel()
        panel.beginSheetModal(for: window) { answer in
            if answer == .OK { self.waitingFiles += panel.urls; self.openWaitingFiles() }
        }
    }

    @objc private func openSettings() { run("SettingsPanel.openAt('out-screen')") }
    @objc private func openLogs() { run("SettingsPanel.openAt('log-section')") }
    @objc private func checkUpdates() { run("SettingsPanel.openAt('update-section'); document.getElementById('update-check').click()") }

    private func run(_ script: String) {
        showDashboard()
        webView.evaluateJavaScript(script + "; null", completionHandler: nil)
    }

    private func bundlePanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.message = "Choose a ProPre2.0 timer bundle"
        panel.prompt = "Import"
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "proprev2"), .json].compactMap { $0 }
        return panel
    }

    /// Import: the page's file field needs this to show the Open window
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = bundlePanel()
        panel.beginSheetModal(for: window) { answer in completionHandler(answer == .OK ? panel.urls : nil) }
    }

    // The actions of the dashboard (js/commands.js), chosen with the mouse or with a key
    @objc private func runCommand(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, begun, pageReady else { return }
        run("Commands.run('\(id)', \(NSApp.currentEvent?.type == .keyDown))")
    }
    /// Called each time a menu opens or its key is pressed: the right words, and grey when there is nothing to do it with
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let id = item.representedObject as? String else {
            switch item.action {
            case #selector(importTimers), #selector(openSettings), #selector(openLogs), #selector(checkUpdates), #selector(openSetup), #selector(openTour),
                 #selector(restartOutput), #selector(showDashboard): return begun
            default: return true
            }
        }
        if let title = menuTitles[id] { item.title = title }
        // Keys without ⌘ are only shown: the dashboard listens to them, so they never get in the way of typing
        if #available(macOS 14.0, *), let key = menuKeys[id] { item.badge = key.isEmpty ? nil : NSMenuItemBadge(string: key) }
        return begun && pageReady && menuCan[id] ?? false
    }

    // Slides (js/clip.js), or text when somebody is typing
    @objc private func undoChange() { edit("undo", Selector(("undo:"))) }
    @objc private func redoChange() { edit("redo", Selector(("redo:"))) }
    @objc private func cutText() { edit("cut", #selector(NSText.cut(_:))) }
    @objc private func copyText() { edit("copy", #selector(NSText.copy(_:))) }
    @objc private func pasteText() { edit("paste", #selector(NSText.paste(_:))) }
    @objc private func selectAllText() { edit("selectAll", #selector(NSText.selectAll(_:))) }
    private func edit(_ what: String, _ text: Selector) {
        guard window.isKeyWindow, pageReady else { NSApp.sendAction(text, to: nil, from: nil); return }
        webView.evaluateJavaScript("Clip.menu('\(what)')") { done, _ in
            if done as? Bool != true { NSApp.sendAction(text, to: nil, from: nil) }
        }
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
        let hideOthers = item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        let fullScreen = item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f")
        fullScreen.keyEquivalentModifierMask = [.command, .control]
        menu("ProPre2.0", [
            item("About ProPre2.0", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            item("Check for Updates…", #selector(checkUpdates), target: self),
            .separator(),
            item("Settings…", #selector(openSettings), ",", target: self),
            .separator(),
            item("Hide ProPre2.0", #selector(NSApplication.hide(_:)), "h"),
            hideOthers,
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit ProPre2.0", #selector(quitByHand), "q"),
        ])
        // One of the actions in js/commands.js
        func command(_ id: String, _ title: String, _ key: String = "", _ mask: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(runCommand(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = mask
            item.representedObject = id
            item.target = self
            return item
        }
        menu("File", [
            command("new", "New Slide", "n"),
            command("tab", "New Service", "t"),
            command("group", "New Group…", "g"),
            .separator(),
            command("save", "Save", "s"),
            .separator(),
            item("Import Slides…", #selector(importTimers), "o", target: self),
            command("export", "Export Slides…"),
            command("days", "Go Back to an Earlier Day…"),
        ])
        menu("Edit", [
            item("Undo", #selector(undoChange), "z", target: self),
            item("Redo", #selector(redoChange), "Z", target: self),
            .separator(),
            item("Cut", #selector(cutText), "x", target: self),
            item("Copy", #selector(copyText), "c", target: self),
            item("Paste", #selector(pasteText), "v", target: self),
            item("Select All", #selector(selectAllText), "a", target: self),
        ])
        menu("Slide", [
            command("next", "Next Slide"),
            command("prev", "Previous Slide"),
            .separator(),
            command("play", "Start Timer"),
            command("restart", "Restart Timer"),
            .separator(),
            command("edit", "Edit Slide", "e"),
            command("duplicate", "Duplicate Slide", "d"),
            command("delete", "Delete Slide"),
        ])
        menu("View", [
            command("side", "Hide Create and Edit", "s", [.command, .control]),
            .separator(),
            command("bigger", "Bigger Slides", "+"),
            command("smaller", "Smaller Slides", "-"),
            command("usual", "Usual Size", "0"),
            .separator(),
            fullScreen,
        ])
        menu("Output", [
            command("output", "Turn Output Off"),
            command("screen", "Close Big Screen"),
            command("mirror", "Mirror on This Mac", "m", [.command, .shift]),
            item("Restart Output Window", #selector(restartOutput), target: self),
            .separator(),
            command("link", "Unlink This Mac"),
            command("sync", "Sync Slides…"),
            command("linkSettings", "Link Settings…"),
        ])
        menu("Window", [
            item("Dashboard", #selector(showDashboard), "1", target: self),
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        menu("Help", [
            command("keys", "Keyboard Shortcuts", "/"),
            item("Quick Tour", #selector(openTour), target: self),
            item("Setup Guide", #selector(openSetup), target: self),
            item("Logs", #selector(openLogs), target: self),
        ])
        NSApp.helpMenu = bar.items.last?.submenu
        NSApp.mainMenu = bar
    }
}

private extension Process {
    /// How it ended, for the log
    var why: String { terminationReason == .uncaughtSignal ? "signal \(terminationStatus)" : "code \(terminationStatus)" }
}

// Update.swift starts a new version like this before it is used: it only has to be able to start
if CommandLine.arguments.contains("--check") { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = App()
app.delegate = delegate
app.run()

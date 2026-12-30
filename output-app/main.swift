// ProPre2.0 output window for Mac.
// Shows output.html on the big screen with nothing around it: no menu bar, no Dock, no title bar.
// It covers the screen with a borderless window placed above the menu bar, so it does not need Chrome,
// macOS full screen mode, or any Accessibility / Automation permission.
//
//   propre-output <address of output.html> [screen name]
//
// Without a screen name (or if that screen is not connected) it uses the first screen that is not the laptop's.
// If there is no other screen, nothing is shown, and the big screen is covered as soon as one is connected.
// The dashboard's output settings (screen, resolution, frame rate) reach it through the server: twice a second it
// sends the connected screens to /api/output/status, and the answer holds the settings to use.
// Built by build_output_app.command. stop_propre.command closes it by its name, propre-output.
import AppKit
import WebKit

final class OutputWindow: NSWindow {
    // macOS normally pushes windows down below the menu bar. The output must cover it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        styleMask.contains(.titled) ? super.constrainFrameRect(frameRect, to: screen) : frameRect
    }
}

final class OutputApp: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private let url: URL
    private let wantedScreen: String
    private var window: OutputWindow!
    private var webView: WKWebView!
    private var activity: NSObjectProtocol?

    private let modes = DisplayModes()
    private var chosenScreen = ""        // uuid from the dashboard; empty is automatic
    private var chosenModes: [String: String] = [:]
    private var identifyCount: Int?
    private var nameWindows: [NSWindow] = []
    private let testPattern = TestPatternView()
    private lazy var cover = Cover(page: url, log: { [weak self] in self?.log($0) }, closed: { [weak self] in self?.coverClosed() })
    private var coverWanted = false      // the last answer of the server
    private var coverLeft = false        // closed here, and the server does not know it yet
    private var shut = false             // "Close big screen": the screen shows the desktop, and the page goes on out of sight
    private var pageFPS = 0
    private var asking = false
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        return URLSession(configuration: config)
    }()

    init(url: URL, wantedScreen: String) {
        self.url = url
        self.wantedScreen = wantedScreen
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Stops macOS slowing the timers down because another app is in front
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Showing timers")

        // Counts how many frames the page really draws each second, for the settings panel
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "fps")
        config.userContentController.addUserScript(WKUserScript(source: """
            (() => { let n = 0; const f = () => { n++; requestAnimationFrame(f); }; f();
              let t = performance.now();
              setInterval(() => { const now = performance.now();
                webkit.messageHandlers.fps.postMessage(Math.round(n * 1000 / (now - t))); n = 0; t = now; }, 1000); })();
            """, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]

        window = OutputWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.title = "ProPre2.0 Output"
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.delegate = self
        window.contentView = webView
        testPattern.autoresizingMask = [.width, .height]
        testPattern.isHidden = true
        webView.addSubview(testPattern)

        placeWindow()
        load()

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.sync() }
        RunLoop.main.add(timer, forMode: .common)

        // A screen was connected, disconnected, moved or changed resolution
        NotificationCenter.default.addObserver(self, selector: #selector(placeWindow),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: Choosing the screen

    private func outputScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if ProcessInfo.processInfo.environment["PROPRE_TEST_ONE_SCREEN"] != nil { return nil }   // tests: as if nothing is plugged in
        if !chosenScreen.isEmpty, let match = screens.first(where: { $0.uuid == chosenScreen }) { return match }
        if !wantedScreen.isEmpty, let match = screens.first(where: { $0.localizedName == wantedScreen }) {
            return match
        }
        // Never cover the only screen: the operator would lose the dashboard
        guard screens.count > 1 else { return nil }
        let external = screens.filter { !$0.isBuiltIn }
        // screens[0] has the menu bar, so it is most likely where the operator works
        return external.first { $0 != screens[0] } ?? external.first
    }

    @objc private func placeWindow() {
        if !shut, let screen = outputScreen() {
            window.alphaValue = 1
            window.ignoresMouseEvents = false
            window.styleMask = .borderless
            window.level = .screenSaver   // above the menu bar and the Dock
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            if window.frame != screen.frame || !window.isVisible {
                window.setFrame(screen.frame, display: true)
                log("Output covers \"\(screen.localizedName)\" at \(window.frame)")
            }
        } else if window.alphaValue != 0 {
            // Clear, not closed: a window over the dashboard would be in the way, and closing it would end the output.
            // The page in it stays awake, so the big screen is right at once when the cable goes in.
            window.alphaValue = 0
            window.ignoresMouseEvents = true
            window.level = .normal
            window.setFrame(NSRect(x: 0, y: 0, width: 960, height: 540), display: true)
            log(shut ? "The big screen is closed. It shows the desktop." : "No other screen is connected. Nothing is shown until one is.")
        }
        // Shown without taking the keyboard away from the dashboard
        window.orderFrontRegardless()
        if cover.isOn { cover.place(on: dashboardScreen()) }
    }

    // MARK: Mirror: the same picture on this Mac's own screen as well (Cover.swift)

    /// The screen the dashboard is on, and never the one that is the big screen already
    private func dashboardScreen() -> NSScreen? {
        let free = NSScreen.screens.filter { $0 != outputScreen() }
        guard let parent = parent, free.count > 1,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return free.first }
        let frames = list.filter { $0[kCGWindowOwnerPID as String] as? Int32 == parent && $0[kCGWindowLayer as String] as? Int == 0 }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        guard let big = frames.max(by: { $0.width * $0.height < $1.width * $1.height }) else { return free.first }
        func shared(_ s: NSScreen) -> CGFloat { let r = CGDisplayBounds(s.displayID).intersection(big); return r.isNull ? 0 : r.width * r.height }
        return free.max { shared($0) < shared($1) }
    }

    private func showCover(_ on: Bool) {
        if on, let screen = dashboardScreen() { cover.show(on: screen) } else { cover.hide() }
        placeWindow()
    }

    /// The X was pressed. The screen is free at once, also when the server does not answer; it is told until it knows.
    private func coverClosed() {
        coverLeft = true
        placeWindow()
        tellClosed()
    }
    private func tellClosed() {
        guard let address = URL(string: "/api/output/cover", relativeTo: url) else { return }
        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{\"on\":false}".utf8)
        session.dataTask(with: request).resume()
    }

    // MARK: Settings from the dashboard

    // Another screen is connected but copies this one, so macOS does not offer it as a screen of its own
    private func mirrored() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), count: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayMirrorsDisplay($0) != kCGNullDirectDisplay }
    }

    private func status() -> [String: Any] {
        let output = outputScreen()
        return [
            "screens": NSScreen.screens.map { screen -> [String: Any] in
                [
                    "id": screen.uuid,
                    "name": screen.localizedName,
                    "builtin": screen.isBuiltIn,
                    "main": screen == NSScreen.screens[0],
                    "mode": CGDisplayCopyDisplayMode(screen.displayID)?.key ?? "",
                    "modes": DisplayModes.usable(screen.displayID).map(\.key),
                ]
            },
            "output": output?.uuid ?? "",
            "mirrored": output == nil && mirrored(),
            "fps": pageFPS,
            "cover": cover.isOn,
            "closed": shut,
            "error": modes.error,
        ]
    }

    // Set by ProPre2.0.app: close if the app is gone, even if it crashed
    private let parent = ProcessInfo.processInfo.environment["PROPRE_PARENT"].flatMap { Int32($0) }

    private func sync() {
        if let parent = parent, getppid() != parent { NSApp.terminate(nil); return }
        guard !asking, let address = URL(string: "/api/output/status", relativeTo: url) else { return }
        asking = true
        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: status())
        session.dataTask(with: request) { [weak self] data, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            let wanted = ok ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] : nil
            DispatchQueue.main.async {
                self?.asking = false
                // Server not answering: keep what is on screen
                if let wanted = wanted { self?.use(wanted) }
            }
        }.resume()
    }

    private func use(_ wanted: [String: Any]) {
        coverWanted = wanted["cover"] as? Bool ?? false
        if !coverWanted { coverLeft = false } else if coverLeft { tellClosed() }
        let show = coverWanted && !coverLeft
        if show != cover.isOn { showCover(show) }

        let close = wanted["closed"] as? Bool ?? false
        if close != shut {
            shut = close
            placeWindow()
        }

        let screen = wanted["screen"] as? String ?? ""
        if screen != chosenScreen {
            chosenScreen = screen
            placeWindow()
        }
        chosenModes = wanted["modes"] as? [String: String] ?? [:]
        let output = outputScreen()
        modes.apply(shut ? nil : output.flatMap { chosenModes[$0.uuid] }, to: output)

        testPattern.isHidden = !(wanted["test"] as? Bool ?? false)
        if !testPattern.isHidden {
            testPattern.frame = webView.bounds
            let mode = output.flatMap { CGDisplayCopyDisplayMode($0.displayID)?.key } ?? ""
            testPattern.label = "\(output?.localizedName ?? "Window")  \(mode.replacingOccurrences(of: "@", with: "  ")) Hz"
        }

        // The number goes up each time "Show names" is pressed; the first one seen is only remembered
        let count = wanted["identify"] as? Int ?? 0
        if let last = identifyCount, count != last { showNames() }
        identifyCount = count
    }

    private func showNames() {
        nameWindows.forEach { $0.orderOut(nil) }
        nameWindows = NSScreen.screens.map { screen in
            let size = NSSize(width: 900, height: 140)
            let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.midY - size.height / 2,
                               width: size.width, height: size.height)
            let label = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            label.isReleasedWhenClosed = false
            label.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            label.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            label.ignoresMouseEvents = true
            let view = NameView()
            view.label = screen.localizedName
            label.contentView = view
            label.orderFrontRegardless()
            return label
        }
        let shown = nameWindows
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { shown.forEach { $0.orderOut(nil) } }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        pageFPS = (message.body as? NSNumber)?.intValue ?? 0
    }

    func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }

    // MARK: Keeping the page up

    private func load() {
        webView.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    }

    private func retry(_ error: Error) {
        log("Could not load \(url): \(error.localizedDescription). Trying again.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.load() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        retry(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        retry(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        log("The page stopped. Loading it again.")
        load()
    }

    private func log(_ message: String) {
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let level = message.hasPrefix("Could not") || message.hasPrefix("The page stopped") ? "ERROR" : "INFO "
        FileHandle.standardError.write(Data("\(time.string(from: Date()))  \(level)  output     \(message)\n".utf8))
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 2, let url = URL(string: arguments[1]), url.scheme != nil else {
    FileHandle.standardError.write(Data("Usage: propre-output <address of output.html> [screen name]\n".utf8))
    exit(2)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)   // no Dock icon and no menu bar of its own
let delegate = OutputApp(url: url, wantedScreen: arguments.count > 2 ? arguments[2] : "")
app.delegate = delegate
app.run()

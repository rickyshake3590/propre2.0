// Mirror: the timer fills this Mac's own screen, on top of the dashboard. For a laptop that is the screen itself.
// It is a window of its own, so the window on the big screen is not touched. It never takes the keyboard, so the arrow keys
// and Space still reach the dashboard under it. Moving the mouse shows an X in the corner, which always works by itself.
import AppKit
import WebKit

private final class CoverPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }   // also over the menu bar
}

/// Lies over the page: sees the mouse, and holds the X and the hint
private final class CoverView: NSView {
    var moved: () -> Void = {}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseMoved(with event: NSEvent) { moved() }
    override func mouseDown(with event: NSEvent) { moved() }
    override func rightMouseDown(with event: NSEvent) { moved() }
}

private final class CloseButton: NSView {
    var pressed: () -> Void = {}
    private var over = false { didSet { needsDisplay = true } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { over = true }
    override func mouseExited(with event: NSEvent) { over = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { pressed() }
    override func draw(_ dirtyRect: NSRect) {
        // The circle is smaller than what can be clicked, which reaches into the corner
        let circle = NSRect(x: 16, y: 16, width: 52, height: 52)
        (over ? NSColor(srgbRed: 0.78, green: 0.12, blue: 0.12, alpha: 1) : NSColor(white: 0.2, alpha: 0.95)).setFill()
        NSBezierPath(ovalIn: circle).fill()
        let cross = NSBezierPath(), c = circle.insetBy(dx: 17, dy: 17)
        cross.move(to: NSPoint(x: c.minX, y: c.minY)); cross.line(to: NSPoint(x: c.maxX, y: c.maxY))
        cross.move(to: NSPoint(x: c.minX, y: c.maxY)); cross.line(to: NSPoint(x: c.maxX, y: c.minY))
        cross.lineWidth = 4
        cross.lineCapStyle = .round
        NSColor.white.setStroke()
        cross.stroke()
    }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "Exit full screen" }
    override func accessibilityPerformPress() -> Bool { pressed(); return true }
}

final class Cover: NSObject, WKNavigationDelegate {
    private(set) var isOn = false
    private let page: URL
    private let log: (String) -> Void
    private let closed: () -> Void
    private var panel: CoverPanel?
    private var web: WKWebView?
    private let over = CoverView()
    private let button = CloseButton()
    private let hint = NSTextField(labelWithString: "Press the X or Esc to exit full screen")
    private var hideLater: Timer?

    init(page: URL, log: @escaping (String) -> Void, closed: @escaping () -> Void) {
        self.page = page
        self.log = log
        self.closed = closed
    }

    func show(on screen: NSScreen) {
        guard !isOn else { return place(on: screen) }
        isOn = true
        let panel = CoverPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "ProPre2.0 Mirror"
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.hasShadow = false
        // Not opaque for macOS: it would call the dashboard hidden, and slow its timers down
        panel.isOpaque = false
        panel.alphaValue = 0.999   // too little to be seen
        panel.backgroundColor = .black
        let box = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let web = WKWebView(frame: box.bounds, configuration: WKWebViewConfiguration())
        web.navigationDelegate = self
        [web, over].forEach { $0.frame = box.bounds; $0.autoresizingMask = [.width, .height]; box.addSubview($0) }
        button.frame = NSRect(x: box.bounds.maxX - 84, y: box.bounds.maxY - 84 - screen.safeAreaInsets.top, width: 84, height: 84 + screen.safeAreaInsets.top)
        button.autoresizingMask = [.minXMargin, .minYMargin]
        button.pressed = { [weak self] in self?.leave() }
        hint.font = .systemFont(ofSize: 17, weight: .medium)
        hint.textColor = .white
        hint.alignment = .center
        hint.wantsLayer = true
        hint.sizeToFit()
        hint.frame = NSRect(x: box.bounds.midX - hint.frame.width / 2, y: 28, width: hint.frame.width, height: hint.frame.height)
        hint.autoresizingMask = [.minXMargin, .maxXMargin, .maxYMargin]
        over.moved = { [weak self] in self?.controls(for: 3) }
        [button, hint].forEach(over.addSubview)
        panel.contentView = box
        self.panel = panel
        self.web = web
        load()
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        controls(for: 5)
        log("Mirror covers \"\(screen.localizedName)\" at \(screen.frame)")
    }

    /// The screens changed
    func place(on screen: NSScreen?) {
        guard isOn, let panel = panel, let screen = screen else { return }
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: true); log("Mirror covers \"\(screen.localizedName)\" at \(screen.frame)") }
        panel.orderFrontRegardless()
    }

    func hide() {
        guard isOn else { return }
        isOn = false
        hideLater?.invalidate()
        panel?.orderOut(nil)
        web?.navigationDelegate = nil
        web?.stopLoading()
        over.removeFromSuperview()
        panel = nil
        web = nil
        log("Mirror is off")
    }

    private func leave() { hide(); closed() }

    private func controls(for seconds: TimeInterval) {
        [button, hint].forEach { $0.isHidden = false }
        hideLater?.invalidate()
        hideLater = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            [self.button, self.hint].forEach { $0.isHidden = true }
        }
    }

    // MARK: Keeping the page up

    private func load() { web?.load(URLRequest(url: page, cachePolicy: .reloadIgnoringLocalCacheData)) }
    private func again() { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.load() } }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { again() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { again() }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
}

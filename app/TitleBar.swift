// The bar with the red, yellow and green buttons. It is a little lighter than the dashboard's header (--bg in index.html),
// so the two are easy to tell apart, and a double-click on either one fills the screen or goes back.
import AppKit

enum TitleBar {
    static let colour = NSColor(red: 37 / 255, green: 40 / 255, blue: 46 / 255, alpha: 1)
    private static var monitor: Any?

    static func prepare(_ window: NSWindow) {
        window.backgroundColor = colour
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // macOS can be set to do something else, or nothing, on a double-click here. This makes it always the same.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak window] event in
            guard let window, event.window === window, event.clickCount == 2, !window.styleMask.contains(.fullScreen),
                  window.attachedSheet == nil, event.locationInWindow.y > window.contentLayoutRect.maxY,
                  !onButton(event.locationInWindow, window) else { return event }
            window.zoom(nil)
            return nil   // macOS must not answer it as well, or the window would go straight back
        }
    }

    private static func onButton(_ point: NSPoint, _ window: NSWindow) -> Bool {
        let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        return kinds.contains { kind in
            guard let button = window.standardWindowButton(kind) else { return false }
            return button.convert(button.bounds, to: nil).insetBy(dx: -4, dy: -4).contains(point)
        }
    }
}

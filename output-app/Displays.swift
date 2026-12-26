// Reads the connected screens and changes their resolution / frame rate for the output window.
// Changes are made "for this app only": macOS puts the screen back by itself when propre-output closes or crashes.
import AppKit

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }
    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }
    // Stays the same when the screen is unplugged and plugged back in, and differs between two screens of one model
    var uuid: String {
        guard let id = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return "" }
        return CFUUIDCreateString(nil, id) as String
    }
}

extension CGDisplayMode {
    // e.g. "1920x1080@59.94", with an "i" on the end when interlaced
    var key: String {
        let interlaced = ioFlags & 0x40 != 0
        return "\(pixelWidth)x\(pixelHeight)@" + String(format: "%.2f", refreshRate) + (interlaced ? "i" : "")
    }
}

final class DisplayModes {
    private var originals: [String: CGDisplayMode] = [:]   // what each changed screen had before
    private var applied: [String: String] = [:]
    private(set) var error = ""

    static func usable(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let all = CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode] ?? []
        var seen = Set<String>()
        return all.filter { $0.isUsableForDesktopGUI() && seen.insert($0.key).inserted }
            .sorted { ($0.pixelWidth, $0.pixelHeight, $0.refreshRate) > ($1.pixelWidth, $1.pixelHeight, $1.refreshRate) }
    }

    // Gives the output screen the wanted mode, and puts back every other screen changed earlier
    func apply(_ wanted: String?, to output: NSScreen?) {
        let screens = Dictionary(NSScreen.screens.map { ($0.uuid, $0.displayID) }, uniquingKeysWith: { a, _ in a })
        applied = applied.filter { screens[$0.key] != nil }   // set again if the screen comes back
        let target = output?.uuid

        for (uuid, original) in originals where uuid != target || wanted == nil {
            if let id = screens[uuid] { _ = set(original, on: id) }
            originals[uuid] = nil
            applied[uuid] = nil
            error = ""
        }
        guard let uuid = target, let id = screens[uuid], let wanted = wanted, applied[uuid] != wanted else { return }
        applied[uuid] = wanted   // tried once; a refused mode is not tried over and over
        error = ""
        guard let current = CGDisplayCopyDisplayMode(id), current.key != wanted else { return }
        guard let mode = Self.usable(id).first(where: { $0.key == wanted }) else {
            error = "This screen does not offer \(wanted)."
            return
        }
        if set(mode, on: id) {
            if originals[uuid] == nil { originals[uuid] = current }
        } else {
            error = "macOS refused \(wanted) on this screen."
        }
    }

    private func set(_ mode: CGDisplayMode, on id: CGDirectDisplayID) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, .forAppOnly) == .success
    }
}

// Border on the very edge of the picture, centre cross and colour bars. A missing border means the picture is cropped.
final class TestPatternView: NSView {
    var label = "" { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        let colours: [NSColor] = [.white, .yellow, .cyan, .green, .magenta, .red, .blue]
        let bar = NSRect(x: bounds.width * 0.15, y: bounds.height * 0.18, width: bounds.width * 0.7, height: bounds.height * 0.2)
        for (i, colour) in colours.enumerated() {
            colour.setFill()
            NSRect(x: bar.minX + bar.width * CGFloat(i) / 7, y: bar.minY, width: bar.width / 7, height: bar.height).fill()
        }
        NSColor.gray.setFill()
        NSRect(x: 0, y: bounds.midY - 1, width: bounds.width, height: 2).fill()
        NSRect(x: bounds.midX - 1, y: 0, width: 2, height: bounds.height).fill()
        NSColor.red.setFill(); bounds.frame(withWidth: 4)
        drawCentred(label, in: bounds, y: bounds.height * 0.68, size: bounds.height * 0.06)
    }
}

final class NameView: NSView {
    var label = ""
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill(); bounds.fill()
        drawCentred(label, in: bounds, y: bounds.midY, size: 44)
    }
}

private func drawCentred(_ text: String, in bounds: NSRect, y: CGFloat, size: CGFloat) {
    let string = NSAttributedString(string: text, attributes: [
        .font: NSFont.boldSystemFont(ofSize: size), .foregroundColor: NSColor.white, .backgroundColor: NSColor.black])
    let s = string.size()
    string.draw(at: NSPoint(x: bounds.midX - s.width / 2, y: y - s.height / 2))
}

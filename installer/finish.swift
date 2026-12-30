// Gives a file an icon and hides its extension. Used by make_installer.command:  finish <icon.icns> <file> ...
import AppKit
let args = CommandLine.arguments
let icon = NSImage(contentsOfFile: args[1])
for path in args.dropFirst(2) {
    NSWorkspace.shared.setIcon(icon, forFile: path)
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.hasHiddenExtension = true
    try? url.setResourceValues(values)
}

import ScreenSaver

// Draws the snapshot Hammerspoon left for this view's display just before
// starting the saver, so a locked screen looks exactly as it was left.
@objc(LockMirrorView)
final class LockMirrorView: ScreenSaverView {
    private var image: NSImage?

    // Sandboxed, so home is legacyScreenSaver's container, where
    // Hammerspoon's lockmirror.lua writes lockmirror-<display UUID>.png and
    // lockmirror-tone.plist.
    private let home = URL(fileURLWithPath: NSHomeDirectory())

    private var shot: URL? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard
            let id = window?.screen?.deviceDescription[key]
                as? CGDirectDisplayID,
            let uuid = CGDisplayCreateUUIDFromDisplayID(id)?
                .takeRetainedValue(),
            let name = CFUUIDCreateString(nil, uuid) as String?
        else { return nil }
        return home.appendingPathComponent("lockmirror-\(name).png")
    }

    private func load(_ url: URL) -> NSImage? {
        let tone = Tone(
            contentsOf: home.appendingPathComponent("lockmirror-tone.plist"))
        guard !tone.isIdentity else { return NSImage(contentsOf: url) }
        guard
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let raw = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let toned = tone.apply(to: raw)
        else { return nil }
        return NSImage(cgImage: toned, size: .zero)
    }

    override func startAnimation() {
        super.startAnimation()
        image = shot.flatMap(load)
        needsDisplay = true
    }

    // The host process outlives the saver, and a full-resolution snapshot
    // is hundreds of megabytes.
    override func stopAnimation() {
        super.stopAnimation()
        image = nil
    }

    override func draw(_ rect: NSRect) {
        guard let image else {
            NSColor.black.setFill()
            bounds.fill()
            return
        }
        image.draw(in: bounds)
    }
}

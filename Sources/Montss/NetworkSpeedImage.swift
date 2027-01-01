import AppKit
import MontssCore

/// Upload over download in two small lines, since a status item title only fits one. The width is fixed so the
/// menu bar does not shift, and the template image takes the menu bar's own text color.
@MainActor
func networkSpeedImage(_ speed: NetworkSpeed?) -> NSImage {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 9, weight: .medium),
        .foregroundColor: NSColor.black,
    ]
    let up = formatSpeed(speed?.uploadBytesPerSecond)
    let down = formatSpeed(speed?.downloadBytesPerSecond)
    let leading: CGFloat = 6
    let height: CGFloat = 22
    let widest = ("\u{2191} 999 KB/s" as NSString).size(withAttributes: attributes)
    let size = NSSize(width: leading + ceil(widest.width), height: height)
    let image = NSImage(size: size, flipped: false) { _ in
        for (arrow, value, middle) in [("\u{2191}", up, height * 0.73), ("\u{2193}", down, height * 0.27)] {
            let y = middle - widest.height / 2
            (arrow as NSString).draw(at: NSPoint(x: leading, y: y), withAttributes: attributes)
            let valueWidth = (value as NSString).size(withAttributes: attributes).width
            (value as NSString).draw(at: NSPoint(x: size.width - valueWidth, y: y), withAttributes: attributes)
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Upload \(up), download \(down)"
    return image
}

// Draws the Montss app icon (a CPU-graph line tracing an "M" on a graphite tile) and writes
// Resources/AppIcon.icns. Run from the repo root: `swift scripts/make-icon.swift`.
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Montss.iconset")
let output = root.appendingPathComponent("Resources/AppIcon.icns")

func drawIcon(size: Int) -> Data {
    let s = CGFloat(size)
    guard
        let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else { fatalError("CGContext failed for \(size)") }
    ctx.scaleBy(x: s / 1024, y: s / 1024)

    // macOS grid: 824 pt tile centered in 1024, continuous-ish corner radius.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(gray: 0.1, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [
            CGColor(srgbRed: 0.17, green: 0.19, blue: 0.21, alpha: 1),
            CGColor(srgbRed: 0.07, green: 0.08, blue: 0.09, alpha: 1),
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(background, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Faint chart grid.
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.06))
    ctx.setLineWidth(4)
    for y in stride(from: 260.0, through: 780.0, by: 130.0) {
        ctx.move(to: CGPoint(x: 100, y: y))
        ctx.addLine(to: CGPoint(x: 924, y: y))
    }
    ctx.strokePath()

    // The graph line: flat lead-in, an "M" of two peaks, flat tail.
    let points: [CGPoint] = [
        CGPoint(x: 150, y: 330), CGPoint(x: 280, y: 330), CGPoint(x: 360, y: 700),
        CGPoint(x: 512, y: 430), CGPoint(x: 664, y: 700), CGPoint(x: 744, y: 330),
        CGPoint(x: 874, y: 330),
    ]
    let line = CGMutablePath()
    line.addLines(between: points)

    // Area under the line.
    let area = CGMutablePath()
    area.addLines(between: [CGPoint(x: 100, y: 330)] + points + [CGPoint(x: 924, y: 330)])
    area.addLine(to: CGPoint(x: 924, y: 100))
    area.addLine(to: CGPoint(x: 100, y: 100))
    area.closeSubpath()
    ctx.saveGState()
    ctx.addPath(area)
    ctx.clip()
    let fill = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [
            CGColor(srgbRed: 0.2, green: 0.85, blue: 0.6, alpha: 0.35),
            CGColor(srgbRed: 0.2, green: 0.85, blue: 0.6, alpha: 0),
        ] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(fill, start: CGPoint(x: 512, y: 700), end: CGPoint(x: 512, y: 200), options: [])
    ctx.restoreGState()

    let green = CGColor(srgbRed: 0.3, green: 0.92, blue: 0.66, alpha: 1)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 40, color: green.copy(alpha: 0.7))
    ctx.addPath(line)
    ctx.setStrokeColor(green)
    ctx.setLineWidth(56)
    ctx.strokePath()
    ctx.restoreGState()

    // Live dot at the end of the graph.
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 874 - 34, y: 330 - 34, width: 68, height: 68))
    ctx.restoreGState()

    guard let image = ctx.makeImage(),
        let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("PNG encode failed for \(size)") }
    return png
}

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try drawIcon(size: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try drawIcon(size: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try FileManager.default.createDirectory(
    at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed: \(iconutil.terminationStatus)") }
print("Wrote \(output.path)")

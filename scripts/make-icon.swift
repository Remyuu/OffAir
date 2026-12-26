// Draws the app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift            (run from the package root)
//
// The picture: a window that is solid on the side you see and only an outline on the side
// your screen share gets.
import AppKit

func drawIcon(size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024   // all measures below are for a 1024 canvas

    // The rounded square every macOS icon sits on, with a soft shadow underneath.
    let tile = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 186 * s, yRadius: 186 * s)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.28)
    shadow.shadowBlurRadius = 22 * s
    shadow.shadowOffset = NSSize(width: 0, height: -10 * s)
    shadow.set()
    NSColor(srgbRed: 0.13, green: 0.14, blue: 0.36, alpha: 1).setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(srgbRed: 0.31, green: 0.33, blue: 0.86, alpha: 1),
                        NSColor(srgbRed: 0.10, green: 0.11, blue: 0.30, alpha: 1)])!.draw(in: tilePath, angle: -90)

    // The window.
    let window = NSRect(x: 252 * s, y: 322 * s, width: 520 * s, height: 380 * s)
    let outline = NSBezierPath(roundedRect: window, xRadius: 56 * s, yRadius: 56 * s)
    outline.lineWidth = 34 * s
    let split = window.minX + window.width * 0.54

    // Left: what you see. Filled faintly, drawn solid, with a title bar and its three dots.
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: split, height: size)).addClip()
    NSColor(white: 1, alpha: 0.16).setFill()
    outline.fill()
    NSColor.white.setStroke()
    outline.stroke()
    let bar = NSBezierPath()
    bar.move(to: NSPoint(x: window.minX, y: window.maxY - 104 * s))
    bar.line(to: NSPoint(x: window.maxX, y: window.maxY - 104 * s))
    bar.lineWidth = 26 * s
    bar.stroke()
    NSColor.white.setFill()
    for i in 0..<3 {
        let c = NSPoint(x: window.minX + (78 + CGFloat(i) * 56) * s, y: window.maxY - 52 * s)
        NSBezierPath(ovalIn: NSRect(x: c.x - 15 * s, y: c.y - 15 * s, width: 30 * s, height: 30 * s)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()

    // Right: what the share gets. Only a dashed trace of where the window would be.
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: NSRect(x: split + 12 * s, y: 0, width: size - split, height: size)).addClip()
    let dashed = NSBezierPath(roundedRect: window, xRadius: 56 * s, yRadius: 56 * s)
    dashed.lineWidth = 22 * s
    dashed.lineCapStyle = .round
    dashed.setLineDash([2 * s, 50 * s], count: 2, phase: 14 * s)
    NSColor(white: 1, alpha: 0.55).setStroke()
    dashed.stroke()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent(".build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let rep = drawIcon(size: CGFloat(points * scale))
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try rep.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try tool.run()
tool.waitUntilExit()
print(tool.terminationStatus == 0 ? "wrote \(out.path)" : "iconutil failed")

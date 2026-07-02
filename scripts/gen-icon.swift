// Generates AppIcon.iconset PNGs (run via scripts/gen-icon.sh, which then
// packs them into Resources/AppIcon.icns with iconutil).
import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func drawIcon(px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    defer { NSGraphicsContext.restoreGraphicsState() }

    let s = CGFloat(px)

    // Rounded-square plate, inset per the macOS icon grid.
    let inset = s * 0.08
    let plate = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: plate, xRadius: plate.width * 0.225, yRadius: plate.width * 0.225)
    let top = NSColor(calibratedRed: 0.906, green: 0.514, blue: 0.380, alpha: 1)    // terra cotta
    let bottom = NSColor(calibratedRed: 0.788, green: 0.373, blue: 0.263, alpha: 1)
    NSGradient(starting: top, ending: bottom)!.draw(in: bg, angle: -90)

    // Usage gauge: 220° track sweeping clockwise from lower-left to lower-right.
    let center = NSPoint(x: s / 2, y: s * 0.45)
    let radius = plate.width * 0.30
    let startAngle: CGFloat = 200, sweep: CGFloat = 220, fill: CGFloat = 0.42
    let lineWidth = s * 0.06

    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: radius,
                    startAngle: startAngle, endAngle: startAngle - sweep, clockwise: true)
    track.lineWidth = lineWidth
    track.lineCapStyle = .round
    NSColor(calibratedWhite: 1, alpha: 0.30).setStroke()
    track.stroke()

    let needleAngle = (startAngle - sweep * fill) * .pi / 180
    let used = NSBezierPath()
    used.appendArc(withCenter: center, radius: radius,
                   startAngle: startAngle, endAngle: startAngle - sweep * fill, clockwise: true)
    used.lineWidth = lineWidth
    used.lineCapStyle = .round
    NSColor.white.setStroke()
    used.stroke()

    // Needle + hub.
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: NSPoint(x: center.x + cos(needleAngle) * radius * 0.72,
                            y: center.y + sin(needleAngle) * radius * 0.72))
    needle.lineWidth = s * 0.035
    needle.lineCapStyle = .round
    NSColor.white.setStroke()
    needle.stroke()

    let hubR = s * 0.045
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: center.x - hubR, y: center.y - hubR,
                                width: hubR * 2, height: hubR * 2)).fill()

    return rep
}

// (pointSize, scale) pairs required by iconutil.
let entries: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
for (pt, scale) in entries {
    let rep = drawIcon(px: pt * scale)
    let name = scale == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
    try rep.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
print("Wrote \(entries.count) PNGs to \(outDir)")

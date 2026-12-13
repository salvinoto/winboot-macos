import AppKit

// Finder draws the two live icons at the positions in dmg.json.
let canvas = NSRect(x: 0, y: 0, width: 600, height: 280)
let output = URL(fileURLWithPath: ".build", isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

for scale in [1, 2] {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600 * scale, pixelsHigh: 280 * scale,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    image.size = canvas.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)!

    let sky = NSColor(srgbRed: 0.84, green: 0.92, blue: 1, alpha: 1)
    NSGradient(starting: .white, ending: sky)!.draw(in: canvas, angle: 90)
    let wave = NSBezierPath()
    wave.move(to: NSPoint(x: 0, y: 218))
    wave.curve(to: NSPoint(x: 600, y: 193), controlPoint1: NSPoint(x: 250, y: 62),
               controlPoint2: NSPoint(x: 480, y: 211))
    wave.line(to: NSPoint(x: 600, y: 0))
    wave.line(to: .zero)
    wave.close()
    NSColor.white.withAlphaComponent(0.42).setFill()
    wave.fill()

    let title = NSAttributedString(string: "Drag WinBoot to Applications", attributes: [
        .font: NSFont.systemFont(ofSize: 21, weight: .semibold),
        .foregroundColor: NSColor(srgbRed: 0.07, green: 0.17, blue: 0.31, alpha: 1)
    ])
    title.draw(at: NSPoint(x: canvas.midX - title.size().width / 2, y: 218))

    let arrow = NSBezierPath()
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 268, y: 130))
    arrow.line(to: NSPoint(x: 332, y: 130))
    arrow.move(to: NSPoint(x: 312, y: 150))
    arrow.line(to: NSPoint(x: 332, y: 130))
    arrow.line(to: NSPoint(x: 312, y: 110))
    NSColor(srgbRed: 0.04, green: 0.42, blue: 0.93, alpha: 1).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()

    let name = scale == 1 ? "Installer.png" : "Installer@2x.png"
    try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name))
}

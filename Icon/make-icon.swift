// Draws Desk's app icon: run `swift Icon/make-icon.swift` → Icon/AppIcon.icns.
import AppKit

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // macOS icon grid: the body is 824/1024 of the canvas, corner radius ~185/1024.
    let inset = s * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: body, xRadius: s * 185 / 1024, yRadius: s * 185 / 1024)
    NSGraphicsContext.current?.cgContext.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.03,
                                                   color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSGradient(colors: [NSColor(red: 0.20, green: 0.50, blue: 0.27, alpha: 1),   // the Herdr green
                        NSColor(red: 0.11, green: 0.29, blue: 0.20, alpha: 1)])!.draw(in: path, angle: -90)
    NSGraphicsContext.current?.cgContext.setShadow(offset: .zero, blur: 0)
    // Three cards, one per job (wheel, mic, clipboard), stacked like papers on a desk.
    let w = s * 0.44, h = s * 0.30, r = s * 0.06
    for (i, a) in [0.35, 0.6, 1.0].enumerated() {
        let off = CGFloat(2 - i) * s * 0.075
        let card = NSRect(x: s / 2 - w / 2 + off, y: s / 2 - h / 2 + off - s * 0.05, width: w, height: h)
        NSColor(red: 0.97, green: 0.96, blue: 0.94, alpha: a).setFill()
        NSBezierPath(roundedRect: card, xRadius: r, yRadius: r).fill()
        if i == 2 {
            // Two lines of "text" on the front card.
            NSColor(red: 0.20, green: 0.50, blue: 0.27, alpha: 0.85).setFill()
            for (j, lw) in [0.62, 0.40].enumerated() {
                let line = NSRect(x: card.minX + w * 0.14, y: card.maxY - h * (0.36 + CGFloat(j) * 0.26),
                                  width: w * lw, height: h * 0.11)
                NSBezierPath(roundedRect: line, xRadius: h * 0.055, yRadius: h * 0.055).fill()
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Icon")
let set = dir.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}

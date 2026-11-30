import Cocoa

let variants: [(Int, String)] = [
    (16, "icon_16x16"), (32, "icon_16x16@2x"),
    (32, "icon_32x32"), (64, "icon_32x32@2x"),
    (128, "icon_128x128"), (256, "icon_128x128@2x"),
    (256, "icon_256x256"), (512, "icon_256x256@2x"),
    (512, "icon_512x512"), (1024, "icon_512x512@2x")
]

func renderIcon(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }
    let s = CGFloat(pixels)

    // 背景：深色圆角方块 + 冷调渐变
    let bg = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: s, height: s),
                          xRadius: s * 0.2225, yRadius: s * 0.2225)
    NSGradient(colors: [
        NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.26, alpha: 1),
        NSColor(calibratedRed: 0.06, green: 0.07, blue: 0.10, alpha: 1)
    ])?.draw(in: bg, angle: -90)

    // 中心柔光
    ctx.saveGState()
    let glowRect = CGRect(x: s * 0.16, y: s * 0.16, width: s * 0.68, height: s * 0.68)
    if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                             colors: [
                                CGColor(red: 0.32, green: 0.52, blue: 1.0, alpha: 0.42),
                                CGColor(red: 0.32, green: 0.52, blue: 1.0, alpha: 0.0)
                             ] as CFArray, locations: [0, 1]) {
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: s / 2, y: s / 2), startRadius: 0,
                               endCenter: CGPoint(x: s / 2, y: s / 2), endRadius: s * 0.40,
                               options: [])
    }
    ctx.restoreGState()
    _ = glowRect

    // 照片图标（SF Symbol），白色
    let config = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .regular)
    if let symbol = NSImage(systemSymbolName: "photo.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        NSColor(calibratedWhite: 0.96, alpha: 1).set()
        let rect = NSRect(origin: .zero, size: symbol.size)
        symbol.draw(in: rect)
        rect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let tw = symbol.size.width
        let th = symbol.size.height
        tinted.draw(in: NSRect(x: (s - tw) / 2, y: (s - th) / 2, width: tw, height: th),
                    from: .zero, operation: .sourceOver, fraction: 1)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments.count > 1
                    ? CommandLine.arguments[1] : "./AppIcon.iconset")
try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

for (pixels, name) in variants {
    guard let data = renderIcon(pixels: pixels) else {
        print("failed: \(name)")
        continue
    }
    try? data.write(to: outputDir.appendingPathComponent("\(name).png"))
}
print("iconset written to \(outputDir.path)")

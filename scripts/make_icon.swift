import AppKit

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let iconsetPath = "\(outDir)/AppIcon.iconset"
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(size)

    // macOS rounded-rect squircle background (warm Mi orange gradient)
    let pad = s * 0.08
    let rect = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let radius = rect.width * 0.225
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 1.00, green: 0.52, blue: 0.12, alpha: 1.0),
        CGColor(red: 0.94, green: 0.34, blue: 0.05, alpha: 1.0),
    ] as CFArray
    let space = CGColorSpaceCreateDeviceRGB()
    if let grad = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.midX, y: rect.maxY),
            end: CGPoint(x: rect.midX, y: rect.minY),
            options: []
        )
    }

    // Subtle top sheen
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.fillEllipse(in: CGRect(x: s * 0.02, y: s * 0.58, width: s * 0.96, height: s * 0.52))
    ctx.restoreGState()

    // Soft border
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.25))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.addPath(bgPath)
    ctx.strokePath()

    // White mouse silhouette
    let mouseW = s * 0.38
    let mouseH = s * 0.58
    let mouseX = (s - mouseW) / 2
    let mouseY = (s - mouseH) / 2 - s * 0.01
    let mouseRect = CGRect(x: mouseX, y: mouseY, width: mouseW, height: mouseH)
    let mousePath = CGPath(roundedRect: mouseRect, cornerWidth: mouseW * 0.49, cornerHeight: mouseW * 0.49, transform: nil)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
    ctx.addPath(mousePath)
    ctx.fillPath()

    // Scroll wheel slot
    let wheelW = mouseW * 0.14
    let wheelH = mouseH * 0.18
    let wheelRect = CGRect(x: mouseRect.midX - wheelW / 2, y: mouseRect.maxY - mouseH * 0.30, width: wheelW, height: wheelH)
    let wheelPath = CGPath(roundedRect: wheelRect, cornerWidth: wheelW / 2, cornerHeight: wheelW / 2, transform: nil)
    ctx.setFillColor(CGColor(red: 0.95, green: 0.37, blue: 0.07, alpha: 1.0))
    ctx.addPath(wheelPath)
    ctx.fillPath()

    // Subtle divider line across upper buttons
    let lineY = mouseRect.maxY - mouseH * 0.37
    ctx.setStrokeColor(CGColor(red: 0.95, green: 0.37, blue: 0.07, alpha: 0.35))
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.move(to: CGPoint(x: mouseRect.minX + s * 0.03, y: lineY))
    ctx.addLine(to: CGPoint(x: mouseRect.maxX - s * 0.03, y: lineY))
    ctx.strokePath()

    // Small green charging dot badge at bottom-right
    let badgeD = s * 0.22
    let badgeRect = CGRect(x: s * 0.64, y: s * 0.16, width: badgeD, height: badgeD)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.fillEllipse(in: badgeRect.insetBy(dx: -s * 0.02, dy: -s * 0.02))
    ctx.setFillColor(CGColor(red: 0.18, green: 0.78, blue: 0.38, alpha: 1.0))
    ctx.fillEllipse(in: badgeRect)

    // Tiny white lightning bolt inside badge
    let bolt = CGMutablePath()
    let bx = badgeRect.midX
    let by = badgeRect.midY
    let br = badgeD * 0.30
    bolt.move(to: CGPoint(x: bx + br * 0.18, y: by + br * 1.15))
    bolt.addLine(to: CGPoint(x: bx - br * 0.70, y: by - br * 0.08))
    bolt.addLine(to: CGPoint(x: bx + br * 0.05, y: by - br * 0.08))
    bolt.addLine(to: CGPoint(x: bx - br * 0.22, y: by - br * 1.15))
    bolt.addLine(to: CGPoint(x: bx + br * 0.72, y: by + br * 0.12))
    bolt.addLine(to: CGPoint(x: bx - br * 0.02, y: by + br * 0.12))
    bolt.closeSubpath()
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1.0))
    ctx.addPath(bolt)
    ctx.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png"),
]

for (px, name) in specs {
    if let data = renderIcon(size: px) {
        try data.write(to: URL(fileURLWithPath: "\(iconsetPath)/\(name)"))
    }
}
print("Iconset generated at \(iconsetPath)")

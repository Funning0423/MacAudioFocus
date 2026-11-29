import AppKit
import CoreGraphics

/// Generates a luminous Blue-and-White AppIcon.icns inspired by ChatGPT Voice Orb × Apple Sonoma Glass:
/// Vibrant sky-azure -> royal-cobalt squircle with soft cloud-white bloom,
/// frosted focus-aperture arcs, and crisp pure-white sculptural soundwave capsules.
let iconsetPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (px, filename) in sizes {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { continue }

    NSGraphicsContext.saveGraphicsState()
    let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = nsCtx
    let cg = nsCtx.cgContext

    let s = CGFloat(px)
    let inset = s * 0.088
    let cardRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.228

    // Soft colored ambient elevation shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.048,
        color: NSColor(calibratedRed: 0.08, green: 0.22, blue: 0.58, alpha: 0.32).cgColor
    )
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)
    NSColor(calibratedRed: 0.14, green: 0.38, blue: 0.92, alpha: 1.0).setFill()
    bgPath.fill()
    cg.restoreGState()

    bgPath.addClip()

    // ChatGPT Voice Orb inspired Sky-Cyan -> Cobalt-Azure diagonal gradient
    let baseGrad = NSGradient(colorsAndLocations:
        (NSColor(calibratedRed: 0.11, green: 0.32, blue: 0.88, alpha: 1.0), 0.0),
        (NSColor(calibratedRed: 0.16, green: 0.50, blue: 0.96, alpha: 1.0), 0.52),
        (NSColor(calibratedRed: 0.30, green: 0.74, blue: 0.99, alpha: 1.0), 1.0)
    )!
    baseGrad.draw(in: cardRect, angle: 58)

    // Soft cloud-white ChatGPT Voice bloom in upper-left
    let cloudBloom = NSGradient(
        starting: NSColor(calibratedWhite: 1.0, alpha: 0.42),
        ending: NSColor(calibratedWhite: 1.0, alpha: 0.0)
    )!
    cloudBloom.draw(
        fromCenter: NSPoint(x: cardRect.minX + cardRect.width * 0.26, y: cardRect.maxY - cardRect.height * 0.20),
        radius: 0,
        toCenter: NSPoint(x: cardRect.minX + cardRect.width * 0.28, y: cardRect.maxY - cardRect.height * 0.24),
        radius: cardRect.width * 0.68,
        options: []
    )

    // Deep indigo-sapphire grounding glow in bottom-right for rich dimensional contrast
    let deepBloom = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.72, alpha: 0.38),
        ending: NSColor(calibratedRed: 0.16, green: 0.18, blue: 0.72, alpha: 0.0)
    )!
    deepBloom.draw(
        fromCenter: NSPoint(x: cardRect.maxX - cardRect.width * 0.16, y: cardRect.minY + cardRect.height * 0.16),
        radius: 0,
        toCenter: NSPoint(x: cardRect.maxX - cardRect.width * 0.20, y: cardRect.minY + cardRect.height * 0.20),
        radius: cardRect.width * 0.62,
        options: []
    )

    let center = NSPoint(x: s * 0.5, y: s * 0.5)

    // Frosted translucent inner circle halo
    let haloR = cardRect.width * 0.345
    let haloRect = NSRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)
    let haloPath = NSBezierPath(ovalIn: haloRect)
    NSColor(calibratedWhite: 1.0, alpha: 0.12).setFill()
    haloPath.fill()

    // Frosted white Focus-Aperture arcs
    let arcRadius = cardRect.width * 0.315
    let arcStroke = max(1.2, cardRect.width * 0.038)
    for (startDeg, endDeg) in [(138.0, 222.0), (-42.0, 42.0)] {
        let arc = NSBezierPath()
        arc.appendArc(
            withCenter: center,
            radius: arcRadius,
            startAngle: CGFloat(startDeg),
            endAngle: CGFloat(endDeg),
            clockwise: false
        )
        arc.lineWidth = arcStroke
        arc.lineCapStyle = .round
        NSColor(calibratedWhite: 1.0, alpha: 0.55).setStroke()
        arc.stroke()
    }

    // 3 Crisp Pure-White Sculptural Soundwave Capsules
    let heights: [CGFloat] = [0.22, 0.43, 0.22]
    let barW = cardRect.width * 0.082
    let gap = cardRect.width * 0.056
    let totalW = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
    let startX = center.x - totalW * 0.5

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.028,
        color: NSColor(calibratedRed: 0.04, green: 0.16, blue: 0.48, alpha: 0.28).cgColor
    )
    for (i, hRatio) in heights.enumerated() {
        let bh = cardRect.height * hRatio
        let bx = startX + CGFloat(i) * (barW + gap)
        let by = center.y - bh * 0.5
        let rect = NSRect(x: bx, y: by, width: barW, height: bh)
        let pill = NSBezierPath(roundedRect: rect, xRadius: barW * 0.5, yRadius: barW * 0.5)
        NSColor(calibratedWhite: 1.0, alpha: i == 1 ? 1.0 : 0.90).setFill()
        pill.fill()
    }
    cg.restoreGState()

    // Crisp specular white glass inner border
    let rimPath = NSBezierPath(
        roundedRect: cardRect.insetBy(dx: max(0.5, s * 0.005), dy: max(0.5, s * 0.005)),
        xRadius: cornerRadius,
        yRadius: cornerRadius
    )
    rimPath.lineWidth = max(1.0, s * 0.010)
    NSColor(calibratedWhite: 1.0, alpha: 0.34).setStroke()
    rimPath.stroke()

    NSGraphicsContext.restoreGraphicsState()

    if let pngData = rep.representation(using: .png, properties: [:]) {
        let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent(filename)
        try? pngData.write(to: outURL)
    }
}

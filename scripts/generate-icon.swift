import AppKit
import CoreGraphics
import Foundation

let fileManager = FileManager.default
let scriptDir = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
let rootDir = scriptDir.deletingLastPathComponent()
let resourcesDir = rootDir.appendingPathComponent("Resources", isDirectory: true)
let iconsetDir = rootDir.appendingPathComponent("build/AppIcon.iconset", isDirectory: true)
let icnsURL = resourcesDir.appendingPathComponent("AppIcon.icns")

try? fileManager.removeItem(at: iconsetDir)
try fileManager.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try fileManager.createDirectory(at: resourcesDir, withIntermediateDirectories: true)

func drawIcon(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext

    let s = CGFloat(pixelSize)
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // macOS icon padding (~10% each side)
    let pad = s * 0.095
    let bodyRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let corner = bodyRect.width * 0.225

    // Soft outer drop shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.022),
        blur: s * 0.048,
        color: NSColor(white: 0, alpha: 0.42).cgColor
    )
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
    cg.addPath(bodyPath)
    cg.setFillColor(NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Background anodized graphite-to-midnight gradient
    cg.saveGState()
    cg.addPath(bodyPath)
    cg.clip()

    let bgColors = [
        NSColor(calibratedRed: 0.19, green: 0.21, blue: 0.26, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.15, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0).cgColor
    ] as CFArray
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.52, 1.0])!
    cg.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: bodyRect.midX, y: bodyRect.maxY),
        end: CGPoint(x: bodyRect.midX, y: bodyRect.minY),
        options: []
    )

    // Subtle radial top sheen
    let sheenColors = [
        NSColor(calibratedRed: 0.40, green: 0.52, blue: 0.85, alpha: 0.20).cgColor,
        NSColor(calibratedRed: 0.40, green: 0.52, blue: 0.85, alpha: 0.0).cgColor
    ] as CFArray
    let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0])!
    cg.drawRadialGradient(
        sheenGrad,
        startCenter: CGPoint(x: bodyRect.midX, y: bodyRect.maxY * 0.92),
        startRadius: 0,
        endCenter: CGPoint(x: bodyRect.midX, y: bodyRect.maxY * 0.92),
        endRadius: bodyRect.width * 0.65,
        options: []
    )

    // Touch Bar dark glass capsule centered across the icon
    let barMargin = bodyRect.width * 0.095
    let barHeight = bodyRect.height * 0.255
    let barRect = CGRect(
        x: bodyRect.minX + barMargin,
        y: bodyRect.midY - barHeight * 0.5,
        width: bodyRect.width - barMargin * 2,
        height: barHeight
    )
    let barCorner = barHeight * 0.29

    // Subtle ambient glow under the Touch Bar
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -s * 0.008),
        blur: s * 0.032,
        color: NSColor(calibratedRed: 0.30, green: 0.56, blue: 1.0, alpha: 0.28).cgColor
    )
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barCorner, cornerHeight: barCorner, transform: nil)
    cg.addPath(barPath)
    cg.setFillColor(NSColor(calibratedRed: 0.02, green: 0.025, blue: 0.035, alpha: 0.96).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Crisp rim around the Touch Bar capsule
    cg.addPath(barPath)
    cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.22).cgColor)
    cg.setLineWidth(max(1.0, s * 0.0045))
    cg.strokePath()

    // Miniature widgets inside the Touch Bar capsule
    let innerPadX = barRect.width * 0.045
    let innerH = barRect.height * 0.62
    let innerY = barRect.midY - innerH * 0.5
    let gap = barRect.width * 0.024
    let pillCorner = innerH * 0.26

    func fillPill(_ rect: CGRect, radius: CGFloat, color: NSColor) {
        let p = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        cg.addPath(p)
        cg.setFillColor(color.cgColor)
        cg.fillPath()
    }

    var cursorX = barRect.minX + innerPadX

    // 3 miniature app icon tiles (blue, emerald, coral)
    let appTileW = innerH
    let appColors: [NSColor] = [
        NSColor(calibratedRed: 0.24, green: 0.58, blue: 1.0, alpha: 1.0),
        NSColor(calibratedRed: 0.22, green: 0.80, blue: 0.50, alpha: 1.0),
        NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.30, alpha: 1.0)
    ]
    for c in appColors {
        fillPill(CGRect(x: cursorX, y: innerY, width: appTileW, height: innerH), radius: pillCorner, color: c)
        cursorX += appTileW + gap * 0.72
    }

    // Tiny close "x" dot right after the open apps (matches v1.2!)
    let closeW = innerH * 0.48
    let closeRect = CGRect(x: cursorX, y: innerY + innerH * 0.14, width: closeW, height: innerH * 0.72)
    fillPill(closeRect, radius: closeRect.height * 0.30, color: NSColor(white: 0.24, alpha: 0.9))
    cg.setStrokeColor(NSColor(white: 0.72, alpha: 0.95).cgColor)
    cg.setLineWidth(max(1.0, s * 0.005))
    cg.setLineCap(.round)
    let xOff = closeRect.width * 0.26
    cg.move(to: CGPoint(x: closeRect.midX - xOff, y: closeRect.midY - xOff))
    cg.addLine(to: CGPoint(x: closeRect.midX + xOff, y: closeRect.midY + xOff))
    cg.move(to: CGPoint(x: closeRect.midX + xOff, y: closeRect.midY - xOff))
    cg.addLine(to: CGPoint(x: closeRect.midX - xOff, y: closeRect.midY + xOff))
    cg.strokePath()
    cursorX += closeW + gap * 1.1

    // Warm amber weather/battery pill
    let amberW = barRect.width * 0.175
    fillPill(
        CGRect(x: cursorX, y: innerY, width: amberW, height: innerH),
        radius: pillCorner,
        color: NSColor(calibratedRed: 1.0, green: 0.67, blue: 0.18, alpha: 0.95)
    )
    cursorX += amberW + gap * 0.85

    // Crisp white clock pill
    let clockW = barRect.width * 0.165
    fillPill(
        CGRect(x: cursorX, y: innerY, width: clockW, height: innerH),
        radius: pillCorner,
        color: NSColor(white: 0.95, alpha: 0.96)
    )
    cursorX += clockW + gap * 1.15

    // Subtle 4-dot Control Strip accent on the far right
    let rightSpace = (barRect.maxX - innerPadX) - cursorX
    let dotSize = max(2.0, min(innerH * 0.26, rightSpace * 0.26))
    let dotGap = dotSize * 0.72
    let stripMidX = cursorX + rightSpace * 0.5
    let stripMidY = barRect.midY
    let offsets: [(CGFloat, CGFloat)] = [
        (-dotGap * 0.5 - dotSize * 0.5, dotGap * 0.5 + dotSize * 0.5),
        (dotGap * 0.5 + dotSize * 0.5, dotGap * 0.5 + dotSize * 0.5),
        (-dotGap * 0.5 - dotSize * 0.5, -dotGap * 0.5 - dotSize * 0.5),
        (dotGap * 0.5 + dotSize * 0.5, -dotGap * 0.5 - dotSize * 0.5)
    ]
    cg.setFillColor(NSColor(white: 0.78, alpha: 0.85).cgColor)
    for (ox, oy) in offsets {
        let dr = CGRect(x: stripMidX + ox - dotSize * 0.5, y: stripMidY + oy - dotSize * 0.5, width: dotSize, height: dotSize)
        cg.fillEllipse(in: dr)
    }

    // Subtle decorative highlight lines above and below the bar
    let accentW = bodyRect.width * 0.16
    let lineH = max(1.0, s * 0.006)
    fillPill(
        CGRect(x: bodyRect.midX - accentW * 0.5, y: barRect.maxY + bodyRect.height * 0.11, width: accentW, height: lineH),
        radius: lineH * 0.5,
        color: NSColor(white: 1.0, alpha: 0.16)
    )
    fillPill(
        CGRect(x: bodyRect.midX - accentW * 0.5, y: barRect.minY - bodyRect.height * 0.11 - lineH, width: accentW, height: lineH),
        radius: lineH * 0.5,
        color: NSColor(white: 1.0, alpha: 0.10)
    )

    cg.restoreGState()

    // Outer subtle rim stroke for the macOS squircle
    cg.addPath(bodyPath)
    cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    cg.setLineWidth(max(1.0, s * 0.004))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for entry in sizes {
    let rep = drawIcon(pixelSize: entry.px)
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: iconsetDir.appendingPathComponent(entry.name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir.path, "-o", icnsURL.path]
try proc.run()
proc.waitUntilExit()

guard proc.terminationStatus == 0 else {
    fputs("Error: iconutil ha fallat (\(proc.terminationStatus))\n", stderr)
    exit(1)
}

try? fileManager.removeItem(at: iconsetDir)
print("Icona generada a \(icnsURL.path)")

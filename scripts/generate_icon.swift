import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let fm = FileManager.default
try? fm.removeItem(atPath: iconsetPath)
try fm.createDirectory(atPath: iconsetPath, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    let size = CGFloat(px)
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
    ) else { fatalError("Failed to create bitmap") }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = size * 0.085
    let bgRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = bgRect.width * 0.225
    let path = NSBezierPath(roundedRect: bgRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.24, green: 0.50, blue: 0.98, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.44, green: 0.24, blue: 0.90, alpha: 1.0)
    )!
    gradient.draw(in: path, angle: -45)

    let symConfig = NSImage.SymbolConfiguration(pointSize: size * 0.44, weight: .semibold)
    if let baseSym = NSImage(systemSymbolName: "sparkles.rectangle.stack.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(symConfig)
        ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
        .withSymbolConfiguration(symConfig) {
        let tinted = NSImage(size: baseSym.size, flipped: false) { rect in
            baseSym.draw(in: rect)
            NSColor.white.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        let symRect = NSRect(
            x: (size - baseSym.size.width) / 2.0,
            y: (size - baseSym.size.height) / 2.0,
            width: baseSym.size.width,
            height: baseSym.size.height
        )
        tinted.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("PNG encode failed")
    }
    try png.write(to: URL(fileURLWithPath: (iconsetPath as NSString).appendingPathComponent(filename)))
}

import AppKit
import Foundation

let size = 1024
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
) else {
    fputs("Could not create the icon bitmap.\n", stderr)
    exit(1)
}
rep.size = NSSize(width: size, height: size)

let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

let purple = CGColor(srgbRed: 133.0 / 255, green: 89.0 / 255, blue: 165.0 / 255, alpha: 1)
let teal = CGColor(srgbRed: 89.0 / 255, green: 165.0 / 255, blue: 154.0 / 255, alpha: 1)
let deep = CGColor(srgbRed: 95.0 / 255, green: 63.0 / 255, blue: 120.0 / 255, alpha: 1)
let locations: [CGFloat] = [0, 0.55, 1]
let gradient = CGGradient(
    colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
    colors: [purple, teal, deep] as CFArray,
    locations: locations
)!
// Match the ShrimpWeb mark: purple at the top-left, teal through the middle, deep purple at the bottom-right.
context.cgContext.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: size),
    end: CGPoint(x: size, y: 0),
    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
)

let configuration = NSImage.SymbolConfiguration(pointSize: 680, weight: .regular)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
guard let symbol = NSImage(systemSymbolName: "bolt.horizontal.circle", accessibilityDescription: nil)?
    .withSymbolConfiguration(configuration) else {
    fputs("Could not load bolt.horizontal.circle.\n", stderr)
    exit(1)
}
let symbolSize = symbol.size
let rect = NSRect(
    x: (CGFloat(size) - symbolSize.width) / 2,
    y: (CGFloat(size) - symbolSize.height) / 2,
    width: symbolSize.width,
    height: symbolSize.height
)
symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Could not encode the icon.\n", stderr)
    exit(1)
}
let destination = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "/tmp/wakebridge-icon.png"
try png.write(to: URL(fileURLWithPath: destination))

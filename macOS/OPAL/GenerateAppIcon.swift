import AppKit
import Foundation

let outputPath = CommandLine.arguments.dropFirst().first
    ?? "OPAL/Assets.xcassets/AppIcon.appiconset/OPAL.png"
let outputURL = URL(fileURLWithPath: outputPath)
try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)

let canvas = NSSize(width: 1024, height: 1024)
let image = NSImage(size: canvas)
image.lockFocus()
defer { image.unlockFocus() }

NSColor.black.setFill()
NSBezierPath(rect: NSRect(origin: .zero, size: canvas)).fill()

// A clean white OPAL mark: a precise, faceted outline surrounding an O.
NSColor.white.setStroke()
let gem = NSBezierPath()
gem.lineWidth = 34
gem.lineJoinStyle = .round
gem.move(to: NSPoint(x: 512, y: 790))
gem.line(to: NSPoint(x: 730, y: 650))
gem.line(to: NSPoint(x: 690, y: 340))
gem.line(to: NSPoint(x: 512, y: 230))
gem.line(to: NSPoint(x: 334, y: 340))
gem.line(to: NSPoint(x: 294, y: 650))
gem.close()
gem.stroke()

let ring = NSBezierPath(ovalIn: NSRect(x: 408, y: 408, width: 208, height: 208))
ring.lineWidth = 38
ring.stroke()

let facets = NSBezierPath()
facets.lineWidth = 18
facets.lineCapStyle = .round
facets.move(to: NSPoint(x: 334, y: 340))
facets.line(to: NSPoint(x: 512, y: 790))
facets.move(to: NSPoint(x: 690, y: 340))
facets.line(to: NSPoint(x: 512, y: 790))
facets.move(to: NSPoint(x: 294, y: 650))
facets.line(to: NSPoint(x: 730, y: 650))
facets.stroke()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else {
    fatalError("Could not render OPAL app icon.")
}
try png.write(to: outputURL, options: .atomic)
print("Generated OPAL app icon at \(outputURL.path)")

// Draws the Speak to Paste parrot: the app icon and the menu bar symbol.
//
// Usage:
//   swiftc -O -o build/make-icons Scripts/make-icons.swift
//   build/make-icons build/AppIcon.iconset OpenSuperWhisper/tray_icon.pdf
//   iconutil -c icns build/AppIcon.iconset -o OpenSuperWhisper/AppIcon.icns

import CoreGraphics
import Foundation
import ImageIO

guard CommandLine.arguments.count == 3 else {
    print("Usage: make-icons <output .iconset folder> <output tray pdf>")
    exit(2)
}
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int) -> CGColor {
    CGColor(colorSpace: sRGB, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, 1])!
}

func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

// All shapes use a 135 unit square with the origin at the top left.
let tile = CGPath(roundedRect: CGRect(x: 0, y: 0, width: 135, height: 135), cornerWidth: 31, cornerHeight: 31, transform: nil)

func body() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(24, 135))
    path.addLine(to: p(24, 72))
    path.addCurve(to: p(104, 72), control1: p(24, 19), control2: p(104, 19))
    path.addLine(to: p(104, 135))
    path.closeSubpath()
    return path
}

func crest() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(26, 60))
    path.addCurve(to: p(102, 58), control1: p(34, 18), control2: p(92, 14))
    path.addCurve(to: p(26, 60), control1: p(80, 44), control2: p(48, 44))
    path.closeSubpath()
    return path
}

func upperBeak() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(72, 64))
    path.addCurve(to: p(110, 104), control1: p(104, 60), control2: p(118, 82))
    path.addCurve(to: p(72, 90), control1: p(100, 94), control2: p(88, 90))
    path.closeSubpath()
    return path
}

func lowerBeak() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(74, 96))
    path.addCurve(to: p(96, 108), control1: p(84, 96), control2: p(93, 100))
    path.addCurve(to: p(74, 96), control1: p(86, 114), control2: p(74, 110))
    path.closeSubpath()
    return path
}

func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
}

func drawIcon(_ context: CGContext) {
    func fill(_ path: CGPath, _ hex: Int) {
        context.addPath(path)
        context.setFillColor(color(hex))
        context.fillPath()
    }
    context.addPath(tile)
    context.clip()
    fill(tile, 0xF6D365)
    fill(body(), 0x1E9E6A)
    fill(crest(), 0xE4572E)
    fill(lowerBeak(), 0x8A4A0C)
    fill(upperBeak(), 0xF08A24)
    fill(circle(53, 72, 14), 0xFFFFFF)
    fill(circle(56, 73, 6.5), 0x222222)
}

// A one-color silhouette: the head with the beak beyond it, and the eye and the mouth cut out.
func drawTray(_ context: CGContext) {
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    let head = CGMutablePath()
    head.move(to: p(2, 16.6))
    head.addLine(to: p(2, 8.6))
    head.addCurve(to: p(11.2, 4.2), control1: p(2, 2.2), control2: p(8.4, 0.2))
    head.addCurve(to: p(16, 11.8), control1: p(15, 4), control2: p(17.2, 7.4))
    head.addCurve(to: p(10.6, 9.8), control1: p(14.6, 10.4), control2: p(12.8, 9.8))
    head.addLine(to: p(10.6, 11.2))
    head.addCurve(to: p(13.6, 12.9), control1: p(11.9, 11.2), control2: p(13.1, 11.8))
    head.addCurve(to: p(10.9, 13.6), control1: p(12.9, 13.6), control2: p(11.9, 13.8))
    head.addLine(to: p(10.9, 16.6))
    head.closeSubpath()
    head.addPath(circle(6.9, 7, 1.35))
    context.addPath(head)
    context.fillPath(using: .evenOdd)
}

let folder = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let size = points * scale
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let unit = CGFloat(size) / 1024
    context.translateBy(x: 100 * unit, y: 924 * unit)
    context.scaleBy(x: 824 / 135 * unit, y: -824 / 135 * unit)
    drawIcon(context)
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    let url = URL(fileURLWithPath: folder).appendingPathComponent(name)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Cannot write \(url.path)") }
}

var box = CGRect(x: 0, y: 0, width: 18, height: 18)
let pdf = CGContext(URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL, mediaBox: &box, nil)!
pdf.beginPDFPage(nil)
pdf.translateBy(x: 0, y: 18)
pdf.scaleBy(x: 1, y: -1)
drawTray(pdf)
pdf.endPDFPage()
pdf.closePDF()

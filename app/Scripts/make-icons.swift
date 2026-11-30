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
    path.move(to: p(28, 135))
    path.addLine(to: p(28, 80))
    path.addArc(center: p(68, 80), radius: 40, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
    path.addLine(to: p(108, 135))
    path.closeSubpath()
    return path
}

func crest() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(30, 72))
    path.addCurve(to: p(106, 70), control1: p(40, 38), control2: p(94, 32))
    path.addCurve(to: p(30, 72), control1: p(84, 56), control2: p(52, 56))
    path.closeSubpath()
    return path
}

func upperBeak() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(70, 72))
    path.addCurve(to: p(100, 106), control1: p(94, 70), control2: p(104, 84))
    path.addCurve(to: p(70, 96), control1: p(92, 98), control2: p(82, 96))
    path.closeSubpath()
    return path
}

func lowerBeak() -> CGPath {
    let path = CGMutablePath()
    path.move(to: p(74, 98))
    path.addCurve(to: p(90, 108), control1: p(82, 98), control2: p(88, 102))
    path.addCurve(to: p(74, 98), control1: p(82, 112), control2: p(74, 108))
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
    fill(circle(54, 80, 14), 0xFFFFFF)
    fill(circle(57, 81, 6), 0x222222)
}

// A one-color outline of the head, with the eye as a dot.
func drawTray(_ context: CGContext) {
    context.translateBy(x: -0.8, y: 1.3)
    context.scaleBy(x: 0.7, y: 0.7)
    let path = CGMutablePath()
    path.move(to: p(3, 22))
    path.addLine(to: p(3, 9))
    path.addArc(center: p(12, 8.5), radius: 9.014, startAngle: atan2(0.5, -9), endAngle: 2 * .pi - atan2(0.5, 9), clockwise: false)
    path.addCurve(to: p(24, 17), control1: p(25, 9), control2: p(26, 13))
    path.addCurve(to: p(17, 14), control1: p(22, 15), control2: p(20, 14))
    path.addLine(to: p(17, 22))
    context.setStrokeColor(CGColor(gray: 0, alpha: 1))
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.setLineWidth(2)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.addPath(path)
    context.strokePath()
    context.addPath(circle(11, 9, 1.8))
    context.fillPath()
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

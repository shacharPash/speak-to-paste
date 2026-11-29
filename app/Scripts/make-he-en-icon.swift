// Builds the HE-EN app icon from the upstream icon: the tiger stays as drawn,
// and the background becomes half Israeli flag, half US flag.
//
// Usage:
//   iconutil -c iconset <upstream AppIcon.icns> -o upstream.iconset
//   swiftc -O -o make-he-en-icon Scripts/make-he-en-icon.swift
//   ./make-he-en-icon upstream.iconset/icon_512x512@2x.png AppIcon.iconset
//   iconutil -c icns AppIcon.iconset -o OpenSuperWhisper/AppIcon.icns

import CoreGraphics
import Foundation
import ImageIO

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("Usage: make-he-en-icon <upstream 1024 px png> <output .iconset folder>\n".utf8))
    exit(2)
}

let N = 1024
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func makeContext(_ size: Int) -> CGContext {
    CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: sRGB,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadImage(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("Cannot read \(path)") }
    guard image.width == N, image.height == N else { fail("Expected a \(N)x\(N) image, got \(image.width)x\(image.height)") }
    return image
}

func writePNG(_ image: CGImage, _ path: String) {
    guard let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else {
        fail("Cannot write \(path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("Cannot write \(path)") }
}

let source = makeContext(N)
source.draw(loadImage(arguments[1]), in: CGRect(x: 0, y: 0, width: N, height: N))
let px = source.data!.bindMemory(to: UInt8.self, capacity: N * N * 4)
func at(_ x: Int, _ y: Int) -> Int { (y * N + x) * 4 }

var minX = N, maxX = 0, minY = N, maxY = 0
for y in 0..<N {
    for x in 0..<N where px[at(x, y) + 3] == 255 {
        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    }
}
guard maxX > minX, maxY > minY else { fail("The icon has no opaque area") }

func features(_ x: Double, _ y: Double) -> [Double] { [1, x, y, x * x, x * y, y * y] }

func solve(_ matrix: [[Double]], _ vector: [Double]) -> [Double] {
    var m = matrix, v = vector
    let n = v.count
    for c in 0..<n {
        var pivot = c
        for r in c..<n where abs(m[r][c]) > abs(m[pivot][c]) { pivot = r }
        m.swapAt(c, pivot); v.swapAt(c, pivot)
        for r in 0..<n where r != c {
            let f = m[r][c] / m[c][c]
            for k in c..<n { m[r][k] -= f * m[c][k] }
            v[r] -= f * v[c]
        }
    }
    return (0..<n).map { v[$0] / m[$0][$0] }
}

var samples: [(Double, Double, [Double])] = []
for y in minY..<maxY {
    for x in minX..<maxX {
        let inBand = (x - minX > 8 && x - minX < 26) || (maxX - x > 8 && maxX - x < 26)
            || (y - minY > 8 && y - minY < 26) || (maxY - y > 8 && maxY - y < 26)
        let i = at(x, y)
        if inBand && px[i + 3] == 255 && (x + y) % 3 == 0 {
            samples.append((Double(x) / Double(N), Double(y) / Double(N), [Double(px[i]), Double(px[i + 1]), Double(px[i + 2])]))
        }
    }
}

var coefficients = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 3)
func predictNormalized(_ x: Double, _ y: Double) -> [Double] {
    let f = features(x, y)
    return (0..<3).map { ch in zip(coefficients[ch], f).map(*).reduce(0, +) }
}
var fitSamples = samples
for _ in 0..<3 {
    for ch in 0..<3 {
        var a = [[Double]](repeating: [Double](repeating: 0, count: 6), count: 6)
        var b = [Double](repeating: 0, count: 6)
        for (x, y, color) in fitSamples {
            let f = features(x, y)
            for r in 0..<6 {
                for k in 0..<6 { a[r][k] += f[r] * f[k] }
                b[r] += f[r] * color[ch]
            }
        }
        coefficients[ch] = solve(a, b)
    }
    fitSamples = fitSamples.filter { sample in
        let p = predictNormalized(sample.0, sample.1)
        return (0..<3).map { abs(p[$0] - sample.2[$0]) }.max()! < 12
    }
}
func predict(_ x: Int, _ y: Int) -> [Double] { predictNormalized(Double(x) / Double(N), Double(y) / Double(N)) }

var weight = [Double](repeating: 0, count: N * N)
var shade = [Double](repeating: 0, count: N * N)
for y in 0..<N {
    for x in 0..<N {
        let i = at(x, y)
        let alpha = px[i + 3]
        if alpha == 0 { continue }
        if alpha < 255 {
            if alpha > 24 {
                let p = predict(x, y)
                let residual = (0..<3).map { abs(p[$0] - Double(px[i + $0]) * 255 / Double(alpha)) }.max()!
                if residual < 40 { weight[y * N + x] = 1 }
            }
            continue
        }
        var nearRim = false
        for d in 1...7 where !nearRim {
            for (dx, dy) in [(d, 0), (-d, 0), (0, d), (0, -d)] {
                let nx = x + dx, ny = y + dy
                if nx < 0 || ny < 0 || nx >= N || ny >= N || px[at(nx, ny) + 3] < 255 { nearRim = true }
            }
        }
        if nearRim {
            weight[y * N + x] = 1
            continue
        }
        let p = predict(x, y)
        let color = [Double(px[i]), Double(px[i + 1]), Double(px[i + 2])]
        let residual = (0..<3).map { abs(p[$0] - color[$0]) }.max()!
        let ratios = (0..<3).map { color[$0] / max(p[$0], 1) }
        if residual < 16 {
            weight[y * N + x] = 1
        } else if residual < 34 {
            weight[y * N + x] = (34 - residual) / 18
        } else if ratios.max()! < 0.98 && ratios.min()! > 0.45 && ratios.max()! - ratios.min()! < 0.09 {
            shade[y * N + x] = ratios.reduce(0, +) / 3
        }
    }
}

var background = [Bool](repeating: false, count: N * N)
var queue: [(Int, Int)] = []
for y in 0..<N {
    for x in 0..<N where (x == minX + 2 || x == maxX - 2 || y == minY + 2 || y == maxY - 2) && weight[y * N + x] > 0.5 {
        background[y * N + x] = true
        queue.append((x, y))
    }
}
var head = 0
while head < queue.count {
    let (x, y) = queue[head]
    head += 1
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
        let nx = x + dx, ny = y + dy
        guard nx >= 0, ny >= 0, nx < N, ny < N, !background[ny * N + nx] else { continue }
        let j = ny * N + nx
        if weight[j] > 0.5 || shade[j] > 0 {
            background[j] = true
            queue.append((nx, ny))
        }
    }
}
var replace = background
for y in 1..<(N - 1) {
    for x in 1..<(N - 1) where !background[y * N + x] && weight[y * N + x] > 0 {
        if background[y * N + x - 1] || background[y * N + x + 1] || background[(y - 1) * N + x] || background[(y + 1) * N + x] {
            replace[y * N + x] = true
        }
    }
}

let israelBlue = CGColor(srgbRed: 0.0, green: 0.22, blue: 0.72, alpha: 1)
let usRed = CGColor(srgbRed: 0.70, green: 0.13, blue: 0.20, alpha: 1)
let usBlue = CGColor(srgbRed: 0.24, green: 0.23, blue: 0.43, alpha: 1)
let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
let flags = makeContext(N)
let half = CGFloat(N) / 2
let stripe = CGFloat(N) / 13
flags.setFillColor(white)
flags.fill(CGRect(x: 0, y: 0, width: N, height: N))
flags.setFillColor(israelBlue)
flags.fill(CGRect(x: 0, y: 120, width: half, height: 105))
flags.fill(CGRect(x: 0, y: CGFloat(N) - 225, width: half, height: 105))
flags.setFillColor(usRed)
for k in stride(from: 0, to: 13, by: 2) {
    flags.fill(CGRect(x: half, y: CGFloat(k) * stripe, width: half, height: stripe))
}
flags.setFillColor(usBlue)
flags.fill(CGRect(x: half, y: CGFloat(N) - stripe * 7, width: half * 0.8, height: stripe * 7))
let fp = flags.data!.bindMemory(to: UInt8.self, capacity: N * N * 4)

let output = makeContext(N)
let op = output.data!.bindMemory(to: UInt8.self, capacity: N * N * 4)
for y in 0..<N {
    for x in 0..<N {
        let i = at(x, y)
        let n = y * N + x
        let alpha = Double(px[i + 3])
        if alpha == 0 { continue }
        guard replace[n] else {
            for c in 0..<4 { op[i + c] = px[i + c] }
            continue
        }
        let newColor = (0..<3).map { Double(fp[i + $0]) }
        let out: [Double]
        if px[i + 3] < 255 {
            out = newColor.map { $0 * alpha / 255 }
        } else if shade[n] > 0 {
            out = newColor.map { $0 * shade[n] }
        } else {
            let p = predict(x, y)
            out = (0..<3).map { Double(px[i + $0]) + weight[n] * (newColor[$0] - p[$0]) }
        }
        for c in 0..<3 { op[i + c] = UInt8(max(0, min(alpha, out[c]))) }
        op[i + 3] = px[i + 3]
    }
}
let master = output.makeImage()!

try? FileManager.default.createDirectory(atPath: arguments[2], withIntermediateDirectories: true)
for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let size = points * scale
    let context = makeContext(size)
    context.interpolationQuality = .high
    context.draw(master, in: CGRect(x: 0, y: 0, width: size, height: size))
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    writePNG(context.makeImage()!, arguments[2] + "/" + name)
}
print("Wrote \(arguments[2])")

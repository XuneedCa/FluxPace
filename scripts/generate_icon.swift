import AppKit
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
let sourceImage: NSImage?
let outputURL: URL

if args.count >= 3 && args[0] == "--from-png" {
    let inputPath = args[1]
    guard let img = NSImage(contentsOfFile: inputPath) else {
        fputs("Failed to load input PNG at \(inputPath)\n", stderr)
        exit(1)
    }
    sourceImage = img
    outputURL = URL(fileURLWithPath: args[2])
} else if args.count >= 1 {
    sourceImage = nil
    outputURL = URL(fileURLWithPath: args[0])
} else {
    fputs("Usage: swift generate_icon.swift [--from-png <input.png>] <output.icns>\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func renderIconPNG(size: Int, source: NSImage?) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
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
    )!

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    ctx.imageInterpolation = .high
    NSGraphicsContext.current = ctx

    if let source {
        source.draw(
            in: NSRect(x: 0, y: 0, width: s, height: s),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
    } else {
        let cg = ctx.cgContext
        let inset = s * 0.06
        let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
        let squircle = CGPath(roundedRect: rect, cornerWidth: s * 0.22, cornerHeight: s * 0.22, transform: nil)
        cg.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.24, alpha: 1.0))
        cg.addPath(squircle)
        cg.fillPath()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func appendBigEndian(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

var bodyData = Data()
var cachedBySize: [Int: Data] = [:]

for (fourCC, px) in specs {
    let png: Data
    if let existing = cachedBySize[px] {
        png = existing
    } else {
        let rendered = renderIconPNG(size: px, source: sourceImage)
        cachedBySize[px] = rendered
        png = rendered
    }

    bodyData.append(contentsOf: fourCC.utf8.prefix(4))
    appendBigEndian(UInt32(8 + png.count), to: &bodyData)
    bodyData.append(png)
}

var icnsData = Data()
icnsData.append(contentsOf: "icns".utf8)
appendBigEndian(UInt32(8 + bodyData.count), to: &icnsData)
icnsData.append(bodyData)

try icnsData.write(to: outputURL, options: .atomic)

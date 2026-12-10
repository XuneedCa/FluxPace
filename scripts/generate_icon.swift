import AppKit
import CoreImage
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
if args.count >= 2 && args[0] == "--menubar-png" {
    let menubarOutURL = URL(fileURLWithPath: args[1])
    try FileManager.default.createDirectory(at: menubarOutURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    let pxSize = 36
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxSize,
        pixelsHigh: pxSize,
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
    let cg = ctx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: pxSize, height: pxSize))
    cg.translateBy(x: 0, y: CGFloat(pxSize))
    cg.scaleBy(x: 2.0, y: -2.0)
    cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))

    let shapes: [CGPath] = [
        CGPath(roundedRect: CGRect(x: 2.0, y: 3.0, width: 9.5, height: 3.2), cornerWidth: 1.6, cornerHeight: 1.6, transform: nil),
        CGPath(ellipseIn: CGRect(x: 12.8, y: 3.0, width: 3.2, height: 3.2), transform: nil),
        CGPath(roundedRect: CGRect(x: 2.0, y: 7.4, width: 9.2, height: 3.2), cornerWidth: 1.6, cornerHeight: 1.6, transform: nil),
        CGPath(roundedRect: CGRect(x: 2.0, y: 11.8, width: 5.2, height: 3.2), cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
    ]
    for path in shapes {
        cg.addPath(path)
        cg.fillPath()
    }

    NSGraphicsContext.restoreGraphicsState()
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fputs("Failed to encode menu bar PNG\n", stderr)
        exit(1)
    }
    try pngData.write(to: menubarOutURL, options: .atomic)
    exit(0)
}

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
    fputs("Usage: swift generate_icon.swift [--from-png <input.png> | --menubar-png <output.png>] <output.icns>\n", stderr)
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

func makeColor(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r / 255.0, g / 255.0, b / 255.0, a])!
}

func makeGradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    let colors = stops.map { $0.1 } as CFArray
    let locs = stops.map { $0.0 }
    return CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: locs)!
}

func drawRadialBlob(in cg: CGContext, center: CGPoint, rx: CGFloat, ry: CGFloat, colors: [(CGFloat, CGColor)]) {
    cg.saveGState()
    cg.translateBy(x: center.x, y: center.y)
    cg.scaleBy(x: 1.0, y: ry / rx)
    let grad = makeGradient(colors)
    cg.drawRadialGradient(
        grad,
        startCenter: .zero,
        startRadius: 0,
        endCenter: .zero,
        endRadius: rx,
        options: [.drawsAfterEndLocation]
    )
    cg.restoreGState()
}

func drawGlassShape(
    in cg: CGContext,
    path: CGPath,
    bounds: CGRect,
    fillStops: [(CGFloat, CGColor)],
    rimStops: [(CGFloat, CGColor)],
    sheenCenter: CGPoint,
    sheenRx: CGFloat,
    sheenRy: CGFloat,
    sheenOpacity: CGFloat,
    scale: CGFloat
) {
    // 1. 悬浮投影（仅用深蓝黑半透明阴影，无任何白底混色）
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 24 * scale, color: makeColor(2, 6, 23, 0.56))
    cg.setFillColor(makeColor(15, 23, 42, 0.32))
    cg.addPath(path)
    cg.fillPath()
    cg.restoreGState()

    // 2. 玻璃半透明本体渐变
    cg.saveGState()
    cg.addPath(path)
    cg.clip()
    let fillGrad = makeGradient(fillStops)
    cg.drawLinearGradient(
        fillGrad,
        start: CGPoint(x: bounds.minX, y: bounds.minY),
        end: CGPoint(x: bounds.maxX, y: bounds.maxY),
        options: []
    )

    // 3. 顶部曲面镜面高光
    drawRadialBlob(
        in: cg,
        center: sheenCenter,
        rx: sheenRx,
        ry: sheenRy,
        colors: [
            (0.0, makeColor(255, 255, 255, 0.52 * sheenOpacity)),
            (1.0, makeColor(255, 255, 255, 0.0))
        ]
    )
    cg.restoreGState()

    // 4. 菲涅尔高光描边
    cg.saveGState()
    let strokeWidth = max(1.0, 3.0 * scale)
    let strokedPath = path.copy(strokingWithWidth: strokeWidth, lineCap: .round, lineJoin: .round, miterLimit: 4)
    cg.addPath(strokedPath)
    cg.clip()
    let rimGrad = makeGradient(rimStops)
    cg.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: bounds.minX, y: bounds.minY),
        end: CGPoint(x: bounds.maxX, y: bounds.maxY),
        options: []
    )
    cg.restoreGState()
}

func renderLiquidGlassMaster1024() -> CGImage {
    let size = 1024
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

    let cg = ctx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))
    // 翻转成左上角为原点，与 SVG 坐标 1:1 对齐
    cg.translateBy(x: 0, y: s)
    cg.scaleBy(x: 1.0, y: -1.0)

    let squircleRect = CGRect(x: 64, y: 64, width: 896, height: 896)
    let squircle = CGPath(roundedRect: squircleRect, cornerWidth: 200, cornerHeight: 200, transform: nil)

    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    // 1. 深空夜幕底色
    let bgGrad = makeGradient([
        (0.0, makeColor(11, 19, 43)),
        (0.52, makeColor(16, 27, 59)),
        (1.0, makeColor(7, 11, 25))
    ])
    cg.drawLinearGradient(bgGrad, start: CGPoint(x: 120, y: 80), end: CGPoint(x: 900, y: 960), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // 2. 玻璃背后的液态极光流（径向柔化光晕）
    drawRadialBlob(
        in: cg,
        center: CGPoint(x: 470, y: 310),
        rx: 340,
        ry: 230,
        colors: [
            (0.0, makeColor(52, 245, 216, 0.85)),
            (0.45, makeColor(14, 165, 233, 0.45)),
            (1.0, makeColor(14, 165, 233, 0.0))
        ]
    )
    drawRadialBlob(
        in: cg,
        center: CGPoint(x: 380, y: 610),
        rx: 320,
        ry: 270,
        colors: [
            (0.0, makeColor(129, 140, 248, 0.82)),
            (0.45, makeColor(79, 70, 229, 0.44)),
            (1.0, makeColor(79, 70, 229, 0.0))
        ]
    )
    drawRadialBlob(
        in: cg,
        center: CGPoint(x: 720, y: 310),
        rx: 200,
        ry: 200,
        colors: [
            (0.0, makeColor(103, 232, 249, 0.82)),
            (0.55, makeColor(6, 182, 212, 0.30)),
            (1.0, makeColor(6, 182, 212, 0.0))
        ]
    )

    // 3. 流动 F 玻璃时间块
    let rimBright: [(CGFloat, CGColor)] = [
        (0.0, makeColor(255, 255, 255, 0.92)),
        (0.35, makeColor(255, 255, 255, 0.25)),
        (0.70, makeColor(103, 232, 249, 0.16)),
        (1.0, makeColor(165, 243, 252, 0.62))
    ]
    let rimSoft: [(CGFloat, CGColor)] = [
        (0.0, makeColor(255, 255, 255, 0.78)),
        (0.40, makeColor(255, 255, 255, 0.16)),
        (0.75, makeColor(129, 140, 248, 0.14)),
        (1.0, makeColor(199, 210, 254, 0.48))
    ]

    // 第 1 块：当前专注任务块
    let topRect = CGRect(x: 236, y: 234, width: 408, height: 144)
    let topPath = CGPath(roundedRect: topRect, cornerWidth: 72, cornerHeight: 72, transform: nil)
    drawGlassShape(
        in: cg,
        path: topPath,
        bounds: topRect,
        fillStops: [
            (0.0, makeColor(255, 255, 255, 0.44)),
            (0.45, makeColor(224, 247, 250, 0.22)),
            (1.0, makeColor(125, 211, 252, 0.14))
        ],
        rimStops: rimBright,
        sheenCenter: CGPoint(x: 440, y: 242),
        sheenRx: 185,
        sheenRy: 44,
        sheenOpacity: 1.0,
        scale: 1.0
    )

    // 流动呼吸圆珠
    let orbRect = CGRect(x: 664, y: 244, width: 124, height: 124)
    let orbPath = CGPath(ellipseIn: orbRect, transform: nil)
    drawGlassShape(
        in: cg,
        path: orbPath,
        bounds: orbRect,
        fillStops: [
            (0.0, makeColor(255, 255, 255, 0.56)),
            (0.48, makeColor(165, 243, 252, 0.28)),
            (1.0, makeColor(34, 211, 238, 0.18))
        ],
        rimStops: rimBright,
        sheenCenter: CGPoint(x: 716, y: 264),
        sheenRx: 42,
        sheenRy: 24,
        sheenOpacity: 1.0,
        scale: 1.0
    )
    // 圆珠中心微光点
    drawRadialBlob(
        in: cg,
        center: CGPoint(x: 726, y: 306),
        rx: 28,
        ry: 28,
        colors: [
            (0.0, makeColor(255, 255, 255, 0.85)),
            (1.0, makeColor(255, 255, 255, 0.0))
        ]
    )
    cg.setFillColor(makeColor(255, 255, 255, 0.92))
    cg.addPath(CGPath(ellipseIn: CGRect(x: 718, y: 298, width: 16, height: 16), transform: nil))
    cg.fillPath()

    // 第 2 块：自动排期块
    let midRect = CGRect(x: 236, y: 430, width: 396, height: 144)
    let midPath = CGPath(roundedRect: midRect, cornerWidth: 72, cornerHeight: 72, transform: nil)
    drawGlassShape(
        in: cg,
        path: midPath,
        bounds: midRect,
        fillStops: [
            (0.0, makeColor(255, 255, 255, 0.34)),
            (0.50, makeColor(224, 231, 255, 0.16)),
            (1.0, makeColor(129, 140, 248, 0.12))
        ],
        rimStops: rimSoft,
        sheenCenter: CGPoint(x: 434, y: 438),
        sheenRx: 176,
        sheenRy: 40,
        sheenOpacity: 0.82,
        scale: 1.0
    )

    // 第 3 块：底部轻量块
    let botRect = CGRect(x: 236, y: 626, width: 172, height: 144)
    let botPath = CGPath(roundedRect: botRect, cornerWidth: 72, cornerHeight: 72, transform: nil)
    drawGlassShape(
        in: cg,
        path: botPath,
        bounds: botRect,
        fillStops: [
            (0.0, makeColor(255, 255, 255, 0.30)),
            (0.55, makeColor(199, 210, 254, 0.14)),
            (1.0, makeColor(99, 102, 241, 0.10))
        ],
        rimStops: rimSoft,
        sheenCenter: CGPoint(x: 322, y: 634),
        sheenRx: 72,
        sheenRy: 34,
        sheenOpacity: 0.75,
        scale: 1.0
    )

    // 4. 外框玻璃边缘高光
    cg.saveGState()
    let outerRimPath = CGPath(roundedRect: CGRect(x: 65.5, y: 65.5, width: 893, height: 893), cornerWidth: 198.5, cornerHeight: 198.5, transform: nil)
    cg.addPath(outerRimPath.copy(strokingWithWidth: 3.0, lineCap: .round, lineJoin: .round, miterLimit: 4))
    cg.clip()
    let outerRimGrad = makeGradient([
        (0.0, makeColor(255, 255, 255, 0.38)),
        (0.30, makeColor(255, 255, 255, 0.06)),
        (0.75, makeColor(56, 189, 248, 0.08)),
        (1.0, makeColor(129, 140, 248, 0.28))
    ])
    cg.drawLinearGradient(outerRimGrad, start: CGPoint(x: 64, y: 64), end: CGPoint(x: 960, y: 960), options: [])
    cg.restoreGState()

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage!
}

let masterIconImage: CGImage? = sourceImage == nil ? renderLiquidGlassMaster1024() : nil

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

    let cg = ctx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    if let source {
        let scale = s / 1024.0
        let clipRect = CGRect(x: 64.0 * scale, y: 64.0 * scale, width: 896.0 * scale, height: 896.0 * scale)
        let squircle = CGPath(roundedRect: clipRect, cornerWidth: 200.0 * scale, cornerHeight: 200.0 * scale, transform: nil)
        cg.saveGState()
        cg.addPath(squircle)
        cg.clip()
        source.draw(
            in: NSRect(x: 0, y: 0, width: s, height: s),
            from: .zero,
            operation: .sourceOver,
            fraction: 1.0
        )
        cg.restoreGState()
    } else if let masterIconImage {
        cg.interpolationQuality = .high
        cg.draw(masterIconImage, in: CGRect(x: 0, y: 0, width: s, height: s))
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

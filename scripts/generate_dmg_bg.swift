import AppKit
import Foundation

let args = Array(CommandLine.arguments.dropFirst())
guard args.count >= 1 else {
    fputs("Usage: swift generate_dmg_bg.swift <output.png> [title]\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: args[0])
let titleText = args.count >= 2 ? args[1] : "FluxPace"
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

// Finder background picture 按 1:1 像素铺窗口，使用精确的 680x440 (72 DPI) 确保槽位与图标坐标完全对齐
let logicalW: CGFloat = 680
let logicalH: CGFloat = 440
let pxW = Int(logicalW)
let pxH = Int(logicalH)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: pxW,
    pixelsHigh: pxH,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
rep.size = NSSize(width: logicalW, height: logicalH)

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

func drawGlassSlot(in cg: CGContext, center: CGPoint, size: CGFloat, radius: CGFloat, dashed: Bool) {
    let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 柔和托盘投影
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: makeColor(15, 23, 42, 0.08))
    cg.setFillColor(makeColor(255, 255, 255, 0.52))
    cg.addPath(path)
    cg.fillPath()
    cg.restoreGState()

    // 冰透玻璃半透明填充
    cg.saveGState()
    cg.addPath(path)
    cg.clip()
    let fillGrad = makeGradient([
        (0.0, makeColor(255, 255, 255, dashed ? 0.56 : 0.78)),
        (0.60, makeColor(248, 250, 252, dashed ? 0.36 : 0.54)),
        (1.0, makeColor(226, 232, 240, dashed ? 0.28 : 0.42))
    ])
    cg.drawLinearGradient(fillGrad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
    cg.restoreGState()

    // 边框：左槽用亮白+微青高光描边，右槽用浅靛虚线提示“拖入”
    cg.saveGState()
    if dashed {
        cg.setLineDash(phase: 0, lengths: [6, 5])
        cg.setStrokeColor(makeColor(99, 102, 241, 0.34))
        cg.setLineWidth(1.5)
        cg.addPath(path)
        cg.strokePath()
    } else {
        let stroked = path.copy(strokingWithWidth: 1.5, lineCap: .round, lineJoin: .round, miterLimit: 4)
        cg.addPath(stroked)
        cg.clip()
        let rimGrad = makeGradient([
            (0.0, makeColor(255, 255, 255, 0.95)),
            (0.5, makeColor(203, 213, 225, 0.45)),
            (1.0, makeColor(56, 189, 248, 0.35))
        ])
        cg.drawLinearGradient(rimGrad, start: CGPoint(x: rect.minX, y: rect.minY), end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])
    }
    cg.restoreGState()
}

NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
ctx.imageInterpolation = .high
NSGraphicsContext.current = ctx

let cg = ctx.cgContext
cg.translateBy(x: 0, y: logicalH)
cg.scaleBy(x: 1.0, y: -1.0)

// 1. 浅色冰透 Liquid Glass 基底（保证 Finder 黑色图标标签清晰可读，同时衬托深色 App 图标）
let bgGrad = makeGradient([
    (0.0, makeColor(244, 247, 252)),
    (0.55, makeColor(235, 242, 250)),
    (1.0, makeColor(227, 235, 247))
])
cg.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: logicalW, y: logicalH), options: [])

// 2. 柔和极光氛围光晕（低饱和青碧 + 靛蓝）
drawRadialBlob(
    in: cg,
    center: CGPoint(x: 180, y: 215),
    rx: 200,
    ry: 155,
    colors: [
        (0.0, makeColor(45, 212, 191, 0.16)),
        (0.55, makeColor(56, 189, 248, 0.08)),
        (1.0, makeColor(56, 189, 248, 0.0))
    ]
)
drawRadialBlob(
    in: cg,
    center: CGPoint(x: 500, y: 235),
    rx: 210,
    ry: 165,
    colors: [
        (0.0, makeColor(129, 140, 248, 0.15)),
        (0.55, makeColor(99, 102, 241, 0.07)),
        (1.0, makeColor(99, 102, 241, 0.0))
    ]
)

// 3. 左右玻璃拖放槽位（与 Finder 图标中心 180,220 与 500,220 对齐）
let leftCenter = CGPoint(x: 180, y: 220)
let rightCenter = CGPoint(x: 500, y: 220)
drawGlassSlot(in: cg, center: leftCenter, size: 164, radius: 36, dashed: false)
drawGlassSlot(in: cg, center: rightCenter, size: 164, radius: 36, dashed: true)

// 4. 中间流动箭头引导 (x: 294 .. 386, y: 220)
let arrowY: CGFloat = 220
let dots: [(CGFloat, CGFloat, CGFloat)] = [
    (298, 2.8, 0.25),
    (314, 3.2, 0.45),
    (332, 3.6, 0.70)
]
for (x, r, alpha) in dots {
    cg.setFillColor(makeColor(14, 165, 233, alpha))
    cg.addPath(CGPath(ellipseIn: CGRect(x: x - r, y: arrowY - r, width: r * 2, height: r * 2), transform: nil))
    cg.fillPath()
}

cg.saveGState()
cg.setStrokeColor(makeColor(51, 65, 85, 0.75))
cg.setLineWidth(2.4)
cg.setLineCap(.round)
cg.setLineJoin(.round)
cg.move(to: CGPoint(x: 348, y: arrowY))
cg.addLine(to: CGPoint(x: 378, y: arrowY))
cg.move(to: CGPoint(x: 368, y: arrowY - 9))
cg.addLine(to: CGPoint(x: 379, y: arrowY))
cg.addLine(to: CGPoint(x: 368, y: arrowY + 9))
cg.strokePath()
cg.restoreGState()

// 5. 顶部标题与安装引导文案
cg.saveGState()
cg.translateBy(x: 0, y: logicalH)
cg.scaleBy(x: 1.0, y: -1.0)

let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center

let titleAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
    .foregroundColor: NSColor(red: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 0.92),
    .paragraphStyle: paragraph
]
let subtitleAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12.5, weight: .regular),
    .foregroundColor: NSColor(red: 71 / 255, green: 85 / 255, blue: 105 / 255, alpha: 0.88),
    .paragraphStyle: paragraph
]

(titleText as NSString).draw(in: CGRect(x: 40, y: logicalH - 64, width: logicalW - 80, height: 28), withAttributes: titleAttr)
("拖移至「应用程序」完成安装 · Drag to Applications" as NSString).draw(
    in: CGRect(x: 40, y: logicalH - 88, width: logicalW - 80, height: 22),
    withAttributes: subtitleAttr
)
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode DMG background PNG\n", stderr)
    exit(1)
}
try pngData.write(to: outputURL, options: .atomic)

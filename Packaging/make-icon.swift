// 앱 아이콘을 그려서 AppIcon.icns를 만든다.
// 사용법: swift Packaging/make-icon.swift Packaging/AppIcon.icns
import AppKit

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// 1024 × 1024 좌표로 그린다. 원점은 왼쪽 아래다.
func draw(_ context: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                      cornerWidth: 186, cornerHeight: 186, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24,
                      color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3))
    context.addPath(tile)
    context.setFillColor(color(0x1B2A6B))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0x3E7BFA), color(0x1B2A6B)] as CFArray,
                                locations: [0, 1])!
    context.drawLinearGradient(background, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 724, y: 100),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    // 모니터
    context.setFillColor(color(0xFFFFFF))
    context.addPath(CGPath(roundedRect: CGRect(x: 222, y: 348, width: 580, height: 404),
                           cornerWidth: 56, cornerHeight: 56, transform: nil))
    context.fillPath()
    context.fill(CGRect(x: 462, y: 268, width: 100, height: 84))
    context.addPath(CGPath(roundedRect: CGRect(x: 372, y: 236, width: 280, height: 48),
                           cornerWidth: 24, cornerHeight: 24, transform: nil))
    context.fillPath()

    // 화면
    context.setFillColor(color(0x14205A))
    context.addPath(CGPath(roundedRect: CGRect(x: 262, y: 388, width: 500, height: 324),
                           cornerWidth: 26, cornerHeight: 26, transform: nil))
    context.fillPath()

    // ⌘: 가운데 정사각형의 네 변을 늘이고 모서리마다 고리를 단다.
    let center = CGPoint(x: 512, y: 550), half: CGFloat = 42, radius: CGFloat = 36
    context.setStrokeColor(color(0xFFFFFF))
    context.setLineWidth(26)
    for sign in [-1.0, 1.0] as [CGFloat] {
        context.move(to: CGPoint(x: center.x + sign * half, y: center.y - half - radius))
        context.addLine(to: CGPoint(x: center.x + sign * half, y: center.y + half + radius))
        context.move(to: CGPoint(x: center.x - half - radius, y: center.y + sign * half))
        context.addLine(to: CGPoint(x: center.x + half + radius, y: center.y + sign * half))
    }
    context.strokePath()
    for x in [-1.0, 1.0] as [CGFloat] {
        for y in [-1.0, 1.0] as [CGFloat] {
            let loop = CGPoint(x: center.x + x * (half + radius), y: center.y + y * (half + radius))
            context.strokeEllipse(in: CGRect(x: loop.x - radius, y: loop.y - radius,
                                             width: radius * 2, height: radius * 2))
        }
    }
}

func png(_ pixels: Int) -> Data {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(context)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let iconutil = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                               arguments: ["-c", "icns", iconset.path, "-o", output.path])
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)

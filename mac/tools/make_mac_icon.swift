// 맥 앱 아이콘: store/icon/full.png(정사각, 꽉 찬 iOS 아이콘)을 macOS 규격(824px 둥근 사각형 + 그림자, 1024 캔버스)으로 바꿔
// Assets.xcassets/AppIcon.appiconset 의 모든 크기를 만든다.  사용: swift tools/make_mac_icon.swift <full.png> <appiconset 폴더>
import AppKit
let src = NSImage(contentsOfFile: CommandLine.arguments[1])!
let out = URL(fileURLWithPath: CommandLine.arguments[2])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let s = CGFloat(px) / 1024
    let rect = NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
    let path = NSBezierPath(roundedRect: rect, xRadius: 185 * s, yRadius: 185 * s)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowBlurRadius = 28 * s; sh.shadowOffset = NSSize(width: 0, height: -12 * s); sh.shadowColor = NSColor(white: 0, alpha: 0.3); sh.set()
    NSColor.white.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    path.addClip()
    src.draw(in: rect)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
var images: [String] = []
for (pt, scale) in [(16,1),(16,2),(32,1),(32,2),(128,1),(128,2),(256,1),(256,2),(512,1),(512,2)] {
    let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
    try! render(pt * scale).write(to: out.appendingPathComponent(name))
    images.append("{\"idiom\":\"mac\",\"size\":\"\(pt)x\(pt)\",\"scale\":\"\(scale)x\",\"filename\":\"\(name)\"}")
}
try! "{\"images\":[\(images.joined(separator: ","))],\"info\":{\"version\":1,\"author\":\"xcode\"}}".write(to: out.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)

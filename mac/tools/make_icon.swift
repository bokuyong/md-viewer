// 앱 아이콘 생성: swift tools/make_icon.swift <출력.iconset>  →  iconutil -c icns
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let rect = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let path = NSBezierPath(roundedRect: rect, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.42, blue: 0.95, alpha: 1),
               ending: NSColor(calibratedRed: 0.05, green: 0.22, blue: 0.62, alpha: 1))!.draw(in: path, angle: -90)
    // 종이
    let paper = NSRect(x: s * 0.27, y: s * 0.2, width: s * 0.46, height: s * 0.6)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: paper, xRadius: s * 0.04, yRadius: s * 0.04).fill()
    let p = NSMutableParagraphStyle(); p.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: s * 0.2, weight: .heavy),
        .foregroundColor: NSColor(calibratedRed: 0.08, green: 0.28, blue: 0.75, alpha: 1), .paragraphStyle: p]
    ("MD" as NSString).draw(in: NSRect(x: paper.minX, y: paper.midY - s * 0.06, width: paper.width, height: s * 0.26), withAttributes: attrs)
    // 표 줄
    NSColor(calibratedWhite: 0.78, alpha: 1).setFill()
    for i in 0..<3 {
        NSBezierPath(roundedRect: NSRect(x: paper.minX + s * 0.06, y: paper.minY + s * (0.07 + Double(i) * 0.07), width: paper.width - s * 0.12, height: s * 0.03), xRadius: s * 0.01, yRadius: s * 0.01).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for (name, px) in [("16x16",16),("16x16@2x",32),("32x32",32),("32x32@2x",64),("128x128",128),("128x128@2x",256),("256x256",256),("256x256@2x",512),("512x512",512),("512x512@2x",1024)] {
    try! render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}

// 앱 아이콘 생성기: swift make_icon.swift <출력폴더>
// full.png(1024, 배경+전경), fg.png / bg.png(안드로이드 적응형 아이콘용 1024 레이어)를 만든다.
import AppKit
import CoreGraphics

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let S: CGFloat = 1024

func makeContext() -> CGContext {
    CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

func save(_ ctx: CGContext, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}

func drawBackground(_ c: CGContext) {
    let colors = [CGColor(srgbRed: 0.20, green: 0.38, blue: 1.00, alpha: 1),
                  CGColor(srgbRed: 0.42, green: 0.22, blue: 0.93, alpha: 1)] as CFArray
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: S), end: CGPoint(x: S, y: 0), options: [])
}

// 문서(접힌 모서리) + "MD" + 표 격자. scale은 전경 크기(안드로이드 안전 영역용으로 줄일 때 사용)
func drawForeground(_ c: CGContext, scale: CGFloat) {
    c.saveGState()
    c.translateBy(x: S / 2, y: S / 2); c.scaleBy(x: scale, y: scale); c.translateBy(x: -S / 2, y: -S / 2)
    let w: CGFloat = 560, h: CGFloat = 700, fold: CGFloat = 150
    let x0 = (S - w) / 2, y0 = (S - h) / 2
    let page = CGMutablePath()
    page.move(to: CGPoint(x: x0, y: y0 + 40))
    page.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + 40, y: y0), radius: 40)
    page.addArc(tangent1End: CGPoint(x: x0 + w, y: y0), tangent2End: CGPoint(x: x0 + w, y: y0 + 40), radius: 40)
    page.addLine(to: CGPoint(x: x0 + w, y: y0 + h - fold))
    page.addLine(to: CGPoint(x: x0 + w - fold, y: y0 + h))
    page.addArc(tangent1End: CGPoint(x: x0, y: y0 + h), tangent2End: CGPoint(x: x0, y: y0 + h - 40), radius: 40)
    page.closeSubpath()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 40, color: CGColor(gray: 0, alpha: 0.28))
    c.addPath(page); c.setFillColor(.white); c.fillPath()
    c.setShadow(offset: .zero, blur: 0, color: nil)
    // 접힌 모서리
    let f = CGMutablePath()
    f.move(to: CGPoint(x: x0 + w, y: y0 + h - fold))
    f.addLine(to: CGPoint(x: x0 + w - fold + 24, y: y0 + h - fold))
    f.addArc(tangent1End: CGPoint(x: x0 + w - fold, y: y0 + h - fold), tangent2End: CGPoint(x: x0 + w - fold, y: y0 + h - fold + 24), radius: 24)
    f.addLine(to: CGPoint(x: x0 + w - fold, y: y0 + h))
    f.closeSubpath()
    c.addPath(f); c.setFillColor(CGColor(srgbRed: 0.80, green: 0.84, blue: 1.0, alpha: 1)); c.fillPath()

    let ink = CGColor(srgbRed: 0.25, green: 0.27, blue: 0.85, alpha: 1)
    // "MD" 텍스트
    let font = NSFont.systemFont(ofSize: 250, weight: .black)
    let attr = NSAttributedString(string: "MD", attributes: [.font: font, .foregroundColor: NSColor(cgColor: ink)!, .kern: -6])
    let line = CTLineCreateWithAttributedString(attr)
    let b = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
    c.textPosition = CGPoint(x: S / 2 - b.width / 2 - b.minX, y: y0 + h - 330)
    CTLineDraw(line, c)
    // 표 격자(3열 x 3행), 첫 행은 헤더처럼 진하게
    let tx = x0 + 70, tw = w - 140, ty = y0 + 70, rowH: CGFloat = 62
    for r in 0..<3 {
        let ry = ty + CGFloat(2 - r) * rowH
        c.setFillColor(r == 0 ? ink : CGColor(srgbRed: 0.25, green: 0.27, blue: 0.85, alpha: r == 1 ? 0.22 : 0.12))
        for col in 0..<3 {
            let cw = (tw - 2 * 14) / 3
            let rect = CGRect(x: tx + CGFloat(col) * (cw + 14), y: ry, width: cw, height: rowH - 14)
            c.addPath(CGPath(roundedRect: rect, cornerWidth: 10, cornerHeight: 10, transform: nil)); c.fillPath()
        }
    }
    c.restoreGState()
}

let full = makeContext(); drawBackground(full); drawForeground(full, scale: 1.0); save(full, "full.png")
let bg = makeContext(); drawBackground(bg); save(bg, "bg.png")
// 안드로이드 적응형: 108dp 중 안전 영역 66dp → 전경을 약 0.62배
let fg = makeContext(); drawForeground(fg, scale: 0.62); save(fg, "fg.png")
print("icons -> \(out)")

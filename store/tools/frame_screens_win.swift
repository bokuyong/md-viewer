// Windows(가로) 홍보 스크린샷: 위에 큰 문구, 아래에 앱 창(데스크톱 배경은 잘라 내고 창만, 그림자).
// 사용: swift frame_screens_win.swift <캡션.tsv> <출력폴더>
//   캡션.tsv 한 줄 = 원본경로 \t 큰 문구 \t 작은 문구 \t 출력폭 \t 출력높이 \t 자를영역(x,y,w,h; 원본 픽셀, 위 기준)
import AppKit

let args = CommandLine.arguments
let tsv = try! String(contentsOfFile: args[1], encoding: .utf8)
let outDir = args[2]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func drawText(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: CGRect) {
    let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byWordWrapping
    let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: p]
    NSAttributedString(string: s, attributes: a).draw(with: rect, options: [.usesLineFragmentOrigin], context: nil)
}

for line in tsv.split(separator: "\n") where !line.hasPrefix("#") {
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count >= 6, let srcImg = NSImage(contentsOfFile: f[0]),
          let srcCG = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
    let c = f[5].split(separator: ",").map { CGFloat(Double($0)!) }
    guard let crop = srcCG.cropping(to: CGRect(x: c[0], y: c[1], width: c[2], height: c[3])) else { continue }
    let W = CGFloat(Double(f[3])!), H = CGFloat(Double(f[4])!)
    let cg = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
    let g = NSGradient(colors: [NSColor(srgbRed: 0.20, green: 0.38, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.42, green: 0.22, blue: 0.93, alpha: 1)])!
    g.draw(in: CGRect(x: 0, y: 0, width: W, height: H), angle: -30)
    let headSize = H * 0.062, subSize = headSize * 0.5
    let top = H * 0.045
    drawText(f[1], size: headSize, weight: .heavy, color: .white, in: CGRect(x: W * 0.05, y: H - top - headSize * 1.3, width: W * 0.9, height: headSize * 1.3))
    if !f[2].isEmpty {
        drawText(f[2], size: subSize, weight: .semibold, color: NSColor(white: 1, alpha: 0.9),
                 in: CGRect(x: W * 0.05, y: H - top - headSize * 1.3 - subSize * 1.7, width: W * 0.9, height: subSize * 1.5))
    }
    // 창: 문구 아래 남은 높이에 맞춤, 아래쪽은 살짝 잘려도 됨
    let areaTop = top + headSize * 1.3 + subSize * 2.2
    let shotW = W * 0.84
    let shotH = shotW * CGFloat(crop.height) / CGFloat(crop.width)
    let rect = CGRect(x: (W - shotW) / 2, y: H - areaTop - shotH, width: shotW, height: shotH)
    let path = NSBezierPath(roundedRect: rect, xRadius: W * 0.006, yRadius: W * 0.006)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowBlurRadius = W * 0.025; sh.shadowOffset = NSSize(width: 0, height: -W * 0.006); sh.shadowColor = NSColor(white: 0, alpha: 0.4); sh.set()
    NSColor.white.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState(); path.addClip(); cg.draw(crop, in: rect); NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
    let name = (f[0] as NSString).lastPathComponent
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print("ok", name)
}

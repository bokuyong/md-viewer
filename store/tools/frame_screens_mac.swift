// 맥 앱스토어(가로 16:10)용 홍보 스크린샷: frame_screens.swift 사본. 위쪽 문구, 아래 앱 창(남은 높이에 맞춰 축소, 작은 모서리).
// 사용: swift frame_screens.swift <캡션.tsv> <출력폴더>
//   캡션.tsv 한 줄 = 원본경로 \t 큰 문구 \t 작은 문구 \t 출력폭 \t 출력높이
import AppKit

let args = CommandLine.arguments
let tsv = try! String(contentsOfFile: args[1], encoding: .utf8)
let outDir = args[2]
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

func drawText(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: CGRect) {
    let p = NSMutableParagraphStyle(); p.alignment = .center; p.lineBreakMode = .byWordWrapping; p.lineSpacing = size * 0.12
    let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: p]
    NSAttributedString(string: s, attributes: a).draw(with: rect, options: [.usesLineFragmentOrigin], context: nil)
}

for line in tsv.split(separator: "\n") where !line.hasPrefix("#") {
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count >= 5, let src = NSImage(contentsOfFile: f[0]) else { continue }
    let W = CGFloat(Double(f[3])!), H = CGFloat(Double(f[4])!)
    // 알파 없는 RGB 버퍼(App Store는 투명 정보가 있는 스크린샷을 거부)
    let cg = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
    // 배경: 아이콘과 같은 파랑→보라
    let g = NSGradient(colors: [NSColor(srgbRed: 0.20, green: 0.38, blue: 1.0, alpha: 1), NSColor(srgbRed: 0.42, green: 0.22, blue: 0.93, alpha: 1)])!
    g.draw(in: CGRect(x: 0, y: 0, width: W, height: H), angle: -60)
    // 문구
    let headSize = H * 0.056, subSize = headSize * 0.5
    let top = H * 0.055
    // 큰 문구 실제 높이를 재서 작은 문구를 바로 아래에 붙인다
    let headFont = NSFont.systemFont(ofSize: headSize, weight: .heavy)
    let headH = ceil((f[1] as NSString).boundingRect(with: NSSize(width: W * 0.88, height: H), options: [.usesLineFragmentOrigin],
                                                    attributes: [.font: headFont]).height * 1.15)
    drawText(f[1], size: headSize, weight: .heavy, color: .white, in: CGRect(x: W * 0.06, y: H - top - headH, width: W * 0.88, height: headH))
    if !f[2].isEmpty {
        drawText(f[2], size: subSize, weight: .semibold, color: NSColor(white: 1, alpha: 0.9),
                 in: CGRect(x: W * 0.08, y: H - top - headH - subSize * 1.9, width: W * 0.84, height: subSize * 1.6))
    }
    // 앱 창: 문구 아래 남은 영역(아래 여백 4%)에 비율 유지로 통째로 맞춘다(하단 알림까지 보이게)
    let shotTop = H * 0.235
    let shotH = H * (1 - 0.235 - 0.04), aspect = src.size.width / src.size.height
    let shotW = min(W * 0.86, shotH * aspect)
    let rect = CGRect(x: (W - shotW) / 2, y: H - shotTop - shotW / aspect, width: shotW, height: shotW / aspect)
    let radius = shotW * 0.012
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowBlurRadius = W * 0.04; sh.shadowOffset = NSSize(width: 0, height: -W * 0.012); sh.shadowColor = NSColor(white: 0, alpha: 0.35); sh.set()
    NSColor.white.setFill(); path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState(); path.addClip(); src.draw(in: rect); NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
    let name = (f[0] as NSString).lastPathComponent.replacingOccurrences(of: ".png", with: ".jpg")
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.92])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    print("ok", name)
}

// 창 캡처 PNG(모서리 투명)를 알파 없는 RGB PNG로 평탄화: swift tools/flatten.swift in.png out.png
import AppKit
let img = NSImage(contentsOfFile: CommandLine.arguments[1])!
let rep0 = img.representations.first!
let W = rep0.pixelsWide, H = rep0.pixelsHigh
let cg = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
cg.setFillColor(NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1).cgColor)
cg.fill(CGRect(x: 0, y: 0, width: W, height: H))
cg.draw(img.cgImage(forProposedRect: nil, context: nil, hints: nil)!, in: CGRect(x: 0, y: 0, width: W, height: H))
try! NSBitmapImageRep(cgImage: cg.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))

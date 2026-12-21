import Foundation
import CMdview

/// mdview C 코어(cmark-gfm) 스위프트 래퍼. 스레드 안전(파서 인스턴스를 호출마다 새로 만든다).
public enum Mdview {
    private static let registerOnce: Void = {
        // mdview_render 내부의 확장 등록은 static 플래그라 동시 첫 호출 시 경합할 수 있으므로
        // 빈 문서로 한 번 먼저 호출해 등록을 끝내 둔다.
        var n = 0
        if let p = mdview_render("", 0, &n) { mdview_free(p) }
    }()

    /// 앱 시작 시 백그라운드에서 한 번 호출하면 첫 문서 열기 때 확장 등록 비용이 사라진다.
    public static func warmUp() { _ = registerOnce }

    /// UTF-8 마크다운 바이트를 HTML 조각으로 변환한다. 실패 시 nil.
    public static func renderHTML(_ data: Data) -> Data? {
        _ = registerOnce
        return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            var outLen = 0
            let base = raw.baseAddress?.assumingMemoryBound(to: CChar.self)
            let ptr: UnsafeMutablePointer<CChar>?
            if let base {
                ptr = mdview_render(base, raw.count, &outLen)
            } else {
                ptr = mdview_render("", 0, &outLen)
            }
            guard let ptr else { return nil }
            // 복사 없이 넘기고 Data가 해제 시 mdview_free를 부르게 한다.
            return Data(bytesNoCopy: ptr, count: outLen, deallocator: .custom { p, _ in
                mdview_free(p.assumingMemoryBound(to: CChar.self))
            })
        }
    }
}

/// core/web 의 template.html / viewer.css / viewer.js 로 뷰어 페이지를 조립한다.
/// 템플릿은 앱 시작 시 한 번 읽어 조각으로 나눠 둔다.
public final class PageAssembler: @unchecked Sendable {
    private enum Piece { case literal(Data), nonce, content }
    private let pieces: [Piece]
    private let fixedSize: Int

    public init(template: String, css: String, js: String) {
        // CSS/JS는 고정이므로 미리 끼워 넣고, NONCE/CONTENT 자리만 남긴다.
        // 한 번에 토큰 단위로 분해하므로 CSS/JS/본문 안에 "{{...}}" 문자열이 있어도 재치환되지 않는다.
        var out: [Piece] = []
        var literal = ""
        var rest = Substring(template)
        let tokens = ["{{NONCE}}", "{{CSS}}", "{{CONTENT}}", "{{JS}}"]
        while !rest.isEmpty {
            var earliest: (Range<Substring.Index>, String)?
            for t in tokens {
                if let r = rest.range(of: t), earliest == nil || r.lowerBound < earliest!.0.lowerBound {
                    earliest = (r, t)
                }
            }
            guard let (r, t) = earliest else { literal += rest; break }
            literal += rest[rest.startIndex..<r.lowerBound]
            switch t {
            case "{{CSS}}": literal += css
            case "{{JS}}": literal += js
            case "{{NONCE}}":
                out.append(.literal(Data(literal.utf8))); literal = ""; out.append(.nonce)
            default:
                out.append(.literal(Data(literal.utf8))); literal = ""; out.append(.content)
            }
            rest = rest[r.upperBound...]
        }
        if !literal.isEmpty { out.append(.literal(Data(literal.utf8))) }
        pieces = out
        fixedSize = out.reduce(0) { if case .literal(let d) = $1 { return $0 + d.count }; return $0 }
    }

    public static func makeNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 18)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    /// 완성된 HTML(UTF-8) 바이트.
    public func assemble(contentHTML: Data, nonce: String = PageAssembler.makeNonce()) -> Data {
        let n = Data(nonce.utf8)
        var out = Data(capacity: fixedSize + contentHTML.count + n.count * 2)
        for p in pieces {
            switch p {
            case .literal(let d): out.append(d)
            case .nonce: out.append(n)
            case .content: out.append(contentHTML)
            }
        }
        return out
    }
}

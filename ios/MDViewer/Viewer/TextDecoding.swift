import Foundation

/// cmark는 UTF-8만 받으므로 UTF-16(BOM)·CP949(EUC-KR) 문서를 UTF-8로 바꾼다.
/// UTF-8 판정은 전체 바이트를 한 번 훑는 스트리밍 검사(추가 복사 없음)로 한다.
/// (mac/ 앱도 이 파일을 참조한다: `TextDecoding.normalizeToUTF8(_:)` 시그니처 유지)
enum TextDecoding {
    static func normalizeToUTF8(_ data: Data) -> Data {
        if data.count >= 2 {
            let b0 = data[data.startIndex], b1 = data[data.startIndex + 1]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                if let s = String(data: data, encoding: .utf16) { return Data(s.utf8) }
            }
        }
        if isValidUTF8(data) { return data }
        let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))
        if let s = String(data: data, encoding: cp949) { return Data(s.utf8) }
        return data // 그래도 안 되면 cmark의 VALIDATE_UTF8이 깨진 바이트를 치환한다.
    }

    /// 전체 바이트에 대한 엄격한 UTF-8 검사(과잉 길이·서로게이트·U+10FFFF 초과 거부).
    /// ASCII 구간은 8바이트씩 건너뛴다.
    static func isValidUTF8(_ data: Data) -> Bool {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return true }
            let n = raw.count
            var i = 0
            while i < n {
                // ASCII 고속 경로
                while i + 8 <= n {
                    let w = UnsafeRawPointer(base + i).loadUnaligned(as: UInt64.self)
                    if w & 0x8080_8080_8080_8080 != 0 { break }
                    i += 8
                }
                if i >= n { break }
                let b = base[i]
                if b < 0x80 { i += 1; continue }
                let len: Int
                var lo: UInt8 = 0x80, hi: UInt8 = 0xBF
                switch b {
                case 0xC2...0xDF: len = 2
                case 0xE0: len = 3; lo = 0xA0
                case 0xE1...0xEC, 0xEE...0xEF: len = 3
                case 0xED: len = 3; hi = 0x9F
                case 0xF0: len = 4; lo = 0x90
                case 0xF1...0xF3: len = 4
                case 0xF4: len = 4; hi = 0x8F
                default: return false
                }
                if i + len > n { return false }
                let b1 = base[i + 1]
                if b1 < lo || b1 > hi { return false }
                var k = 2
                while k < len {
                    if base[i + k] & 0xC0 != 0x80 { return false }
                    k += 1
                }
                i += len
            }
            return true
        }
    }
}

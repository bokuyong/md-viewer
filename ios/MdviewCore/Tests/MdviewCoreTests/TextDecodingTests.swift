import XCTest
@testable import MdviewCore

/// ios/MDViewer/Viewer/TextDecoding.swift (심볼릭 링크로 테스트 타깃에 포함) 검증.
final class TextDecodingTests: XCTestCase {
    private let cp949 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))

    func testAsciiPrefixOver256KBThenCP949() throws {
        var data = Data(repeating: UInt8(ascii: "a"), count: 300 * 1024)
        data.append(try XCTUnwrap("\n# 한글 제목\n".data(using: cp949)))
        XCTAssertFalse(TextDecoding.isValidUTF8(data))
        let out = String(decoding: TextDecoding.normalizeToUTF8(data), as: UTF8.self)
        XCTAssertTrue(out.hasSuffix("\n# 한글 제목\n"))
        XCTAssertFalse(out.contains("\u{FFFD}"))
    }

    func testValidUTF8Unchanged() {
        let d = Data((String(repeating: "x", count: 300_000) + "한글 😀").utf8)
        XCTAssertTrue(TextDecoding.isValidUTF8(d))
        XCTAssertEqual(TextDecoding.normalizeToUTF8(d), d)
    }

    func testStrictRejections() {
        for bad: [UInt8] in [[0xC0, 0xAF], [0xE0, 0x80, 0xAF], [0xED, 0xA0, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xE4, 0xB8], [0xFF]] {
            XCTAssertFalse(TextDecoding.isValidUTF8(Data(bad)), "\(bad)")
        }
        XCTAssertTrue(TextDecoding.isValidUTF8(Data()))
    }

    func testCP949Small() throws {
        let d = try XCTUnwrap("안녕하세요".data(using: cp949))
        XCTAssertEqual(String(decoding: TextDecoding.normalizeToUTF8(d), as: UTF8.self), "안녕하세요")
    }

    func testUTF16BOM() {
        var d = Data([0xFF, 0xFE]); d.append("가나".data(using: .utf16LittleEndian)!)
        XCTAssertEqual(String(decoding: TextDecoding.normalizeToUTF8(d), as: UTF8.self), "가나")
    }

    func testValidationSpeed() {
        let d = Data(repeating: UInt8(ascii: "a"), count: 50 * 1024 * 1024)
        let t0 = Date()
        XCTAssertTrue(TextDecoding.isValidUTF8(d))
        print(String(format: "[timing] UTF-8 validate 50MB ASCII: %.1f ms", Date().timeIntervalSince(t0) * 1000))
    }
}

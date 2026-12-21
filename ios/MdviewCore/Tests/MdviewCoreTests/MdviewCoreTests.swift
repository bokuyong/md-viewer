import XCTest
@testable import MdviewCore

final class MdviewCoreTests: XCTestCase {
    static let core = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("core")

    func testBasicRender() throws {
        let html = String(decoding: Mdview.renderHTML(Data("# 제목\n\n| a | b |\n|---|---|\n| 1 | 2 |\n".utf8))!, as: UTF8.self)
        XCTAssertTrue(html.contains("<h1>제목</h1>"))
        XCTAssertTrue(html.contains("<table>"))
    }

    func testEmpty() {
        XCTAssertEqual(Mdview.renderHTML(Data())?.count, 0)
    }

    func testAssemblerDoesNotReplaceInsideContent() {
        let a = PageAssembler(template: "<a n=\"{{NONCE}}\">{{CSS}}|{{CONTENT}}|{{JS}}<b n=\"{{NONCE}}\">", css: "C{{JS}}", js: "J")
        let out = String(decoding: a.assemble(contentHTML: Data("X{{NONCE}}".utf8), nonce: "N"), as: UTF8.self)
        XCTAssertEqual(out, "<a n=\"N\">C{{JS}}|X{{NONCE}}|J<b n=\"N\">")
    }

    func testSamplesTiming() throws {
        Mdview.warmUp()
        let dir = Self.core.appendingPathComponent("samples")
        let web = Self.core.appendingPathComponent("web")
        let asm = PageAssembler(
            template: try String(contentsOf: web.appendingPathComponent("template.html"), encoding: .utf8),
            css: try String(contentsOf: web.appendingPathComponent("viewer.css"), encoding: .utf8),
            js: try String(contentsOf: web.appendingPathComponent("viewer.js"), encoding: .utf8))
        for f in try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted() where f.hasSuffix(".md") {
            let data = try Data(contentsOf: dir.appendingPathComponent(f))
            let t0 = Date()
            let html = Mdview.renderHTML(data)!
            let page = asm.assemble(contentHTML: html)
            let ms = Date().timeIntervalSince(t0) * 1000
            print(String(format: "[timing] %@ %d bytes -> page %d bytes: %.2f ms", f, data.count, page.count, ms))
            if f.contains("보안") {
                let s = String(decoding: html, as: UTF8.self)
                XCTAssertFalse(s.contains("<script>"), "tagfilter must neutralize <script>")
            }
        }
    }
}

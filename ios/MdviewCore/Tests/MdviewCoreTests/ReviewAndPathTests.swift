import XCTest

final class ReviewAndPathTests: XCTestCase {
    private func fresh() -> UserDefaults {
        let n = "review-test-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: n) }
        return UserDefaults(suiteName: n)!
    }
    private let day1 = Date(timeIntervalSince1970: 1_800_000_000)
    private var day2: Date { day1.addingTimeInterval(86_400) }

    func testAsksOnlyAfterFiveOpensOnTwoDaysAndOncePerVersion() {
        let d = fresh(), p = ReviewPolicy(defaults: d, version: "1.0.1")
        for _ in 0..<6 { p.noteOpened(on: day1) }
        XCTAssertFalse(p.shouldAsk, "하루 만에 여러 번 연 것으로는 묻지 않는다")
        p.noteOpened(on: day2)
        XCTAssertTrue(p.shouldAsk)
        p.markAsked()
        XCTAssertFalse(p.shouldAsk)
        XCTAssertTrue(ReviewPolicy(defaults: d, version: "1.1.0").shouldAsk)
    }
    func testNotEnoughOpens() {
        let p = ReviewPolicy(defaults: fresh(), version: "1")
        p.noteOpened(on: day1); p.noteOpened(on: day2)
        XCTAssertFalse(p.shouldAsk)
    }
    func testContainerPathIgnoresUUID() {
        let a = "/private/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555/Documents/a.md"
        let b = "/var/mobile/Containers/Data/Application/AAAAAAAA-2222-3333-4444-555555555555/Documents/a.md"
        XCTAssertEqual(DocumentPath.stableKey(a), DocumentPath.stableKey(b))
        XCTAssertNotEqual(DocumentPath.stableKey(a), DocumentPath.stableKey(b.replacingOccurrences(of: "a.md", with: "b.md")))
        XCTAssertEqual(DocumentPath.stableKey("/x/Shared/a.md"), "/x/Shared/a.md")
    }
}

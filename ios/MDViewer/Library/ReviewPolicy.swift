import Foundation

/// 애플 평점 요청 창을 언제 띄울지 정한다(화면 코드와 분리해 테스트한다).
/// 문서를 5번 이상, 서로 다른 날 2일 이상 정상적으로 연 뒤 버전마다 한 번만 요청한다.
struct ReviewPolicy {
    static let minOpens = 5, minDays = 2

    let defaults: UserDefaults
    let version: String

    private let opensKey = "review.opens", daysKey = "review.days"
    private let lastDayKey = "review.lastDay", askedKey = "review.askedVersion"

    init(defaults: UserDefaults = .standard, version: String) {
        self.defaults = defaults
        self.version = version
    }

    func noteOpened(on date: Date = Date(), calendar: Calendar = .current) {
        defaults.set(defaults.integer(forKey: opensKey) + 1, forKey: opensKey)
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        let day = "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
        if defaults.string(forKey: lastDayKey) != day {
            defaults.set(day, forKey: lastDayKey)
            defaults.set(defaults.integer(forKey: daysKey) + 1, forKey: daysKey)
        }
    }

    var shouldAsk: Bool {
        defaults.integer(forKey: opensKey) >= Self.minOpens
            && defaults.integer(forKey: daysKey) >= Self.minDays
            && defaults.string(forKey: askedKey) != version
    }

    func markAsked() { defaults.set(version, forKey: askedKey) }
}

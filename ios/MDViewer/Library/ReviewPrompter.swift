import StoreKit
import UIKit

/// 문서를 다 보고 닫은 뒤에만 애플 공식 평점 창을 요청한다(실제 표시 여부는 iOS가 정한다).
@MainActor
enum ReviewPrompter {
    static let policy = ReviewPolicy(
        version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0")

    static func askIfNeeded(in scene: UIWindowScene?) {
        guard let scene, scene.activationState == .foregroundActive, policy.shouldAsk else { return }
        policy.markAsked()
        AppStore.requestReview(in: scene)
    }
}

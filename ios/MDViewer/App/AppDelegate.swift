import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // 콜드 스타트 단축: 템플릿/CSS/JS 읽기, cmark 확장 등록, WKWebView 프로세스 기동을 미리 해 둔다.
        ViewerEnvironment.shared.prepare()
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

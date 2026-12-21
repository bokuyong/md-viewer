import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var browser: DocumentBrowserViewController? { window?.rootViewController as? DocumentBrowserViewController }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = DocumentBrowserViewController()
        window.makeKeyAndVisible()
        self.window = window
        if let ctx = connectionOptions.urlContexts.first { handle(ctx) }
        #if DEBUG
        // 검증용: `-openPath samples/01_표.md` (Documents 기준 상대 경로 또는 절대 경로)로 바로 연다.
        if let p = UserDefaults.standard.string(forKey: "openPath") {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let url = p.hasPrefix("/") ? URL(fileURLWithPath: p) : docs.appendingPathComponent(p)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.browser?.presentDocument(at: url) }
        }
        #endif
    }

    // 파일 앱·메일·카카오톡 "다른 앱으로 열기" / "MD 뷰어로 열기"
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let ctx = URLContexts.first { handle(ctx) }
    }

    private func handle(_ ctx: UIOpenURLContext) {
        let url = ctx.url
        guard url.isFileURL, let browser else { return }
        if ctx.options.openInPlace {
            browser.presentDocument(at: url)
        } else {
            // 복사본으로 전달된 경우(Inbox) 문서 브라우저가 앱 폴더로 가져와 준다.
            browser.revealDocument(at: url, importIfNeeded: true) { revealed, _ in
                browser.presentDocument(at: revealed ?? url)
            }
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        ViewerViewController.current?.saveScrollPosition()
    }
}

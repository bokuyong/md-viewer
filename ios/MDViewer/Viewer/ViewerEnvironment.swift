import UIKit
import WebKit
import MdviewCore

/// 뷰어 공용 자원: 페이지 조립기(템플릿/CSS/JS), 네트워크 차단 규칙, 미리 띄워 둔 WKWebView.
final class ViewerEnvironment {
    static let shared = ViewerEnvironment()

    /// 앱 시작 예열용 직렬 큐. 문서 열기는 문서마다 취소 가능한 별도 작업(전역 큐)으로 돌린다. (mac/ 호환 위해 유지)
    let parseQueue = DispatchQueue(label: "mdview.parse", qos: .userInitiated)

    private var assemblerStorage: PageAssembler?
    private let assemblerLock = NSLock()
    private var ruleList: WKContentRuleList?
    private var warmWebView: WKWebView?
    /// 규칙 컴파일 전에 만들어진 WebView에도 나중에 규칙을 붙이기 위해 약하게 추적한다.
    private let liveWebViews = NSHashTable<WKWebView>.weakObjects()

    /// http/https/ws/ftp 등 모든 네트워크 로드를 차단(CSP에 더한 2중 방어). WebKit 규칙 정규식은 `|`를 지원하지 않아 규칙을 나눈다.
    private static let blockRules = """
    [{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]
    """

    func prepare() {
        parseQueue.async { [self] in
            _ = assembler
            Mdview.warmUp()
        }
        let store = WKContentRuleListStore.default()
        store?.compileContentRuleList(forIdentifier: "mdview.block-network.v2", encodedContentRuleList: Self.blockRules) { [weak self] list, error in
            DispatchQueue.main.async {
                guard let self, let list else { if let error { NSLog("[mdview] rule list error: \(error)") }; return }
                self.ruleList = list
                for w in self.liveWebViews.allObjects { w.configuration.userContentController.add(list) }
            }
        }
        DispatchQueue.main.async { self.warmUp() }
    }

    /// 템플릿 조립기. 처음 호출 시 번들의 core/web 파일을 읽는다(백그라운드에서 호출 권장).
    var assembler: PageAssembler {
        assemblerLock.lock(); defer { assemblerLock.unlock() }
        if let a = assemblerStorage { return a }
        func read(_ name: String, _ ext: String) -> String {
            guard let url = Bundle.main.url(forResource: name, withExtension: ext),
                  let s = try? String(contentsOf: url, encoding: .utf8) else {
                assertionFailure("missing web asset \(name).\(ext)")
                return ""
            }
            return s
        }
        let a = PageAssembler(template: read("template", "html"), css: read("viewer", "css"), js: read("viewer", "js"))
        assemblerStorage = a
        return a
    }

    // MARK: WebView 풀

    /// 미리 만들어 둔 WebView를 넘겨주고, 다음 것을 잠시 뒤에 다시 데워 둔다.
    func takeWebView() -> WKWebView {
        let w = warmWebView ?? makeWebView()
        warmWebView = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.warmUp() }
        return w
    }

    private func warmUp() {
        guard warmWebView == nil else { return }
        let w = makeWebView()
        // WebContent 프로세스를 미리 기동시킨다.
        w.loadHTMLString("<!doctype html><meta charset=utf-8><body></body>", baseURL: nil)
        warmWebView = w
    }

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true // viewer.js 용(문서 스크립트는 CSP가 차단)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.dataDetectorTypes = []
        config.allowsInlineMediaPlayback = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.upgradeKnownHostsToHTTPS = false
        if let ruleList { config.userContentController.add(ruleList) }
        let w = WKWebView(frame: UIScreen.main.bounds, configuration: config)
        if ruleList == nil { liveWebViews.add(w) }
        w.allowsBackForwardNavigationGestures = false
        w.allowsLinkPreview = false
        w.isOpaque = false
        w.backgroundColor = .systemBackground
        w.scrollView.backgroundColor = .systemBackground
        w.scrollView.contentInsetAdjustmentBehavior = .automatic
        #if DEBUG
        if #available(iOS 16.4, *) { w.isInspectable = true }
        #endif
        return w
    }
}

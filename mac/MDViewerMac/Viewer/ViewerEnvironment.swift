import AppKit
import WebKit
import UniformTypeIdentifiers
import MdviewCore

/// 뷰어 공용 자원: 페이지 조립기(템플릿/CSS/JS), 네트워크 차단 규칙, 미리 띄워 둔 WKWebView.
/// (ios/MDViewer/Viewer/ViewerEnvironment.swift 의 맥 버전)
final class ViewerEnvironment {
    static let shared = ViewerEnvironment()

    /// 문서 파싱 전용 큐(메인 스레드 차단 금지).
    let parseQueue = DispatchQueue(label: "mdview.parse", qos: .userInitiated, attributes: .concurrent)

    private var assemblerStorage: PageAssembler?
    private let assemblerLock = NSLock()
    private var ruleList: WKContentRuleList?
    private var warmWebView: MDWebView?
    /// 규칙 컴파일 전에 넘겨준 WebView 들(약한 참조).
    private let liveWebViews = NSHashTable<MDWebView>.weakObjects()
    let schemeHandler = LocalFileSchemeHandler()

    /// 문서 기준 URL 스킴. 상대 경로 이미지(`img.png`)가 mdview:///폴더/img.png 로 풀려 스킴 핸들러가
    /// 앱 권한으로 읽어 준다(WebContent 프로세스에 파일 접근을 주지 않음). template CSP img-src 에 이미 `mdview:` 가 있다.
    static let docScheme = "mdview"

    /// http/https/ws/ftp 등 모든 네트워크 로드를 차단(CSP에 더한 2중 방어).
    /// WebKit 콘텐츠 규칙 정규식은 `|` 교대를 지원하지 않으므로 스킴마다 규칙을 나눈다.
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
                guard let self, let list else { if let error { TimingLog.append("[mdview] rule list error: \(error)") }; return }
                self.ruleList = list
                TimingLog.append("[mdview] network block rules compiled")
                // 컴파일 전에 만들어진 WebView(예열분·이미 열린 창)에도 붙인다.
                self.warmWebView?.configuration.userContentController.add(list)
                for w in self.liveWebViews.allObjects { w.configuration.userContentController.add(list) }
            }
        }
        warmUp()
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
    func takeWebView() -> MDWebView {
        let w = warmWebView ?? makeWebView()
        warmWebView = nil
        if ruleList == nil { liveWebViews.add(w) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.warmUp() }
        return w
    }

    private func warmUp() {
        guard warmWebView == nil else { return }
        let w = makeWebView()
        // WebContent 프로세스를 미리 기동시킨다.
        w.loadHTMLString("<!doctype html><meta charset=utf-8><body></body>", baseURL: nil)
        warmWebView = w
    }

    private func makeWebView() -> MDWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true // viewer.js 용(문서 스크립트는 CSP가 차단)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isElementFullscreenEnabled = false
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.upgradeKnownHostsToHTTPS = false
        config.setURLSchemeHandler(schemeHandler, forURLScheme: Self.docScheme)
        if let ruleList { config.userContentController.add(ruleList) }
        let w = MDWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 700), configuration: config)
        w.allowsBackForwardNavigationGestures = false
        w.allowsLinkPreview = false
        w.allowsMagnification = true
        w.setValue(false, forKey: "drawsBackground") // 테마 전환 시 흰 깜빡임 방지
        if #available(macOS 13.3, *) {
            #if DEBUG
            w.isInspectable = true
            #endif
        }
        return w
    }

    static func docBaseURL(for fileURL: URL) -> URL {
        var c = URLComponents()
        c.scheme = docScheme
        c.host = ""
        c.path = fileURL.deletingLastPathComponent().standardizedFileURL.path + "/"
        return c.url ?? URL(string: "\(docScheme):///")!
    }
}

/// mdview:///절대/경로 → 디스크의 이미지 파일을 앱 권한으로 읽어 돌려준다(이미지 확장자만).
final class LocalFileSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let allowed: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg", "bmp", "ico", "heic", "avif", "tif", "tiff"]
    private let queue = DispatchQueue(label: "mdview.scheme", qos: .userInitiated, attributes: .concurrent)
    private var stopped = Set<ObjectIdentifier>()
    private let lock = NSLock()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { task.didFailWithError(URLError(.badURL)); return }
        let path = url.path // 퍼센트 디코딩된 경로
        let fileURL = URL(fileURLWithPath: path).standardizedFileURL
        let ext = fileURL.pathExtension.lowercased()
        let id = ObjectIdentifier(task)
        queue.async { [weak self] in
            guard let self else { return }
            var data: Data?
            if Self.allowed.contains(ext) {
                do { data = try Data(contentsOf: fileURL, options: [.mappedIfSafe]) }
                catch { TimingLog.append("[mdview] image load failed: \((error as NSError).code)") }
            }
            DispatchQueue.main.async {
                self.lock.lock(); let wasStopped = self.stopped.remove(id) != nil; self.lock.unlock()
                if wasStopped { return }
                guard let data else { task.didFailWithError(URLError(.fileDoesNotExist)); return }
                let mime = UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
                task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
                task.didReceive(data)
                task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(task)); lock.unlock()
    }
}

/// 파일 끌어다 놓기를 받는 WKWebView(기본 동작인 '파일로 이동' 대신 문서로 연다).
final class MDWebView: WKWebView {
    static let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]
    /// 앱에서 여는 확장자(끌어다 놓기·상대 링크). 이름은 호환을 위해 유지.
    static let markdownExtensions: Set<String> = Set(["md", "markdown", "mdown", "mkd", "mkdn", "mdx", "txt"]).union(htmlExtensions)

    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    private func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.filter { Self.markdownExtensions.contains($0.pathExtension.lowercased()) }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURLs(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedURLs(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = droppedURLs(sender)
        guard !urls.isEmpty else { return super.performDragOperation(sender) }
        for u in urls { AppDelegate.openDocument(u) }
        return true
    }

    // 웹 기본 컨텍스트 메뉴에서 '다시 로드'·'새 창에서 열기' 같은 항목은 숨긴다.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        let keep: Set<String> = ["WKMenuItemIdentifierCopy", "WKMenuItemIdentifierCopyImage", "WKMenuItemIdentifierLookUp",
                                 "WKMenuItemIdentifierTranslate", "WKMenuItemIdentifierSearchWeb", "WKMenuItemIdentifierShareMenu",
                                 "WKMenuItemIdentifierSpeechMenu"]
        for item in menu.items where !(item.identifier.map { keep.contains($0.rawValue) } ?? item.isSeparatorItem) {
            item.isHidden = true
        }
        super.willOpenMenu(menu, with: event)
    }
}

import UIKit
import SwiftUI
import WebKit
import MdviewCore

/// 마크다운·HTML 뷰어 화면. core/README.md 의 연동 규칙을 따른다.
final class ViewerViewController: UIViewController {
    static weak var current: ViewerViewController?

    static let maxFileSize = 64 * 1024 * 1024
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdx", "txt"]
    static let htmlExtensions: Set<String> = ["html", "htm"]
    /// 앱 안에서 열 수 있는 문서(같은 뷰어로 여는 상대 경로 링크 판정에도 쓴다).
    static var documentExtensions: Set<String> { markdownExtensions.union(htmlExtensions) }

    static func isHTML(_ url: URL) -> Bool { htmlExtensions.contains(url.pathExtension.lowercased()) }

    private(set) var url: URL
    private var history: [URL] = []
    private let webView: WKWebView
    private let handler = WeakScriptHandler()
    private var accessingURL: URL?
    private var expectedBaseURL: URL?
    private var isReady = false
    private var modalOpen = false
    private var loadToken = 0
    private var currentJob: LoadJob?
    private var openStart: CFAbsoluteTime = 0
    private var readMs = 0.0, parseMs = 0.0, fileBytes = 0

    private let spinner = UIActivityIndicatorView(style: .large)
    private let messageLabel = UILabel()
    private let findBar = FindBar()
    private var themeItem: UIBarButtonItem!
    private var shareItem: UIBarButtonItem!
    private var findDebounce: DispatchWorkItem?

    init(url: URL) {
        self.url = url
        self.webView = ViewerEnvironment.shared.takeWebView()
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    deinit {
        currentJob?.cancel()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mdview")
        accessingURL?.stopAccessingSecurityScopedResource()
    }

    // MARK: 생명주기

    override func viewDidLoad() {
        super.viewDidLoad()
        Self.current = self
        view.backgroundColor = .systemBackground

        handler.target = self
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mdview")
        webView.configuration.userContentController.add(handler, name: "mdview")
        webView.navigationDelegate = self

        let stack = UIStackView(arrangedSubviews: [findBar, webView])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        findBar.isHidden = true
        setupFindBar()

        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.numberOfLines = 0
        messageLabel.textAlignment = .center
        messageLabel.textColor = .secondaryLabel
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        view.addSubview(messageLabel)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            messageLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.layoutMarginsGuide.leadingAnchor),
            messageLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.layoutMarginsGuide.trailingAnchor),
        ])

        setupBars()
        applyThemeToNative()

        // 왼쪽 가장자리 스와이프 = 뒤로가기(모달이 열려 있으면 모달부터 닫음)
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwipe(_:)))
        edge.edges = .left
        edge.delegate = self
        view.addGestureRecognizer(edge)

        open(url, pushHistory: false, initial: true)
    }

    // MARK: 문서 열기

    func open(_ newURL: URL, pushHistory: Bool, initial: Bool = false) {
        if !initial {
            saveScrollPosition()
            if pushHistory { history.append(url) }
        }
        url = newURL
        navigationItem.title = newURL.lastPathComponent
        isReady = false
        modalOpen = false
        loadToken += 1
        let token = loadToken
        openStart = CFAbsoluteTimeGetCurrent()
        messageLabel.isHidden = true
        webView.alpha = initial ? 1 : 0
        spinner.startAnimating()
        if !findBar.isHidden { hideFindBar() }

        // 보안 범위 접근(문서 브라우저/북마크로 받은 URL). 뷰어가 열려 있는 동안 유지해 상대 경로 이미지도 읽히게 한다.
        let previous = accessingURL
        accessingURL = newURL.startAccessingSecurityScopedResource() ? newURL : nil
        previous?.stopAccessingSecurityScopedResource()

        // 이전 문서 작업은 취소한다. 작업마다 별도 백그라운드 실행이라 오래 걸리는 이전 문서가 새 문서를 막지 않는다.
        currentJob?.cancel()
        let job = LoadJob()
        currentJob = job
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let result = Self.readAndRender(newURL, job: job) else { return } // 취소됨
            DispatchQueue.main.async {
                guard let self, token == self.loadToken, !job.isCancelled else { return }
                switch result {
                case .failure(let error):
                    self.spinner.stopAnimating()
                    self.messageLabel.text = error.message
                    self.messageLabel.isHidden = false
                case .success(let page):
                    self.readMs = page.readMs; self.parseMs = page.parseMs; self.fileBytes = page.bytes
                    self.load(page.html)
                }
            }
        }
    }

    private struct RenderedPage { let html: Data; let bytes: Int; let readMs: Double; let parseMs: Double }
    private struct OpenError: Error { let message: String }

    /// 백그라운드: 파일 읽기(코디네이터로 iCloud 다운로드 포함) → 인코딩 정리 → cmark 변환 → 페이지 조립.
    /// 단계마다 취소 여부를 확인하고, 취소되면 nil을 돌려준다(cmark 변환 자체는 중간에 끊을 수 없다).
    private static func readAndRender(_ url: URL, job: LoadJob) -> Result<RenderedPage, OpenError>? {
        if job.isCancelled { return nil }
        let t0 = CFAbsoluteTimeGetCurrent()
        var data: Data?
        var readError: Error?
        var coordError: NSError?
        let coordinator = NSFileCoordinator()
        job.coordinator = coordinator
        coordinator.coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordError) { u in
            do {
                let size = (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size > maxFileSize { throw OpenError(message: String(format: L("error.tooLarge"), maxFileSize / 1024 / 1024)) }
                data = try Data(contentsOf: u, options: [.mappedIfSafe])
            } catch {
                readError = error
            }
        }
        job.coordinator = nil
        if job.isCancelled { return nil }
        guard var md = data else {
            if let e = readError as? OpenError { return .failure(e) }
            NSLog("[mdview] read failed: \(String(describing: readError ?? coordError))")
            return .failure(OpenError(message: L("error.cannotOpen")))
        }
        let t1 = CFAbsoluteTimeGetCurrent()
        md = TextDecoding.normalizeToUTF8(md)
        if job.isCancelled { return nil }
        // HTML 문서는 cmark 변환을 건너뛰고 본문에 그대로 넣는다(core/README "HTML 파일 보기"). 보안은 template의 CSP가 맡는다.
        let rendered: Data? = isHTML(url) ? md : Mdview.renderHTML(md)
        guard let fragment = rendered else { return .failure(OpenError(message: L("error.cannotOpen"))) }
        if job.isCancelled { return nil }
        let page = ViewerEnvironment.shared.assembler.assemble(contentHTML: fragment)
        let t2 = CFAbsoluteTimeGetCurrent()
        return .success(RenderedPage(html: page, bytes: md.count, readMs: (t1 - t0) * 1000, parseMs: (t2 - t1) * 1000))
    }

    private func load(_ html: Data) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        // 글자 크기·테마를 첫 페인트 전에 적용(깜빡임 방지). 사용자 스크립트는 페이지 CSP 대상이 아니다.
        let theme = ViewerSettings.theme
        let js = "(function(){var d=document.documentElement;d.style.setProperty('--fs','\(ViewerSettings.fontSize)px');"
            + (theme == .system ? "" : "d.className='theme-\(theme.rawValue)';") + "})();"
        ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))

        let base = url.deletingLastPathComponent()
        expectedBaseURL = base
        webView.load(html, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: base)
    }

    // MARK: JS 브리지

    fileprivate func handleMessage(_ body: Any) {
        guard let s = body as? String, let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "ready":
            didBecomeReady(obj["payload"] as? [String: Any] ?? [:])
        case "link":
            if let href = obj["payload"] as? String { handleLink(href) }
        case "modal":
            modalOpen = (obj["payload"] as? Bool) ?? false
        default:
            break
        }
    }

    private func didBecomeReady(_ info: [String: Any]) {
        isReady = true
        spinner.stopAnimating()
        let totalMs = (CFAbsoluteTimeGetCurrent() - openStart) * 1000
        let line = String(format: "[mdview] ready %@ bytes=%d read=%.1fms parse=%.1fms open→ready=%.1fms tables=%@ images=%@",
                          url.lastPathComponent, fileBytes, readMs, parseMs, totalMs,
                          "\(info["tables"] ?? 0)", "\(info["images"] ?? 0)")
        #if DEBUG
        NSLog("%@", line)
        #endif
        TimingLog.append(line) // DEBUG 빌드에서만 파일 기록

        if let r = BookmarkStore.shared.scrollRatio(for: url), r > 0 {
            webView.evaluateJavaScript("mdview.restoreScroll(\(r))")
        }
        UIView.animate(withDuration: 0.12) { self.webView.alpha = 1 }
        let opened = url
        DispatchQueue.main.async {
            BookmarkStore.shared.noteOpened(opened)
            ReviewPrompter.policy.noteOpened()
        }
    }

    private func handleLink(_ href: String) {
        let base = url.deletingLastPathComponent()
        guard let target = URL(string: href, relativeTo: base)?.absoluteURL,
              let scheme = target.scheme?.lowercased() else { return }
        switch scheme {
        case "http", "https", "mailto":
            UIApplication.shared.open(target)
        case "file":
            // 상대 경로 .md/.html 링크는 같은 뷰어에서 연다(같은 폴더 접근 권한이 있을 때만 성공).
            var comps = URLComponents(url: target, resolvingAgainstBaseURL: false)
            comps?.fragment = nil
            if let doc = comps?.url, Self.documentExtensions.contains(doc.pathExtension.lowercased()) {
                open(doc, pushHistory: true)
            }
        default:
            break // javascript: 등은 무시
        }
    }

    // MARK: 뒤로가기

    @objc private func backTapped() { handleBack() }

    @objc private func edgeSwipe(_ g: UIScreenEdgePanGestureRecognizer) {
        if g.state == .ended, g.translation(in: view).x > 60 { handleBack() }
    }

    /// 규칙 7: 먼저 mdview.back() → true면 모달만 닫고 끝.
    func handleBack() {
        guard isReady else { goBackOrClose(); return }
        webView.evaluateJavaScript("window.mdview ? mdview.back() : false") { [weak self] result, _ in
            guard let self else { return }
            if (result as? Bool) == true { self.modalOpen = false; return }
            if !self.findBar.isHidden { self.hideFindBar(); return }
            self.goBackOrClose()
        }
    }

    private func goBackOrClose() {
        if let prev = history.popLast() {
            open(prev, pushHistory: false)
        } else {
            close()
        }
    }

    private func close() {
        currentJob?.cancel()
        saveScrollPosition { [weak self] in
            guard let self else { return }
            self.webView.configuration.userContentController.removeScriptMessageHandler(forName: "mdview")
            let scene = self.view.window?.windowScene
            let opened = self.isReady
            self.dismiss(animated: true) { if opened { ReviewPrompter.askIfNeeded(in: scene) } }
        }
    }

    func saveScrollPosition(completion: (() -> Void)? = nil) {
        guard isReady else { completion?(); return }
        let u = url
        webView.evaluateJavaScript("mdview.scrollRatio()") { result, _ in
            if let r = (result as? NSNumber)?.doubleValue { BookmarkStore.shared.setScrollRatio(r, for: u) }
            completion?()
        }
    }

    // MARK: 툴바

    private func setupBars() {
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"),
                                                           style: .plain, target: self, action: #selector(backTapped))
        navigationItem.leftBarButtonItem?.accessibilityLabel = L("common.back")
        let nav = UINavigationBarAppearance(); nav.configureWithDefaultBackground()
        navigationItem.standardAppearance = nav

        let toc = UIBarButtonItem(image: UIImage(systemName: "list.bullet"), primaryAction: UIAction { [weak self] _ in self?.showTOC() })
        toc.accessibilityLabel = L("viewer.toc")
        let search = UIBarButtonItem(image: UIImage(systemName: "magnifyingglass"), primaryAction: UIAction { [weak self] _ in self?.showFindBar() })
        search.accessibilityLabel = L("viewer.find")
        let font = UIBarButtonItem(image: UIImage(systemName: "textformat.size"), menu: fontMenu())
        font.accessibilityLabel = L("viewer.fontSize")
        themeItem = UIBarButtonItem(image: UIImage(systemName: "circle.lefthalf.filled"), menu: themeMenu())
        themeItem.accessibilityLabel = L("viewer.theme")
        shareItem = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), primaryAction: UIAction { [weak self] _ in self?.share() })
        shareItem.accessibilityLabel = L("viewer.share")
        let flex = { UIBarButtonItem(systemItem: .flexibleSpace) }
        toolbarItems = [toc, flex(), search, flex(), font, flex(), themeItem, flex(), shareItem]
        navigationController?.isToolbarHidden = false
    }

    private func fontMenu() -> UIMenu {
        let bigger = UIAction(title: L("viewer.fontBigger"), image: UIImage(systemName: "plus.magnifyingglass"), attributes: .keepsMenuPresented) { [weak self] _ in
            self?.changeFont(by: 2)
        }
        let smaller = UIAction(title: L("viewer.fontSmaller"), image: UIImage(systemName: "minus.magnifyingglass"), attributes: .keepsMenuPresented) { [weak self] _ in
            self?.changeFont(by: -2)
        }
        let reset = UIAction(title: L("viewer.fontReset"), image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
            self?.changeFont(by: ViewerSettings.defaultFont - ViewerSettings.fontSize)
        }
        return UIMenu(title: L("viewer.fontSize"), children: [bigger, smaller, reset])
    }

    private func changeFont(by delta: Int) {
        ViewerSettings.fontSize += delta
        webView.evaluateJavaScript("mdview.setFontSize(\(ViewerSettings.fontSize))")
    }

    private func themeMenu() -> UIMenu {
        let current = ViewerSettings.theme
        let items: [(ViewerSettings.Theme, String, String)] = [
            (.system, L("viewer.themeSystem"), "circle.lefthalf.filled"),
            (.light, L("viewer.themeLight"), "sun.max"),
            (.dark, L("viewer.themeDark"), "moon"),
        ]
        return UIMenu(title: L("viewer.theme"), children: items.map { theme, title, icon in
            UIAction(title: title, image: UIImage(systemName: icon), state: theme == current ? .on : .off) { [weak self] _ in
                self?.setTheme(theme)
            }
        })
    }

    private func setTheme(_ theme: ViewerSettings.Theme) {
        ViewerSettings.theme = theme
        applyThemeToNative()
        webView.evaluateJavaScript("mdview.setTheme('\(theme.rawValue)')")
        themeItem.menu = themeMenu()
    }

    private func applyThemeToNative() {
        let style: UIUserInterfaceStyle
        switch ViewerSettings.theme {
        case .system: style = .unspecified
        case .light: style = .light
        case .dark: style = .dark
        }
        navigationController?.overrideUserInterfaceStyle = style
        overrideUserInterfaceStyle = style
    }

    private func share() {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceItem = shareItem
        present(vc, animated: true)
    }

    // MARK: 목차

    private func showTOC() {
        guard isReady else { return }
        webView.evaluateJavaScript("mdview.toc()") { [weak self] result, _ in
            guard let self, let s = result as? String,
                  let entries = try? JSONDecoder().decode([TOCEntry].self, from: Data(s.utf8)) else { return }
            var host: UIHostingController<TOCView>!
            host = UIHostingController(rootView: TOCView(entries: entries) { [weak self] entry in
                host.dismiss(animated: true)
                self?.webView.callAsyncJavaScript("mdview.scrollTo(id)", arguments: ["id": entry.id], in: nil, in: .page)
            })
            if let sheet = host.sheetPresentationController {
                sheet.detents = [.medium(), .large()]
                sheet.prefersGrabberVisible = true
            }
            self.present(host, animated: true)
        }
    }

    // MARK: 문서 내 검색

    private func setupFindBar() {
        findBar.field.addTarget(self, action: #selector(findChanged), for: .editingChanged)
        findBar.field.delegate = self
        findBar.prevButton.addAction(UIAction { [weak self] _ in self?.findStep("findPrev") }, for: .touchUpInside)
        findBar.nextButton.addAction(UIAction { [weak self] _ in self?.findStep("findNext") }, for: .touchUpInside)
        findBar.doneButton.addAction(UIAction { [weak self] _ in self?.hideFindBar() }, for: .touchUpInside)
    }

    private func showFindBar() {
        guard isReady else { return }
        findBar.isHidden = false
        findBar.field.becomeFirstResponder()
    }

    private func hideFindBar() {
        findBar.field.resignFirstResponder()
        findBar.field.text = ""
        findBar.setCount(current: 0, total: nil)
        findBar.isHidden = true
        webView.evaluateJavaScript("window.mdview && mdview.clearFind()")
    }

    @objc private func findChanged() {
        findDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.runFind() }
        findDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func runFind() {
        let q = findBar.field.text ?? ""
        webView.callAsyncJavaScript("return mdview.find(q)", arguments: ["q": q], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            let total = (try? result.get() as? NSNumber)?.intValue ?? 0
            self.findBar.setCount(current: total > 0 ? 1 : 0, total: q.isEmpty ? nil : total)
        }
    }

    private func findStep(_ fn: String) {
        webView.evaluateJavaScript("mdview.\(fn)()") { [weak self] result, _ in
            guard let self, let i = (result as? NSNumber)?.intValue, i >= 0 else { return }
            self.findBar.setCount(current: i + 1, total: self.findBar.total)
        }
    }
}

// MARK: - 델리게이트

extension ViewerViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let target = action.request.url
        // 허용: 우리가 시작한 문서 로드(기준 URL 일치), 예열용 about:blank. 그 외 이동은 모두 차단.
        if target?.absoluteString == "about:blank" {
            decisionHandler(.allow); return
        }
        if action.navigationType == .other, action.targetFrame?.isMainFrame == true,
           let expected = expectedBaseURL, let target, target.isFileURL,
           target.standardizedFileURL.path == expected.standardizedFileURL.path {
            expectedBaseURL = nil
            decisionHandler(.allow); return
        }
        decisionHandler(.cancel)
        if action.navigationType == .linkActivated, let target { handleLink(target.absoluteString) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // 메모리 부족 등으로 WebContent 프로세스가 죽으면 다시 연다.
        open(url, pushHistory: false)
    }
}

extension ViewerViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

extension ViewerViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        findDebounce?.cancel()
        if findBar.total == nil { runFind() } else { findStep("findNext") }
        return false
    }
}

/// 문서 하나의 백그라운드 작업 취소 표시(스레드 안전). 대기 중인 파일 코디네이션도 함께 취소한다.
private final class LoadJob: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var _coordinator: NSFileCoordinator?

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

    var coordinator: NSFileCoordinator? {
        get { lock.lock(); defer { lock.unlock() }; return _coordinator }
        set {
            lock.lock(); _coordinator = newValue; let c = cancelled; lock.unlock()
            if c { newValue?.cancel() }
        }
    }

    func cancel() {
        lock.lock(); cancelled = true; let c = _coordinator; lock.unlock()
        c?.cancel()
    }
}

/// WKUserContentController가 핸들러를 강하게 잡으므로 약한 참조 프록시를 둔다.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: ViewerViewController?
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        // 우리 페이지(메인 프레임)에서 온 메시지만 받는다.
        guard message.frameInfo.isMainFrame else { return }
        target?.handleMessage(message.body)
    }
}

/// 디버그 빌드에서 열기→ready 시간을 Library/Caches/mdview-timings.log 에 남긴다.
enum TimingLog {
    static func append(_ line: String) {
        #if DEBUG
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let file = dir.appendingPathComponent("mdview-timings.log")
        let data = Data((ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: file)
        }
        #endif
    }
}

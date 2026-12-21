import AppKit
import WebKit

/// 마크다운 뷰어 본문. core/README.md 의 연동 규칙을 따른다.
final class ViewerViewController: NSViewController {
    private(set) var url: URL
    var onTOC: (([TOCEntry]) -> Void)?

    private let webView: MDWebView
    private let handler = WeakScriptHandler()
    private var prefetch: RenderJob?
    private var watcher: FileWatcher?
    private var expectedBaseURL: URL?
    private(set) var isReady = false
    private var loadToken = 0
    private var openStart: CFAbsoluteTime
    private var page: RenderJob.Page?
    private var pendingScrollRatio: Double?
    private var isReload = false
    private var reloadCount = 0
    private var autotestCount = 0
    private var crashCount = 0

    private let findBar = FindBarView()
    private let banner = BannerView()
    private let spinner = NSProgressIndicator()
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let toast = ToastView()
    private var findDebounce: DispatchWorkItem?
    private var lastQuery = ""
    var hasFindQuery: Bool { !lastQuery.isEmpty }

    init(url: URL, prefetch: RenderJob?, openStart: CFAbsoluteTime) {
        self.url = url
        self.prefetch = prefetch
        self.openStart = openStart
        self.webView = ViewerEnvironment.shared.takeWebView()
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: 화면 구성

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        handler.target = self
        let ucc = webView.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: "mdview")
        ucc.add(handler, name: "mdview")
        webView.navigationDelegate = self

        let stack = NSStackView(views: [banner, findBar, webView])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.alignment = .leading
        stack.distribution = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        for v in [banner, findBar, webView] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        webView.setContentHuggingPriority(.defaultLow, for: .vertical)
        banner.isHidden = true
        findBar.isHidden = true
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.alignment = .center
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.isHidden = true
        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        toast.alphaValue = 0
        toast.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(spinner)
        root.addSubview(messageLabel)
        root.addSubview(toast)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            messageLabel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
            messageLabel.widthAnchor.constraint(lessThanOrEqualTo: root.widthAnchor, multiplier: 0.8),
            toast.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            toast.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
        ])

        findBar.field.target = self
        findBar.field.action = #selector(findFieldAction)
        findBar.field.delegate = self
        findBar.onStep = { [weak self] d in self?.findStep(d) }
        findBar.onDone = { [weak self] in self?.hideFindBar() }
        banner.button.target = self
        banner.button.action = #selector(grantFromBanner)
        view = root

        NotificationCenter.default.addObserver(self, selector: #selector(folderAccessChanged), name: .folderAccessChanged, object: nil)
        startWatching()
        open(initial: true)
    }

    func teardown() {
        watcher = nil
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mdview")
        webView.navigationDelegate = nil
    }

    // MARK: 문서 열기

    private func open(initial: Bool = false) {
        isReady = false
        loadToken += 1
        let token = loadToken
        messageLabel.isHidden = true
        if !isReload { spinner.startAnimation(nil) }
        let job = (prefetch?.url == url ? prefetch : nil) ?? RenderJob.start(url)
        prefetch = nil
        job.whenDone { [weak self] result in
            guard let self, token == self.loadToken else { return }
            switch result {
            case .failure(.message(let msg)):
                self.spinner.stopAnimation(nil)
                if self.isReload, self.page != nil { self.isReload = false; return } // 저장 도중 등: 기존 화면 유지
                self.messageLabel.stringValue = msg
                self.messageLabel.isHidden = false
                self.webView.isHidden = true
            case .success(let page):
                self.page = page
                self.webView.isHidden = false
                self.load(page.html)
            }
        }
    }

    private func load(_ html: Data) {
        let ucc = webView.configuration.userContentController
        ucc.removeAllUserScripts()
        // 글자 크기·테마를 첫 페인트 전에 적용(깜빡임 방지). 사용자 스크립트는 페이지 CSP 대상이 아니다.
        ucc.addUserScript(WKUserScript(source: settingsJS(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let base = ViewerEnvironment.docBaseURL(for: url)
        expectedBaseURL = base
        webView.load(html, mimeType: "text/html", characterEncodingName: "utf-8", baseURL: base)
    }

    private func settingsJS() -> String {
        let theme = ViewerSettings.theme
        return "(function(){var d=document.documentElement;d.style.setProperty('--fs','\(ViewerSettings.fontSize)px');"
            + (theme == .system ? "" : "d.className='theme-\(theme.rawValue)';") + "})();"
    }

    func applySettings() {
        guard isReady else { return }
        webView.evaluateJavaScript("mdview.setFontSize(\(ViewerSettings.fontSize));mdview.setTheme('\(ViewerSettings.theme.rawValue)')")
        if ViewerSettings.autoReload, watcher == nil { startWatching() }
        if !ViewerSettings.autoReload { watcher = nil }
    }

    // MARK: 다시 불러오기 / 파일 감시

    private func startWatching() {
        guard ViewerSettings.autoReload else { return }
        watcher = FileWatcher(url: url) { [weak self] in self?.reload(userInitiated: false) }
    }

    func reload(userInitiated: Bool) {
        if isReady {
            webView.evaluateJavaScript("mdview.scrollRatio()") { [weak self] r, _ in
                guard let self else { return }
                self.pendingScrollRatio = (r as? NSNumber)?.doubleValue
                self.isReload = true
                self.openStart = CFAbsoluteTimeGetCurrent()
                self.open()
            }
        } else {
            isReload = page != nil
            openStart = CFAbsoluteTimeGetCurrent()
            open()
        }
        if !userInitiated { reloadCount += 1 }
    }

    // MARK: JS 브리지

    fileprivate func handleMessage(_ body: Any) {
        guard let s = body as? String, let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else { return }
        switch type {
        case "ready": didBecomeReady(obj["payload"] as? [String: Any] ?? [:])
        case "link": if let href = obj["payload"] as? String { handleLink(href) }
        default: break // modal: 맥에서는 Esc 처리 시 mdview.back() 으로 확인
        }
    }

    private func didBecomeReady(_ info: [String: Any]) {
        isReady = true
        spinner.stopAnimation(nil)
        let now = CFAbsoluteTimeGetCurrent()
        let totalMs = (now - openStart) * 1000
        var line = String(format: "[mdview] %@ %@ bytes=%d read=%.1fms parse=%.1fms open→ready=%.1fms tables=%@ images=%@",
                          isReload ? "reload" : "ready", url.lastPathComponent, page?.bytes ?? 0, page?.readMs ?? 0, page?.parseMs ?? 0, totalMs,
                          "\(info["tables"] ?? 0)", "\(info["images"] ?? 0)")
        if !TimingLog.firstRenderLogged {
            TimingLog.firstRenderLogged = true
            line += String(format: " launch→firstRender=%.1fms", Date().timeIntervalSince(TimingLog.processStart) * 1000)
        }
        TimingLog.append(line)

        // 스크롤 복원: 다시 불러오기면 직전 위치, 처음 열기면 지난번 위치.
        let ratio = isReload ? pendingScrollRatio : ViewerSettings.scrollRatio(for: url)
        if let r = ratio, r > 0 { webView.evaluateJavaScript("mdview.restoreScroll(\(r))") }
        if isReload, ViewerSettings.autoReload, reloadCount > 0 { showToast(L("status.reloaded")) }
        isReload = false
        pendingScrollRatio = nil
        if !lastQuery.isEmpty, !findBar.isHidden { runFind() }

        webView.evaluateJavaScript("mdview.toc()") { [weak self] r, _ in
            guard let s = r as? String, let entries = try? JSONDecoder().decode([TOCEntry].self, from: Data(s.utf8)) else { return }
            self?.onTOC?(entries)
        }
        checkLocalResources()
        runAutotestIfRequested()
    }

    /// 상대 경로 이미지·.md 링크가 있는데 폴더를 읽을 수 없으면 안내 띠를 보여 준다.
    private func checkLocalResources() {
        // 문서가 참조하는 로컬 이미지·.md 링크(상대 경로) 목록 → 실제로 열어 보고 권한 없음(EPERM)이면 안내.
        let js = """
        (function(){var r=[];var im=document.querySelectorAll('#doc img');for(var i=0;i<im.length&&r.length<30;i++){var s=im[i].getAttribute('src')||'';if(s&&!/^[a-z][a-z0-9+.-]*:/i.test(s))r.push(s);}
        var a=document.querySelectorAll('#doc a[href]');for(var j=0;j<a.length&&r.length<40;j++){var h=a[j].getAttribute('href')||'';if(h&&!/^[a-z][a-z0-9+.-]*:/i.test(h)&&h.charAt(0)!=='#')r.push(h);}return r;})()
        """
        webView.evaluateJavaScript(js) { [weak self] r, _ in
            guard let self else { return }
            let refs = r as? [String] ?? []
            let dir = self.url.deletingLastPathComponent()
            let blocked = refs.contains { ref in
                guard let u = URL(string: ref, relativeTo: dir)?.absoluteURL, u.isFileURL else { return false }
                var c = URLComponents(url: u, resolvingAgainstBaseURL: false); c?.fragment = nil; c?.query = nil
                guard let path = c?.url?.path else { return false }
                let fd = Darwin.open(path, O_RDONLY)
                if fd >= 0 { Darwin.close(fd); return false }
                return errno == EPERM || errno == EACCES
            }
            self.banner.isHidden = !blocked
            #if MDVIEW_DIAG
            if UserDefaults.standard.bool(forKey: "MDViewAutotest") { TimingLog.append("[autotest] localRefs=\(refs.count) blocked=\(blocked)") }
            #endif
        }
    }

    @objc private func grantFromBanner() { requestFolderAccess() }

    func requestFolderAccess() {
        FolderAccess.shared.requestAccess(to: url.deletingLastPathComponent(), from: view.window) { _ in }
    }

    @objc private func folderAccessChanged() {
        guard isReady else { return }
        banner.isHidden = true
        reload(userInitiated: true)
    }

    private func handleLink(_ href: String) {
        let base = url.deletingLastPathComponent()
        guard let target = URL(string: href, relativeTo: base)?.absoluteURL,
              let scheme = target.scheme?.lowercased() else { return }
        switch scheme {
        case "http", "https", "mailto":
            NSWorkspace.shared.open(target)
        case "file":
            // 상대 경로 .md 링크는 같은 앱(새 탭)에서 연다. 폴더 권한이 없으면 먼저 허용을 받는다.
            var comps = URLComponents(url: target, resolvingAgainstBaseURL: false)
            comps?.fragment = nil
            guard let doc = comps?.url, MDWebView.markdownExtensions.contains(doc.pathExtension.lowercased()) else { return }
            if FileManager.default.isReadableFile(atPath: doc.path) {
                AppDelegate.openDocument(doc)
            } else {
                let alert = NSAlert()
                alert.messageText = L("link.needAccessTitle")
                alert.informativeText = String(format: L("link.needAccessBody"), doc.deletingLastPathComponent().lastPathComponent)
                alert.addButton(withTitle: L("folder.grant"))
                alert.addButton(withTitle: L("common.cancel"))
                guard let window = view.window else { return }
                alert.beginSheetModal(for: window) { resp in
                    guard resp == .alertFirstButtonReturn else { return }
                    FolderAccess.shared.requestAccess(to: doc.deletingLastPathComponent(), from: window) { ok in
                        if ok { AppDelegate.openDocument(doc) }
                    }
                }
            }
        default:
            break // javascript: 등은 무시
        }
    }

    // MARK: 목차·스크롤

    func scrollTo(id: String) {
        webView.callAsyncJavaScript("mdview.scrollTo(id)", arguments: ["id": id], in: nil, in: .page)
    }

    func saveScrollPosition() {
        guard isReady else { return }
        let u = url
        webView.evaluateJavaScript("mdview.scrollRatio()") { r, _ in
            if let r = (r as? NSNumber)?.doubleValue { ViewerSettings.setScrollRatio(r, for: u) }
        }
    }

    /// Esc: 표/이미지 모달 → 검색 막대 순으로 닫는다(규칙 7).
    func handleEscape() {
        guard isReady else { return }
        webView.evaluateJavaScript("window.mdview ? mdview.back() : false") { [weak self] r, _ in
            guard let self else { return }
            if (r as? Bool) == true { return }
            if !self.findBar.isHidden { self.hideFindBar() }
        }
    }

    // MARK: 검색

    func showFindBar() {
        findBar.isHidden = false
        view.window?.makeFirstResponder(findBar.field)
        findBar.field.currentEditor()?.selectAll(nil)
    }

    private func hideFindBar() {
        findBar.isHidden = true
        findBar.field.stringValue = ""
        lastQuery = ""
        findBar.setCount(current: 0, total: nil)
        webView.evaluateJavaScript("window.mdview && mdview.clearFind()")
        view.window?.makeFirstResponder(webView)
    }

    func useSelectionForFind() {
        webView.evaluateJavaScript("String(window.getSelection()||'')") { [weak self] r, _ in
            guard let self, let s = r as? String, !s.isEmpty else { return }
            self.showFindBar()
            self.findBar.field.stringValue = s
            self.runFind()
        }
    }

    @objc private func findFieldAction() {
        findDebounce?.cancel()
        let q = findBar.field.stringValue
        if q != lastQuery || findBar.total == nil { runFind() } else { findStep(NSEvent.modifierFlags.contains(.shift) ? -1 : 1) }
    }

    fileprivate func scheduleFind() {
        findDebounce?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.runFind() }
        findDebounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: w)
    }

    private func runFind() {
        guard isReady else { return }
        let q = findBar.field.stringValue
        lastQuery = q
        webView.callAsyncJavaScript("return mdview.find(q)", arguments: ["q": q], in: nil, in: .page) { [weak self] result in
            guard let self else { return }
            let total = (try? result.get() as? NSNumber)?.intValue ?? 0
            self.findBar.setCount(current: total > 0 ? 1 : 0, total: q.isEmpty ? nil : total)
        }
    }

    func findStep(_ dir: Int) {
        guard isReady else { return }
        if findBar.isHidden, !lastQuery.isEmpty { findBar.isHidden = false }
        if findBar.total == nil, !findBar.field.stringValue.isEmpty { runFind(); return }
        webView.evaluateJavaScript(dir > 0 ? "mdview.findNext()" : "mdview.findPrev()") { [weak self] r, _ in
            guard let self, let i = (r as? NSNumber)?.intValue, i >= 0 else { return }
            self.findBar.setCount(current: i + 1, total: self.findBar.total)
        }
    }

    private func showToast(_ text: String) {
        toast.label.stringValue = text
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; toast.animator().alphaValue = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            NSAnimationContext.runAnimationGroup { $0.duration = 0.3; self?.toast.animator().alphaValue = 0 }
        }
    }

    // MARK: 프린트 / PDF

    private var themeBeforePrint: String?

    private func makePrintOperation(_ info: NSPrintInfo) -> NSPrintOperation {
        // 인쇄는 항상 밝은 테마로.
        webView.evaluateJavaScript("mdview.setTheme('light')")
        themeBeforePrint = ViewerSettings.theme.rawValue
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.topMargin = 36; info.bottomMargin = 36; info.leftMargin = 36; info.rightMargin = 36
        let op = webView.printOperation(with: info)
        op.view?.frame = webView.bounds
        op.jobTitle = url.deletingPathExtension().lastPathComponent
        return op
    }

    func printDocument() {
        guard isReady, let window = view.window else { return }
        let op = makePrintOperation(NSPrintInfo.shared.copy() as! NSPrintInfo)
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.runModal(for: window, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
    }

    func exportPDF() {
        guard isReady, let window = view.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + ".pdf"
        panel.beginSheetModal(for: window) { [weak self] resp in
            guard let self, resp == .OK, let dest = panel.url else { return }
            DispatchQueue.main.async { self.exportPDF(to: dest) }
        }
    }

    func exportPDF(to dest: URL) {
        guard let window = view.window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = dest
        let op = makePrintOperation(info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.runModal(for: window, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
    }

    @objc private func printOperationDidRun(_ op: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        // PDF 저장(패널 없음)일 때 AppKit 이 백그라운드 스레드에서 부르므로 메인으로 넘긴다(WKWebView 는 메인 전용).
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let t = self.themeBeforePrint { self.webView.evaluateJavaScript("mdview.setTheme('\(t)')") }
            self.themeBeforePrint = nil
            TimingLog.append("[mdview] print/export finished success=\(success)")
        }
    }

    // MARK: 자동 검증 훅 (진단 빌드(-DMDVIEW_DIAG) + `-MDViewAutotest YES` 실행 인자일 때만. 스토어 빌드에는 없음)

    private func runAutotestIfRequested() {
        #if MDVIEW_DIAG
        guard UserDefaults.standard.bool(forKey: "MDViewAutotest") else { return }
        autotestCount += 1
        let name = url.deletingPathExtension().lastPathComponent + "-\(autotestCount)"
        let probe = """
        JSON.stringify({text:document.body.innerText.slice(0,80),scriptRan:!document.getElementById('doc')||/^(SCRIPT|ONERROR) 실행됨/.test(document.body.innerText.trim()),
        bodyBg:getComputedStyle(document.body).backgroundColor,iframes:document.querySelectorAll('iframe').length,
        tables:document.querySelectorAll('.tbl').length,expandButtons:document.querySelectorAll('.tbl-expand').length,
        wideScroll:Array.prototype.some.call(document.querySelectorAll('.tbl-scroll'),function(s){return s.scrollWidth>s.clientWidth}),
        images:Array.prototype.map.call(document.images,function(i){return {w:i.naturalWidth,h:i.naturalHeight,ok:i.complete&&i.naturalWidth>0,src:i.src.slice(0,40)}})})
        """
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            self.webView.evaluateJavaScript(probe) { r, e in
                TimingLog.append("[autotest] \(name) probe=\(r as? String ?? "nil") err=\(String(describing: e))")
            }
            // 표가 있으면 '크게 보기' 버튼을 눌러 전체화면 모달을 열고, 외부 화면 캡처를 위해 4초 뒤 닫는다.
            guard self.autotestCount == 1 else { return }
            self.webView.evaluateJavaScript("var b=document.querySelectorAll('.tbl-expand');b.length>1?(b[1].click(),true):(b.length?(b[0].click(),true):false)") { r, _ in
                guard (r as? Bool) == true else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.webView.evaluateJavaScript("[document.getElementById('table-modal').hidden, document.querySelector('#table-modal-body table') ? 1 : 0]") { h, _ in
                        TimingLog.append("[autotest] \(name) tableModal(hidden,hasTable)=\(String(describing: h))")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                        self.webView.evaluateJavaScript("mdview.back()") { r, _ in TimingLog.append("[autotest] \(name) back()=\(String(describing: r))") }
                    }
                }
            }
        }
        #endif
    }
}

// MARK: - 델리게이트

extension ViewerViewController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let target = action.request.url
        // 허용: 우리가 시작한 문서 로드(기준 URL 일치), 예열용 about:blank. 그 외 이동은 모두 차단.
        if target?.absoluteString == "about:blank" { decisionHandler(.allow); return }
        if action.navigationType == .other, action.targetFrame?.isMainFrame == true,
           let expected = expectedBaseURL, let target, target.absoluteString == expected.absoluteString {
            expectedBaseURL = nil
            decisionHandler(.allow); return
        }
        decisionHandler(.cancel)
        if action.navigationType == .linkActivated, let target { handleLink(target.absoluteString) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // 메모리 부족 등으로 죽으면 다시 연다(반복 크래시 방지: 최대 3번).
        crashCount += 1
        isReady = false
        guard crashCount <= 3 else {
            spinner.stopAnimation(nil)
            messageLabel.stringValue = L("error.cannotOpen")
            messageLabel.isHidden = false
            return
        }
        reload(userInitiated: true)
    }
}

extension ViewerViewController: NSSearchFieldDelegate {
    func controlTextDidChange(_ obj: Notification) { scheduleFind() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { hideFindBar(); return true }
        if sel == #selector(NSResponder.insertNewline(_:)) { findFieldAction(); return true }
        return false
    }
}

/// WKUserContentController가 핸들러를 강하게 잡으므로 약한 참조 프록시를 둔다.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: ViewerViewController?
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        target?.handleMessage(message.body)
    }
}

// MARK: - 검색 막대 / 안내 띠

final class FindBarView: NSView {
    let field = NSSearchField()
    private let countLabel = NSTextField(labelWithString: "")
    private let nav = NSSegmentedControl()
    private let done = NSButton(title: L("find.done"), target: nil, action: nil)
    var onStep: ((Int) -> Void)?
    var onDone: (() -> Void)?
    private(set) var total: Int?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.placeholderString = L("find.placeholder")
        field.sendsSearchStringImmediately = false
        field.sendsWholeSearchString = true
        countLabel.textColor = .secondaryLabelColor
        countLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        nav.segmentCount = 2
        nav.trackingMode = .momentary
        nav.setImage(NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("menu.findPrev")), forSegment: 0)
        nav.setImage(NSImage(systemSymbolName: "chevron.down", accessibilityDescription: L("menu.findNext")), forSegment: 1)
        nav.setToolTip(L("menu.findPrev") + " (⇧⌘G)", forSegment: 0)
        nav.setToolTip(L("menu.findNext") + " (⌘G)", forSegment: 1)
        nav.target = self
        nav.action = #selector(navClicked)
        done.bezelStyle = .rounded
        done.controlSize = .small
        done.target = self
        done.action = #selector(doneClicked)
        field.controlSize = .regular
        let row = NSStackView(views: [field, countLabel, nav, done])
        row.orientation = .horizontal
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addSubview(row)
        let line = NSBox(); line.boxType = .separator; line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func setCount(current: Int, total: Int?) {
        self.total = total
        guard let total else { countLabel.stringValue = ""; return }
        countLabel.stringValue = total == 0 ? L("find.none") : "\(current)/\(total)"
    }

    @objc private func navClicked() { onStep?(nav.selectedSegment == 0 ? -1 : 1) }
    @objc private func doneClicked() { onDone?() }
}

final class BannerView: NSView {
    let button = NSButton(title: L("folder.grant"), target: nil, action: nil)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.18).cgColor
        let icon = NSImageView(image: NSImage(systemSymbolName: "folder.badge.questionmark", accessibilityDescription: nil) ?? NSImage())
        let label = NSTextField(wrappingLabelWithString: L("folder.bannerImages"))
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.controlSize = .small
        button.bezelStyle = .rounded
        let row = NSStackView(views: [icon, label, button])
        row.spacing = 8
        row.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// 하단 가운데에 잠깐 뜨는 알림(자동 새로고침 등).
final class ToastView: NSView {
    let label = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 17
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
        let icon = NSImageView(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = .white
        icon.symbolConfiguration = .init(pointSize: 13, weight: .semibold)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .white
        let row = NSStackView(views: [icon, label])
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 16)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        setAccessibilityRole(.staticText)
    }
    required init?(coder: NSCoder) { fatalError() }
}

import AppKit
import MdviewCore

/// 읽기 전용 마크다운/HTML 문서. 실제 읽기·변환은 RenderJob 이 백그라운드에서 한다.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    /// read(from:) 시점에 바로 백그라운드 변환을 시작해 창 생성과 겹치게 한다.
    private(set) var prefetch: RenderJob?
    let openStart = CFAbsoluteTimeGetCurrent()

    override class var autosavesInPlace: Bool { false }
    override class var preservesVersions: Bool { false }
    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { true }
    override var isDocumentEdited: Bool { false }
    override func canAsynchronouslyWrite(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType) -> Bool { false }

    override func read(from url: URL, ofType typeName: String) throws {
        prefetch = RenderJob.start(url)
        TimingLog.append(String(format: "[mdview] launch→documentRead=%.1fms", Date().timeIntervalSince(TimingLog.processStart) * 1000))
    }

    override func data(ofType typeName: String) throws -> Data {
        throw CocoaError(.featureUnsupported)
    }

    override func makeWindowControllers() {
        guard let url = fileURL else { return }
        let wc = ViewerWindowController(document: self, url: url, prefetch: prefetch)
        prefetch = nil
        addWindowController(wc)
    }

    // 파일 변경 감지는 ViewerWindowController 의 FileWatcher 가 맡는다(편집기 대부분이 파일 조정을 안 쓰므로).
    override func presentedItemDidChange() {}
    override func presentedItemDidMove(to newURL: URL) {
        DispatchQueue.main.async { self.fileURL = newURL }
    }
}

/// 백그라운드: 파일 읽기 → 인코딩 정리 → cmark 변환 → 페이지 조립.
final class RenderJob {
    struct Page { let html: Data; let bytes: Int; let readMs: Double; let parseMs: Double }
    enum Failure: Error { case message(String) }
    static let maxFileSize = 64 * 1024 * 1024

    let url: URL
    private var result: Result<Page, Failure>?
    private var waiters: [(Result<Page, Failure>) -> Void] = []
    private let lock = NSLock()

    private init(url: URL) { self.url = url }

    static func start(_ url: URL) -> RenderJob {
        let job = RenderJob(url: url)
        ViewerEnvironment.shared.parseQueue.async {
            let r = render(url)
            job.lock.lock()
            job.result = r
            let w = job.waiters; job.waiters = []
            job.lock.unlock()
            DispatchQueue.main.async { w.forEach { $0(r) } }
        }
        return job
    }

    /// 완료되면 메인 스레드에서 호출.
    func whenDone(_ f: @escaping (Result<Page, Failure>) -> Void) {
        lock.lock()
        if let r = result { lock.unlock(); DispatchQueue.main.async { f(r) }; return }
        waiters.append(f)
        lock.unlock()
    }

    private static func render(_ url: URL) -> Result<Page, Failure> {
        let t0 = CFAbsoluteTimeGetCurrent()
        let md: Data
        do {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            if size > maxFileSize { return .failure(.message(String(format: L("error.tooLarge"), maxFileSize / 1024 / 1024))) }
            // 다른 편집기가 저장 중인 파일을 mmap 하면 잘릴 때 SIGBUS 가 날 수 있어 일반 읽기를 쓴다.
            md = try Data(contentsOf: url)
        } catch {
            NSLog("[mdview] read failed: \(error)")
            let missing = (error as NSError).code == NSFileReadNoSuchFileError
            return .failure(.message(L(missing ? "error.deleted" : "error.cannotOpen")))
        }
        let t1 = CFAbsoluteTimeGetCurrent()
        let utf8 = TextDecoding.normalizeToUTF8(md)
        // HTML 문서(.html/.htm)는 파서를 건너뛰고 그대로 {{CONTENT}} 에 넣는다(core/README.md 'HTML 파일 보기').
        // 보안은 template 의 CSP 가 맡는다(문서 스크립트·iframe·외부 요청 차단).
        let fragment: Data
        if MDWebView.htmlExtensions.contains(url.pathExtension.lowercased()) {
            fragment = utf8
        } else {
            guard let f = Mdview.renderHTML(utf8) else { return .failure(.message(L("error.cannotOpen"))) }
            fragment = f
        }
        let page = ViewerEnvironment.shared.assembler.assemble(contentHTML: fragment)
        let t2 = CFAbsoluteTimeGetCurrent()
        return .success(Page(html: page, bytes: utf8.count, readMs: (t1 - t0) * 1000, parseMs: (t2 - t1) * 1000))
    }
}

/// 파일 변경 감시. 편집기의 원자적 저장(임시 파일 → rename)도 경로를 다시 열어 따라간다.
final class FileWatcher {
    private let url: URL
    private var source: DispatchSourceFileSystemObject?
    private let onChange: () -> Void
    private var debounce: DispatchWorkItem?

    private var lastStamp: (Date?, Int?)

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        lastStamp = Self.stamp(url)
        arm()
    }

    /// 수정 시각+크기. 실제 내용이 바뀐 경우에만 다시 불러온다.
    private static func stamp(_ url: URL) -> (Date?, Int?) {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return (nil, nil) }
        return (a[.modificationDate] as? Date, (a[.size] as? NSNumber)?.intValue)
    }

    deinit { source?.cancel() }

    private func arm(retry: Int = 0) {
        source?.cancel(); source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            // 원자적 저장 도중이면 잠깐 뒤 다시 시도.
            if retry < 20 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.arm(retry: retry + 1) } }
            return
        }
        // .attrib 는 넣지 않는다(Finder/LaunchServices 가 '최근 사용일' xattr 을 쓰는 것만으로도 오므로).
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .revoke], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            let ev = src.data
            if ev.contains(.delete) || ev.contains(.rename) || ev.contains(.revoke) {
                // 파일이 교체됨 → 새 파일을 다시 감시
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.arm() }
            }
            self.fire()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func fire() {
        debounce?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let now = Self.stamp(self.url)
            guard now.0 != self.lastStamp.0 || now.1 != self.lastStamp.1 else { return }
            self.lastStamp = now
            self.onChange()
        }
        debounce = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
}

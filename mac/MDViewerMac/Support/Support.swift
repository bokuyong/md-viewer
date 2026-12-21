import AppKit
import Darwin
import os

func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

extension Notification.Name {
    static let viewerSettingsChanged = Notification.Name("mdview.settingsChanged")
    static let folderAccessChanged = Notification.Name("mdview.folderAccessChanged")
}

/// 사용자 설정(UserDefaults). 바뀌면 모든 창에 알린다.
enum ViewerSettings {
    enum Theme: String { case system = "", light, dark }
    static let defaultFont = 16
    private static let d = UserDefaults.standard

    static var fontSize: Int {
        get { let v = d.integer(forKey: "fontSize"); return v == 0 ? defaultFont : v }
        set { d.set(min(32, max(10, newValue)), forKey: "fontSize"); changed() }
    }
    static var theme: Theme {
        get { Theme(rawValue: d.string(forKey: "theme") ?? "") ?? .system }
        set { d.set(newValue.rawValue, forKey: "theme"); changed() }
    }
    static var autoReload: Bool {
        get { d.object(forKey: "autoReload") as? Bool ?? true }
        set { d.set(newValue, forKey: "autoReload"); changed() }
    }
    static var sidebarVisible: Bool {
        get { d.object(forKey: "sidebarVisible") as? Bool ?? true }
        set { d.set(newValue, forKey: "sidebarVisible") }
    }

    private static func changed() { NotificationCenter.default.post(name: .viewerSettingsChanged, object: nil) }

    /// 문서별 마지막 스크롤 위치(최대 300개).
    static func scrollRatio(for url: URL) -> Double? {
        (d.dictionary(forKey: "scroll") as? [String: Double])?[url.standardizedFileURL.path]
    }
    static func setScrollRatio(_ r: Double, for url: URL) {
        var dict = (d.dictionary(forKey: "scroll") as? [String: Double]) ?? [:]
        if dict.count > 300 { dict.removeAll() }
        dict[url.standardizedFileURL.path] = r
        d.set(dict, forKey: "scroll")
    }

    static var appearance: NSAppearance? {
        switch theme {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// 샌드박스: 사용자가 허용한 폴더(보안 범위 북마크)를 기억해 상대 경로 이미지·링크를 읽게 한다.
final class FolderAccess {
    static let shared = FolderAccess()
    private let key = "folderBookmarks"
    private var active: [URL] = []
    private let lock = NSLock()

    private init() {
        var fresh: [Data] = []
        for data in (UserDefaults.standard.array(forKey: key) as? [Data]) ?? [] {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            if url.startAccessingSecurityScopedResource() { active.append(url) }
            if stale, let d = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil) {
                fresh.append(d)
            } else { fresh.append(data) }
        }
        UserDefaults.standard.set(fresh, forKey: key)
    }

    /// 이 위치를 읽을 수 있는지(허용 폴더 아래이거나 실제로 읽히는지).
    func covers(_ url: URL) -> Bool {
        let p = url.standardizedFileURL.path
        lock.lock(); defer { lock.unlock() }
        return active.contains { p == $0.standardizedFileURL.path || p.hasPrefix($0.standardizedFileURL.path + "/") }
    }

    /// NSOpenPanel로 폴더 허용을 받는다.
    func requestAccess(to directory: URL, from window: NSWindow?, completion: @escaping (Bool) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = directory
        panel.message = L("folder.panelMessage")
        panel.prompt = L("folder.panelPrompt")
        let handler: (NSApplication.ModalResponse) -> Void = { [self] resp in
            guard resp == .OK, let url = panel.url else { completion(false); return }
            add(url)
            completion(true)
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: handler) } else { handler(panel.runModal()) }
    }

    func add(_ url: URL) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        _ = url.startAccessingSecurityScopedResource()
        lock.lock(); active.append(url); lock.unlock()
        var list = (UserDefaults.standard.array(forKey: key) as? [Data]) ?? []
        list.append(data)
        if list.count > 50 { list.removeFirst(list.count - 50) }
        UserDefaults.standard.set(list, forKey: key)
        NotificationCenter.default.post(name: .folderAccessChanged, object: nil)
    }
}

/// 열기→ready 시간 기록. 컨테이너 Library/Caches/mdview-timings.log 에 남는다.
enum TimingLog {
    /// 프로세스 시작 시각(커널 기준) — 앱 실행→첫 렌더 측정용.
    #if MDVIEW_DIAG
    static let processStart: Date = {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        if sysctl(&mib, 4, &info, &size, nil, 0) == 0 {
            let tv = info.kp_proc.p_un.__p_starttime
            return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1e6)
        }
        return Date()
    }()
    #else
    /// 스토어 빌드: 시스템 API 없이 앱 코드가 처음 실행된 시각을 기준으로 한다.
    static let processStart = Date()
    #endif
    static var firstRenderLogged = false

    static var fileURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("mdview-timings.log")
    }

    static let logger = Logger(subsystem: "com.harrycode.mdviewer.mac", category: "timing")

    static func append(_ line: String) {
        logger.notice("\(line, privacy: .public)")
        guard let file = fileURL else { return }
        let data = Data((ISO8601DateFormatter().string(from: Date()) + " " + line + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: file) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: file)
        }
    }
}

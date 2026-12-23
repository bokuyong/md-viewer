import Foundation
import Combine

/// 최근 문서·즐겨찾는 폴더(보안 범위 북마크)와 문서별 스크롤 위치, 보기 설정을 UserDefaults에 저장한다.
final class BookmarkStore: ObservableObject {
    static let shared = BookmarkStore()

    struct Item: Codable, Identifiable, Equatable {
        var id: String { path }
        var path: String          // 표시·식별용 마지막 경로
        var name: String
        var bookmark: Data
        var date: Date
    }

    @Published private(set) var recents: [Item] = []
    @Published private(set) var folders: [Item] = []

    private let defaults = UserDefaults.standard
    private let recentsKey = "recents.v1", foldersKey = "folders.v1", scrollKey = "scroll.v1"
    private let maxRecents = 30
    /// 즐겨찾기 폴더는 앱 실행 동안 접근을 유지한다(하위 파일·상대 경로 이미지 접근용).
    private var activeScopes: [String: URL] = [:]

    private init() {
        recents = load(recentsKey)
        folders = load(foldersKey)
    }

    // MARK: 최근 문서

    func noteOpened(_ url: URL) {
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        let key = DocumentPath.stableKey(url.path)
        var list = recents.filter { DocumentPath.stableKey($0.path) != key }
        list.insert(Item(path: url.path, name: url.lastPathComponent, bookmark: data, date: Date()), at: 0)
        if list.count > maxRecents { list.removeLast(list.count - maxRecents) }
        recents = list
        save(list, recentsKey)
    }

    func removeRecent(_ item: Item) {
        recents.removeAll { $0 == item }
        save(recents, recentsKey)
    }

    // MARK: 즐겨찾는 폴더

    func addFolder(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var list = folders.filter { $0.path != url.path }
        list.append(Item(path: url.path, name: url.lastPathComponent, bookmark: data, date: Date()))
        folders = list
        save(list, foldersKey)
    }

    func removeFolder(_ item: Item) {
        folders.removeAll { $0 == item }
        if let u = activeScopes.removeValue(forKey: item.path) { u.stopAccessingSecurityScopedResource() }
        save(folders, foldersKey)
    }

    /// 북마크를 URL로 되살린다. 낡은(stale) 북마크는 새로 저장한다.
    func resolve(_ item: Item, keepAccess: Bool = false) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: item.bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        if keepAccess, activeScopes[item.path] == nil, url.startAccessingSecurityScopedResource() {
            activeScopes[item.path] = url
        }
        if stale, let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            var updated = item; updated.bookmark = fresh
            if let i = folders.firstIndex(of: item) { folders[i] = updated; save(folders, foldersKey) }
            if let i = recents.firstIndex(of: item) { recents[i] = updated; save(recents, recentsKey) }
        }
        return url
    }

    // MARK: 스크롤 위치

    func scrollRatio(for url: URL) -> Double? {
        (defaults.dictionary(forKey: scrollKey) as? [String: Double])?[url.path]
    }

    func setScrollRatio(_ r: Double, for url: URL) {
        var d = (defaults.dictionary(forKey: scrollKey) as? [String: Double]) ?? [:]
        d[url.path] = r
        if d.count > 300 { d = Dictionary(uniqueKeysWithValues: d.prefix(200).map { ($0.key, $0.value) }) }
        defaults.set(d, forKey: scrollKey)
    }

    // MARK: 저장

    private func load(_ key: String) -> [Item] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    private func save(_ items: [Item], _ key: String) {
        if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: key) }
    }
}

/// 보기 설정(글자 크기·테마).
enum ViewerSettings {
    enum Theme: String, CaseIterable { case system = "", light, dark }

    static let minFont = 12, maxFont = 30, defaultFont = 16

    static var fontSize: Int {
        get { let v = UserDefaults.standard.integer(forKey: "fontSize"); return v == 0 ? defaultFont : v }
        set { UserDefaults.standard.set(min(max(newValue, minFont), maxFont), forKey: "fontSize") }
    }

    static var theme: Theme {
        get { Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "theme") }
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// 최근 문서 + 즐겨찾는 폴더 화면.
struct LibraryView: View {
    let onOpen: (URL) -> Void
    @ObservedObject private var store = BookmarkStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickingFolder = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                Section(L("library.folders")) {
                    ForEach(store.folders) { item in
                        NavigationLink {
                            folderDestination(item)
                        } label: {
                            Label(item.name, systemImage: "folder.fill")
                        }
                    }
                    .onDelete { idx in idx.map { store.folders[$0] }.forEach(store.removeFolder) }
                    Button {
                        pickingFolder = true
                    } label: {
                        Label(L("library.addFolder"), systemImage: "plus")
                    }
                }
                Section(L("library.recents")) {
                    if store.recents.isEmpty {
                        Text(L("library.noRecents")).foregroundStyle(.secondary)
                    }
                    ForEach(store.recents) { item in
                        Button {
                            if let url = store.resolve(item) { open(url) } else { errorText = L("error.cannotOpen") }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).foregroundStyle(.primary)
                                Text(item.date, style: .relative).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { idx in idx.map { store.recents[$0] }.forEach(store.removeRecent) }
                }
            }
            .navigationTitle(L("library.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("common.close")) { dismiss() } }
            }
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { store.addFolder(url) }
            }
            .alert(errorText ?? "", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
                Button(L("common.ok"), role: .cancel) {}
            }
        }
    }

    @ViewBuilder private func folderDestination(_ item: BookmarkStore.Item) -> some View {
        if let url = store.resolve(item, keepAccess: true) {
            FolderView(url: url, title: item.name, onOpen: open)
        } else {
            Text(L("error.cannotOpen"))
        }
    }

    private func open(_ url: URL) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onOpen(url) }
    }
}

/// 즐겨찾기 폴더 안의 하위 폴더와 .md 파일 목록.
struct FolderView: View {
    let url: URL
    let title: String
    let onOpen: (URL) -> Void
    @State private var entries: [Entry] = []
    @State private var loaded = false

    struct Entry: Identifiable { let url: URL; let isDir: Bool; var id: URL { url } }

    static let extensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdx", "txt"]

    var body: some View {
        List {
            if loaded && entries.isEmpty {
                Text(L("library.emptyFolder")).foregroundStyle(.secondary)
            }
            ForEach(entries) { e in
                if e.isDir {
                    NavigationLink {
                        FolderView(url: e.url, title: e.url.lastPathComponent, onOpen: onOpen)
                    } label: { Label(e.url.lastPathComponent, systemImage: "folder") }
                } else {
                    Button { onOpen(e.url) } label: {
                        Label(e.url.lastPathComponent, systemImage: "doc.text").foregroundStyle(.primary)
                    }
                }
            }
        }
        .navigationTitle(title)
        .task { await load() }
    }

    private func load() async {
        let url = self.url
        let list: [Entry] = await Task.detached(priority: .userInitiated) {
            let keys: [URLResourceKey] = [.isDirectoryKey]
            let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
            return items.compactMap { u -> Entry? in
                let isDir = (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir { return Entry(url: u, isDir: true) }
                // iCloud 미다운로드 파일은 ".이름.md.icloud" 로 보인다 → 숨김 처리됨(skipsHiddenFiles)
                return Self.extensions.contains(u.pathExtension.lowercased()) ? Entry(url: u, isDir: false) : nil
            }
            .sorted { a, b in
                if a.isDir != b.isDir { return a.isDir }   // 폴더 먼저
                return a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
            }
        }.value
        entries = list
        loaded = true
    }
}

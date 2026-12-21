import AppKit
import WebKit

/// 문서 창: 왼쪽 목차 사이드바 + 오른쪽 뷰어. 메뉴/툴바 동작을 받는다.
final class ViewerWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let viewer: ViewerViewController
    private let toc = TOCViewController()
    private let split = NSSplitViewController()
    private var sidebarItem: NSSplitViewItem!

    init(document: MarkdownDocument, url: URL, prefetch: RenderJob?) {
        viewer = ViewerViewController(url: url, prefetch: prefetch, openStart: document.openStart)
        let frame = Self.initialFrame()
        let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 420, height: 300)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "mdview.document"
        window.isRestorable = false
        window.appearance = ViewerSettings.appearance
        super.init(window: window)
        shouldCascadeWindows = true

        toc.onSelect = { [weak self] id in self?.viewer.scrollTo(id: id) }
        viewer.onTOC = { [weak self] entries in self?.toc.entries = entries }

        sidebarItem = NSSplitViewItem(sidebarWithViewController: toc)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 420
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = !ViewerSettings.sidebarVisible
        let content = NSSplitViewItem(viewController: viewer)
        content.minimumThickness = 320
        split.addSplitViewItem(sidebarItem)
        split.addSplitViewItem(content)
        window.contentViewController = split
        window.setFrame(frame, display: false)
        window.delegate = self

        let toolbar = NSToolbar(identifier: "mdview.toolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified

        NotificationCenter.default.addObserver(self, selector: #selector(settingsChanged), name: .viewerSettingsChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func initialFrame() -> NSRect {
        #if MDVIEW_DIAG
        if let s = UserDefaults.standard.string(forKey: "MDViewWindowSize"), let screen = NSScreen.main?.visibleFrame {
            let p = s.split(separator: "x").compactMap { Double($0) }
            if p.count == 2 { return NSRect(x: screen.minX + 20, y: screen.maxY - p[1] - 20, width: p[0], height: p[1]) }
        }
        #endif
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = min(1100, screen.width * 0.8), h = min(860, screen.height * 0.88)
        return NSRect(x: screen.midX - w / 2, y: screen.midY - h / 2, width: w, height: h)
    }

    override func windowTitle(forDocumentDisplayName displayName: String) -> String { displayName }

    @objc private func settingsChanged() {
        window?.appearance = ViewerSettings.appearance
        viewer.applySettings()
    }

    func windowWillClose(_ notification: Notification) {
        viewer.saveScrollPosition()
        viewer.teardown()
    }

    // MARK: 메뉴 동작 (응답자 체인)

    @objc func mdShowFind(_ sender: Any?) { viewer.showFindBar() }
    @objc func mdFindNext(_ sender: Any?) { viewer.findStep(1) }
    @objc func mdFindPrevious(_ sender: Any?) { viewer.findStep(-1) }
    @objc func mdUseSelectionForFind(_ sender: Any?) { viewer.useSelectionForFind() }
    @objc func mdFontBigger(_ sender: Any?) { ViewerSettings.fontSize += 1 }
    @objc func mdFontSmaller(_ sender: Any?) { ViewerSettings.fontSize -= 1 }
    @objc func mdFontReset(_ sender: Any?) { ViewerSettings.fontSize = ViewerSettings.defaultFont }
    @objc func mdReload(_ sender: Any?) { viewer.reload(userInitiated: true) }
    @objc func mdShowInFinder(_ sender: Any?) { NSWorkspace.shared.activateFileViewerSelecting([viewer.url]) }
    @objc func mdGrantFolder(_ sender: Any?) { viewer.requestFolderAccess() }
    @objc func mdExportPDF(_ sender: Any?) { viewer.exportPDF() }
    @objc func mdPrint(_ sender: Any?) { viewer.printDocument() }
    @objc func mdSetTheme(_ sender: NSMenuItem) {
        ViewerSettings.theme = ViewerSettings.Theme(rawValue: sender.representedObject as? String ?? "") ?? .system
    }
    @objc func mdToggleAutoReload(_ sender: Any?) { ViewerSettings.autoReload.toggle() }
    @objc func mdToggleSidebar(_ sender: Any?) {
        sidebarItem.animator().isCollapsed.toggle()
        ViewerSettings.sidebarVisible = !sidebarItem.isCollapsed
    }
    override func cancelOperation(_ sender: Any?) { viewer.handleEscape() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(mdSetTheme(_:)):
            item.state = (item.representedObject as? String ?? "") == ViewerSettings.theme.rawValue ? .on : .off
        case #selector(mdToggleAutoReload(_:)):
            item.state = ViewerSettings.autoReload ? .on : .off
        case #selector(mdFindNext(_:)), #selector(mdFindPrevious(_:)):
            return viewer.hasFindQuery
        case #selector(mdToggleSidebar(_:)):
            item.state = sidebarItem.isCollapsed ? .off : .on
        default: break
        }
        return true
    }

    // MARK: 툴바

    private enum TB {
        static let font = NSToolbarItem.Identifier("mdview.font")
        static let theme = NSToolbarItem.Identifier("mdview.theme")
        static let find = NSToolbarItem.Identifier("mdview.find")
        static let reload = NSToolbarItem.Identifier("mdview.reload")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, TB.reload, TB.font, TB.theme, TB.find]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        func symbol(_ name: String, _ label: String) -> NSImage {
            NSImage(systemSymbolName: name, accessibilityDescription: label) ?? NSImage()
        }
        func button(_ sym: String, _ label: String, _ key: String, _ action: Selector) -> NSToolbarItem {
            let item = NSToolbarItem(itemIdentifier: id)
            item.image = symbol(sym, label)
            item.label = label
            item.toolTip = label + " (" + key + ")"
            item.target = self
            item.action = action
            item.isBordered = true
            return item
        }
        switch id {
        case TB.font:
            let group = NSToolbarItemGroup(itemIdentifier: id, images: [
                symbol("textformat.size.smaller", L("toolbar.fontSmaller")),
                symbol("textformat.size.larger", L("toolbar.fontBigger")),
            ], selectionMode: .momentary, labels: [L("toolbar.fontSmaller"), L("toolbar.fontBigger")], target: self, action: #selector(fontGroup(_:)))
            group.label = L("toolbar.font")
            group.toolTip = L("toolbar.font") + " (⌘- / ⌘+)"
            return group
        case TB.theme:
            let item = NSMenuToolbarItem(itemIdentifier: id)
            item.image = symbol("circle.lefthalf.filled", L("toolbar.theme"))
            item.label = L("toolbar.theme")
            item.toolTip = L("toolbar.theme")
            item.menu = AppDelegate.themeMenu()
            item.showsIndicator = true
            return item
        case TB.find:
            return button("magnifyingglass", L("toolbar.find"), "⌘F", #selector(mdShowFind(_:)))
        case TB.reload:
            return button("arrow.clockwise", L("toolbar.reload"), "⌘R", #selector(mdReload(_:)))
        default:
            return nil
        }
    }

    @objc private func fontGroup(_ sender: NSToolbarItemGroup) {
        if sender.selectedIndex == 0 { mdFontSmaller(nil) } else { mdFontBigger(nil) }
    }
}

// MARK: - 목차 사이드바

struct TOCEntry: Decodable { let level: Int; let text: String; let id: String }

final class TOCViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    var onSelect: ((String) -> Void)?
    var entries: [TOCEntry] = [] {
        didSet {
            minLevel = entries.map(\.level).min() ?? 1
            table.reloadData()
            emptyLabel.isHidden = !entries.isEmpty
        }
    }
    private var minLevel = 1
    private let table = NSTableView()
    private let emptyLabel = NSTextField(labelWithString: L("toc.empty"))

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        table.addTableColumn(NSTableColumn(identifier: .init("t")))
        table.headerView = nil
        table.style = .sourceList
        table.usesAutomaticRowHeights = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel(L("toc.title"))
        scroll.documentView = table

        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.isHidden = true

        let v = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        v.addSubview(scroll)
        v.addSubview(emptyLabel)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: v.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: v.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: v.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: v.trailingAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            emptyLabel.topAnchor.constraint(equalTo: v.safeAreaLayoutGuide.topAnchor, constant: 24),
        ])
        view = v
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let e = entries[row]
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? TOCCell) ?? TOCCell()
        cell.identifier = id
        cell.configure(text: e.text, indent: CGFloat(max(0, e.level - minLevel)) * 12, bold: e.level == minLevel)
        return cell
    }

    // 키보드(↑↓)·접근성 선택으로도 이동하게 한다.
    func tableViewSelectionDidChange(_ notification: Notification) {
        let row = table.selectedRow
        guard row >= 0, row < entries.count else { return }
        onSelect?(entries[row].id)
    }

    @objc private func clicked() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard row >= 0, row < entries.count else { return }
        onSelect?(entries[row].id)
    }
}

private final class TOCCell: NSTableCellView {
    private let label = NSTextField(labelWithString: "")
    private var leading: NSLayoutConstraint!

    init() {
        super.init(frame: .zero)
        label.lineBreakMode = .byTruncatingTail
        label.maximumNumberOfLines = 2
        label.cell?.truncatesLastVisibleLine = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        leading = label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2)
        NSLayoutConstraint.activate([
            leading,
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func configure(text: String, indent: CGFloat, bold: Bool) {
        label.stringValue = text
        label.toolTip = text
        label.font = bold ? .boldSystemFont(ofSize: NSFont.systemFontSize) : .systemFont(ofSize: NSFont.systemFontSize)
        leading.constant = 2 + indent
    }
}

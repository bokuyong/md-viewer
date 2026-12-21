import AppKit

/// 문서 없이 실행했을 때의 시작 창: 끌어다 놓기 영역 + 열기 버튼 + 최근 문서.
final class WelcomeWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private var recents: [URL] = []
    /// 샌드박스에서는 NSHomeDirectory() 가 컨테이너 경로라 실제 홈을 따로 구한다.
    private static let realHome: String = {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }()
    private let table = NSTableView()

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isRestorable = false
        window.tabbingMode = .disallowed
        window.appearance = ViewerSettings.appearance
        window.title = L("welcome.title")
        super.init(window: window)
        window.contentView = buildContent()
        window.center()
        reloadRecents()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        reloadRecents()
        super.showWindow(sender)
    }

    private func reloadRecents() {
        recents = NSDocumentController.shared.recentDocumentURLs
        table.reloadData()
    }

    private func buildContent() -> NSView {
        let drop = DropView()
        drop.onDrop = { urls in urls.forEach(AppDelegate.openDocument) }

        let icon = NSImageView(image: NSApp.applicationIconImage ?? NSImage())
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 72).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let title = NSTextField(labelWithString: L("welcome.title"))
        title.font = .systemFont(ofSize: 26, weight: .bold)
        let subtitle = NSTextField(labelWithString: L("welcome.subtitle"))
        subtitle.textColor = .secondaryLabelColor
        let open = NSButton(title: L("welcome.open"), target: nil, action: #selector(NSDocumentController.openDocument(_:)))
        open.bezelStyle = .rounded
        open.controlSize = .large
        open.keyEquivalent = "\r"

        let recentTitle = NSTextField(labelWithString: L("welcome.recents"))
        recentTitle.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        recentTitle.textColor = .secondaryLabelColor

        table.addTableColumn(NSTableColumn(identifier: .init("r")))
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 30
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.action = #selector(openSelected)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.heightAnchor.constraint(equalToConstant: 150).isActive = true

        let tip = NSTextField(wrappingLabelWithString: L("welcome.tip"))
        tip.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        tip.textColor = .tertiaryLabelColor
        tip.alignment = .center

        let stack = NSStackView(views: [icon, title, subtitle, open, recentTitle, scroll, tip])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(18, after: subtitle)
        stack.setCustomSpacing(22, after: open)
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        tip.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        drop.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: drop.topAnchor, constant: 40),
            stack.leadingAnchor.constraint(equalTo: drop.leadingAnchor, constant: 40),
            stack.trailingAnchor.constraint(equalTo: drop.trailingAnchor, constant: -40),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: drop.bottomAnchor, constant: -20),
        ])
        return drop
    }

    func numberOfRows(in tableView: NSTableView) -> Int { max(recents.count, 1) }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: "")
        let image = NSImageView()
        label.lineBreakMode = .byTruncatingMiddle
        if recents.isEmpty {
            label.stringValue = L("welcome.noRecents")
            label.textColor = .tertiaryLabelColor
        } else {
            let u = recents[row]
            label.stringValue = u.lastPathComponent + "  —  " + u.deletingLastPathComponent().path.replacingOccurrences(of: Self.realHome, with: "~")
            image.image = NSWorkspace.shared.icon(forFile: u.path)
            cell.toolTip = u.path
        }
        let row = NSStackView(views: [image, label])
        row.spacing = 6
        row.translatesAutoresizingMaskIntoConstraints = false
        image.widthAnchor.constraint(equalToConstant: 16).isActive = true
        image.heightAnchor.constraint(equalToConstant: 16).isActive = true
        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { !recents.isEmpty }

    @objc private func openSelected() {
        let row = table.clickedRow
        guard row >= 0, row < recents.count else { return }
        AppDelegate.openDocument(recents[row])
    }
}

/// .md 파일 끌어다 놓기 영역.
final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    private var highlighted = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? [])
            .filter { MDWebView.markdownExtensions.contains($0.pathExtension.lowercased()) }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let ok = !urls(sender).isEmpty; highlighted = ok; return ok ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { highlighted = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        let u = urls(sender)
        guard !u.isEmpty else { return false }
        onDrop?(u)
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        guard highlighted else { return }
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 10, dy: 10), xRadius: 14, yRadius: 14)
        path.lineWidth = 3
        path.setLineDash([8, 6], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }
}

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var welcome: WelcomeWindowController?
    private let recentMenu = NSMenu(title: L("menu.openRecent"))

    static func openDocument(_ url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        _ = TimingLog.processStart
        _ = NSDocumentController.shared
        NSApp.mainMenu = buildMainMenu()
        NSWindow.allowsAutomaticWindowTabbing = true
        TimingLog.append(String(format: "[mdview] launch→willFinishLaunching=%.1fms", Date().timeIntervalSince(TimingLog.processStart) * 1000))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(self, selector: #selector(windowsChanged), name: NSWindow.didBecomeKeyNotification, object: nil)
        // 문서 없이 실행됐으면(더블클릭으로 앱만 실행) 시작 창을 띄운다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            if NSDocumentController.shared.documents.isEmpty { self?.showWelcome() }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcome() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    @objc private func windowsChanged(_ n: Notification) {
        // 문서 창이 뜨면 시작 창은 닫는다.
        if let w = n.object as? NSWindow, w.windowController is ViewerWindowController { welcome?.close(); welcome = nil }
    }

    @objc func showWelcome() {
        if welcome == nil { welcome = WelcomeWindowController() }
        welcome?.showWindow(nil)
        welcome?.window?.makeKeyAndOrderFront(nil)
    }

    // MARK: 메뉴

    static func themeMenu() -> NSMenu {
        let m = NSMenu(title: L("menu.theme"))
        for (key, raw) in [("menu.themeSystem", ""), ("menu.themeLight", "light"), ("menu.themeDark", "dark")] {
            let item = NSMenuItem(title: L(key), action: #selector(AppDelegate.mdSetThemeGlobal(_:)), keyEquivalent: "")
            item.representedObject = raw
            m.addItem(item)
        }
        return m
    }

    /// 테마는 창이 없어도 바꿀 수 있게 앱 델리게이트가 받는다.
    @objc func mdSetThemeGlobal(_ sender: NSMenuItem) {
        ViewerSettings.theme = ViewerSettings.Theme(rawValue: sender.representedObject as? String ?? "") ?? .system
        NSApp.appearance = nil
        welcome?.window?.appearance = ViewerSettings.appearance
    }

    @objc func mdToggleAutoReload(_ sender: Any?) { ViewerSettings.autoReload.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(mdSetThemeGlobal(_:)) {
            item.state = (item.representedObject as? String ?? "") == ViewerSettings.theme.rawValue ? .on : .off
        } else if item.action == #selector(mdToggleAutoReload(_:)) {
            item.state = ViewerSettings.autoReload ? .on : .off
        }
        return true
    }

    private func buildMainMenu() -> NSMenu {
        let main = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let m = NSMenu(title: title)
            items.forEach(m.addItem)
            top.submenu = m
            main.addItem(top)
            return top
        }
        func item(_ key: String, _ action: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: L(key), action: action, keyEquivalent: k)
            i.keyEquivalentModifierMask = mods
            return i
        }

        // 앱
        let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: "")
        let servicesMenu = NSMenu(); services.submenu = servicesMenu; NSApp.servicesMenu = servicesMenu
        _ = sub(L("app.name"), [
            item("menu.about", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(), services, .separator(),
            item("menu.hide", #selector(NSApplication.hide(_:)), "h"),
            item("menu.hideOthers", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("menu.showAll", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("menu.quit", #selector(NSApplication.terminate(_:)), "q"),
        ])

        // 파일
        let recent = NSMenuItem(title: L("menu.openRecent"), action: nil, keyEquivalent: "")
        recentMenu.delegate = self
        recent.submenu = recentMenu
        _ = sub(L("menu.file"), [
            item("menu.open", #selector(NSDocumentController.openDocument(_:)), "o"),
            recent,
            .separator(),
            item("menu.close", #selector(NSWindow.performClose(_:)), "w"),
            item("menu.reload", #selector(ViewerWindowController.mdReload(_:)), "r"),
            item("menu.showInFinder", #selector(ViewerWindowController.mdShowInFinder(_:)), "r", [.command, .shift]),
            item("menu.grantFolder", #selector(ViewerWindowController.mdGrantFolder(_:))),
            .separator(),
            item("menu.exportPDF", #selector(ViewerWindowController.mdExportPDF(_:)), "e", [.command, .shift]),
            item("menu.pageSetup", #selector(NSApplication.runPageLayout(_:)), "p", [.command, .shift]),
            item("menu.print", #selector(ViewerWindowController.mdPrint(_:)), "p"),
        ])

        // 편집
        let findMenu = NSMenuItem(title: L("menu.find"), action: nil, keyEquivalent: "")
        let fm = NSMenu(title: L("menu.find"))
        fm.addItem(item("menu.findEllipsis", #selector(ViewerWindowController.mdShowFind(_:)), "f"))
        fm.addItem(item("menu.findNext", #selector(ViewerWindowController.mdFindNext(_:)), "g"))
        fm.addItem(item("menu.findPrev", #selector(ViewerWindowController.mdFindPrevious(_:)), "g", [.command, .shift]))
        fm.addItem(item("menu.useSelectionForFind", #selector(ViewerWindowController.mdUseSelectionForFind(_:)), "e"))
        findMenu.submenu = fm
        _ = sub(L("menu.edit"), [
            item("menu.copy", #selector(NSText.copy(_:)), "c"),
            item("menu.selectAll", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            findMenu,
        ])

        // 보기
        let themeItem = NSMenuItem(title: L("menu.theme"), action: nil, keyEquivalent: "")
        themeItem.submenu = Self.themeMenu()
        let biggerAlt = item("menu.fontBigger", #selector(ViewerWindowController.mdFontBigger(_:)), "=")
        biggerAlt.isHidden = true
        biggerAlt.allowsKeyEquivalentWhenHidden = true
        let sidebar = item("menu.toggleSidebar", #selector(ViewerWindowController.mdToggleSidebar(_:)), "s", [.command, .control])
        let full = item("menu.fullScreen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        _ = sub(L("menu.view"), [
            sidebar,
            .separator(),
            item("menu.fontBigger", #selector(ViewerWindowController.mdFontBigger(_:)), "+"),
            biggerAlt,
            item("menu.fontSmaller", #selector(ViewerWindowController.mdFontSmaller(_:)), "-"),
            item("menu.fontReset", #selector(ViewerWindowController.mdFontReset(_:)), "0"),
            .separator(),
            themeItem,
            item("menu.autoReload", #selector(AppDelegate.mdToggleAutoReload(_:))),
            .separator(),
            full,
        ])

        // 윈도우
        let win = sub(L("menu.window"), [
            item("menu.minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("menu.zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("menu.bringAllToFront", #selector(NSApplication.arrangeInFront(_:))),
        ])
        NSApp.windowsMenu = win.submenu
        let help = sub(L("menu.help"), [])
        NSApp.helpMenu = help.submenu
        return main
    }

    // 최근 사용 항목: NSDocumentController 가 샌드박스용 보안 범위 북마크까지 관리한다.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        for url in NSDocumentController.shared.recentDocumentURLs {
            let i = NSMenuItem(title: url.lastPathComponent, action: #selector(openRecent(_:)), keyEquivalent: "")
            i.representedObject = url
            i.target = self
            i.toolTip = url.path
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            i.image = icon
            menu.addItem(i)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(NSMenuItem(title: L("menu.clearRecent"), action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: ""))
    }

    @objc func openRecent(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { Self.openDocument(url) }
    }
}

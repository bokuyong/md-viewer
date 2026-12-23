import UIKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// Info.plist의 UTImportedTypeDeclarations에도 선언되어 있다.
    static let markdownDoc = UTType("net.daringfireball.markdown") ?? UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
}

/// 앱 첫 화면(마크다운·HTML): 파일 앱과 같은 문서 브라우저(나의 iPhone, iCloud Drive, 다운로드 등).
final class DocumentBrowserViewController: UIDocumentBrowserViewController, UIDocumentBrowserViewControllerDelegate {

    init() {
        super.init(forOpening: [.markdownDoc, .html])
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        allowsDocumentCreation = false
        allowsPickingMultipleItems = false
        browserUserInterfaceStyle = .white
        let library = UIBarButtonItem(title: L("library.title"), image: UIImage(systemName: "star"),
                                      primaryAction: UIAction { [weak self] _ in self?.showLibrary() })
        additionalLeadingNavigationBarButtonItems = [library]
    }

    // MARK: UIDocumentBrowserViewControllerDelegate

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didPickDocumentsAt documentURLs: [URL]) {
        if let url = documentURLs.first { presentDocument(at: url) }
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didImportDocumentAt sourceURL: URL, toDestinationURL destinationURL: URL) {
        presentDocument(at: destinationURL)
    }

    // MARK: 표시

    /// 닫히는 중인 화면이 있으면 다 닫힌 뒤 실행한다(문서를 닫는 순간 다른 앱에서 새 문서가 넘어와도 놓치지 않게).
    private func whenIdle(_ action: @escaping () -> Void) -> Bool {
        guard let closing = presentedViewController, closing.isBeingDismissed,
              let coordinator = closing.transitionCoordinator else { return true }
        coordinator.animate(alongsideTransition: nil) { _ in DispatchQueue.main.async(execute: action) }
        return false
    }

    func presentDocument(at url: URL) {
        guard whenIdle({ [weak self] in self?.presentDocument(at: url) }) else { return }
        // 이미 뷰어가 떠 있으면 그 안에서 문서만 바꾼다.
        if let nav = presentedViewController as? UINavigationController,
           let viewer = nav.viewControllers.first as? ViewerViewController {
            viewer.open(url, pushHistory: false)
            return
        }
        let show = { [weak self] in
            guard let self else { return }
            let viewer = ViewerViewController(url: url)
            let nav = UINavigationController(rootViewController: viewer)
            nav.modalPresentationStyle = .fullScreen
            self.present(nav, animated: true)
        }
        if let presented = presentedViewController {
            presented.dismiss(animated: false, completion: show)
        } else {
            show()
        }
    }

    private func showLibrary() {
        let view = LibraryView(onOpen: { [weak self] url in
            self?.presentDocument(at: url)
        })
        let host = UIHostingController(rootView: view)
        host.modalPresentationStyle = .formSheet
        present(host, animated: true)
    }
}

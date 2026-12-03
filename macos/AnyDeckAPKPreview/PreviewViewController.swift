import AppKit
import Quartz
import SwiftUI

/// Finder 的 view-based Quick Look 入口。并发切换文件时仅发布当前请求的视图。
final class PreviewViewController: NSViewController, QLPreviewingController {
    private static let queue = DispatchQueue(label: "com.github.anydeck.apk-preview", qos: .userInitiated)
    private var request: PreviewReader?
    private lazy var content = NSHostingView(rootView: AnyView(ProgressView()))

    override func loadView() {
        preferredContentSize = NSSize(width: 1120, height: 740)
        content.frame = NSRect(origin: .zero, size: preferredContentSize)
        view = content
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        request?.cancel()
        let reader = PreviewReader()
        request = reader
        Self.queue.async { [weak self] in
            let result = Result { try reader.read(url) }
            DispatchQueue.main.async {
                guard let self = self, self.request === reader, !reader.isCancelled else {
                    handler(CocoaError(.userCancelled))
                    return
                }
                let retry = { [weak self] in
                    self?.content.rootView = AnyView(ProgressView())
                    self?.preparePreviewOfFile(at: url) { _ in }
                }
                switch result {
                case .success(let document):
                    self.content.rootView = AnyView(APKPreviewView(document: document, reload: retry,
                        openInAnyDeck: { done in Self.openInHost(url, completion: done) }).id(ObjectIdentifier(reader)))
                case .failure(let error):
                    self.content.rootView = AnyView(VStack(spacing: 14) {
                        Text(previewText("title")).font(.headline)
                        Text(error.localizedDescription)
                        Button(previewText("reload"), action: retry)
                    }.padding())
                }
                handler(nil)
            }
        }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        request?.cancel()
    }

    deinit { request?.cancel() }

    /// 明确打开包含本扩展的 AnyDeck，即使用户为 APK 选择了其他默认应用也能交接正确。
    private static func openInHost(_ url: URL, completion: @escaping (Error?) -> Void) {
        let app = Bundle(for: self).bundleURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard app.pathExtension == "app" else {
            completion(PreviewReader.Failure(key: "openFailed"))
            return
        }
        let access = url.startAccessingSecurityScopedResource()
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init()) { _, error in
            if access { url.stopAccessingSecurityScopedResource() }
            DispatchQueue.main.async { completion(error) }
        }
    }
}

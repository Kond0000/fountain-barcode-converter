import SwiftUI
import WebKit
import UniformTypeIdentifiers

struct LabelWebView: UIViewRepresentable {
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(BundledWebAssets(), forURLScheme: "labelprint")
        configuration.userContentController.addScriptMessageHandler(context.coordinator, contentWorld: .page, name: "ipad")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        if #available(iOS 16.4, *) { view.isInspectable = _isDebugAssertConfiguration() }
        view.load(URLRequest(url: URL(string: "labelprint://app/index.html")!))
        return view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "ipad", contentWorld: .page)
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandlerWithReply {
        private let printer = LabelPrinter()
        private var sharing = false

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping (Any?, String?) -> Void) {
            guard message.frameInfo.isMainFrame, trusted(message.frameInfo.request.url),
                  let payload = message.body as? [String: Any] else {
                replyHandler(nil, "アプリ内の画面から操作してください。")
                return
            }
            if payload["action"] as? String == "shareFile" {
                share(payload, from: message.webView, reply: replyHandler)
            } else {
                Task {
                    do { replyHandler(try await printer.handle(payload), nil) }
                    catch { replyHandler(nil, error.localizedDescription) }
                }
            }
        }

        private func trusted(_ url: URL?) -> Bool { url?.scheme == "labelprint" && url?.host == "app" }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            // Blob PDFs are allowed only in child frames, never as an app/bridge origin.
            decisionHandler(trusted(url) || (action.targetFrame?.isMainFrame == false && ["blob", "about"].contains(url.scheme ?? ""))
                ? .allow : .cancel)
        }

        private func share(_ payload: [String: Any], from view: WKWebView?, reply: @escaping (Any?, String?) -> Void) {
            guard !sharing, let name = payload["fileName"] as? String, name.utf8.count <= 220,
                  !name.contains("/"), !name.contains("\\"), !name.hasPrefix("."),
                  ["pdf", "zip"].contains((name as NSString).pathExtension.lowercased()),
                  let base64 = payload["base64"] as? String, base64.utf8.count <= 90_000_000,
                  let data = Data(base64Encoded: base64), data.count <= 64 * 1024 * 1024,
                  let root = view?.window?.rootViewController else {
                reply(nil, "保存画面を開けません。ファイル名・容量と、他の画面が開いていないか確認してください。")
                return
            }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let file = directory.appendingPathComponent(name)
                try data.write(to: file, options: .atomic)
                let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
                sheet.popoverPresentationController?.sourceView = view
                sheet.popoverPresentationController?.sourceRect = CGRect(x: (view?.bounds.midX ?? 0), y: (view?.bounds.midY ?? 0), width: 1, height: 1)
                sheet.completionWithItemsHandler = { [weak self] _, completed, _, error in
                    try? FileManager.default.removeItem(at: directory)
                    self?.sharing = false
                    reply(error == nil ? ["completed": completed] : nil, error?.localizedDescription)
                }
                sharing = true
                var presenter = root
                while let presented = presenter.presentedViewController { presenter = presented }
                presenter.present(sheet, animated: true)
            } catch { reply(nil, "ファイルを保存できませんでした。端末の空き容量を確認してください。") }
        }
    }
}

private final class BundledWebAssets: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "app", let root = Bundle.main.url(forResource: "Web", withExtension: nil) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let file = root.appendingPathComponent(url.path == "/" ? "index.html" : String(url.path.dropFirst()))
            .standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(root.standardizedFileURL.resolvingSymlinksInPath().path + "/"),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist)); return
        }
        let types = ["js": "text/javascript", "css": "text/css", "html": "text/html", "svg": "image/svg+xml"]
        let mime = types[file.pathExtension] ?? UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }
    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

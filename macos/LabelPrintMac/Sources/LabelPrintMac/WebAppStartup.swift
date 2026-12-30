import AppKit
import WebKit

/// Check the initial screen only. Reloading a running session could discard an open CSV.
@MainActor
final class WebAppStartup: NSObject {
  let container = NSView()
  private let makeBrowser: () -> WKWebView
  private let message = NSTextField(labelWithString: "LABEL PRINT を起動しています…")
  private let retry = NSButton(title: "再読み込み", target: nil, action: nil)
  private let cover = NSBox()
  private var pending: WKWebView?
  private var timeout: DispatchWorkItem?
  private var retries = 0
  private var pageURL: URL?

  init(makeBrowser: @escaping () -> WKWebView) {
    self.makeBrowser = makeBrowser
    super.init()
    retry.target = self
    retry.action = #selector(restart)
    retry.isHidden = true
    let stack = NSStackView(views: [message, retry])
    stack.orientation = .vertical
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    cover.boxType = .custom
    cover.borderWidth = 0
    cover.fillColor = .windowBackgroundColor
    cover.frame = container.bounds
    cover.autoresizingMask = [.width, .height]
    container.addSubview(cover)
    cover.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
    ])
  }

  func start(_ url: URL) {
    pageURL = url
    load(url)
  }

  @objc private func restart() {
    guard let pageURL else { return }
    retries = 0
    retry.isHidden = true
    message.stringValue = "LABEL PRINT を起動しています…"
    load(pageURL)
  }

  private func load(_ url: URL) {
    let browser = makeBrowser()
    pending = browser
    browser.frame = container.bounds
    browser.autoresizingMask = [.width, .height]
    container.addSubview(browser, positioned: .below, relativeTo: cover)
    browser.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
    // A stuck WebKit process may never call the JS or snapshot completion handler.
    let deadline = DispatchWorkItem { [weak self, weak browser] in
      guard let self, let browser, self.pending === browser else { return }
      self.failed(browser)
    }
    timeout = deadline
    DispatchQueue.main.asyncAfter(deadline: .now() + 12, execute: deadline)
    checkSoon(browser)
  }

  private func checkSoon(_ browser: WKWebView) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self, weak browser] in
      guard let self, let browser, self.pending === browser else { return }
      if browser.isLoading {
        self.checkSoon(browser)
        return
      }
      // HTML and scripts can finish loading while the React root is still empty.
      browser.evaluateJavaScript("!!document.querySelector('#root main button')?.offsetWidth") {
        [weak self, weak browser] result, _ in
        guard let self, let browser, self.pending === browser else { return }
        guard result as? Bool == true else {
          self.checkSoon(browser)
          return
        }
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = 240
        config.afterScreenUpdates = true
        browser.takeSnapshot(with: config) { [weak self, weak browser] image, _ in
          guard let self, let browser, self.pending === browser else { return }
          guard let image, Self.hasVisibleContent(image) else {
            self.checkSoon(browser)
            return
          }
          self.timeout?.cancel()
          self.timeout = nil
          self.pending = nil
          self.cover.removeFromSuperview()
          browser.window?.makeFirstResponder(browser)
          NSLog("LABEL PRINT: startup screen ready (retries: %d)", self.retries)
        }
      }
    }
  }

  // A uniform white or dark frame can also occur with a populated DOM.
  static func hasVisibleContent(_ image: NSImage) -> Bool {
    guard let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
    var samples = [UInt8](repeating: 0, count: 160 * 100)
    let drawn = samples.withUnsafeMutableBytes { bytes in
      guard let context = CGContext(data: bytes.baseAddress, width: 160, height: 100, bitsPerComponent: 8,
        bytesPerRow: 160, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.draw(pixels, in: CGRect(x: 0, y: 0, width: 160, height: 100))
      return true
    }
    guard drawn, let light = samples.max(), let dark = samples.min() else { return false }
    return light - dark > 24
  }

  func failed(_ browser: WKWebView) {
    guard pending === browser else { return }
    stop()
    browser.removeFromSuperview()
    if retries < 2, let pageURL {
      retries += 1
      NSLog("LABEL PRINT: recreating startup web view (%d)", retries)
      message.stringValue = "画面を読み込み直しています…"
      load(pageURL)
    } else {
      message.stringValue = "画面を表示できませんでした。もう一度お試しください。"
      retry.isHidden = false
    }
  }

  func stop() {
    timeout?.cancel()
    timeout = nil
    pending?.navigationDelegate = nil
    pending?.stopLoading()
    pending = nil
  }
}

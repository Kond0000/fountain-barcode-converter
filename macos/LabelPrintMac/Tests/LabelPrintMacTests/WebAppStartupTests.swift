import WebKit
import XCTest
@testable import LabelPrintMac

@MainActor
private final class TestBrowser: WKWebView {
  var html = ""

  override func load(_ request: URLRequest) -> WKNavigation? {
    loadHTMLString(html, baseURL: request.url)
  }
}

final class WebAppStartupTests: XCTestCase {
  private let url = URL(string: "http://127.0.0.1:47831/index.html")!

  @MainActor
  func testRecoversFromBlankFirstFrameAndLeavesWorkingSessionAlone() async throws {
    _ = NSApplication.shared
    var attempts = 0
    let startup = WebAppStartup {
      attempts += 1
      let browser = TestBrowser()
      let style = attempts == 1 ? "opacity:0" : "background:black;color:white"
      browser.html = "<div id='root'><main><button style='width:500px;height:200px;\(style)'>CSV</button></main></div>"
      return browser
    }
    startup.container.frame = NSRect(x: 0, y: 0, width: 1000, height: 700)
    startup.start(url)
    defer { startup.stop() }
    for _ in 0..<100 {
      if startup.container.subviews.count == 1 { break }
      try await Task.sleep(nanoseconds: 200_000_000)
    }
    XCTAssertEqual(attempts, 2)
    XCTAssertEqual(startup.container.subviews.count, 1)
    let ready = try XCTUnwrap(startup.container.subviews.first as? WKWebView)
    startup.failed(ready)
    XCTAssertEqual(attempts, 2)
    XCTAssertTrue(ready.superview === startup.container)
  }

  @MainActor
  func testStopsAfterTwoRetriesAndIgnoresFailuresFromReplacedViews() throws {
    _ = NSApplication.shared
    var views: [WKWebView] = []
    let startup = WebAppStartup {
      let browser = TestBrowser()
      views.append(browser)
      return browser
    }
    startup.start(url)
    defer { startup.stop() }
    startup.failed(views[0])
    startup.failed(views[0])
    XCTAssertEqual(views.count, 2)
    startup.failed(views[1])
    startup.failed(views[2])
    XCTAssertEqual(views.count, 3)
    XCTAssertTrue(views.allSatisfy { $0.superview == nil })
    XCTAssertNotNil(startup.container.subviews.first as? NSBox)
  }
}

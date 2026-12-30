import XCTest
import WebKit
import SwiftUI
@testable import LabelPrint

@MainActor final class LabelPrintTests: XCTestCase {
    private var suite: String!
    private var defaults: UserDefaults!
    override func setUp() async throws {
        suite = "labelprint.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func printer() -> LabelPrinter {
        defaults.set("test-printer", forKey: "labelprint.bluetoothPrinterID")
        return LabelPrinter(defaults: defaults)
    }
    private func imagePayload(jobID: String, copies: Int = 1, declaredWidth: Int = 464) -> [String: Any] {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 464, height: 160), format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 464, height: 160))
            UIColor.black.setFill(); context.fill(CGRect(x: 12, y: 12, width: 100, height: 100))
        }
        return ["action": "addPrintImage", "jobId": jobID, "width": declaredWidth, "height": 160,
                "copies": copies, "png": image.pngData()!.base64EncodedString()]
    }

    func testRequiresSelectionAndRejectsBooleanCounts() async throws {
        let unselected = LabelPrinter(defaults: defaults)
        do { _ = try await unselected.handle(["action": "beginPrint", "total": 1]); XCTFail("No printer selected") } catch {}
        let service = printer()
        for total: Any in [true, 0, 1.5, 10_001] {
            do { _ = try await service.handle(["action": "beginPrint", "total": total]); XCTFail("Invalid total") } catch {}
        }
    }

    func testRejectsResizedOrExcessImagesAndIncompleteCommit() async throws {
        let service = printer()
        let id = try await service.handle(["action": "beginPrint", "total": 2])["jobId"] as! String
        do { _ = try await service.handle(imagePayload(jobID: id, declaredWidth: 463)); XCTFail("Would resize barcode") } catch {}
        do { _ = try await service.handle(imagePayload(jobID: id, copies: 3)); XCTFail("Exceeds total") } catch {}
        _ = try await service.handle(imagePayload(jobID: id))
        do { _ = try await service.handle(["action": "commitPrint", "jobId": id]); XCTFail("Incomplete job") } catch {}
        let state = try await service.handle(["action": "printStatus", "jobId": id])
        XCTAssertEqual(state["status"] as? String, "staging")
        XCTAssertEqual(state["completed"] as? Int, 0)
        _ = try await service.handle(["action": "discardPrint", "jobId": id])
        do { _ = try await service.handle(["action": "printStatus", "jobId": id]); XCTFail("Discarded job") } catch {}
    }

    func testReloadDiscardsUncommittedUpload() async throws {
        let service = printer()
        _ = try await service.handle(["action": "beginPrint", "total": 1])
        _ = try await service.handle(["action": "printers"])
        _ = try await service.handle(["action": "beginPrint", "total": 1])
    }

    func testBundledWebAppImportsCSVAndCreatesPDF() async throws {
        let controller = UIHostingController(rootView: LabelWebView())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 820, height: 1180))
        window.rootViewController = controller; window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func findWeb(_ view: UIView) -> WKWebView? {
            if let web = view as? WKWebView { return web }
            return view.subviews.lazy.compactMap { findWeb($0) }.first
        }
        controller.view.layoutIfNeeded()
        var web: WKWebView?
        for _ in 0..<100 {
            web = findWeb(controller.view)
            if web != nil { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        let browser = try XCTUnwrap(web)
        func waitForText(_ text: String) async throws {
            for _ in 0..<150 {
                if let value = try? await browser.evaluateJavaScript("document.body.innerText"), String(describing: value).contains(text) { return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            XCTFail("Missing text: \(text)")
        }
        try await waitForText("CSVファイルを選択")
        XCTAssertEqual(browser.url?.absoluteString, "labelprint://app/index.html")
        let state = try await browser.callAsyncJavaScript("return await window.webkit.messageHandlers.ipad.postMessage({action:'printers'});", arguments: [:], in: nil, contentWorld: .page) as? [String: Any]
        XCTAssertNotNil(state?["printers"])
        _ = try await browser.evaluateJavaScript("""
        (() => {
          const file = new File(['商品コード,商品名,価格\\n1234567890128,iPad検証商品,1200\\n'], 'ipad-test.csv', {type:'text/csv'});
          const files = new DataTransfer(); files.items.add(file);
          const input = document.querySelector('input[type=file]'); input.files = files.files;
          input.dispatchEvent(new Event('change', {bubbles:true})); return true;
        })()
        """)
        try await waitForText("iPad検証商品")
        _ = try await browser.evaluateJavaScript("(() => { Array.from(document.querySelectorAll('button')).find(b=>b.textContent==='PDFを確認').click(); return true; })()")
        try await waitForText("PDFプレビュー")
        var hasPDF = false
        for _ in 0..<100 {
            if let value = try? await browser.callAsyncJavaScript("const frame=document.querySelector('#pdf-preview-frame'); if(!frame?.src.startsWith('blob:')) return false; const bytes=new Uint8Array(await (await fetch(frame.src.split('#')[0])).arrayBuffer()); return String.fromCharCode(...bytes.slice(0,4))==='%PDF';", arguments: [:], in: nil, contentWorld: .page) as? Bool, value {
                hasPDF = true; break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        XCTAssertTrue(hasPDF, "Actual generated PDF is readable from the bundled app")
    }
}

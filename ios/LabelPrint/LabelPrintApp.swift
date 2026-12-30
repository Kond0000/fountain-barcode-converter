import SwiftUI
import StarIO10

@main struct LabelPrintApp: App {
    init() { StarIO10DiagInfoUpload.shared.isEnabled = false }
    var body: some Scene {
        WindowGroup { LabelWebView().preferredColorScheme(.light) }
    }
}

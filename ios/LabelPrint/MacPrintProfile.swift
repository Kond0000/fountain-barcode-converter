import Foundation

// Reference: the installed Star MCL32 PPD and mclabel3-print-example.sh.
// A local, offline rastertostarm run confirmed these per-document bytes.
enum MacPrintProfile {
    static let minimumWidthDots = 120 // 15 mm
    static let maximumWidthDots = 576 // 72 mm printable area; roll paper can be 80 mm
    static let topMarginMm = 3.0
    static let monochromeThreshold = 128
    static let standardDensityAndLowSpeed = Data([0x1b, 0x1e, 0x64, 0x33, 0x1b, 0x1e, 0x72, 0x32])

    @MainActor static func waitForPaperRemoval(
        isPaperPresent: () async throws -> Bool,
        onWaiting: () -> Void,
        pause: () async throws -> Void = { try await Task.sleep(nanoseconds: 500_000_000) },
        maximumWaits: Int = 600
    ) async throws {
        var waits = 0
        while try await isPaperPresent() {
            guard waits < maximumWaits else { throw PaperRemovalTimeout() }
            onWaiting()
            waits += 1
            try await pause()
        }
    }
}

private struct PaperRemovalTimeout: LocalizedError {
    var errorDescription: String? {
        "ラベルの取り除きを確認できなかったため、次のラベルを送信せず停止しました。排出口のラベルを取り除いてください。"
    }
}

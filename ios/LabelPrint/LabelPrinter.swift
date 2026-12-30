import UIKit
import StarIO10

enum LabelPrintError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

@MainActor final class PrinterDiscovery: NSObject, StarDeviceDiscoveryManagerDelegate {
    private var manager: (any StarDeviceDiscoveryManager)?
    private var continuation: CheckedContinuation<[StarPrinter], Error>?
    private var found: [StarPrinter] = []
    private var deadline: Task<Void, Never>?
    private var connection = LabelPrinterConnection.bluetooth

    func find(_ connection: LabelPrinterConnection) async throws -> [StarPrinter] {
        self.connection = connection
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            do {
                let manager = try StarDeviceDiscoveryManagerFactory.create(interfaceTypes: [connection == .lan ? .lan : .bluetooth])
                self.manager = manager
                manager.discoveryTime = connection == .lan ? 5000 : 2000
                manager.delegate = self
                try manager.startDiscovery()
                deadline = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                    guard !Task.isCancelled else { return }
                    self?.finish(error: LabelPrintError.message("検索がタイムアウトしました。\(Self.connectionHelp(connection))"))
                }
            } catch { finish(error: LabelPrintError.message("\(connection.label)の検索を開始できません。\(Self.connectionHelp(connection))")) }
        }
    }
    nonisolated func manager(_ manager: any StarDeviceDiscoveryManager, didFind printer: StarPrinter) {
        Task { @MainActor in
            guard self.continuation != nil, printer.information?.model == .mC_Label3,
                  printer.connectionSettings.interfaceType == (self.connection == .lan ? .lan : .bluetooth),
                  !self.found.contains(where: { $0.connectionSettings.identifier == printer.connectionSettings.identifier }) else { return }
            self.found.append(printer)
        }
    }
    nonisolated func managerDidFinishDiscovery(_ manager: any StarDeviceDiscoveryManager) {
        Task { @MainActor in self.finish() }
    }
    private func finish(error: Error? = nil) {
        guard let continuation else { return }
        self.continuation = nil
        deadline?.cancel()
        manager?.delegate = nil
        manager?.stopDiscovery()
        if let error { continuation.resume(throwing: error) }
        else { continuation.resume(returning: found) }
    }
    static func connectionHelp(_ connection: LabelPrinterConnection) -> String {
        connection == .lan
            ? "USB-CのLANアダプターとLANケーブルで、iPadとプリンターを同じLANへ接続してください。LABEL PRINTのローカルネットワーク利用も許可してください。"
            : "iPadのBluetooth設定でペアリングし、LABEL PRINTのBluetooth利用を許可してください。USB-Cで充電する場合は、プリンターのUSB-C機能を「給電専用」に設定してください。"
    }
}

@MainActor final class LabelPrinter {
    private struct ImagePage { let file: URL; let width: Int; let height: Int; let copies: Int }
    private struct Job {
        let id: String; let total: Int; let selection: LabelPrinterSelection; let directory: URL
        var pages: [ImagePage] = []; var prepared = 0; var completed = 0; var byteCount = 0
        var status = "staging"; var message = "ラベルを準備しています。"
    }
    private let preferences: LabelPrinterPreferences
    private var printers: [[String: String]] = []
    private var operating = false
    private var job: Job?

    init(defaults: UserDefaults = .standard) { self.preferences = LabelPrinterPreferences(defaults: defaults) }

    func handle(_ payload: [String: Any]) async throws -> [String: Any] {
        guard let action = payload["action"] as? String else { throw fault("操作が不正です。") }
        if action == "printStatus" {
            try requireJob(payload)
            return ["status": job!.status, "completed": job!.completed, "total": job!.total, "message": job!.message]
        }
        if action == "discardPrint" {
            try requireJob(payload)
            if job?.status == "staging" { removeStaging(); job = nil }
            return ["accepted": true]
        }
        guard !operating else { throw fault("プリンターを操作中です。完了するまでお待ちください。") }
        operating = true
        defer { operating = false }
        switch action {
        case "printers":
            // A page reload may abandon an upload, but can never restart a committed job.
            if job?.status == "staging" { removeStaging(); job = nil }
            return printerState()
        case "discoverPrinters":
            try requireIdle()
            let connection = preferences.connection
            let discovery = PrinterDiscovery()
            printers = try await discovery.find(connection).map {
                let address = connection == .lan ? $0.information?.detail.lan.ipAddress : nil
                return ["id": $0.connectionSettings.identifier,
                        "name": "mC-Label3 · \(address ?? $0.connectionSettings.identifier)"]
            }
            return printerState()
        case "setConnection":
            try requireIdle()
            guard let value = payload["connection"] as? String,
                  let connection = LabelPrinterConnection(rawValue: value) else { throw fault("LANまたはBluetoothを選択してください。") }
            preferences.setConnection(connection)
            printers = []
            return printerState()
        case "selectPrinter":
            try requireIdle()
            guard let id = payload["id"] as? String else { throw fault("プリンターを選択してください。") }
            guard id.isEmpty || printers.contains(where: { $0["id"] == id }) else { throw fault("検索したmC-Label3を選択してください。") }
            preferences.select(id)
            return printerState()
        case "checkPrinter":
            try requireIdle()
            let selection = try selectedPrinter()
            let device = try await openSelected(selection)
            await device.close()
            return ["ready": true, "connection": selection.connection.rawValue]
        case "beginPrint":
            try requireIdle()
            guard let total = integer(payload["total"]), (1...10_000).contains(total) else { throw fault("印刷枚数は1〜10,000枚にしてください。") }
            let selection = try selectedPrinter()
            let id = UUID().uuidString
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("labelprint-\(id)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            removeStaging()
            job = Job(id: id, total: total, selection: selection, directory: directory)
            return ["jobId": id]
        case "addPrintImage":
            try requireJob(payload)
            guard job?.status == "staging", let width = integer(payload["width"]),
                  (MacPrintProfile.minimumWidthDots...MacPrintProfile.maximumWidthDots).contains(width),
                  let height = integer(payload["height"]), (1...16_000).contains(height),
                  let copies = integer(payload["copies"]), (1...999).contains(copies),
                  let png = payload["png"] as? String, png.utf8.count <= 12_000_000,
                  let data = Data(base64Encoded: png), data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
                  let image = UIImage(data: data, scale: 1), image.cgImage?.width == width, image.cgImage?.height == height,
                  job!.prepared + copies <= job!.total, job!.byteCount + data.count <= 128 * 1024 * 1024 else {
                throw fault("ラベル画像の寸法・容量・枚数が不正です。商品を分けるか印字幅を15〜72mmに設定してください。")
            }
            let file = job!.directory.appendingPathComponent("\(job!.pages.count).png")
            try data.write(to: file, options: .atomic)
            job!.pages.append(ImagePage(file: file, width: width, height: height, copies: copies))
            job!.prepared += copies
            job!.byteCount += data.count
            return ["accepted": true]
        case "commitPrint":
            try requireJob(payload)
            // Idempotent: a repeated commit must never send the labels twice.
            if job!.status != "staging" { return ["accepted": true] }
            guard job!.prepared == job!.total else { throw fault("ラベルの準備枚数が一致しません。印刷は開始していません。") }
            job!.status = "printing"
            UIApplication.shared.isIdleTimerDisabled = true
            Task { await executeJob() }
            return ["accepted": true]
        default: throw fault("対応していない操作です。")
        }
    }

    private func executeJob() async {
        guard let current = job else { return }
        defer { UIApplication.shared.isIdleTimerDisabled = false; try? FileManager.default.removeItem(at: current.directory) }
        var device: StarPrinter?
        var sending = false
        var failureMessage: String?
        do {
            let opened = try await openSelected(current.selection)
            device = opened
            for page in current.pages {
                guard let image = UIImage(contentsOfFile: page.file.path), image.cgImage?.width == page.width,
                      image.cgImage?.height == page.height else { throw fault("印刷画像を読み込めませんでした。") }
                let parameter = StarXpandCommand.Printer.ImageParameter(image: image, width: page.width)
                    .setEffectDiffusion(false).setThreshold(MacPrintProfile.monochromeThreshold)
                let document = StarXpandCommand.DocumentBuilder()
                    .settingTopMargin(MacPrintProfile.topMarginMm)
                    .settingHoldPrint(StarXpandCommand.Printer.HoldPrintParameter(enable: true))
                    .settingBlackMark(StarXpandCommand.Printer.BlackMarkParameter().setEnable(false))
                    .settingLabel(StarXpandCommand.Printer.LabelParameter().setEnable(false))
                    .settingPrintableArea(Double(page.width) / 8.0)
                    .addRaw(MacPrintProfile.standardDensityAndLowSpeed)
                    .addPrinter(StarXpandCommand.PrinterBuilder().styleAlignment(.left)
                        .actionPrintImage(parameter).actionCut(.partial))
                let command = StarXpandCommand.StarXpandCommandBuilder().addDocument(document).getCommands()
                for _ in 0..<page.copies {
                    try await MacPrintProfile.waitForPaperRemoval(isPaperPresent: {
                        let status = try await opened.getStatus()
                        try self.check(status)
                        return status.detail.paperPresent == true
                    }, onWaiting: {
                        self.job!.message = "排出口のラベルを取り除いてください（\(self.job!.completed)/\(current.total)枚送信済み）"
                    })
                    job!.message = "印刷中（\(job!.completed)/\(current.total)枚送信済み）"
                    sending = true
                    try await opened.print(command: command)
                    sending = false
                    job!.completed += 1
                }
            }
        } catch {
            // The SDK explicitly reports a held label before printing. Distinguish
            // that refusal from communication/printing failures with unknown output.
            if case StarIO10Error.unprintable(_, .printerHoldingPaper, _) = error {
                sending = false
            }
            let count = job!.completed
            let detail: String
            if case StarIO10Error.unprintable(_, .printerHoldingPaper, _) = error {
                detail = "排出口のラベルが残っているため、次のラベルの印刷を開始できませんでした。ラベルを取り除いてください。"
            } else { detail = error.localizedDescription }
            failureMessage = sending
                ? "\(count)枚の送信後、次のラベルの送信中に通信が止まりました。最後の1枚は結果不明です。出力済みラベルを確認してから、残りだけを選んで印刷してください。自動再送は行いません。"
                : "\(count)/\(current.total)枚を送信済みです。\(detail) 出力済みラベルを確認してから残りだけを印刷してください。"
        }
        if let device { await device.close() }
        job!.status = failureMessage == nil ? "completed" : "failed"
        job!.message = failureMessage ?? "\(current.total)枚を\(current.selection.connection.label)でmC-Label3へ送信しました。"
    }

    private func openSelected(_ selection: LabelPrinterSelection) async throws -> StarPrinter {
        let settings = StarConnectionSettings(interfaceType: selection.connection == .lan ? .lan : .bluetooth,
                                              identifier: selection.identifier, autoSwitchInterface: false)
        let printer = StarPrinter(settings)
        printer.openTimeout = 8000; printer.getStatusTimeout = 5000; printer.printTimeout = 30_000
        do {
            try await printer.open()
            guard printer.information?.model == .mC_Label3 else { throw fault("接続先がmC-Label3ではありません。印刷先を選び直してください。") }
            try check(try await printer.getStatus())
            return printer
        } catch {
            await printer.close()
            if error is LabelPrintError { throw error }
            throw fault("mC-Label3と\(selection.connection.label)で接続できません。電源と他端末の使用状況を確認してください。\(PrinterDiscovery.connectionHelp(selection.connection))")
        }
    }
    private func check(_ status: StarPrinterStatus) throws {
        if status.coverOpen { throw fault("プリンターのカバーを閉じてください。") }
        if status.paperEmpty { throw fault("プリンターの用紙を補充してください。") }
        if status.hasError { throw fault("プリンターにエラーがあります。用紙詰まりなどを確認してください。") }
    }
    private func printerState() -> [String: Any] {
        let selected = preferences.selected.map { selection in
            printers.first(where: { $0["id"] == selection.identifier }) ?? ["id": selection.identifier, "name": "mC-Label3 · \(selection.identifier)"]
        }
        return ["connection": preferences.connection.rawValue, "printers": printers, "selectedPrinter": selected as Any? ?? NSNull()]
    }
    private func selectedPrinter() throws -> LabelPrinterSelection {
        guard let selection = preferences.selected else { throw fault("画面上部でmC-Label3を検索して印刷先を保存してください。") }
        return selection
    }
    private func requireIdle() throws {
        if let job, ["staging", "printing"].contains(job.status) { throw fault("ラベルを準備・印刷中です。完了するまでお待ちください。") }
    }
    private func requireJob(_ payload: [String: Any]) throws {
        guard let id = payload["jobId"] as? String, job?.id == id else { throw fault("印刷状況を確認できません。出力済みラベルを確認してから再操作してください。") }
    }
    private func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite, number.doubleValue.rounded() == number.doubleValue,
              number.doubleValue >= 0, number.doubleValue <= 100_000 else { return nil }
        return number.intValue
    }
    private func removeStaging() { if let job { try? FileManager.default.removeItem(at: job.directory) } }
    private func fault(_ message: String) -> LabelPrintError { .message(message) }
}

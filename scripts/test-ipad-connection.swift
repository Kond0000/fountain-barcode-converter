import Foundation

@main struct PrinterConnectionTests {
    @MainActor static func main() async throws {
        let suite = "labelprint.connection.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var count = 0
        func check(_ condition: @autoclosure () -> Bool, _ message: String) {
            guard condition() else { fatalError(message) }
            count += 1
        }

        let preferences = LabelPrinterPreferences(defaults: defaults)
        check(preferences.connection == .bluetooth, "New installs must default to Bluetooth")
        check(preferences.selected == nil, "New installs must require a printer selection")
        defaults.set("legacy-BT", forKey: "labelprint.bluetoothPrinterID")
        check(preferences.selected?.identifier == "legacy-BT", "Keep the previous Bluetooth selection")
        preferences.setConnection(.lan)
        check(preferences.selected == nil, "LAN must not reuse a saved Bluetooth identifier")
        preferences.select("00:11:62:00:00:01")
        let stagedSelection = preferences.selected
        let restoredLAN = LabelPrinterPreferences(defaults: defaults)
        check(restoredLAN.connection == .lan, "After setup, preserve an explicit LAN choice on relaunch")
        preferences.setConnection(.bluetooth)
        check(preferences.selected?.identifier == "legacy-BT", "Keep the previous Bluetooth selection")
        preferences.select("BT-new")
        check(stagedSelection?.connection == .lan && stagedSelection?.identifier == "00:11:62:00:00:01",
              "A captured print job must keep its original transport and identifier")
        let restored = LabelPrinterPreferences(defaults: defaults)
        check(restored.connection == .bluetooth && restored.selected?.identifier == "BT-new", "Persist the chosen transport")
        preferences.setConnection(.lan)
        check(preferences.selected?.identifier == "00:11:62:00:00:01", "Restore the LAN printer independently")
        preferences.select("")
        check(preferences.selected == nil, "Clearing the LAN selection must work")
        preferences.setConnection(.bluetooth)
        check(preferences.selected?.identifier == "BT-new", "Clearing LAN must not clear Bluetooth")
        defaults.set("usb", forKey: "labelprint.printerConnection")
        check(preferences.connection == .bluetooth, "Invalid preferences must never enable unsupported USB printing")

        defaults.removeObject(forKey: "labelprint.usbCChargingBluetoothSetup")
        defaults.set("lan", forKey: "labelprint.printerConnection")
        defaults.set("saved-LAN", forKey: "labelprint.lanPrinterID")
        let upgraded = LabelPrinterPreferences(defaults: defaults)
        check(upgraded.connection == .bluetooth && upgraded.selected?.identifier == "BT-new",
              "Upgrade from the LAN build to the selected Bluetooth setup and restore its printer")
        upgraded.setConnection(.lan)
        check(upgraded.selected?.identifier == "saved-LAN", "The one-time migration must preserve the LAN printer")

        var presence = [true, true, false]
        var events: [String] = []
        try await MacPrintProfile.waitForPaperRemoval(isPaperPresent: {
            events.append("status"); return presence.removeFirst()
        }, onWaiting: { events.append("wait") }, pause: { events.append("pause") })
        events.append("send")
        check(events == ["status", "wait", "pause", "status", "wait", "pause", "status", "send"],
              "Never send the next label until the previous label is removed")
        var sent = false
        do {
            try await MacPrintProfile.waitForPaperRemoval(isPaperPresent: { true }, onWaiting: {}, pause: {}, maximumWaits: 2)
            sent = true
        } catch {}
        check(!sent, "A held label must eventually stop the job without sending another copy")
        enum Offline: Error { case disconnected }
        do {
            try await MacPrintProfile.waitForPaperRemoval(isPaperPresent: { throw Offline.disconnected }, onWaiting: {}, pause: {})
            sent = true
        } catch Offline.disconnected {} catch { fatalError("Lost the original connection error") }
        check(!sent, "A connection error during the removal wait must not send a label")
        if CommandLine.arguments.count > 1 {
            let driverOutput = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
            check(driverOutput.range(of: MacPrintProfile.standardDensityAndLowSpeed) != nil,
                  "The density and speed bytes must match actual offline Mac driver output")
        }
        print("iPad connection and paper handling: \(count) checks passed")
    }
}

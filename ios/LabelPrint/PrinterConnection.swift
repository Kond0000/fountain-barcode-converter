import Foundation

enum LabelPrinterConnection: String {
    case lan, bluetooth
    var label: String { self == .lan ? "LAN" : "Bluetooth" }
    var selectionKey: String { self == .lan ? "labelprint.lanPrinterID" : "labelprint.bluetoothPrinterID" }
}

struct LabelPrinterSelection: Equatable {
    let connection: LabelPrinterConnection
    let identifier: String
}

struct LabelPrinterPreferences {
    let defaults: UserDefaults
    private let connectionKey = "labelprint.printerConnection"
    private let bluetoothSetupKey = "labelprint.usbCChargingBluetoothSetup"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // Apply the selected USB-C charging + Bluetooth setup once, including
        // upgrades from the LAN build. Later explicit LAN choices stay saved.
        if !defaults.bool(forKey: bluetoothSetupKey) {
            defaults.set(LabelPrinterConnection.bluetooth.rawValue, forKey: connectionKey)
            defaults.set(true, forKey: bluetoothSetupKey)
        }
    }

    var connection: LabelPrinterConnection {
        LabelPrinterConnection(rawValue: defaults.string(forKey: connectionKey) ?? "") ?? .bluetooth
    }
    var selected: LabelPrinterSelection? {
        guard let identifier = defaults.string(forKey: connection.selectionKey), !identifier.isEmpty else { return nil }
        return LabelPrinterSelection(connection: connection, identifier: identifier)
    }
    func setConnection(_ value: LabelPrinterConnection) { defaults.set(value.rawValue, forKey: connectionKey) }
    func select(_ identifier: String) {
        if identifier.isEmpty { defaults.removeObject(forKey: connection.selectionKey) }
        else { defaults.set(identifier, forKey: connection.selectionKey) }
    }
}

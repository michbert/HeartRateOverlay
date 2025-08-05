
import Foundation
import CoreBluetooth
import Combine

/// Keys for persistence
private enum HRPrefs {
    static let lastPeripheralUUID = "LastPeripheralUUID"
}

class HeartRateService: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private(set) var centralManager: CBCentralManager!
    private(set) var heartRatePeripheral: CBPeripheral?

    /// Discovered peripherals cache for menu listing
    @Published private(set) var discoveredPeripherals: [CBPeripheral] = []

    @Published var heartRate: Int = 0
    @Published var connectionState: String = "Initializing..."

    private var pendingConnectIdentifier: UUID?

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: .main)
    }

    // MARK: - Public API for menu integration

    func startScan() {
        guard centralManager.state == .poweredOn else { return }
        discoveredPeripherals.removeAll()
        centralManager.scanForPeripherals(withServices: [CBUUID(string: "180D")], options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        connectionState = "Scanning for Heart Rate Monitor..."
        // When scanning, avoid displaying stale HR
        heartRate = 0
    }

    func stopScan() {
        centralManager.stopScan()
    }

    func connect(to peripheral: CBPeripheral) {
        stopScan()
        heartRatePeripheral = peripheral
        heartRatePeripheral?.delegate = self
        // Clear HR while establishing a new connection to keep UI consistent
        heartRate = 0
        centralManager.connect(peripheral, options: nil)
        connectionState = "Connecting to \(peripheral.name ?? "device")..."
        // Persist selection
        UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: HRPrefs.lastPeripheralUUID)
    }

    func disconnect() {
        if let p = heartRatePeripheral {
            centralManager.cancelPeripheralConnection(p)
        }
        // Immediately clear state so UI updates synchronously
        heartRatePeripheral = nil
        heartRate = 0
        connectionState = "Disconnected"
        // Stop scanning to avoid instant auto-reconnect right after manual disconnect
        stopScan()
        pendingConnectIdentifier = nil
        // Do NOT clear the persisted last device so we can auto-reconnect next launch as requested
        // UserDefaults.standard.removeObject(forKey: HRPrefs.lastPeripheralUUID)
    }

    // MARK: - Auto-reconnect

    private func attemptAutoReconnect() {
        // Prefer reconnecting to last used if available, else scan and auto-connect to nearest/first
        if let uuidString = UserDefaults.standard.string(forKey: HRPrefs.lastPeripheralUUID),
           let uuid = UUID(uuidString: uuidString) {
            // Try immediate retrieval paths
            let retrieved = centralManager.retrievePeripherals(withIdentifiers: [uuid])
            if let known = retrieved.first {
                connect(to: known)
                return
            }
            // Also check already-connected peripherals for the Heart Rate service
            let connected = centralManager.retrieveConnectedPeripherals(withServices: [CBUUID(string: "180D")])
            if let match = connected.first(where: { $0.identifier == uuid }) {
                connect(to: match)
                return
            }
            // Otherwise scan and connect when it appears
            pendingConnectIdentifier = uuid
            startScan()
        } else {
            // No remembered device; begin scanning and auto-connect to nearest/first discovered
            startScan()
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            // On startup, automatically scan. Prefer reconnect to last used; else connect to nearest/first.
            attemptAutoReconnect()
        case .poweredOff:
            connectionState = "Bluetooth is powered off."
        case .unauthorized:
            connectionState = "Bluetooth is not authorized."
        case .unsupported:
            connectionState = "Bluetooth is unsupported."
        default:
            connectionState = "Bluetooth unavailable."
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        // Maintain unique list
        if !discoveredPeripherals.contains(where: { $0.identifier == peripheral.identifier }) {
            discoveredPeripherals.append(peripheral)
        }

        // If no stored device and no target, auto-connect to the nearest/first discovered device
        if UserDefaults.standard.string(forKey: HRPrefs.lastPeripheralUUID) == nil && pendingConnectIdentifier == nil && heartRatePeripheral == nil {
            connect(to: peripheral)
            return
        }

        // If we are waiting for a specific device, connect when found
        if let target = pendingConnectIdentifier, target == peripheral.identifier, heartRatePeripheral == nil {
            pendingConnectIdentifier = nil
            connect(to: peripheral)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionState = "Connected to \(peripheral.name ?? "device")"
        peripheral.discoverServices([CBUUID(string: "180D")])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        connectionState = "Failed to connect to \(peripheral.name ?? "device")"
        // Try scanning again
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connectionState = "Disconnected from \(peripheral.name ?? "device")"
        // Ensure peripheral reference and HR are cleared
        if heartRatePeripheral?.identifier == peripheral.identifier {
            heartRatePeripheral = nil
        }
        heartRate = 0
        pendingConnectIdentifier = nil
        // Do NOT auto-resume scanning here if the disconnection was user-initiated.
        // We cannot perfectly know here, so we choose conservative behavior: stop scanning.
        stopScan()
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics([CBUUID(string: "2A37")], for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics where characteristic.uuid == CBUUID(string: "2A37") {
            peripheral.setNotifyValue(true, for: characteristic)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let heartRateValue = parseHeartRateValue(from: data)
        DispatchQueue.main.async {
            self.heartRate = heartRateValue
            // Feed recorder with every sample; device name if available
            RecordingSessionController.shared.recordSample(bpm: heartRateValue, deviceName: peripheral.name)
        }
    }

    // MARK: - Parsing

    private func parseHeartRateValue(from data: Data) -> Int {
        let bytes = [UInt8](data)
        guard !bytes.isEmpty else { return 0 }
        // First bit of first byte indicates HR value format (8 or 16 bit). Here we handle 8-bit for simplicity.
        if bytes.count >= 2 {
            return Int(bytes[1])
        }
        return 0
    }
}


import Foundation
import CoreBluetooth

class HeartRateService: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var centralManager: CBCentralManager!
    private var heartRatePeripheral: CBPeripheral?

    @Published var heartRate: Int = 0
    @Published var connectionState: String = "Scanning..."

    override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            centralManager.scanForPeripherals(withServices: [CBUUID(string: "180D")], options: nil)
            connectionState = "Scanning for Heart Rate Monitor..."
        } else {
            connectionState = "Bluetooth is not available."
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        heartRatePeripheral = peripheral
        heartRatePeripheral?.delegate = self
        centralManager.stopScan()
        centralManager.connect(heartRatePeripheral!)
        connectionState = "Connecting to \(peripheral.name ?? "device")..."
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectionState = "Connected to \(peripheral.name ?? "device")"
        peripheral.discoverServices([CBUUID(string: "180D")])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristics = service.characteristics else { return }
        for characteristic in characteristics {
            if characteristic.uuid == CBUUID(string: "2A37") {
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        let heartRateValue = parseHeartRateValue(from: data)
        DispatchQueue.main.async {
            self.heartRate = heartRateValue
        }
    }

    private func parseHeartRateValue(from data: Data) -> Int {
        let byteArray = [UInt8](data)
        // The heart rate value is in the second byte
        if byteArray.count >= 2 {
            return Int(byteArray[1])
        } else {
            return 0
        }
    }
}

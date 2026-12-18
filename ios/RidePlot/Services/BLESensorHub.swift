import Foundation
import CoreBluetooth
import AudioToolbox

struct DiscoveredSensor: Identifiable, Equatable {
    let id: UUID
    let name: String
    let typeLabel: String
    var isConnected: Bool
}

final class BLESensorHub: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = BLESensorHub()

    // Standard SIG Cycling Services + Garmin Varia Radar Custom Service
    private let hrServiceUUID = CBUUID(string: "180D")
    private let hrMeasurementUUID = CBUUID(string: "2A37")
    private let cscServiceUUID = CBUUID(string: "1816")
    private let cscMeasurementUUID = CBUUID(string: "2A5B")
    private let powerServiceUUID = CBUUID(string: "1818")
    private let powerMeasurementUUID = CBUUID(string: "2A63")
    private let variaServiceUUID = CBUUID(string: "6A4E3200-667B-11E3-949A-0800200C9A66")
    private let variaDataUUID = CBUUID(string: "6A4E3203-667B-11E3-949A-0800200C9A66")

    @Published var bluetoothState: CBManagerState = .unknown
    @Published var isScanning: Bool = false
    @Published var sensors: [DiscoveredSensor] = []

    // Live Telemetry
    @Published var heartRateBpm: Int?
    @Published var cadenceRpm: Int?
    @Published var powerWatts: Int?
    @Published var radarThreats: [RadarThreat] = []
    @Published var isVariaConnected: Bool = false

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var lastCrankRevs: UInt16?
    private var lastCrankTime: UInt16?
    private var lastRadarAlertDate: Date = .distantPast

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func startScanning() {
        guard central.state == .poweredOn else { return }
        isScanning = true
        central.scanForPeripherals(
            withServices: [hrServiceUUID, cscServiceUUID, powerServiceUUID, variaServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }

    func stopScanning() {
        isScanning = false
        central.stopScan()
    }

    func toggleConnection(for sensorID: UUID) {
        guard let peripheral = peripherals[sensorID] else { return }
        if peripheral.state == .connected {
            central.cancelPeripheralConnection(peripheral)
        } else {
            central.connect(peripheral, options: nil)
        }
    }

    // MARK: - CBCentralManagerDelegate
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        bluetoothState = central.state
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Cycling Sensor"
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        var typeLabel = "BLE Sensor"
        if serviceUUIDs.contains(variaServiceUUID) || name.lowercased().contains("varia") {
            typeLabel = "Garmin Varia Radar"
        } else if serviceUUIDs.contains(powerServiceUUID) {
            typeLabel = "Power Meter"
        } else if serviceUUIDs.contains(hrServiceUUID) {
            typeLabel = "Heart Rate"
        } else if serviceUUIDs.contains(cscServiceUUID) {
            typeLabel = "Speed / Cadence"
        }

        peripherals[peripheral.identifier] = peripheral
        if !sensors.contains(where: { $0.id == peripheral.identifier }) {
            sensors.append(DiscoveredSensor(id: peripheral.identifier, name: name, typeLabel: typeLabel, isConnected: false))
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = self
        updateSensorStatus(peripheral.identifier, connected: true)
        peripheral.discoverServices([hrServiceUUID, cscServiceUUID, powerServiceUUID, variaServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        updateSensorStatus(peripheral.identifier, connected: false)
        if sensors.first(where: { $0.id == peripheral.identifier })?.typeLabel.contains("Varia") == true {
            isVariaConnected = false
            radarThreats = []
        }
    }

    private func updateSensorStatus(_ id: UUID, connected: Bool) {
        if let idx = sensors.firstIndex(where: { $0.id == id }) {
            sensors[idx].isConnected = connected
        }
    }

    // MARK: - CBPeripheralDelegate
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            if service.uuid == variaServiceUUID {
                isVariaConnected = true
                peripheral.discoverCharacteristics([variaDataUUID], for: service)
            } else if service.uuid == hrServiceUUID {
                peripheral.discoverCharacteristics([hrMeasurementUUID], for: service)
            } else if service.uuid == cscServiceUUID {
                peripheral.discoverCharacteristics([cscMeasurementUUID], for: service)
            } else if service.uuid == powerServiceUUID {
                peripheral.discoverCharacteristics([powerMeasurementUUID], for: service)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for ch in chars {
            if [hrMeasurementUUID, cscMeasurementUUID, powerMeasurementUUID, variaDataUUID].contains(ch.uuid) {
                peripheral.setNotifyValue(true, for: ch)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let bytes = [UInt8](data)

        switch characteristic.uuid {
        case hrMeasurementUUID:
            let flags = bytes[0]
            if (flags & 0x01) == 0 && bytes.count >= 2 {
                heartRateBpm = Int(bytes[1])
            } else if bytes.count >= 3 {
                heartRateBpm = Int(UInt16(bytes[1]) | (UInt16(bytes[2]) << 8))
            }

        case powerMeasurementUUID:
            if bytes.count >= 4 {
                let raw = Int16(bitPattern: UInt16(bytes[2]) | (UInt16(bytes[3]) << 8))
                powerWatts = max(0, Int(raw))
            }

        case cscMeasurementUUID:
            let flags = bytes[0]
            let hasWheel = (flags & 0x01) != 0
            let hasCrank = (flags & 0x02) != 0
            let crankOffset = hasWheel ? 7 : 1
            if hasCrank && bytes.count >= crankOffset + 4 {
                let revs = UInt16(bytes[crankOffset]) | (UInt16(bytes[crankOffset + 1]) << 8)
                let time = UInt16(bytes[crankOffset + 2]) | (UInt16(bytes[crankOffset + 3]) << 8)
                if let prevRevs = lastCrankRevs, let prevTime = lastCrankTime {
                    let dRevs = revs &- prevRevs
                    let dTime = time &- prevTime
                    if dTime > 0 && dRevs < 20 {
                        let rpm = Int((Double(dRevs) * 60.0 * 1024.0) / Double(dTime))
                        if rpm >= 0 && rpm <= 220 { cadenceRpm = rpm }
                    }
                }
                lastCrankRevs = revs
                lastCrankTime = time
            }

        case variaDataUUID:
            parseVariaPacket(bytes)

        default:
            break
        }
    }

    private func parseVariaPacket(_ bytes: [UInt8]) {
        // Garmin Varia BLE stream: Byte 0 = packet header, followed by 3-byte chunks per tracked vehicle:
        // [threatId, distanceMeters, closingSpeedKph]
        guard bytes.count >= 1 else { return }
        if bytes.count < 4 {
            radarThreats = []
            return
        }
        var detected: [RadarThreat] = []
        var idx = 1
        while idx + 2 < bytes.count {
            let threatID = Int(bytes[idx])
            let dist = Int(bytes[idx + 1])
            let speed = Int(bytes[idx + 2])
            if dist > 0 && dist <= 160 {
                let level = speed >= 45 || dist <= 25 ? 2 : 1
                detected.append(RadarThreat(id: threatID, distanceMeters: dist, closingSpeedKph: speed, threatLevel: level))
            }
            idx += 3
        }
        let hadThreats = !radarThreats.isEmpty
        radarThreats = detected.sorted { $0.distanceMeters < $1.distanceMeters }

        if !detected.isEmpty && !hadThreats && Date().timeIntervalSince(lastRadarAlertDate) > 3.5 {
            lastRadarAlertDate = Date()
            AudioServicesPlaySystemSound(1057) // Crisp warning ping
        }
    }
}

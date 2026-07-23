import CoreBluetooth
import Foundation

public final class BLETransport: NSObject, TourBoxTransport {
    public weak var delegate: TourBoxTransportDelegate?
    public private(set) var state: TransportState = .stopped { didSet { delegate?.transport(self, didChange: state) } }

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var notifyCharacteristic: CBCharacteristic?
    private var writeCharacteristic: CBCharacteristic?
    private var pendingHaptics: HapticConfig?

    public override init() {
        super.init()
    }

    public func start() {
        guard central == nil else { return }
        state = .searching
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func stop() {
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        central?.stopScan()
        central = nil
        peripheral = nil
        notifyCharacteristic = nil
        writeCharacteristic = nil
        state = .stopped
    }

    public func sendHaptics(_ config: HapticConfig) {
        guard let peripheral, let characteristic = writeCharacteristic else {
            pendingHaptics = config
            return
        }
        for packet in HapticMessageBuilder.BLEPackets(for: config) {
            peripheral.writeValue(packet, for: characteristic, type: .withoutResponse)
        }
    }

    private func scan() {
        guard central?.state == .poweredOn else { return }
        state = .searching
        central?.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
    }
}

extension BLETransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: scan()
        case .unauthorized: state = .failed("Bluetooth permission was denied")
        case .unsupported: state = .failed("Bluetooth LE is unavailable")
        case .poweredOff: state = .failed("Bluetooth is turned off")
        default: state = .searching
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        guard name.hasPrefix(TourBoxProtocol.deviceNamePrefix) else { return }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        state = .connecting(name)
        central.connect(peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([CBUUID(string: TourBoxProtocol.bleServiceUUID)])
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        state = .failed(error?.localizedDescription ?? "Connection failed")
        scan()
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        timestamp: CFAbsoluteTime,
        isReconnecting: Bool,
        error: Error?
    ) {
        self.peripheral = nil
        notifyCharacteristic = nil
        writeCharacteristic = nil
        scan()
    }
}

extension BLETransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil else {
            state = .failed(error!.localizedDescription)
            return
        }
        peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil else {
            state = .failed(error!.localizedDescription)
            return
        }
        for characteristic in service.characteristics ?? [] {
            switch characteristic.uuid.uuidString.lowercased() {
            case TourBoxProtocol.bleNotifyUUID:
                notifyCharacteristic = characteristic
                peripheral.setNotifyValue(true, for: characteristic)
            case TourBoxProtocol.bleWriteUUID:
                writeCharacteristic = characteristic
                peripheral.writeValue(TourBoxProtocol.unlockCommand, for: characteristic, type: .withoutResponse)
            default:
                break
            }
        }
        if notifyCharacteristic != nil, writeCharacteristic != nil {
            state = .connected(peripheral.name ?? "TourBox")
            if let pendingHaptics {
                self.pendingHaptics = nil
                sendHaptics(pendingHaptics)
            }
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, characteristic.uuid.uuidString.lowercased() == TourBoxProtocol.bleNotifyUUID else {
            return
        }
        for byte in characteristic.value ?? Data() {
            delegate?.transport(self, didReceive: byte)
        }
    }
}

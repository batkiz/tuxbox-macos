import CoreBluetooth
import Foundation

struct ReconnectBackoff {
    private(set) var delay: TimeInterval = 5

    mutating func next() -> TimeInterval {
        let current = delay
        delay = min(delay * 1.5, 60)
        return current
    }

    mutating func reset() { delay = 5 }
}

public final class BLETransport: NSObject, TourBoxTransport {
    public weak var delegate: TourBoxTransportDelegate?
    public private(set) var state: TransportState = .stopped { didSet { delegate?.transport(self, didChange: state) } }

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var notifyCharacteristic: CBCharacteristic?
    private var writeCharacteristic: CBCharacteristic?
    var initialHaptics: (() -> HapticConfig?)?
    private var subscribeAfterWrite = false
    private var lastRequested: HapticConfig?
    private var packets: [Data] = []
    private var pendingHaptics: HapticConfig?
    private var sendWork: DispatchWorkItem?
    private var scheduledWork: DispatchWorkItem?
    private var backoff = ReconnectBackoff()

    public override init() {
        super.init()
    }

    public func start() {
        guard central == nil else { return }
        backoff.reset()
        state = .searching
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func stop() {
        scheduledWork?.cancel()
        scheduledWork = nil
        let previous = peripheral
        peripheral = nil
        if let previous { central?.cancelPeripheralConnection(previous) }
        central?.stopScan()
        central = nil
        notifyCharacteristic = nil
        writeCharacteristic = nil
        clearPackets()
        backoff.reset()
        state = .stopped
    }

    public func sendHaptics(_ config: HapticConfig) {
        guard config != lastRequested else { return }
        lastRequested = config
        pendingHaptics = config
        flushPackets()
    }

    private func clearPackets() {
        sendWork?.cancel()
        sendWork = nil
        lastRequested = nil
        subscribeAfterWrite = false
        packets.removeAll()
        pendingHaptics = nil
    }

    // Finish the current 94-byte frame before switching to a newer profile.
    private func flushPackets() {
        guard sendWork == nil, let peripheral, let characteristic = writeCharacteristic,
            peripheral.canSendWriteWithoutResponse
        else { return }
        if packets.isEmpty, let pendingHaptics {
            packets = HapticMessageBuilder.BLEPackets(for: pendingHaptics)
            self.pendingHaptics = nil
        }
        guard !packets.isEmpty else {
            if subscribeAfterWrite, let notify = notifyCharacteristic {
                subscribeAfterWrite = false
                peripheral.setNotifyValue(true, for: notify)
            }
            return
        }
        peripheral.writeValue(packets.removeFirst(), for: characteristic, type: .withoutResponse)
        let work = DispatchWorkItem { [weak self] in
            self?.sendWork = nil
            self?.flushPackets()
        }
        sendWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10), execute: work)
    }

    private func schedule(after delay: TimeInterval, action: @escaping (BLETransport) -> Void) {
        scheduledWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.central != nil else { return }
            self.scheduledWork = nil
            action(self)
        }
        scheduledWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func retry() {
        guard let central else { return }
        clearPackets()
        central.stopScan()
        let previous = peripheral
        peripheral = nil
        notifyCharacteristic = nil
        writeCharacteristic = nil
        if let previous { central.cancelPeripheralConnection(previous) }
        state = .searching
        schedule(after: backoff.next()) { $0.scan() }
    }

    private func scan() {
        guard central?.state == .poweredOn else { return }
        guard peripheral == nil else { return }
        state = .searching
        central?.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        schedule(after: 10) { $0.retry() }
    }
}

extension BLETransport: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        scheduledWork?.cancel()
        scheduledWork = nil
        if central.state != .poweredOn {
            clearPackets()
            peripheral = nil
            notifyCharacteristic = nil
            writeCharacteristic = nil
        }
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
        guard central === self.central, self.peripheral == nil else { return }
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        guard name.hasPrefix(TourBoxProtocol.deviceNamePrefix) else { return }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        state = .connecting(name)
        central.connect(peripheral)
        schedule(after: 15) { $0.retry() }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === self.peripheral else { return }
        peripheral.discoverServices([CBUUID(string: TourBoxProtocol.bleServiceUUID)])
    }

    public func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        guard central === self.central, peripheral === self.peripheral else { return }
        state = .failed(error?.localizedDescription ?? "Connection failed")
        retry()
    }

    // The legacy callback is also supported on the minimum macOS 13 target.
    public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        guard central === self.central, peripheral === self.peripheral else { return }
        retry()
    }

}

extension BLETransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard peripheral === self.peripheral else { return }
        guard error == nil else {
            state = .failed(error!.localizedDescription)
            retry()
            return
        }
        peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard peripheral === self.peripheral else { return }
        guard error == nil else {
            state = .failed(error!.localizedDescription)
            retry()
            return
        }
        guard service.uuid == CBUUID(string: TourBoxProtocol.bleServiceUUID) else { return }
        let characteristics = service.characteristics ?? []
        guard let notify = characteristics.first(where: { $0.uuid == CBUUID(string: TourBoxProtocol.bleNotifyUUID) }),
            let write = characteristics.first(where: { $0.uuid == CBUUID(string: TourBoxProtocol.bleWriteUUID) })
        else {
            retry()
            return
        }
        notifyCharacteristic = notify
        writeCharacteristic = write
        peripheral.writeValue(TourBoxProtocol.unlockCommand, for: write, type: .withoutResponse)
        schedule(after: 0.1) { transport in
            guard transport.peripheral === peripheral else { return }
            // Match the device setup sequence: unlock, configuration, subscribe.
            transport.schedule(after: 10) { $0.retry() }
            transport.subscribeAfterWrite = true
            if let config = transport.initialHaptics?() {
                transport.sendHaptics(config)
            } else {
                transport.flushPackets()
            }
        }
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        if peripheral === self.peripheral { flushPackets() }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === self.peripheral, characteristic === notifyCharacteristic else { return }
        guard error == nil, characteristic.isNotifying else {
            retry()
            return
        }
        scheduledWork?.cancel()
        scheduledWork = nil
        backoff.reset()
        state = .connected(peripheral.name ?? "TourBox")
    }

    public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard peripheral === self.peripheral, error == nil, characteristic === notifyCharacteristic,
            case .connected = state, let data = characteristic.value, data.count == 1, let byte = data.first
        else { return }
        delegate?.transport(self, didReceive: byte)
    }
}

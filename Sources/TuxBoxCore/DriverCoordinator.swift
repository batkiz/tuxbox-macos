import Foundation

/// Single owner of connection arbitration and the active mapping. Transport
/// callbacks, workspace notifications and AppKit commands all run on main.
public final class DriverCoordinator: TourBoxTransportDelegate {
    public var onChange: (() -> Void)?
    public var onControl: ((Control) -> Void)?
    public var onMappingTriggered: ((MappingTrigger) -> Void)?
    public private(set) var configuration: Configuration
    public private(set) var activeProfile: Profile
    public private(set) var running = false
    public private(set) var deviceName: String?
    public private(set) var connectionError: String?
    public var editing = false {
        didSet { if editing != oldValue { engine.reset() } }
    }

    private let store: ConfigStore
    private let options: DriverOptions
    private var connection: ConnectionMode { options.connection ?? configuration.device.connection }
    private let monitor = ForegroundAppMonitor()
    private var usb: any TourBoxTransport
    private let ble: any TourBoxTransport
    private let makeUSB: (String?) -> any TourBoxTransport
    private var active: (any TourBoxTransport)?
    private var bleFallback: DispatchWorkItem?
    private let engine: ButtonEventEngine

    public convenience init(store: ConfigStore = ConfigStore(), options: DriverOptions = DriverOptions()) throws {
        try self.init(
            store: store, emitter: NativeInputEmitter(), ble: BLETransport(), options: options,
            makeUSB: { USBTransport(path: $0) })
    }

    init(
        store: ConfigStore, emitter: InputEmitting, ble: any TourBoxTransport,
        options: DriverOptions = DriverOptions(), makeUSB: @escaping (String?) -> any TourBoxTransport
    ) throws {
        self.store = store
        self.options = options
        self.ble = ble
        self.makeUSB = makeUSB
        configuration = try store.load()
        activeProfile = configuration.defaultProfile
        engine = ButtonEventEngine(
            profile: activeProfile, emitter: emitter,
            defaultModifierDelayMS: configuration.device.modifierDelayMS)
        engine.controlKey = configuration.device.controlKey
        usb = makeUSB(options.port ?? configuration.device.usbPort)
        usb.delegate = self
        ble.delegate = self
        (ble as? BLETransport)?.initialHaptics = { [weak self] in self?.hapticConfig }
        engine.onMappingTriggered = { [weak self] trigger in self?.onMappingTriggered?(trigger) }
        monitor.onChange = { [weak self] info in self?.selectProfile(for: info) }
    }

    public static func captureWindow() -> WindowInfo { ForegroundAppMonitor.current(withTitle: true) }

    public func start() {
        guard !running else { return }
        running = true
        monitor.start(configuration: configuration)
        switch connection {
        case .usb: usb.start()
        case .ble: ble.start()
        case .auto:
            usb.start()
            scheduleBLEFallback()
        }
        onChange?()
    }

    private func scheduleBLEFallback() {
        guard running, connection == .auto, bleFallback == nil,
            ble.state == .stopped, active == nil
        else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.bleFallback = nil
            if self.running && self.connection == .auto && self.active == nil {
                self.ble.start()
            }
        }
        bleFallback = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    public func stop() {
        guard running else { return }
        running = false
        monitor.stop()
        bleFallback?.cancel()
        bleFallback = nil
        usb.stop()
        ble.stop()
        active = nil
        deviceName = nil
        connectionError = nil
        engine.reset()
        onChange?()
    }

    public func reload() throws {
        let next = try store.load()
        let reconnect =
            (options.connection == nil && next.device.connection != configuration.device.connection)
            || (options.port == nil && next.device.usbPort != configuration.device.usbPort)
        let wasRunning = running
        if reconnect {
            stop()
            usb.delegate = nil
            usb = makeUSB(options.port ?? next.device.usbPort)
            usb.delegate = self
        }
        configuration = next
        engine.defaultModifierDelayMS = next.device.modifierDelayMS
        engine.controlKey = next.device.controlKey
        let previous = activeProfile
        if running {
            // Reevaluate the current window even if the previous name still exists.
            monitor.start(configuration: next)
        } else {
            activeProfile = next.defaultProfile
        }
        if !running || previous == activeProfile {
            engine.setProfile(activeProfile)
            sendHaptics()
        }
        if reconnect && wasRunning { start() }
        onChange?()
    }

    public func transport(_ transport: AnyObject, didReceive byte: UInt8) {
        guard running, transport === active, let event = TourBoxProtocol.decode(byte),
            configuration.device.controllerModel.controls.contains(event.control)
        else { return }
        if editing {
            if event.pressed { onControl?(event.control) }
        } else {
            engine.handle(control: event.control, pressed: event.pressed)
        }
    }

    public func transport(_ transport: AnyObject, didChange state: TransportState) {
        guard running else { return }
        let isUSB = transport === usb
        guard isUSB ? connection != .ble : transport === ble && connection != .usb && active !== usb else { return }
        switch state {
        case .connected(let name):
            engine.reset()
            active = isUSB ? usb : ble
            deviceName = (isUSB ? "USB · " : "BLE · ") + name
            connectionError = nil
            if isUSB {
                bleFallback?.cancel()
                bleFallback = nil
                if ble.state != .stopped { ble.stop() }
            }
            sendHaptics()
        case .searching, .failed, .stopped:
            if transport === active {
                engine.reset()
                active = nil
                deviceName = nil
            }
            if case .failed(let reason) = state, active == nil { connectionError = reason }
            if isUSB { scheduleBLEFallback() }
        case .connecting: break
        }
        onChange?()
    }

    func selectProfile(for window: WindowInfo) {
        let match = configuration.profile(for: window)
        guard match != activeProfile else { return }
        activeProfile = match
        engine.setProfile(match)
        sendHaptics()
        onChange?()
    }

    private var hapticConfig: HapticConfig {
        let device = configuration.device
        if !device.forceHaptics && (device.controllerModel == .lite || (active as? USBTransport)?.isNeo == true) {
            // TourBox hardware still requires the 94-byte setup packet after
            // unlock before it begins streaming control bytes.
            return HapticConfig()
        }
        return activeProfile.haptics
    }

    private func sendHaptics() {
        active?.sendHaptics(hapticConfig)
    }
}

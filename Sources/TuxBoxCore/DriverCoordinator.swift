import Foundation

public final class DriverCoordinator: TourBoxTransportDelegate {
    public var onStatus: ((String) -> Void)?
    public var onProfileChange: ((Profile) -> Void)?

    private let store: ConfigStore
    private let emitter: VirtualHIDInputEmitter
    private let monitor = ForegroundAppMonitor()
    private let usb: USBTransport
    private let ble = BLETransport()
    private var configuration: Configuration
    private var engine: ButtonEventEngine
    private var activeProfile: Profile

    public init(store: ConfigStore = ConfigStore()) throws {
        self.store = store
        configuration = try store.load()
        activeProfile = configuration.defaultProfile
        emitter = VirtualHIDInputEmitter()
        engine = ButtonEventEngine(
            profile: activeProfile,
            emitter: emitter,
            defaultModifierDelayMS: configuration.device.modifierDelayMS
        )
        usb = USBTransport(path: configuration.device.usbPort)
        usb.delegate = self
        ble.delegate = self
        emitter.onSendFailure = { [weak self] detail in
            self?.onStatus?("HID send failed: \(detail)")
        }
        engine.onMappingTriggered = { [weak self] trigger in
            self?.onStatus?("Mapping: \(trigger.inputDescription) -> \(trigger.action)")
        }
        monitor.onChange = { [weak self] info in self?.selectProfile(for: info) }
    }

    public func start() {
        onStatus?("Virtual HID: \(emitter.virtualHIDState.description)")
        monitor.start()
        usb.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, case .connected = usb.state else {
                self?.ble.start()
                return
            }
        }
        onStatus?("Driver started with profile \(activeProfile.name)")
    }

    public func stop() {
        monitor.stop()
        usb.stop()
        ble.stop()
        engine.reset()
        onStatus?("Driver stopped")
    }

    public func reload() {
        do {
            configuration = try store.load()
            engine.defaultModifierDelayMS = configuration.device.modifierDelayMS
            activeProfile =
                configuration.profiles.first(where: {
                    $0.name == activeProfile.name && ($0.enabled || $0.name == "default")
                })
                ?? configuration.defaultProfile
            engine.setProfile(activeProfile)
            sendHaptics()
            onProfileChange?(activeProfile)
            onStatus?("Configuration reloaded")
        } catch {
            onStatus?("Could not reload configuration: \(error.localizedDescription)")
        }
    }

    public func transport(_ transport: AnyObject, didReceive byte: UInt8) {
        engine.handle(byte: byte)
    }

    public func transport(_ transport: AnyObject, didChange state: TransportState) {
        if transport === usb {
            switch state {
            case .connected:
                engine.reset()
                ble.stop()
                sendHaptics()
            case .searching, .failed, .stopped:
                engine.reset()
                if case .searching = state, case .stopped = ble.state {
                    ble.start()
                }
            case .connecting:
                break
            }
            onStatus?("USB: \(state.description)")
        } else {
            switch state {
            case .connected:
                engine.reset()
                sendHaptics()
            case .searching, .failed, .stopped:
                engine.reset()
            case .connecting:
                break
            }
            onStatus?("Bluetooth: \(state.description)")
        }
    }

    private func selectProfile(for window: WindowInfo) {
        let match =
            configuration.profiles.first { $0.name != "default" && $0.matches(window) }
            ?? configuration.defaultProfile
        guard match.name != activeProfile.name else { return }
        activeProfile = match
        engine.setProfile(match)
        sendHaptics()
        onProfileChange?(match)
        onStatus?("Profile: \(match.name) for \(window.appName)")
    }

    private func sendHaptics() {
        usb.sendHaptics(activeProfile.haptics)
        ble.sendHaptics(activeProfile.haptics)
    }
}

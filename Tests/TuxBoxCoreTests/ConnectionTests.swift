import Darwin
import Foundation
import Testing

@testable import TuxBoxCore

@Test func connectionModeLoadsFromConfiguration() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    #expect(try store.load().device.connection == .auto)
    for (value, expected) in [("USB", ConnectionMode.usb), (" ble ", .ble), ("auto", .auto), ("invalid", .auto)] {
        try "[device]\nconnection = \(value)\n".write(to: store.configURL, atomically: true, encoding: .utf8)
        #expect(try store.load().device.connection == expected)
    }
}

@Test func reconnectBackoffIsBoundedAndResetsAfterSuccess() {
    var backoff = ReconnectBackoff()
    #expect(backoff.next() == 5)
    #expect(backoff.next() == 7.5)
    for _ in 0..<30 { #expect(backoff.next() <= 60) }
    #expect(backoff.next() == 60)
    backoff.reset()
    #expect(backoff.next() == 5)
}

@MainActor
@Test func connectionModesReloadAndCancelFallback() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    _ = try store.load()
    let usb = FakeTransport()
    let ble = FakeTransport()
    var paths: [String?] = []
    let coordinator = try DriverCoordinator(
        store: store, emitter: RecordingInputEmitter(), ble: ble,
        makeUSB: { path in
            paths.append(path); return usb
        }
    )
    defer { coordinator.stop() }
    coordinator.start()
    #expect(usb.starts == 1)
    #expect(ble.starts == 0)
    // Changing mode cancels the auto-mode fallback, and reload applies usb_port.
    try "[device]\nconnection = usb\nusb_port = /dev/test\n".write(
        to: store.configURL, atomically: true, encoding: .utf8)
    try coordinator.reload()
    #expect(paths.last! == "/dev/test")
    #expect(usb.starts == 2)
    try await Task.sleep(for: .seconds(2.2))
    #expect(ble.starts == 0)

    try "[device]\nconnection = ble\n".write(to: store.configURL, atomically: true, encoding: .utf8)
    try coordinator.reload()
    #expect(ble.starts == 1)
    #expect(usb.state == .stopped)
    #expect(usb.starts == 2)

    try "[device]\nconnection = auto\n".write(to: store.configURL, atomically: true, encoding: .utf8)
    try coordinator.reload()
    coordinator.stop()
    try await Task.sleep(for: .seconds(2.2))
    #expect(ble.starts == 1)
    #expect(ble.state == .stopped)
}

@MainActor
@Test func autoModeFallsBackAndPromotesUSB() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let usb = FakeTransport()
    let ble = FakeTransport()
    let coordinator = try DriverCoordinator(
        store: ConfigStore(rootURL: root), emitter: RecordingInputEmitter(),
        ble: ble, makeUSB: { _ in usb })
    defer { coordinator.stop() }
    coordinator.start()
    try await Task.sleep(for: .seconds(2.2))
    #expect(ble.starts == 1)
    ble.state = .connected("BLE")
    usb.state = .connected("USB")
    #expect(ble.state == .stopped)
    #expect(usb.hapticSends == 1)
    usb.state = .searching
    try await Task.sleep(for: .seconds(2.2))
    #expect(ble.starts == 2)
}

@MainActor
@Test func usbConsumesUnlockAndResponseReadsWithoutInjectingButtons() async throws {
    var master: Int32 = -1
    var slave: Int32 = -1
    var name = [CChar](repeating: 0, count: 256)
    try #require(openpty(&master, &slave, &name, nil, nil) == 0)
    defer { Darwin.close(master); Darwin.close(slave) }
    let transport = USBTransport(path: String(cString: name))
    let recorder = TransportRecorder()
    transport.delegate = recorder
    defer { transport.stop() }
    transport.start()
    try await Task.sleep(for: .milliseconds(50))
    // Simulate an unlock reply arriving in two sub-20-byte reads.
    let fragment = [UInt8](repeating: 0, count: 13)
    fragment.withUnsafeBytes { _ = Darwin.write(master, $0.baseAddress, $0.count) }
    try await Task.sleep(for: .milliseconds(50))
    fragment.withUnsafeBytes { _ = Darwin.write(master, $0.baseAddress, $0.count) }
    try await Task.sleep(for: .milliseconds(300))
    #expect(recorder.bytes.isEmpty)
    #expect(transport.state == .connected(String(cString: name)))
    let response = [UInt8](repeating: 0, count: 26)
    response.withUnsafeBytes { _ = Darwin.write(master, $0.baseAddress, $0.count) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(recorder.bytes.isEmpty)
    let buttons: [UInt8] = [0x01, 0x81, 0x00, 0x80]
    buttons.withUnsafeBytes { _ = Darwin.write(master, $0.baseAddress, $0.count) }
    try await Task.sleep(for: .milliseconds(50))
    #expect(recorder.bytes == buttons)
}

private final class FakeTransport: TourBoxTransport {
    weak var delegate: TourBoxTransportDelegate?
    var state: TransportState = .stopped { didSet { delegate?.transport(self, didChange: state) } }
    var starts = 0
    var hapticSends = 0
    var sentHaptics: [HapticConfig] = []
    func start() { starts += 1; state = .searching }
    func stop() { state = .stopped }
    func sendHaptics(_ config: HapticConfig) {
        hapticSends += 1
        sentHaptics.append(config)
    }
}

@MainActor
@Test func liteModelSendsDisabledHapticConfigPacketUnlessForced() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    var profile = Profile(name: "default")
    profile.haptics.globalStrength = .strong
    profile.haptics.globalSpeed = .slow
    try store.save(profile)
    var settings = DeviceSettings()
    settings.controllerModel = .lite
    settings.forceHaptics = false
    try store.saveDevice(settings)

    let usb = FakeTransport()
    let ble = FakeTransport()
    let coordinator = try DriverCoordinator(
        store: store, emitter: RecordingInputEmitter(), ble: ble, makeUSB: { _ in usb })
    defer { coordinator.stop() }
    coordinator.start()
    usb.state = .connected("/dev/cu.usbmodemTourBox1")
    #expect(usb.sentHaptics == [HapticConfig()])

    settings.forceHaptics = true
    try store.saveDevice(settings)
    try coordinator.reload()
    #expect(usb.sentHaptics.last == profile.haptics)
}

private final class TransportRecorder: TourBoxTransportDelegate {
    var bytes: [UInt8] = []
    func transport(_ transport: AnyObject, didReceive byte: UInt8) { bytes.append(byte) }
    func transport(_ transport: AnyObject, didChange state: TransportState) {}
}

@MainActor
@Test func commandLineOverridesAndEditorRoutingSurviveReload() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    let ble = FakeTransport()
    let usb = FakeTransport()
    let emitter = RecordingInputEmitter()
    let options = try DriverOptions(arguments: ["--usb", "-p", "/dev/test", "-v"])
    #expect(throws: (any Error).self) { try DriverOptions(arguments: ["--usb", "--ble"]) }
    let driver = try DriverCoordinator(
        store: store, emitter: emitter, ble: ble, options: options,
        makeUSB: { path in
            #expect(path == "/dev/test")
            return usb
        })
    defer { driver.stop() }
    var selection = [Control]()
    driver.onControl = { selection.append($0) }
    driver.start()
    var settings = DeviceSettings()
    settings.connection = .ble
    settings.usbPort = "/dev/other"
    settings.controlKey = .right
    settings.modifierDelayMS = 31
    settings.windowPollInterval = 1.5
    try store.saveDevice(settings)
    try driver.reload()
    #expect(driver.configuration.device == settings)
    #expect(usb.starts == 1 && ble.starts == 0)
    usb.state = .connected("USB")
    driver.editing = true
    let count = emitter.records.count
    for code: UInt8 in [1, 0x81, 0x44, 0xc4] { driver.transport(usb, didReceive: code) }
    #expect(selection == [.side, .knobCW])
    #expect(count == emitter.records.count)
    driver.editing = false
    driver.transport(ble, didReceive: 0x02)
    driver.transport(usb, didReceive: 1)
    #expect(emitter.records.last == .press([.key("KEY_LEFTMETA")]))
    usb.state = .searching
    #expect(emitter.records.last == .releaseAll)
}

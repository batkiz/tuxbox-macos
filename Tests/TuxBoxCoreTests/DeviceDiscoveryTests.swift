import Darwin
import Foundation
import Testing

@testable import TuxBoxCore

@Test func liteLayoutFiltersControlsAndModifiers() {
    #expect(ControllerModel.elite.controls == Control.allCases)
    #expect(
        ControllerModel.lite.controls == [
            .top, .tall, .short, .c1, .c2, .tour,
            .scrollUp, .scrollDown, .scrollClick, .knobCW, .knobCCW, .knobClick
        ])
    var profile = Profile(name: "default")
    profile.modifierButtons = [.side, .top, .dpadUp]
    #expect(ControllerModel.lite.modifiers(in: profile) == [.top])
    #expect(ControllerModel(configValue: " LITE ") == .lite)
    #expect(ControllerModel(configValue: "unknown") == .elite)
    #expect(ControllerModel(configValue: nil) == .elite)
}

@Test func layoutSettingPreservesOtherSettingsAndHiddenMappings() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    var profile = Profile(name: "default")
    profile.mappings[.dialCW] = "KEY_A"
    profile.modifierButtons = [.side]
    profile.modifierMappings["side.dial_cw"] = "KEY_B"
    try store.save(profile)
    let profileData = try Data(contentsOf: store.profileURL(named: "default"))
    let config =
        "# Keep this comment\r\n[DEVICE]\r\nconnection = usb\r\nusb_port = /dev/custom\r\n[service]\r\ncustom = preserved\r\n"
    try config.write(to: store.configURL, atomically: true, encoding: .utf8)
    try store.saveControllerModel(.lite)
    var loaded = try store.load()
    #expect(loaded.device.controllerModel == .lite)
    #expect(loaded.device.connection == .usb)
    #expect(loaded.device.usbPort == "/dev/custom")
    #expect(
        try String(contentsOf: store.configURL, encoding: .utf8)
            == config.replacingOccurrences(
                of: "[DEVICE]\r\n", with: "[DEVICE]\r\ncontroller_model = lite\r\n"))
    #expect(try Data(contentsOf: store.profileURL(named: "default")) == profileData)
    // Saving a profile while in Lite mode must also preserve hidden bindings.
    try store.save(loaded.defaultProfile)
    try store.saveControllerModel(.elite)
    loaded = try store.load()
    #expect(loaded.device.controllerModel == .elite)
    #expect(loaded.defaultProfile.mappings[.dialCW] == "KEY_A")
    #expect(loaded.defaultProfile.modifierMappings["side.dial_cw"] == "KEY_B")
}

@Test func layoutSettingCreatesMissingDeviceSection() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    try store.saveControllerModel(.lite)
    #expect(try store.load().device.controllerModel == .lite)
    try "[service]\ncustom = value".write(to: store.configURL, atomically: true, encoding: .utf8)
    try store.saveControllerModel(.lite)
    #expect(try store.load().device.controllerModel == .lite)
    let ini = INIFile(contents: try String(contentsOf: store.configURL, encoding: .utf8))
    #expect(ini["service", "custom"] == "value")
}

@Test func usbCandidatesRequireKnownIDsOrTourBoxManufacturer() {
    let devices = [
        USBSerialDevice(path: "/dev/cu.elite", vendorID: 0xc251, productID: 0x2005, manufacturer: ""),
        USBSerialDevice(path: "/dev/cu.neo", vendorID: 0x2e3c, productID: 0x5740, manufacturer: ""),
        USBSerialDevice(path: "/dev/cu.neoNew", vendorID: 0xcafe, productID: 0x4001, manufacturer: "TourBox Tech"),
        USBSerialDevice(path: "/dev/cu.board", vendorID: 0xcafe, productID: 0x4001, manufacturer: "TinyUSB"),
        USBSerialDevice(path: "/dev/cu.future", vendorID: 1, productID: 2, manufacturer: "TOURBOX"),
        USBSerialDevice(path: "/dev/cu.wrongPID", vendorID: 0xc251, productID: 1, manufacturer: "Other")
    ]
    #expect(
        USBDeviceDiscovery.candidatePaths(in: devices + [devices[0]]) == [
            "/dev/cu.elite", "/dev/cu.future", "/dev/cu.neo", "/dev/cu.neoNew"
        ])
}

@Test func usbAncestorLookupContinuesPastInterfaceForVendorName() {
    // AppleUSBACMData exposes idVendor/idProduct without USB Vendor Name; the
    // manufacturer string lives on the parent IOUSBHostInterface / IOUSBHostDevice.
    let lite = USBDeviceDiscovery.resolveUSBDevice(
        path: "/dev/cu.usbmodemTourBox1",
        ancestors: [
            .init(),
            .init(vendorID: 0xcafe, productID: 0x4001),
            .init(vendorID: 0xcafe, productID: 0x4001, manufacturer: "TourBox Tech Inc."),
            .init(vendorID: 0xcafe, productID: 0x4001, manufacturer: "TourBox Tech Inc.", isUSBDevice: true)
        ])
    #expect(
        lite
            == USBSerialDevice(
                path: "/dev/cu.usbmodemTourBox1", vendorID: 0xcafe, productID: 0x4001,
                manufacturer: "TourBox Tech Inc."))
    #expect(lite?.isTourBoxCandidate == true)

    // Never inherit a parent hub's vendor string after reaching the USB device or a different ID.
    let otherBoard = USBDeviceDiscovery.resolveUSBDevice(
        path: "/dev/cu.usbmodemOther1",
        ancestors: [
            .init(vendorID: 0xcafe, productID: 0x4001),
            .init(vendorID: 0xcafe, productID: 0x4001, isUSBDevice: true),
            .init(vendorID: 0x1234, productID: 0x5678, manufacturer: "TourBox Hub", isUSBDevice: true)
        ])
    #expect(
        otherBoard
            == USBSerialDevice(
                path: "/dev/cu.usbmodemOther1", vendorID: 0xcafe, productID: 0x4001, manufacturer: ""))
    #expect(otherBoard?.isTourBoxCandidate == false)

    #expect(USBDeviceDiscovery.resolveUSBDevice(path: "/dev/cu.debug-console", ancestors: [.init()]) == nil)
}

@MainActor
@Test func automaticUSBDiscoveryRequiresReplyAndRetriesAfterRestart() async throws {
    var master: Int32 = -1
    var slave: Int32 = -1
    var name = [CChar](repeating: 0, count: 256)
    try #require(openpty(&master, &slave, &name, nil, nil) == 0)
    defer { Darwin.close(master); Darwin.close(slave) }
    let path = String(cString: name)
    let device = USBSerialDevice(path: path, vendorID: 0xc251, productID: 0x2005, manufacturer: "TourBox")
    let unavailable = USBSerialDevice(
        path: "/dev/000-tuxbox-missing-\(UUID().uuidString)", vendorID: 0xc251,
        productID: 0x2005, manufacturer: "TourBox")
    // A failed open on an earlier candidate must not hide the usable port.
    var includeUnavailable = false
    let transport = USBTransport(
        path: nil,
        discoverDevices: {
            includeUnavailable ? [unavailable, device] : [device]
        })
    defer { transport.stop() }
    transport.start()
    try await Task.sleep(for: .milliseconds(400))
    #expect(transport.state == .searching)
    // A rejected port stays rejected until unplugged or an explicit restart.
    try await Task.sleep(for: .seconds(2))
    #expect(transport.state == .searching)
    transport.stop()
    includeUnavailable = true
    transport.start()
    try await Task.sleep(for: .milliseconds(50))
    let reply = [UInt8](repeating: 0, count: 26)
    reply.withUnsafeBytes { _ = Darwin.write(master, $0.baseAddress, $0.count) }
    try await Task.sleep(for: .milliseconds(350))
    #expect(transport.state == .connected(path))
}

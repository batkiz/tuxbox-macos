import Foundation
import Testing

@testable import TuxBoxCore

@Test func protocolDecodesPressAndRelease() {
    #expect(TourBoxProtocol.decode(0x01)?.control == .side)
    #expect(TourBoxProtocol.decode(0x01)?.pressed == true)
    #expect(TourBoxProtocol.decode(0x81)?.pressed == false)
    #expect(TourBoxProtocol.decode(0xff) == nil)
}

@Test func actionParserSupportsKeysMouseAndScroll() {
    #expect(ActionParser.parse("KEY_LEFTMETA+KEY_C") == [.key("KEY_LEFTMETA"), .key("KEY_C")])
    #expect(ActionParser.parse("BTN_LEFT") == [.mouseButton(.left)])
    #expect(ActionParser.parse("REL_WHEEL:-1") == [.scroll(vertical: -1, horizontal: 0)])
    #expect(ActionParser.parse("none").isEmpty)
}

@Test func disabledApplicationProfileDoesNotMatch() {
    let window = WindowInfo(appID: "com.example.Editor", appName: "Editor")
    var profile = Profile(name: "Editor")
    profile.appID = window.appID
    #expect(profile.matches(window))

    profile.enabled = false
    #expect(!profile.matches(window))
}

@Test func hapticMessageRetainsWireSizeAndHeader() {
    var config = HapticConfig()
    config.globalStrength = .strong
    config.globalSpeed = .slow
    let message = HapticMessageBuilder.message(for: config)
    #expect(message.count == 94)
    #expect(Array(message.prefix(4)) == [0xb5, 0x00, 0x5d, 0x04])
    #expect(message[4] == 0x0a)
    #expect(HapticMessageBuilder.BLEPackets(for: config).map(\.count) == [20, 20, 20, 20, 14])
}

@Test func profileRoundTripsThroughCompatibleINI() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("TuxBoxTests-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    var profile = Profile(name: "Final Cut")
    profile.appID = "com.apple.FinalCut"
    profile.enabled = false
    profile.mappings[.side] = "KEY_LEFTMETA+KEY_Z"
    profile.modifierButtons.insert(.top)
    profile.modifierMappings["top.dial_cw"] = "KEY_EQUAL"
    profile.doublePressActions[.side] = "KEY_LEFTMETA+KEY_LEFTSHIFT+KEY_Z"
    profile.onReleaseControls.insert(.tour)
    profile.mappings[.tour] = "KEY_SPACE"
    profile.haptics.globalStrength = .weak
    try store.save(profile)

    let loaded = try store.load().profiles.first { $0.name == "Final Cut" }
    #expect(loaded?.appID == profile.appID)
    #expect(loaded?.enabled == false)
    #expect(loaded?.mappings[.side] == "KEY_LEFTMETA+KEY_Z")
    #expect(loaded?.modifierButtons.contains(.top) == true)
    #expect(loaded?.modifierMappings["top.dial_cw"] == "KEY_EQUAL")
    #expect(loaded?.doublePressActions[.side] == "KEY_LEFTMETA+KEY_LEFTSHIFT+KEY_Z")
    #expect(loaded?.onReleaseControls.contains(.tour) == true)
    #expect(loaded?.haptics.globalStrength == .weak)
}

@Test func engineEmitsNormalModifierDoubleAndReleaseActions() {
    var profile = Profile(name: "test")
    profile.mappings[.side] = "KEY_A"
    profile.mappings[.tour] = "KEY_SPACE"
    profile.onReleaseControls.insert(.tour)
    profile.doublePressActions[.side] = "KEY_B"
    profile.modifierButtons.insert(.top)
    profile.modifierBaseActions[.top] = "KEY_LEFTSHIFT"
    profile.modifierMappings["top.side"] = "KEY_C"
    let emitter = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: emitter)
    var mappingTriggers: [MappingTrigger] = []
    engine.onMappingTriggered = { mappingTriggers.append($0) }

    engine.handle(control: .tour, pressed: true, timestamp: 1)
    engine.handle(control: .tour, pressed: false, timestamp: 1.1)
    #expect(emitter.records == [.tap([.key("KEY_SPACE")])])

    engine.handle(control: .side, pressed: true, timestamp: 2)
    engine.handle(control: .side, pressed: false, timestamp: 2.1)
    engine.handle(control: .side, pressed: true, timestamp: 2.2)
    #expect(emitter.records.contains(.press([.key("KEY_B")])))

    engine.handle(control: .side, pressed: false, timestamp: 2.3)
    engine.handle(control: .top, pressed: true, timestamp: 3)
    engine.handle(control: .side, pressed: true, timestamp: 3.1)
    #expect(
        emitter.records.suffix(3) == [
            .press([.key("KEY_LEFTSHIFT")]),
            .release([.key("KEY_LEFTSHIFT")]),
            .press([.key("KEY_C")])
        ])
    #expect(
        mappingTriggers.contains(
            MappingTrigger(
                control: .tour,
                action: "KEY_SPACE",
                kind: .onRelease
            )))
    #expect(
        mappingTriggers.contains(
            MappingTrigger(
                control: .side,
                action: "KEY_B",
                kind: .doublePress
            )))
    #expect(
        mappingTriggers.contains(
            MappingTrigger(
                control: .side,
                action: "KEY_C",
                kind: .modifierCombination(modifier: .top)
            )))
}

@Test func heldKeyboardModifierSurvivesAnotherTourBoxPress() {
    var profile = Profile(name: "test")
    profile.mappings[.short] = "KEY_LEFTMETA"
    profile.mappings[.dpadUp] = "KEY_C"
    let emitter = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: emitter)

    engine.handle(control: .short, pressed: true)
    engine.handle(control: .dpadUp, pressed: true)

    #expect(
        emitter.records == [
            .press([.key("KEY_LEFTMETA")]),
            .press([.key("KEY_C")])
        ])

    engine.handle(control: .dpadUp, pressed: false)
    engine.handle(control: .short, pressed: false)
    #expect(
        emitter.records.suffix(2) == [
            .release([.key("KEY_C")]),
            .release([.key("KEY_LEFTMETA")])
        ])
}

@Test func releasingComboModifierFirstDoesNotFireNormalReleaseAction() {
    var profile = Profile(name: "test")
    profile.mappings[.side] = "KEY_A"
    profile.onReleaseControls.insert(.side)
    profile.modifierButtons.insert(.top)
    profile.modifierMappings["top.side"] = "KEY_C"
    let emitter = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: emitter)

    engine.handle(control: .top, pressed: true)
    engine.handle(control: .side, pressed: true)
    engine.handle(control: .top, pressed: false)
    engine.handle(control: .side, pressed: false)

    #expect(
        emitter.records == [
            .press([.key("KEY_C")]),
            .release([.key("KEY_C")])
        ])
}

@Test func comboReleaseRestoresItsOwnerWhenAnotherModifierIsActive() {
    var profile = Profile(name: "test")
    profile.modifierButtons = [.top, .side]
    profile.modifierBaseActions[.top] = "KEY_LEFTSHIFT"
    profile.modifierBaseActions[.side] = "KEY_LEFTALT"
    profile.modifierMappings["top.tour"] = "KEY_C"
    profile.modifierMappings["side.tour"] = "KEY_D"
    let emitter = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: emitter)

    engine.handle(control: .top, pressed: true)
    engine.handle(control: .tour, pressed: true)
    engine.handle(control: .side, pressed: true)
    engine.handle(control: .tour, pressed: false)

    #expect(
        emitter.records == [
            .press([.key("KEY_LEFTSHIFT")]),
            .release([.key("KEY_LEFTSHIFT")]),
            .press([.key("KEY_C")]),
            .press([.key("KEY_LEFTALT")]),
            .release([.key("KEY_C")]),
            .press([.key("KEY_LEFTSHIFT")])
        ])
}

@Test func virtualHIDEmitterKeepsCommandInKeyboardReports() {
    let sender = RecordingVirtualHIDSender()
    let emitter = VirtualHIDInputEmitter(virtualHID: sender)

    emitter.press([.key("KEY_LEFTMETA")], modifierDelayMS: 0)
    emitter.press([.key("KEY_C")], modifierDelayMS: 0)
    emitter.release([.key("KEY_C")])
    emitter.release([.key("KEY_LEFTMETA")])

    #expect(
        sender.keyboardReports == [
            .init(modifiers: 1 << 3, keys: []),
            .init(modifiers: 1 << 3, keys: [0x06]),
            .init(modifiers: 1 << 3, keys: []),
            .init(modifiers: 0, keys: [])
        ])
}

@Test func virtualHIDEmitterSendsConsumerAndPointingReports() {
    let sender = RecordingVirtualHIDSender()
    let emitter = VirtualHIDInputEmitter(virtualHID: sender)

    emitter.press([.key("KEY_VOLUMEUP")], modifierDelayMS: 0)
    emitter.release([.key("KEY_VOLUMEUP")])
    emitter.press([.mouseButton(.left)], modifierDelayMS: 0)
    emitter.release([.mouseButton(.left)])
    emitter.tap([.scroll(vertical: 1, horizontal: -1)], modifierDelayMS: 0)

    #expect(
        sender.consumerReports == [
            [0x00e9],
            []
        ])
    #expect(
        sender.pointingReports == [
            .init(buttons: 1, vertical: 0, horizontal: 0),
            .init(buttons: 0, vertical: 0, horizontal: 0),
            .init(buttons: 0, vertical: 1, horizontal: -1)
        ])
}

@Test func virtualHIDEmitterReportsSendFailures() {
    let sender = RecordingVirtualHIDSender()
    sender.succeeds = false
    let emitter = VirtualHIDInputEmitter(virtualHID: sender)
    var failures: [String] = []
    emitter.onSendFailure = { failures.append($0) }

    emitter.press([.key("KEY_A")], modifierDelayMS: 0)
    emitter.press([.key("KEY_VOLUMEUP")], modifierDelayMS: 0)
    emitter.press([.mouseButton(.left)], modifierDelayMS: 0)
    emitter.tap([.scroll(vertical: 1, horizontal: 0)], modifierDelayMS: 0)
    emitter.releaseAll()

    #expect(
        failures == [
            "keyboard press KEY_A",
            "consumer press KEY_VOLUMEUP",
            "mouse press left",
            "scroll",
            "releaseAll keyboard",
            "releaseAll consumer",
            "releaseAll pointing"
        ])
}

private final class RecordingVirtualHIDSender: VirtualHIDReportSending {
    struct KeyboardReport: Equatable {
        var modifiers: UInt8
        var keys: Set<UInt16>
    }

    struct PointingReport: Equatable {
        var buttons: UInt32
        var vertical: Int8
        var horizontal: Int8
    }

    var keyboardReports: [KeyboardReport] = []
    var consumerReports: [Set<UInt16>] = []
    var pointingReports: [PointingReport] = []
    var succeeds = true
    var state: VirtualHIDState { .ready }

    func sendKeyboardReport(modifiers: UInt8, keys: Set<UInt16>) -> Bool {
        keyboardReports.append(.init(modifiers: modifiers, keys: keys))
        return succeeds
    }

    func sendConsumerReport(keys: Set<UInt16>) -> Bool {
        consumerReports.append(keys)
        return succeeds
    }

    func sendPointingReport(buttons: UInt32, vertical: Int8, horizontal: Int8) -> Bool {
        pointingReports.append(
            .init(
                buttons: buttons,
                vertical: vertical,
                horizontal: horizontal
            ))
        return succeeds
    }
}

private final class RecordingInputEmitter: InputEmitting {
    enum Record: Equatable {
        case press([InputAtom])
        case release([InputAtom])
        case tap([InputAtom])
        case releaseAll
    }

    private(set) var records: [Record] = []

    func press(_ atoms: [InputAtom], modifierDelayMS: Int) {
        records.append(.press(atoms))
    }

    func release(_ atoms: [InputAtom]) {
        records.append(.release(atoms))
    }

    func tap(_ atoms: [InputAtom], modifierDelayMS: Int) {
        records.append(.tap(atoms))
    }

    func releaseAll() {
        records.append(.releaseAll)
    }
}

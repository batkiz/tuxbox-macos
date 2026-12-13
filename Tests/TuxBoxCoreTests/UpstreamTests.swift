import CoreGraphics
import Foundation
import Testing

@testable import TuxBoxCore

@Test func upstreamProfileSurvivesTwoSavesAndRename() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    _ = try store.load()
    let url = store.profilesURL.appendingPathComponent("my_editor.profile")
    try #"""
    [profile]
    name = My Editor
    app_id = org.editor
    modifier_delay = 42
    haptic = strong
    haptic_speed = medium

    [mappings]
    side = KEY_LEFTCTRL + BTN_MOUSE   # alias
    side.on_release = true
    side.double = KEY_MIN_INTERESTING
    top = KEY_PERIOD
    top.on_release_disabled = true
    scroll_up = REL_DIAL:1

    [modifiers]
    tall = modifier
    tall.base_action = KEY_LEFTALT
    tall.knob_cw = KEY_LEFTCTRL+KEY_LEFTSHIFT+REL_HWHEEL:1

    [haptic]
    haptic.knob = off
    haptic.knob.tall = weak
    haptic_speed.knob.tall = slow

    [comments]
    side = Line one\nLine two
    side.double = Mute
    tall.base_action = Hold
    tall.knob_cw = Pan
    """#.write(to: url, atomically: true, encoding: .utf8)
    var first = try store.readProfile(from: url)
    #expect(first.mappings[.side] == "KEY_LEFTCTRL+BTN_LEFT")
    #expect(first.mappings[.top] == "KEY_DOT")
    #expect(first.doublePressActions[.side] == "KEY_MUTE")
    #expect(first.onReleaseControls == [.side])
    #expect(first.onReleaseDisabled == [.top])
    #expect(first.modifierButtons == [.tall])
    #expect(first.comments[.side] == "Line one\nLine two")
    #expect(first.modifierComments["tall.base_action"] == "Hold")
    #expect(first.haptics.globalStrength == .strong)
    let bytes = HapticMessageBuilder.message(for: first.haptics)
    #expect(bytes[4] == 1 && bytes[6] == 6 && bytes[24] == 9)
    for _ in 0..<2 {
        try store.save(first)
        let file = INIFile(contents: try String(contentsOf: url, encoding: .utf8))
        #expect(file["mappings", "side.on_release"] == "true")
        #expect(file["modifiers", "tall"] == "modifier")
        #expect(file["profile", "haptic_speed"] == "medium")
        #expect(try store.readProfile(from: url) == first)
    }
    first.name = "编辑器"
    try store.save(first, replacing: "My Editor")
    #expect(try store.load().profiles.map(\.name) == ["default", "编辑器"])
    try store.deleteProfile(named: first.name)
    #expect(!FileManager.default.fileExists(atPath: url.path))
}

@Test func allSupportedActionsRoundTrip() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let store = ConfigStore(rootURL: root)
    let url = root.appendingPathComponent("file.profile")
    for action in MacKeys.names + [
        "KEY_LEFTCTRL+BTN_LEFT", "KEY_LEFTALT+REL_WHEEL:-1", "KEY_LEFTCTRL+KEY_MUTE",
        "BTN_RIGHT", "BTN_MIDDLE", "REL_HWHEEL:1", "REL_DIAL:-1"
    ] {
        var profile = Profile(name: "Action")
        profile.mappings[.side] = action
        profile.mappings[.knobCW] = action
        #expect(!ActionParser.parse(action).isEmpty)
        try store.export(profile, to: url)
        try store.export(store.readProfile(from: url), to: url)
        #expect(try store.readProfile(from: url) == profile)
    }
    #expect(ActionParser.parse("KEY_BAD+KEY_Z").isEmpty)
    #expect(ActionParser.parse("KEY_LEFTCTRL", controlKey: .right) == [.key("KEY_RIGHTCTRL")])
    #expect(ActionParser.parse("KEY_LEFTCTRL", controlKey: .capslock) == [.key("KEY_CAPSLOCK")])
}

@Test func protectedNamesAndBackupRotation() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    for name in ["", "  ", "..", "../parent", "bad\nname", ".hidden", "Default", "[foo]"] {
        #expect(throws: ConfigStoreError.self) { try store.save(Profile(name: name)) }
    }
    _ = try store.load()
    #expect(throws: ConfigStoreError.self) { try store.deleteProfile(named: "default") }
    #expect(throws: ConfigStoreError.self) { try store.save(Profile(name: "foo"), replacing: "default") }
    for i in 0..<7 {
        var profile = Profile(name: "default")
        profile.mappings[.side] = "KEY_\(i)"
        try store.save(profile)
    }
    let backups = root.appendingPathComponent("backups/default.profile")
    #expect(try FileManager.default.contentsOfDirectory(atPath: backups.path).count == 5)
    let bad = root.appendingPathComponent("bad.profile")
    try "name = missing section".write(to: bad, atomically: true, encoding: .utf8)
    #expect(throws: ConfigStoreError.self) { try store.readProfile(from: bad) }
}

@Test func rulesUseAnyMatchAndSkipDisabledProfiles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    for name in ["B", "A", "0"] {
        var p = Profile(name: name)
        p.enabled = name != "0"
        p.appID = "org.example"
        p.windowClass = "Editor"
        p.windowTitle = "Document"
        try store.save(p)
    }
    let config = try store.load()
    for window in [WindowInfo(appID: "ORG.EXAMPLE"), WindowInfo(appName: "editor"), WindowInfo(title: "A document.txt")]
    {
        let match = config.profile(for: window)
        #expect(match.name == "A")
        #expect(config.conflicts(with: match) == ["B"])
    }
    #expect(config.profile(for: WindowInfo()).name == "default")
}

@Test func releaseWindowStartsAtFirstReleaseAndIsCancelledByCombo() {
    var profile = Profile(name: "test")
    profile.modifierButtons = [.top, .side]
    profile.modifierMappings["top.side"] = "KEY_Y"
    profile.modifierBaseActions[.top] = "KEY_X"
    profile.doublePressActions[.top] = "KEY_Z"
    profile.onReleaseControls = [.top, .side]
    let output = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: output)
    for (time, code) in [(1.0, 2), (2, 1), (2.1, 130), (2.2, 129), (2.3, 2), (5, 130), (5.2, 2), (5.3, 130)] {
        engine.handle(byte: UInt8(code), timestamp: time)
    }
    #expect(output.records == [.tap([.key("KEY_Y")]), .tap([.key("KEY_X")]), .tap([.key("KEY_Z")])])
}

@Test func repeatedTicksAndStaleReleases() {
    var profile = Profile(name: "test")
    profile.modifierButtons = [.tall]
    profile.modifierBaseActions[.tall] = "KEY_LEFTALT"
    profile.modifierMappings["tall.knob_cw"] = "KEY_RIGHT"
    profile.onReleaseControls = [.tall, .top]
    profile.mappings[.top] = "KEY_A"
    let output = RecordingInputEmitter()
    let engine = ButtonEventEngine(profile: profile, emitter: output)
    for code: UInt8 in [0x00, 0x44, 0x44, 0xc4, 0x80, 2] { engine.handle(byte: code) }
    engine.setProfile(profile)
    engine.handle(byte: 0x82)
    #expect(output.records == [.tap([.key("KEY_RIGHT")]), .tap([.key("KEY_RIGHT")]), .releaseAll])
}

@MainActor
@Test func nativeEmitterBalancesSharedKeysAndCancelsDelayedTaps() async throws {
    var edges = [String]()
    var masks = [CGEventFlags]()
    let emitter = NativeInputEmitter { atom, down, flags in
        if case .key(let name) = atom { edges.append((down ? "+" : "-") + name) }
        masks.append(flags)
    }
    let command = InputAtom.key("KEY_LEFTMETA")
    emitter.press([command], modifierDelayMS: 0)
    emitter.tap([command, .key("KEY_C")], modifierDelayMS: 0)
    emitter.release([command])
    #expect(edges == ["+KEY_LEFTMETA", "+KEY_C", "-KEY_C", "-KEY_LEFTMETA"])
    #expect(masks == [.maskCommand, .maskCommand, .maskCommand, []])
    emitter.tap([command, .key("KEY_X")], modifierDelayMS: 30)
    emitter.releaseAll()
    try await Task.sleep(for: .milliseconds(60))
    #expect(edges.suffix(2) == ["+KEY_LEFTMETA", "-KEY_LEFTMETA"])
    #expect(edges.count == 6)
}

@MainActor
@Test func mouseAndMediaChordsAlwaysReleaseInOrder() async throws {
    var events = [InputAtom]()
    var states = [Bool]()
    let emitter = NativeInputEmitter { atom, down, _ in
        events.append(atom); states.append(down)
    }
    let alt = InputAtom.key("KEY_LEFTALT")
    let wheel = InputAtom.scroll(vertical: -1, horizontal: 0)
    let mute = InputAtom.key("KEY_MUTE")
    emitter.tap([alt, wheel], modifierDelayMS: 0)
    emitter.tap([alt, mute], modifierDelayMS: 10)
    #expect(events == [alt])
    try await Task.sleep(for: .milliseconds(90))
    #expect(events == [alt, wheel, alt, alt, mute, mute, alt])
    #expect(states == [true, true, false, true, true, false, false])
}

@Test func examplesCanBeImportedAndMatchTheirApps() throws {
    let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Examples")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = ConfigStore(rootURL: root)
    for name in ["VSCode", "Gimp", "Krita", "Firefox"] {
        let profile = try store.readProfile(from: examples.appendingPathComponent(name + ".profile"))
        for value in profile.mappings.values where value != "none" {
            #expect(!ActionParser.parse(value).isEmpty)
        }
        try store.save(profile)
        #expect(try store.load().profile(for: WindowInfo(appName: profile.windowClass)) == profile)
    }
}

import Foundation

/// Emits every supported action through Karabiner VirtualHIDDevice.
public final class VirtualHIDInputEmitter: InputEmitting {
    private let virtualHID: any VirtualHIDReportSending
    private var modifiers: UInt8 = 0
    private var keyboardKeys: Set<UInt16> = []
    private var consumerKeys: Set<UInt16> = []
    private var mouseButtons: UInt32 = 0

    public var onSendFailure: ((String) -> Void)?

    public init(virtualHID: any VirtualHIDReportSending = VirtualHIDHelperClient()) {
        self.virtualHID = virtualHID
    }

    public var virtualHIDState: VirtualHIDState { virtualHID.state }

    public func press(_ atoms: [InputAtom], modifierDelayMS: Int) {
        let modifierAtoms = atoms.filter(\.isModifier)
        let remainingAtoms = atoms.filter { !$0.isModifier }
        modifierAtoms.forEach(pressAtom)
        if !modifierAtoms.isEmpty, !remainingAtoms.isEmpty, modifierDelayMS > 0 {
            usleep(useconds_t(modifierDelayMS * 1_000))
        }
        remainingAtoms.forEach(pressAtom)
    }

    public func release(_ atoms: [InputAtom]) {
        atoms.reversed().forEach(releaseAtom)
    }

    public func tap(_ atoms: [InputAtom], modifierDelayMS: Int) {
        press(atoms, modifierDelayMS: modifierDelayMS)
        release(atoms)
    }

    public func releaseAll() {
        modifiers = 0
        keyboardKeys.removeAll()
        consumerKeys.removeAll()
        mouseButtons = 0
        if !virtualHID.sendKeyboardReport(modifiers: 0, keys: []) {
            onSendFailure?("releaseAll keyboard")
        }
        if !virtualHID.sendConsumerReport(keys: []) {
            onSendFailure?("releaseAll consumer")
        }
        if !virtualHID.sendPointingReport(buttons: 0, vertical: 0, horizontal: 0) {
            onSendFailure?("releaseAll pointing")
        }
    }

    private func pressAtom(_ atom: InputAtom) {
        switch atom {
        case .key(let name):
            if let hid = Self.keyboardKeys[name] {
                if let mask = hid.modifierMask {
                    modifiers |= mask
                } else if let usage = hid.usage {
                    keyboardKeys.insert(usage)
                }
                if !virtualHID.sendKeyboardReport(modifiers: modifiers, keys: keyboardKeys) {
                    onSendFailure?("keyboard press \(name)")
                }
            } else if let usage = Self.consumerUsages[name] {
                consumerKeys.insert(usage)
                if !virtualHID.sendConsumerReport(keys: consumerKeys) {
                    onSendFailure?("consumer press \(name)")
                }
            }
        case .mouseButton(let button):
            mouseButtons |= Self.buttonMask(button)
            if !virtualHID.sendPointingReport(buttons: mouseButtons, vertical: 0, horizontal: 0) {
                onSendFailure?("mouse press \(button)")
            }
        case .scroll(let vertical, let horizontal):
            if !virtualHID.sendPointingReport(
                buttons: mouseButtons,
                vertical: Self.clampedInt8(vertical),
                horizontal: Self.clampedInt8(horizontal)
            ) {
                onSendFailure?("scroll")
            }
        }
    }

    private func releaseAtom(_ atom: InputAtom) {
        switch atom {
        case .key(let name):
            if let hid = Self.keyboardKeys[name] {
                if let mask = hid.modifierMask {
                    modifiers &= ~mask
                } else if let usage = hid.usage {
                    keyboardKeys.remove(usage)
                }
                if !virtualHID.sendKeyboardReport(modifiers: modifiers, keys: keyboardKeys) {
                    onSendFailure?("keyboard release \(name)")
                }
            } else if let usage = Self.consumerUsages[name] {
                consumerKeys.remove(usage)
                if !virtualHID.sendConsumerReport(keys: consumerKeys) {
                    onSendFailure?("consumer release \(name)")
                }
            }
        case .mouseButton(let button):
            mouseButtons &= ~Self.buttonMask(button)
            if !virtualHID.sendPointingReport(buttons: mouseButtons, vertical: 0, horizontal: 0) {
                onSendFailure?("mouse release \(button)")
            }
        case .scroll:
            break
        }
    }

    private static func buttonMask(_ button: MouseButton) -> UInt32 {
        switch button {
        case .left: 1 << 0
        case .right: 1 << 1
        case .middle: 1 << 2
        }
    }

    private static func clampedInt8(_ value: Int32) -> Int8 {
        Int8(clamping: value)
    }

    private struct HIDKey {
        var usage: UInt16?
        var modifierMask: UInt8?

        static func key(_ usage: UInt16) -> Self { .init(usage: usage, modifierMask: nil) }
        static func modifier(_ mask: UInt8) -> Self { .init(usage: nil, modifierMask: mask) }
    }

    // USB HID Usage Tables, Keyboard/Keypad page (0x07).
    private static let keyboardKeys: [String: HIDKey] = {
        var result: [String: HIDKey] = [
            "KEY_LEFTCTRL": .modifier(1 << 0),
            "KEY_LEFTSHIFT": .modifier(1 << 1),
            "KEY_LEFTALT": .modifier(1 << 2),
            "KEY_LEFTMETA": .modifier(1 << 3),
            "KEY_RIGHTCTRL": .modifier(1 << 4),
            "KEY_RIGHTSHIFT": .modifier(1 << 5),
            "KEY_RIGHTALT": .modifier(1 << 6),
            "KEY_RIGHTMETA": .modifier(1 << 7),
            "KEY_ENTER": .key(0x28), "KEY_ESC": .key(0x29),
            "KEY_BACKSPACE": .key(0x2a), "KEY_TAB": .key(0x2b),
            "KEY_SPACE": .key(0x2c), "KEY_MINUS": .key(0x2d),
            "KEY_EQUAL": .key(0x2e), "KEY_LEFTBRACE": .key(0x2f),
            "KEY_RIGHTBRACE": .key(0x30), "KEY_BACKSLASH": .key(0x31),
            "KEY_SEMICOLON": .key(0x33), "KEY_APOSTROPHE": .key(0x34),
            "KEY_GRAVE": .key(0x35), "KEY_COMMA": .key(0x36),
            "KEY_DOT": .key(0x37), "KEY_SLASH": .key(0x38),
            "KEY_CAPSLOCK": .key(0x39), "KEY_INSERT": .key(0x49),
            "KEY_HOME": .key(0x4a), "KEY_PAGEUP": .key(0x4b),
            "KEY_DELETE": .key(0x4c), "KEY_END": .key(0x4d),
            "KEY_PAGEDOWN": .key(0x4e), "KEY_RIGHT": .key(0x4f),
            "KEY_LEFT": .key(0x50), "KEY_DOWN": .key(0x51),
            "KEY_UP": .key(0x52), "KEY_NUMLOCK": .key(0x53),
            "KEY_KPSLASH": .key(0x54), "KEY_KPASTERISK": .key(0x55),
            "KEY_KPMINUS": .key(0x56), "KEY_KPPLUS": .key(0x57),
            "KEY_KPENTER": .key(0x58), "KEY_KPDOT": .key(0x63),
            "KEY_KPEQUAL": .key(0x67)
        ]
        for (offset, character) in Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").enumerated() {
            result["KEY_\(character)"] = .key(UInt16(0x04 + offset))
        }
        let digitUsages: [Character: UInt16] = [
            "1": 0x1e, "2": 0x1f, "3": 0x20, "4": 0x21, "5": 0x22,
            "6": 0x23, "7": 0x24, "8": 0x25, "9": 0x26, "0": 0x27
        ]
        for (digit, usage) in digitUsages { result["KEY_\(digit)"] = .key(usage) }
        for number in 1...12 { result["KEY_F\(number)"] = .key(UInt16(0x39 + number)) }
        for number in 13...19 { result["KEY_F\(number)"] = .key(UInt16(0x68 + number - 13)) }
        for number in 0...9 {
            result["KEY_KP\(number)"] = .key(number == 0 ? 0x62 : UInt16(0x58 + number))
        }
        return result
    }()

    // USB HID Consumer page (0x0c).
    private static let consumerUsages: [String: UInt16] = [
        "KEY_BRIGHTNESSUP": 0x006f,
        "KEY_BRIGHTNESSDOWN": 0x0070,
        "KEY_NEXTSONG": 0x00b5,
        "KEY_PREVIOUSSONG": 0x00b6,
        "KEY_PLAYPAUSE": 0x00cd,
        "KEY_MUTE": 0x00e2,
        "KEY_VOLUMEUP": 0x00e9,
        "KEY_VOLUMEDOWN": 0x00ea
    ]
}

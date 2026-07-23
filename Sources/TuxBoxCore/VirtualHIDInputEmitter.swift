import Foundation

/// Uses a real virtual HID keyboard when the privileged helper is ready, while
/// retaining Quartz for pointer, scroll, media, and unsupported keyboard events.
public final class VirtualHIDInputEmitter: InputEmitting {
    private let virtualHID: any VirtualHIDKeyboardSending
    private let quartz: any InputEmitting
    private var modifiers: UInt8 = 0
    private var keys: Set<UInt16> = []
    private var virtualHeldNames: Set<String> = []
    private var quartzHeldNames: Set<String> = []

    public init(
        virtualHID: any VirtualHIDKeyboardSending = VirtualHIDHelperClient(),
        quartz: any InputEmitting = QuartzInputEmitter()
    ) {
        self.virtualHID = virtualHID
        self.quartz = quartz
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
        keys.removeAll()
        virtualHeldNames.removeAll()
        _ = virtualHID.sendKeyboardReport(modifiers: 0, keys: [])
        quartzHeldNames.removeAll()
        quartz.releaseAll()
    }

    private func pressAtom(_ atom: InputAtom) {
        guard case .key(let name) = atom,
              let hid = Self.hidKeys[name] else {
            quartz.press([atom], modifierDelayMS: 0)
            return
        }

        let previousModifiers = modifiers
        let previousKeys = keys
        if let mask = hid.modifierMask {
            modifiers |= mask
        } else if let usage = hid.usage {
            keys.insert(usage)
        }

        if virtualHID.sendKeyboardReport(modifiers: modifiers, keys: keys) {
            virtualHeldNames.insert(name)
        } else {
            modifiers = previousModifiers
            keys = previousKeys
            quartzHeldNames.insert(name)
            quartz.press([atom], modifierDelayMS: 0)
        }
    }

    private func releaseAtom(_ atom: InputAtom) {
        guard case .key(let name) = atom else {
            quartz.release([atom])
            return
        }
        if quartzHeldNames.remove(name) != nil {
            quartz.release([atom])
            return
        }
        guard virtualHeldNames.remove(name) != nil,
              let hid = Self.hidKeys[name] else {
            quartz.release([atom])
            return
        }
        if let mask = hid.modifierMask {
            modifiers &= ~mask
        } else if let usage = hid.usage {
            keys.remove(usage)
        }
        _ = virtualHID.sendKeyboardReport(modifiers: modifiers, keys: keys)
    }

    private struct HIDKey {
        var usage: UInt16?
        var modifierMask: UInt8?

        static func key(_ usage: UInt16) -> Self { .init(usage: usage, modifierMask: nil) }
        static func modifier(_ mask: UInt8) -> Self { .init(usage: nil, modifierMask: mask) }
    }

    // USB HID Usage Tables, Keyboard/Keypad page (0x07).
    private static let hidKeys: [String: HIDKey] = {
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
            "KEY_KPEQUAL": .key(0x67),
        ]
        for (offset, character) in Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").enumerated() {
            result["KEY_\(character)"] = .key(UInt16(0x04 + offset))
        }
        let digitUsages: [Character: UInt16] = [
            "1": 0x1e, "2": 0x1f, "3": 0x20, "4": 0x21, "5": 0x22,
            "6": 0x23, "7": 0x24, "8": 0x25, "9": 0x26, "0": 0x27,
        ]
        for (digit, usage) in digitUsages { result["KEY_\(digit)"] = .key(usage) }
        for number in 1...12 { result["KEY_F\(number)"] = .key(UInt16(0x39 + number)) }
        for number in 13...19 { result["KEY_F\(number)"] = .key(UInt16(0x68 + number - 13)) }
        for number in 0...9 {
            result["KEY_KP\(number)"] = .key(number == 0 ? 0x62 : UInt16(0x58 + number))
        }
        return result
    }()
}

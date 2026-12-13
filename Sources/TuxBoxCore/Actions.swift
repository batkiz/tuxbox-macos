import CoreGraphics
import Foundation

public enum MouseButton: String, Sendable {
    case left, right, middle
}

public enum InputAtom: Hashable, Sendable {
    case key(String)
    case mouseButton(MouseButton)
    case scroll(vertical: Int32, horizontal: Int32)

    var isModifier: Bool {
        guard case .key(let name) = self else { return false }
        return MacKeys.flags[name] != nil
    }
}

/// Physical macOS virtual key codes, shared by shortcut recording and playback.
public enum MacKeys {
    public static let keyboard: [String: CGKeyCode] = {
        var codes: [String: CGKeyCode] = [
            "ENTER": 36, "TAB": 48, "SPACE": 49, "BACKSPACE": 51, "ESC": 53,
            "RIGHTMETA": 54, "LEFTMETA": 55, "LEFTSHIFT": 56, "CAPSLOCK": 57,
            "LEFTALT": 58, "LEFTCTRL": 59, "RIGHTSHIFT": 60, "RIGHTALT": 61, "RIGHTCTRL": 62,
            "MINUS": 27, "EQUAL": 24, "LEFTBRACE": 33, "RIGHTBRACE": 30, "APOSTROPHE": 39,
            "SEMICOLON": 41, "BACKSLASH": 42, "COMMA": 43, "SLASH": 44, "DOT": 47, "GRAVE": 50,
            "KPDOT": 65, "KPASTERISK": 67, "KPPLUS": 69, "NUMLOCK": 71, "KPSLASH": 75,
            "KPENTER": 76, "KPMINUS": 78, "KPEQUAL": 81, "CONTEXT_MENU": 110, "INSERT": 114,
            "HOME": 115, "PAGEUP": 116, "DELETE": 117, "END": 119, "PAGEDOWN": 121,
            "LEFT": 123, "RIGHT": 124, "DOWN": 125, "UP": 126
        ]
        let letters: [CGKeyCode] = [
            0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46, 45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 16, 6
        ]
        for (key, code) in zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", letters) { codes[String(key)] = code }
        for (n, code) in [29, 18, 19, 20, 21, 23, 22, 26, 28, 25].enumerated() { codes["\(n)"] = CGKeyCode(code) }
        for (n, code) in [82, 83, 84, 85, 86, 87, 88, 89, 91, 92].enumerated() { codes["KP\(n)"] = CGKeyCode(code) }
        let functions = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        for (i, code) in functions.enumerated() { codes["F\(i + 1)"] = CGKeyCode(code) }
        return Dictionary(uniqueKeysWithValues: codes.map { ("KEY_" + $0.key, $0.value) })
    }()

    // NX_KEYTYPE_* values for AppKit system-defined events.
    public static let media = [
        "KEY_VOLUMEUP": 0, "KEY_VOLUMEDOWN": 1, "KEY_BRIGHTNESSUP": 2, "KEY_BRIGHTNESSDOWN": 3,
        "KEY_MUTE": 7, "KEY_PLAYPAUSE": 16, "KEY_NEXTSONG": 17, "KEY_PREVIOUSSONG": 18
    ]

    static let flags: [String: CGEventFlags] = [
        "KEY_LEFTMETA": .maskCommand, "KEY_RIGHTMETA": .maskCommand,
        "KEY_LEFTSHIFT": .maskShift, "KEY_RIGHTSHIFT": .maskShift,
        "KEY_LEFTALT": .maskAlternate, "KEY_RIGHTALT": .maskAlternate,
        "KEY_LEFTCTRL": .maskControl, "KEY_RIGHTCTRL": .maskControl
    ]

    static let shortcuts = [
        "KEY_ZOOMIN": "KEY_EQUAL", "KEY_ZOOMOUT": "KEY_MINUS", "KEY_ZOOMRESET": "KEY_0",
        "KEY_STOPCD": "KEY_DOT"
    ]

    public static let names = (Array(keyboard.keys) + Array(media.keys) + Array(shortcuts.keys))
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
}

public enum ActionParser {
    public static func normalize(_ source: String) -> String {
        let aliases = ["BTN_MOUSE": "BTN_LEFT", "KEY_MIN_INTERESTING": "KEY_MUTE", "KEY_PERIOD": "KEY_DOT"]
        let parts = source.components(separatedBy: "+").map { part in
            let key = part.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return aliases[key] ?? key
        }
        return parts == [""] || parts == ["NONE"] ? "none" : parts.joined(separator: "+")
    }

    /// An invalid chord must not turn into a partial shortcut.
    public static func parse(_ source: String, controlKey: ControlKey = .left) -> [InputAtom] {
        var atoms = [InputAtom]()
        for part in normalize(source).components(separatedBy: "+") {
            switch part {
            case "BTN_LEFT": atoms.append(.mouseButton(.left))
            case "BTN_RIGHT": atoms.append(.mouseButton(.right))
            case "BTN_MIDDLE": atoms.append(.mouseButton(.middle))
            case "KEY_LEFTCTRL": atoms.append(.key(controlKey.action))
            default:
                if let shortcut = MacKeys.shortcuts[part] {
                    atoms += [.key("KEY_LEFTMETA"), .key(shortcut)]
                } else if MacKeys.keyboard[part] != nil || MacKeys.media[part] != nil {
                    atoms.append(.key(part))
                } else {
                    let pair = part.split(separator: ":", omittingEmptySubsequences: false)
                    guard pair.count == 2, let value = Int32(pair[1]) else { return [] }
                    switch pair[0] {
                    case "REL_WHEEL": atoms.append(.scroll(vertical: value, horizontal: 0))
                    case "REL_HWHEEL", "REL_DIAL": atoms.append(.scroll(vertical: 0, horizontal: value))
                    default: return []
                    }
                }
            }
        }
        return atoms
    }
}

public protocol InputEmitting: AnyObject {
    func press(_ atoms: [InputAtom], modifierDelayMS: Int)
    func release(_ atoms: [InputAtom])
    func tap(_ atoms: [InputAtom], modifierDelayMS: Int)
    func releaseAll()
}

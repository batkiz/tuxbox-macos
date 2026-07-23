import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public final class QuartzInputEmitter: InputEmitting {
    private var heldKeys: Set<CGKeyCode> = []
    private var heldButtons: Set<MouseButton> = []
    private let eventSource: CGEventSource?

    public init() {
        // Share the same modifier state table as physical HID devices. This
        // makes a synthesized held Command/Shift/Option/Control key visible
        // to real trackpad and mouse events.
        eventSource = CGEventSource(stateID: .hidSystemState)
    }

    public static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    @discardableResult
    public static func requestAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func press(_ atoms: [InputAtom], modifierDelayMS: Int) {
        let modifiers = atoms.filter(\.isModifier)
        let remaining = atoms.filter { !$0.isModifier }
        modifiers.forEach(pressAtom)
        if !modifiers.isEmpty, !remaining.isEmpty, modifierDelayMS > 0 {
            usleep(useconds_t(modifierDelayMS * 1_000))
        }
        remaining.forEach(pressAtom)
    }

    public func release(_ atoms: [InputAtom]) {
        atoms.reversed().forEach(releaseAtom)
    }

    public func tap(_ atoms: [InputAtom], modifierDelayMS: Int) {
        press(atoms, modifierDelayMS: modifierDelayMS)
        release(atoms)
    }

    public func releaseAll() {
        for code in Array(heldKeys) {
            heldKeys.remove(code)
            postKey(code, down: false)
        }
        for button in heldButtons {
            postMouse(button, down: false)
        }
        heldButtons.removeAll()
    }

    private func pressAtom(_ atom: InputAtom) {
        switch atom {
        case .key(let name):
            if let media = Self.mediaKeyCodes[name] {
                postMediaKey(media, down: true)
            } else if let code = Self.keyCodes[name] {
                heldKeys.insert(code)
                postKey(code, down: true)
            }
        case .mouseButton(let button):
            heldButtons.insert(button)
            postMouse(button, down: true)
        case .scroll(let vertical, let horizontal):
            let event = CGEvent(
                scrollWheelEvent2Source: eventSource,
                units: .line,
                wheelCount: 2,
                wheel1: vertical,
                wheel2: horizontal,
                wheel3: 0
            )
            event?.flags = currentFlags
            event?.post(tap: .cghidEventTap)
        }
    }

    private func releaseAtom(_ atom: InputAtom) {
        switch atom {
        case .key(let name):
            if let media = Self.mediaKeyCodes[name] {
                postMediaKey(media, down: false)
            } else if let code = Self.keyCodes[name] {
                heldKeys.remove(code)
                postKey(code, down: false)
            }
        case .mouseButton(let button):
            heldButtons.remove(button)
            postMouse(button, down: false)
        case .scroll:
            break
        }
    }

    private func postMouse(_ button: MouseButton, down: Bool) {
        let point = NSEvent.mouseLocation
        let cgPoint = CGPoint(x: point.x, y: NSScreen.screens.first.map { $0.frame.height - point.y } ?? point.y)
        let cgButton: CGMouseButton
        let eventType: CGEventType
        switch (button, down) {
        case (.left, true): (cgButton, eventType) = (.left, .leftMouseDown)
        case (.left, false): (cgButton, eventType) = (.left, .leftMouseUp)
        case (.right, true): (cgButton, eventType) = (.right, .rightMouseDown)
        case (.right, false): (cgButton, eventType) = (.right, .rightMouseUp)
        case (.middle, true): (cgButton, eventType) = (.center, .otherMouseDown)
        case (.middle, false): (cgButton, eventType) = (.center, .otherMouseUp)
        }
        CGEvent(
            mouseEventSource: eventSource,
            mouseType: eventType,
            mouseCursorPosition: cgPoint,
            mouseButton: cgButton
        )?
            .withFlags(currentFlags)
            .post(tap: .cghidEventTap)
    }

    private func postKey(_ code: CGKeyCode, down: Bool) {
        let event = CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: down)
        event?.flags = currentFlags
        event?.post(tap: .cghidEventTap)
    }

    private var currentFlags: CGEventFlags {
        var flags: CGEventFlags = []
        if heldKeys.contains(Self.keyCodes["KEY_LEFTMETA"]!)
            { flags.insert(.maskCommand) }
        if heldKeys.contains(Self.keyCodes["KEY_LEFTSHIFT"]!)
            || heldKeys.contains(Self.keyCodes["KEY_RIGHTSHIFT"]!)
            { flags.insert(.maskShift) }
        if heldKeys.contains(Self.keyCodes["KEY_LEFTALT"]!)
            || heldKeys.contains(Self.keyCodes["KEY_RIGHTALT"]!)
            { flags.insert(.maskAlternate) }
        if heldKeys.contains(Self.keyCodes["KEY_LEFTCTRL"]!)
            || heldKeys.contains(Self.keyCodes["KEY_RIGHTCTRL"]!)
            { flags.insert(.maskControl) }
        return flags
    }

    private func postMediaKey(_ key: Int32, down: Bool) {
        let flags = down ? 0xA00 : 0xB00
        let data1 = Int((key << 16) | Int32(flags))
        NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: 0,
            context: nil,
            subtype: 8,
            data1: data1,
            data2: -1
        )?.cgEvent?.post(tap: .cghidEventTap)
    }

    private static let mediaKeyCodes: [String: Int32] = [
        "KEY_VOLUMEUP": 0, "KEY_VOLUMEDOWN": 1, "KEY_MUTE": 7,
        "KEY_PLAYPAUSE": 16, "KEY_NEXTSONG": 17, "KEY_PREVIOUSSONG": 18,
        "KEY_BRIGHTNESSUP": 2, "KEY_BRIGHTNESSDOWN": 3,
    ]

    private static let keyCodes: [String: CGKeyCode] = [
        "KEY_A": 0, "KEY_S": 1, "KEY_D": 2, "KEY_F": 3, "KEY_H": 4, "KEY_G": 5,
        "KEY_Z": 6, "KEY_X": 7, "KEY_C": 8, "KEY_V": 9, "KEY_B": 11, "KEY_Q": 12,
        "KEY_W": 13, "KEY_E": 14, "KEY_R": 15, "KEY_Y": 16, "KEY_T": 17,
        "KEY_1": 18, "KEY_2": 19, "KEY_3": 20, "KEY_4": 21, "KEY_6": 22,
        "KEY_5": 23, "KEY_EQUAL": 24, "KEY_9": 25, "KEY_7": 26, "KEY_MINUS": 27,
        "KEY_8": 28, "KEY_0": 29, "KEY_RIGHTBRACE": 30, "KEY_O": 31, "KEY_U": 32,
        "KEY_LEFTBRACE": 33, "KEY_I": 34, "KEY_P": 35, "KEY_ENTER": 36,
        "KEY_L": 37, "KEY_J": 38, "KEY_APOSTROPHE": 39, "KEY_K": 40,
        "KEY_SEMICOLON": 41, "KEY_BACKSLASH": 42, "KEY_COMMA": 43,
        "KEY_SLASH": 44, "KEY_N": 45, "KEY_M": 46, "KEY_DOT": 47, "KEY_TAB": 48,
        "KEY_SPACE": 49, "KEY_GRAVE": 50, "KEY_BACKSPACE": 51, "KEY_ESC": 53,
        "KEY_LEFTMETA": 55, "KEY_LEFTSHIFT": 56, "KEY_CAPSLOCK": 57,
        "KEY_LEFTALT": 58, "KEY_LEFTCTRL": 59, "KEY_RIGHTSHIFT": 60,
        "KEY_RIGHTALT": 61, "KEY_RIGHTCTRL": 62, "KEY_FN": 63,
        "KEY_F17": 64, "KEY_KPDOT": 65, "KEY_KPASTERISK": 67, "KEY_KPPLUS": 69,
        "KEY_NUMLOCK": 71, "KEY_KPSLASH": 75, "KEY_KPENTER": 76,
        "KEY_KPMINUS": 78, "KEY_F18": 79, "KEY_F19": 80, "KEY_KPEQUAL": 81,
        "KEY_KP0": 82, "KEY_KP1": 83, "KEY_KP2": 84, "KEY_KP3": 85,
        "KEY_KP4": 86, "KEY_KP5": 87, "KEY_KP6": 88, "KEY_KP7": 89,
        "KEY_KP8": 91, "KEY_KP9": 92, "KEY_F5": 96, "KEY_F6": 97,
        "KEY_F7": 98, "KEY_F3": 99, "KEY_F8": 100, "KEY_F9": 101,
        "KEY_F11": 103, "KEY_F13": 105, "KEY_F16": 106, "KEY_F14": 107,
        "KEY_F10": 109, "KEY_F12": 111, "KEY_F15": 113, "KEY_INSERT": 114,
        "KEY_HOME": 115, "KEY_PAGEUP": 116, "KEY_DELETE": 117, "KEY_F4": 118,
        "KEY_END": 119, "KEY_F2": 120, "KEY_PAGEDOWN": 121, "KEY_F1": 122,
        "KEY_LEFT": 123, "KEY_RIGHT": 124, "KEY_DOWN": 125, "KEY_UP": 126,
    ]
}

private extension CGEvent {
    func withFlags(_ flags: CGEventFlags) -> CGEvent {
        self.flags = flags
        return self
    }
}

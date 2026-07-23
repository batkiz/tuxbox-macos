import Foundation

public enum MouseButton: String, Sendable {
    case left, right, middle
}

public enum InputAtom: Equatable, Sendable {
    case key(String)
    case mouseButton(MouseButton)
    case scroll(vertical: Int32, horizontal: Int32)

    var isModifier: Bool {
        guard case .key(let name) = self else { return false }
        return [
            "KEY_LEFTMETA", "KEY_LEFTSHIFT", "KEY_LEFTALT", "KEY_LEFTCTRL",
            "KEY_RIGHTMETA", "KEY_RIGHTSHIFT", "KEY_RIGHTALT", "KEY_RIGHTCTRL",
        ].contains(name)
    }
}

public enum ActionParser {
    public static func parse(_ source: String) -> [InputAtom] {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "none" else { return [] }

        return trimmed.split(separator: "+").compactMap { rawPart in
            let part = rawPart.trimmingCharacters(in: .whitespaces)
            if part.hasPrefix("REL_WHEEL:"),
               let value = Int32(part.dropFirst("REL_WHEEL:".count)) {
                return .scroll(vertical: value, horizontal: 0)
            }
            if part.hasPrefix("REL_HWHEEL:"),
               let value = Int32(part.dropFirst("REL_HWHEEL:".count)) {
                return .scroll(vertical: 0, horizontal: value)
            }
            switch part {
            case "BTN_LEFT": return .mouseButton(.left)
            case "BTN_RIGHT": return .mouseButton(.right)
            case "BTN_MIDDLE": return .mouseButton(.middle)
            default:
                return part.hasPrefix("KEY_") ? .key(part) : nil
            }
        }
    }
}

public protocol InputEmitting: AnyObject {
    func press(_ atoms: [InputAtom], modifierDelayMS: Int)
    func release(_ atoms: [InputAtom])
    func tap(_ atoms: [InputAtom], modifierDelayMS: Int)
    func releaseAll()
}

public final class RecordingInputEmitter: InputEmitting {
    public enum Record: Equatable {
        case press([InputAtom])
        case release([InputAtom])
        case tap([InputAtom])
        case releaseAll
    }

    public private(set) var records: [Record] = []
    public init() {}
    public func press(_ atoms: [InputAtom], modifierDelayMS: Int) { records.append(.press(atoms)) }
    public func release(_ atoms: [InputAtom]) { records.append(.release(atoms)) }
    public func tap(_ atoms: [InputAtom], modifierDelayMS: Int) { records.append(.tap(atoms)) }
    public func releaseAll() { records.append(.releaseAll) }
}

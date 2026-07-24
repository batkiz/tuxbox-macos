import SwiftUI

struct ActionMappingEditor: View {
    private enum ActionKind: String, CaseIterable, Identifiable {
        case keyboard
        case mouse
        case none
        case custom

        var id: Self { self }

        var label: String {
            switch self {
            case .keyboard: return "Keyboard"
            case .mouse: return "Mouse"
            case .none: return "None"
            case .custom: return "Custom"
            }
        }
    }

    private struct KeyOption: Identifiable {
        let label: String
        let value: String
        var id: String { value }
    }

    private struct MouseOption: Identifiable {
        let label: String
        let value: String
        var id: String { value }
    }

    private static let modifiers: [(label: String, value: String)] = [
        ("Control", "KEY_LEFTCTRL"),
        ("Option", "KEY_LEFTALT"),
        ("Shift", "KEY_LEFTSHIFT"),
        ("Command", "KEY_LEFTMETA")
    ]

    private static let keyOptions: [KeyOption] = {
        var options = [KeyOption(label: "No key", value: "")]
        options += Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map {
            KeyOption(label: String($0), value: "KEY_\($0)")
        }
        options += Array("1234567890").map {
            KeyOption(label: String($0), value: "KEY_\($0)")
        }
        options += [
            KeyOption(label: "Space", value: "KEY_SPACE"),
            KeyOption(label: "Return", value: "KEY_ENTER"),
            KeyOption(label: "Escape", value: "KEY_ESC"),
            KeyOption(label: "Tab", value: "KEY_TAB"),
            KeyOption(label: "Backspace", value: "KEY_BACKSPACE"),
            KeyOption(label: "Delete", value: "KEY_DELETE"),
            KeyOption(label: "Insert", value: "KEY_INSERT"),
            KeyOption(label: "Home", value: "KEY_HOME"),
            KeyOption(label: "End", value: "KEY_END"),
            KeyOption(label: "Page Up", value: "KEY_PAGEUP"),
            KeyOption(label: "Page Down", value: "KEY_PAGEDOWN"),
            KeyOption(label: "Up Arrow", value: "KEY_UP"),
            KeyOption(label: "Down Arrow", value: "KEY_DOWN"),
            KeyOption(label: "Left Arrow", value: "KEY_LEFT"),
            KeyOption(label: "Right Arrow", value: "KEY_RIGHT"),
            KeyOption(label: "=", value: "KEY_EQUAL"),
            KeyOption(label: "-", value: "KEY_MINUS"),
            KeyOption(label: "[", value: "KEY_LEFTBRACE"),
            KeyOption(label: "]", value: "KEY_RIGHTBRACE"),
            KeyOption(label: ";", value: "KEY_SEMICOLON"),
            KeyOption(label: "'", value: "KEY_APOSTROPHE"),
            KeyOption(label: ",", value: "KEY_COMMA"),
            KeyOption(label: ".", value: "KEY_DOT"),
            KeyOption(label: "/", value: "KEY_SLASH"),
            KeyOption(label: "\\", value: "KEY_BACKSLASH"),
            KeyOption(label: "`", value: "KEY_GRAVE")
        ]
        options += (1...19).map { KeyOption(label: "F\($0)", value: "KEY_F\($0)") }
        options += [
            KeyOption(label: "Volume Up", value: "KEY_VOLUMEUP"),
            KeyOption(label: "Volume Down", value: "KEY_VOLUMEDOWN"),
            KeyOption(label: "Mute", value: "KEY_MUTE"),
            KeyOption(label: "Play / Pause", value: "KEY_PLAYPAUSE"),
            KeyOption(label: "Previous Track", value: "KEY_PREVIOUSSONG"),
            KeyOption(label: "Next Track", value: "KEY_NEXTSONG"),
            KeyOption(label: "Brightness Up", value: "KEY_BRIGHTNESSUP"),
            KeyOption(label: "Brightness Down", value: "KEY_BRIGHTNESSDOWN")
        ]
        return options
    }()

    private static let mouseOptions = [
        MouseOption(label: "Scroll Up", value: "REL_WHEEL:1"),
        MouseOption(label: "Scroll Down", value: "REL_WHEEL:-1"),
        MouseOption(label: "Scroll Left", value: "REL_HWHEEL:-1"),
        MouseOption(label: "Scroll Right", value: "REL_HWHEEL:1"),
        MouseOption(label: "Left Click", value: "BTN_LEFT"),
        MouseOption(label: "Right Click", value: "BTN_RIGHT"),
        MouseOption(label: "Middle Click", value: "BTN_MIDDLE")
    ]

    let title: String
    let action: Binding<String>
    let emptyValue: String
    @State private var kind: ActionKind

    init(title: String, action: Binding<String>, emptyValue: String = "none") {
        self.title = title
        self.action = action
        self.emptyValue = emptyValue
        _kind = State(initialValue: Self.kind(for: action.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(title, selection: kindBinding) {
                ForEach(ActionKind.allCases) { kind in
                    Text(appLocalized(kind.label)).tag(kind)
                }
            }

            switch kind {
            case .keyboard:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        ForEach(Self.modifiers, id: \.value) { modifier in
                            Toggle(modifier.label, isOn: modifierBinding(modifier.value))
                                .toggleStyle(.button)
                        }
                        Spacer()
                        Picker(appLocalized("Key"), selection: keyboardKeyBinding) {
                            ForEach(Self.keyOptions) { option in
                                // Physical key names are intentionally language-neutral.
                                Text(option.label).tag(option.value)
                            }
                        }
                        .frame(minWidth: 150)
                    }
                    if keyboardKeyBinding.wrappedValue.isEmpty,
                        Self.modifiers.contains(where: {
                            Self.parts(of: action.wrappedValue).contains($0.value)
                        })
                    {
                        Text(appLocalized("Hold this TourBox control to use the selected keyboard modifiers."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            case .mouse:
                HStack {
                    ForEach(Self.modifiers, id: \.value) { modifier in
                        Toggle(modifier.label, isOn: modifierBinding(modifier.value))
                            .toggleStyle(.button)
                    }
                    Spacer()
                    Picker(appLocalized("Action"), selection: mouseActionBinding) {
                        ForEach(Self.mouseOptions) { option in
                            Text(appLocalized(option.label)).tag(option.value)
                        }
                    }
                    .frame(minWidth: 170)
                }
            case .custom:
                TextField(appLocalized("Raw mapping"), text: action)
                    .help(appLocalized("Examples: KEY_LEFTMETA+KEY_C or REL_WHEEL:1"))
            case .none:
                EmptyView()
            }
        }
    }

    private var kindBinding: Binding<ActionKind> {
        Binding {
            kind
        } set: { newKind in
            kind = newKind
            switch newKind {
            case .keyboard:
                if !Self.isKeyboard(action.wrappedValue) {
                    action.wrappedValue = "KEY_SPACE"
                }
            case .mouse:
                if Self.mouseValue(in: action.wrappedValue) == nil {
                    action.wrappedValue = Self.mouseOptions[0].value
                }
            case .none:
                action.wrappedValue = emptyValue
            case .custom:
                break
            }
        }
    }

    private var keyboardKeyBinding: Binding<String> {
        Binding {
            Self.keyboardKey(in: action.wrappedValue) ?? ""
        } set: { key in
            rebuild(withAction: key)
        }
    }

    private var mouseActionBinding: Binding<String> {
        Binding {
            Self.mouseValue(in: action.wrappedValue) ?? Self.mouseOptions[0].value
        } set: { value in
            rebuild(withAction: value)
        }
    }

    private func modifierBinding(_ modifier: String) -> Binding<Bool> {
        Binding {
            Self.parts(of: action.wrappedValue).contains(modifier)
        } set: { enabled in
            var parts = Self.parts(of: action.wrappedValue)
            parts.removeAll { $0 == modifier }
            if enabled {
                parts.insert(modifier, at: 0)
            }
            action.wrappedValue = Self.normalized(parts)
        }
    }

    private func rebuild(withAction selectedAction: String) {
        let selectedModifiers = Self.modifiers.map(\.value).filter {
            Self.parts(of: action.wrappedValue).contains($0)
        }
        action.wrappedValue = Self.normalized(selectedModifiers + [selectedAction])
    }

    private static func kind(for action: String) -> ActionKind {
        let trimmed = action.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.lowercased() == "none" { return .none }
        if mouseValue(in: action) != nil { return .mouse }
        if isKeyboard(action) { return .keyboard }
        return .custom
    }

    private static func isKeyboard(_ action: String) -> Bool {
        let parts = parts(of: action)
        guard !parts.isEmpty, parts.allSatisfy({ $0.hasPrefix("KEY_") }) else { return false }
        let keys = parts.filter { part in !modifiers.contains { $0.value == part } }
        return keys.count <= 1 && (keys.first.map { keyOptions.map(\.value).contains($0) } ?? true)
    }

    private static func keyboardKey(in action: String) -> String? {
        parts(of: action).first { part in
            !modifiers.contains { $0.value == part }
        }
    }

    private static func mouseValue(in action: String) -> String? {
        let parts = parts(of: action)
        let actions = parts.filter { mouseOptions.map(\.value).contains($0) }
        let validParts = parts.allSatisfy { part in
            actions.contains(part) || modifiers.contains { $0.value == part }
        }
        return actions.count == 1 && validParts ? actions[0] : nil
    }

    private static func parts(of action: String) -> [String] {
        action
            .split(separator: "+")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.lowercased() != "none" }
    }

    private static func normalized(_ parts: [String]) -> String {
        let result = parts.filter { !$0.isEmpty }
        return result.isEmpty ? "none" : result.joined(separator: "+")
    }
}

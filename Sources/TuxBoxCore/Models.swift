import Foundation

public enum Control: String, CaseIterable, Codable, Identifiable, Sendable {
    case side, top, tall, short, c1, c2, tour
    case dpadUp = "dpad_up"
    case dpadDown = "dpad_down"
    case dpadLeft = "dpad_left"
    case dpadRight = "dpad_right"
    case scrollUp = "scroll_up"
    case scrollDown = "scroll_down"
    case scrollClick = "scroll_click"
    case knobCW = "knob_cw"
    case knobCCW = "knob_ccw"
    case knobClick = "knob_click"
    case dialCW = "dial_cw"
    case dialCCW = "dial_ccw"
    case dialClick = "dial_click"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dpadUp: "D-pad Up"
        case .dpadDown: "D-pad Down"
        case .dpadLeft: "D-pad Left"
        case .dpadRight: "D-pad Right"
        case .scrollUp: "Scroll Up"
        case .scrollDown: "Scroll Down"
        case .scrollClick: "Scroll Click"
        case .knobCW: "Knob Clockwise"
        case .knobCCW: "Knob Counter-clockwise"
        case .knobClick: "Knob Click"
        case .dialCW: "Dial Clockwise"
        case .dialCCW: "Dial Counter-clockwise"
        case .dialClick: "Dial Click"
        default: rawValue.capitalized
        }
    }

    public var isRotary: Bool {
        switch self {
        case .scrollUp, .scrollDown, .knobCW, .knobCCW, .dialCW, .dialCCW:
            true
        default:
            false
        }
    }
}

public struct WindowInfo: Equatable, Sendable {
    public var appID: String
    public var appName: String
    public var title: String

    public init(appID: String = "", appName: String = "", title: String = "") {
        self.appID = appID
        self.appName = appName
        self.title = title
    }
}

public enum HapticStrength: String, CaseIterable, Codable, Sendable {
    case off, weak, strong

    public var byte: UInt8 {
        switch self {
        case .off: 0x00
        case .weak: 0x04
        case .strong: 0x08
        }
    }

    public init(configValue: String?) {
        switch configValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "weak", "light", "low", "1": self = .weak
        case "strong", "heavy", "high", "2": self = .strong
        default: self = .off
        }
    }
}

public enum HapticSpeed: String, CaseIterable, Codable, Sendable {
    case fast, medium, slow

    public var byte: UInt8 {
        switch self {
        case .fast: 0x00
        case .medium: 0x01
        case .slow: 0x02
        }
    }

    public init(configValue: String?) {
        switch configValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "medium", "med", "normal", "1": self = .medium
        case "slow", "low", "2": self = .slow
        default: self = .fast
        }
    }
}

public struct HapticConfig: Equatable, Codable, Sendable {
    public var globalStrength: HapticStrength = .off
    public var globalSpeed: HapticSpeed = .fast
    public var strengths: [String: HapticStrength] = [:]
    public var speeds: [String: HapticSpeed] = [:]

    public init() {}

    public func strength(dial: String, modifier: Control? = nil) -> HapticStrength {
        if let modifier, let value = strengths["\(dial).\(modifier.rawValue)"] {
            return value
        }
        return strengths[dial] ?? globalStrength
    }

    public func speed(dial: String, modifier: Control? = nil) -> HapticSpeed {
        if let modifier, let value = speeds["\(dial).\(modifier.rawValue)"] {
            return value
        }
        return speeds[dial] ?? globalSpeed
    }
}

public struct Profile: Identifiable, Equatable, Codable, Sendable {
    public var id: String { name }
    public var name: String
    public var appID: String = ""
    public var windowClass: String = ""
    public var windowTitle: String = ""
    public var enabled = true
    public var doubleClickTimeoutMS = 300
    public var modifierDelayMS: Int?
    public var mappings: [Control: String] = [:]
    public var comments: [Control: String] = [:]
    public var modifierButtons: Set<Control> = []
    public var modifierBaseActions: [Control: String] = [:]
    public var modifierMappings: [String: String] = [:]
    public var modifierComments: [String: String] = [:]
    public var doublePressActions: [Control: String] = [:]
    public var doublePressComments: [Control: String] = [:]
    public var onReleaseControls: Set<Control> = []
    public var haptics = HapticConfig()

    public init(name: String) {
        self.name = name
        for control in Control.allCases {
            mappings[control] = "none"
        }
    }

    public func matches(_ window: WindowInfo) -> Bool {
        guard enabled || name == "default" else { return false }
        if !appID.isEmpty, appID.caseInsensitiveCompare(window.appID) == .orderedSame {
            return true
        }
        if !windowClass.isEmpty,
            windowClass.caseInsensitiveCompare(window.appName) == .orderedSame
        {
            return true
        }
        if !windowTitle.isEmpty,
            window.title.range(of: windowTitle, options: .caseInsensitive) != nil
        {
            return true
        }
        return false
    }

    public func comboKey(modifier: Control, control: Control) -> String {
        "\(modifier.rawValue).\(control.rawValue)"
    }
}

public struct DeviceSettings: Equatable, Sendable {
    public var usbPort: String?
    public var modifierDelayMS = 0
    public var forceHaptics = false

    public init() {}
}

public struct Configuration: Equatable, Sendable {
    public var device = DeviceSettings()
    public var profiles: [Profile] = []

    public init() {}

    public var defaultProfile: Profile {
        profiles.first(where: { $0.name == "default" }) ?? Profile(name: "default")
    }
}

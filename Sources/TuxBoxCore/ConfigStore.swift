import Foundation

public struct INIFile: Equatable, Sendable {
    public var sections: [String: [String: String]] = [:]

    public init() {}

    public init(contents: String) {
        var current = ""
        for rawLine in contents.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix(";") else { continue }
            if line.hasPrefix("["), line.hasSuffix("]") {
                current = String(line.dropFirst().dropLast()).lowercased()
                if sections[current] == nil { sections[current] = [:] }
                continue
            }
            guard let separator = line.firstIndex(of: "=") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            sections[current, default: [:]][key] = value
        }
    }

    public subscript(section: String, key: String) -> String? {
        get { sections[section.lowercased()]?[key.lowercased()] }
        set { sections[section.lowercased(), default: [:]][key.lowercased()] = newValue }
    }

    public func rendered(sectionOrder: [String] = []) -> String {
        let prioritized = sectionOrder.filter { sections[$0] != nil }
        let remaining = sections.keys.filter { !prioritized.contains($0) }.sorted()
        return (prioritized + remaining).map { section in
            let pairs = sections[section, default: [:]].keys.sorted().map {
                "\($0) = \(sections[section]?[$0] ?? "")"
            }
            return "[\(section)]\n" + pairs.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

public enum ConfigStoreError: LocalizedError {
    case invalidProfileName

    public var errorDescription: String? {
        switch self {
        case .invalidProfileName: "Profile names may contain letters, numbers, spaces, dots, dashes, and underscores."
        }
    }
}

public final class ConfigStore {
    public let rootURL: URL
    public var profilesURL: URL { rootURL.appendingPathComponent("profiles", isDirectory: true) }
    public var configURL: URL { rootURL.appendingPathComponent("config.conf") }

    public init(rootURL: URL? = nil) {
        self.rootURL =
            rootURL
            ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/tuxbox", isDirectory: true)
    }

    public func load() throws -> Configuration {
        try ensureDirectories()
        var configuration = Configuration()
        configuration.device = try loadDeviceSettings()
        configuration.profiles = try loadProfiles()
        if configuration.profiles.isEmpty {
            let profile = Self.defaultProfile()
            try save(profile)
            configuration.profiles = [profile]
        }
        configuration.profiles.sort {
            if $0.name == "default" { return true }
            if $1.name == "default" { return false }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return configuration
    }

    public func save(_ profile: Profile) throws {
        guard Self.isValidProfileName(profile.name) else { throw ConfigStoreError.invalidProfileName }
        try ensureDirectories()
        let destination = profileURL(named: profile.name)
        let data = render(profile).data(using: .utf8)!
        try data.write(to: destination, options: .atomic)
    }

    public func deleteProfile(named name: String) throws {
        guard name != "default" else { return }
        let url = profileURL(named: name)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    public func profileURL(named name: String) -> URL {
        profilesURL.appendingPathComponent(name).appendingPathExtension("profile")
    }

    public static func defaultProfile() -> Profile {
        var profile = Profile(name: "default")
        profile.mappings[.dpadUp] = "KEY_UP"
        profile.mappings[.dpadDown] = "KEY_DOWN"
        profile.mappings[.dpadLeft] = "KEY_LEFT"
        profile.mappings[.dpadRight] = "KEY_RIGHT"
        profile.mappings[.scrollUp] = "REL_WHEEL:1"
        profile.mappings[.scrollDown] = "REL_WHEEL:-1"
        profile.mappings[.knobCW] = "KEY_RIGHT"
        profile.mappings[.knobCCW] = "KEY_LEFT"
        profile.mappings[.dialCW] = "KEY_EQUAL"
        profile.mappings[.dialCCW] = "KEY_MINUS"
        profile.mappings[.tour] = "KEY_SPACE"
        return profile
    }

    public static func isValidProfileName(_ name: String) -> Bool {
        !name.isEmpty && name.range(of: #"^[\p{L}\p{N} ._-]+$"#, options: .regularExpression) != nil
    }

    private func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: profilesURL, withIntermediateDirectories: true)
    }

    private func loadDeviceSettings() throws -> DeviceSettings {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return DeviceSettings() }
        let ini = INIFile(contents: try String(contentsOf: configURL, encoding: .utf8))
        var settings = DeviceSettings()
        settings.usbPort = ini["device", "usb_port"]
        settings.modifierDelayMS = Int(ini["device", "modifier_delay"] ?? "") ?? 0
        settings.forceHaptics = Self.bool(ini["device", "force_haptics"]) ?? false
        return settings
    }

    private func loadProfiles() throws -> [Profile] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: profilesURL,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "profile" }
        return try urls.map(loadProfile)
    }

    private func loadProfile(from url: URL) throws -> Profile {
        let ini = INIFile(contents: try String(contentsOf: url, encoding: .utf8))
        let fallbackName = url.deletingPathExtension().lastPathComponent
        var profile = Profile(name: ini["profile", "name"] ?? fallbackName)
        profile.appID = ini["profile", "app_id"] ?? ""
        profile.windowClass = ini["profile", "window_class"] ?? ""
        profile.windowTitle = ini["profile", "window_title"] ?? ""
        profile.enabled = Self.bool(ini["profile", "enabled"]) ?? true
        profile.doubleClickTimeoutMS = Int(ini["profile", "double_click_timeout"] ?? "") ?? 300
        profile.modifierDelayMS = Int(ini["profile", "modifier_delay"] ?? "")

        for (rawKey, value) in ini.sections["mappings", default: [:]] {
            if rawKey.hasSuffix(".double") {
                let controlName = String(rawKey.dropLast(".double".count))
                if let control = Control(rawValue: controlName) { profile.doublePressActions[control] = value }
            } else if rawKey.hasSuffix(".on_release_disabled") {
                continue
            } else if rawKey.hasSuffix(".on_release") {
                let controlName = String(rawKey.dropLast(".on_release".count))
                if let control = Control(rawValue: controlName) {
                    profile.mappings[control] = value
                    profile.onReleaseControls.insert(control)
                }
            } else if let control = Control(rawValue: rawKey) {
                if value.lowercased() == "modifier" {
                    profile.modifierButtons.insert(control)
                    profile.mappings[control] = "none"
                } else {
                    profile.mappings[control] = value
                }
            }
        }

        for (key, value) in ini.sections["modifiers", default: [:]] {
            if key.hasSuffix(".base_action") {
                let name = String(key.dropLast(".base_action".count))
                if let control = Control(rawValue: name) { profile.modifierBaseActions[control] = value }
            } else {
                profile.modifierMappings[key] = value
            }
        }

        for (rawKey, value) in ini.sections["comments", default: [:]] {
            if rawKey.hasSuffix(".double") {
                let name = String(rawKey.dropLast(".double".count))
                if let control = Control(rawValue: name) { profile.doublePressComments[control] = value }
            } else if let control = Control(rawValue: rawKey) {
                profile.comments[control] = value
            } else {
                profile.modifierComments[rawKey] = value
            }
        }

        let haptic = ini.sections["haptic", default: [:]]
        profile.haptics.globalStrength = HapticStrength(configValue: haptic["haptic"])
        profile.haptics.globalSpeed = HapticSpeed(configValue: haptic["haptic_speed"])
        for (key, value) in haptic {
            if key.hasPrefix("haptic_speed.") {
                profile.haptics.speeds[String(key.dropFirst("haptic_speed.".count))] = HapticSpeed(configValue: value)
            } else if key.hasPrefix("haptic.") {
                profile.haptics.strengths[String(key.dropFirst("haptic.".count))] = HapticStrength(configValue: value)
            }
        }
        return profile
    }

    private func render(_ profile: Profile) -> String {
        var ini = INIFile()
        ini["profile", "name"] = profile.name
        ini["profile", "app_id"] = profile.appID
        ini["profile", "window_class"] = profile.windowClass
        ini["profile", "window_title"] = profile.windowTitle
        ini["profile", "enabled"] = profile.enabled ? "true" : "false"
        ini["profile", "double_click_timeout"] = String(profile.doubleClickTimeoutMS)
        if let delay = profile.modifierDelayMS { ini["profile", "modifier_delay"] = String(delay) }

        for control in Control.allCases {
            if profile.modifierButtons.contains(control) {
                ini["mappings", control.rawValue] = "modifier"
            } else if profile.onReleaseControls.contains(control) {
                ini["mappings", "\(control.rawValue).on_release"] = profile.mappings[control] ?? "none"
            } else {
                ini["mappings", control.rawValue] = profile.mappings[control] ?? "none"
            }
            if let action = profile.doublePressActions[control], !action.isEmpty {
                ini["mappings", "\(control.rawValue).double"] = action
            }
            if let comment = profile.comments[control], !comment.isEmpty {
                ini["comments", control.rawValue] = comment
            }
            if let comment = profile.doublePressComments[control], !comment.isEmpty {
                ini["comments", "\(control.rawValue).double"] = comment
            }
        }
        for (control, action) in profile.modifierBaseActions {
            ini["modifiers", "\(control.rawValue).base_action"] = action
        }
        for (key, action) in profile.modifierMappings { ini["modifiers", key] = action }
        for (key, comment) in profile.modifierComments where !comment.isEmpty { ini["comments", key] = comment }

        ini["haptic", "haptic"] = profile.haptics.globalStrength.rawValue
        ini["haptic", "haptic_speed"] = profile.haptics.globalSpeed.rawValue
        for (key, value) in profile.haptics.strengths { ini["haptic", "haptic.\(key)"] = value.rawValue }
        for (key, value) in profile.haptics.speeds { ini["haptic", "haptic_speed.\(key)"] = value.rawValue }
        return ini.rendered(sectionOrder: ["profile", "mappings", "modifiers", "haptic", "comments"])
    }

    private static func bool(_ value: String?) -> Bool? {
        guard let value else { return nil }
        switch value.lowercased() {
        case "1", "true", "yes", "on": return true
        case "0", "false", "no", "off": return false
        default: return nil
        }
    }
}

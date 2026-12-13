import Foundation

enum ProfileCodec {
    static func read(_ url: URL) throws -> Profile {
        let ini = INIFile(contents: try String(contentsOf: url, encoding: .utf8))
        guard let name = ini["profile", "name"], ConfigStore.isValidProfileName(name) else {
            throw ConfigStoreError.invalidFile(url.lastPathComponent)
        }
        var profile = Profile(name: name)
        profile.appID = ini["profile", "app_id"] ?? ""
        profile.windowClass = ini["profile", "window_class"] ?? ""
        profile.windowTitle = ini["profile", "window_title"] ?? ""
        profile.enabled = name == "default" || (ini["profile", "enabled"].map(isTrue) ?? true)
        profile.doubleClickTimeoutMS = Int(ini["profile", "double_click_timeout"] ?? "") ?? 300
        profile.modifierDelayMS = Int(ini["profile", "modifier_delay"] ?? "")

        for control in Control.allCases {
            let key = control.rawValue
            let binding = ini["mappings", key] ?? "none"
            if !control.isRotary
                && (binding.lowercased() == "modifier" || ini["modifiers", key]?.lowercased() == "modifier")
            {
                profile.modifierButtons.insert(control)
                if let base = ini["modifiers", key + ".base_action"] {
                    profile.modifierBaseActions[control] = ActionParser.normalize(base)
                }
                for target in Control.allCases where target != control {
                    let combo = profile.comboKey(modifier: control, control: target)
                    if let value = ini["modifiers", combo] {
                        profile.modifierMappings[combo] = ActionParser.normalize(value)
                    }
                }
            } else {
                profile.mappings[control] = ActionParser.normalize(binding)
            }
            guard !control.isRotary else { continue }
            if let value = ini["mappings", key + ".double"] {
                profile.doublePressActions[control] = ActionParser.normalize(value)
            }
            if isTrue(ini["mappings", key + ".on_release"] ?? "") { profile.onReleaseControls.insert(control) }
            if isTrue(ini["mappings", key + ".on_release_disabled"] ?? "") { profile.onReleaseDisabled.insert(control) }
        }

        for (key, raw) in ini.sections["comments", default: [:]] {
            let value = raw.replacingOccurrences(of: "\\n", with: "\n")
            if let control = Control(rawValue: key) {
                profile.comments[control] = value
            } else if key.hasSuffix(".double"), let control = Control(rawValue: String(key.dropLast(7))) {
                profile.doublePressComments[control] = value
            } else {
                profile.modifierComments[key] = value
            }
        }
        let haptic = ini.sections["haptic", default: [:]]
        profile.haptics.globalStrength = HapticStrength(configValue: ini["profile", "haptic"])
        profile.haptics.globalSpeed = HapticSpeed(configValue: ini["profile", "haptic_speed"])
        for (key, value) in haptic {
            if key.hasPrefix("haptic_speed.") {
                profile.haptics.speeds[String(key.dropFirst("haptic_speed.".count))] = HapticSpeed(configValue: value)
            } else if key.hasPrefix("haptic.") {
                profile.haptics.strengths[String(key.dropFirst("haptic.".count))] = HapticStrength(configValue: value)
            }
        }
        return profile
    }

    static func render(_ profile: Profile) -> String {
        var ini = INIFile()
        ini["profile", "name"] = profile.name
        ini["profile", "app_id"] = profile.appID
        ini["profile", "window_class"] = profile.windowClass
        ini["profile", "window_title"] = profile.windowTitle
        ini["profile", "enabled"] = (profile.enabled || profile.name == "default") ? "true" : "false"
        ini["profile", "double_click_timeout"] = String(profile.doubleClickTimeoutMS)
        if let delay = profile.modifierDelayMS { ini["profile", "modifier_delay"] = String(delay) }

        for control in Control.allCases {
            if profile.modifierButtons.contains(control) {
                ini["mappings", control.rawValue] = "modifier"
                ini["modifiers", control.rawValue] = "modifier"
            } else {
                ini["mappings", control.rawValue] = ActionParser.normalize(profile.mappings[control] ?? "none")
            }
            if profile.onReleaseControls.contains(control) {
                ini["mappings", control.rawValue + ".on_release"] = "true"
            }
            if profile.onReleaseDisabled.contains(control) {
                ini["mappings", control.rawValue + ".on_release_disabled"] = "true"
            }
            if let action = profile.doublePressActions[control], !action.isEmpty {
                ini["mappings", "\(control.rawValue).double"] = ActionParser.normalize(action)
            }
            if let comment = profile.comments[control], !comment.isEmpty {
                ini["comments", control.rawValue] = comment
            }
            if let comment = profile.doublePressComments[control], !comment.isEmpty {
                ini["comments", "\(control.rawValue).double"] = comment
            }
        }
        for (control, action) in profile.modifierBaseActions {
            ini["modifiers", "\(control.rawValue).base_action"] = ActionParser.normalize(action)
        }
        for (key, action) in profile.modifierMappings { ini["modifiers", key] = ActionParser.normalize(action) }
        for (key, comment) in profile.modifierComments where !comment.isEmpty { ini["comments", key] = comment }

        ini["profile", "haptic"] = profile.haptics.globalStrength.rawValue
        ini["profile", "haptic_speed"] = profile.haptics.globalSpeed.rawValue
        for (key, value) in profile.haptics.strengths { ini["haptic", "haptic.\(key)"] = value.rawValue }
        for (key, value) in profile.haptics.speeds { ini["haptic", "haptic_speed.\(key)"] = value.rawValue }
        return ini.rendered(sectionOrder: ["profile", "mappings", "modifiers", "haptic", "comments"])
    }

    static func isTrue(_ value: String) -> Bool {
        ["1", "true", "yes", "on"].contains(value.lowercased())
    }
}

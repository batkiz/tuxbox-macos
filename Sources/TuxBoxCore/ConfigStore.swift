import Foundation

public enum ConfigStoreError: LocalizedError {
    case invalidProfileName
    case invalidFile(String)
    case duplicate(String)
    case protectedDefault

    public var errorDescription: String? {
        switch self {
        case .invalidProfileName: "Choose a nonempty profile name without path separators or INI delimiters."
        case .invalidFile(let file): "Invalid profile in \(file). Check [profile] and name."
        case .duplicate(let name): "Another profile already uses the name “\(name)”."
        case .protectedDefault: "The default profile must remain enabled and cannot be renamed or removed."
        }
    }
}

public final class ConfigStore {
    public let rootURL: URL
    public var profilesURL: URL { rootURL.appendingPathComponent("profiles", isDirectory: true) }
    public let configURL: URL

    public init(rootURL: URL? = nil) {
        self.rootURL =
            rootURL
            ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/tuxbox", isDirectory: true)
        configURL = self.rootURL.appendingPathComponent("config.conf")
    }

    public init(configURL: URL) {
        self.configURL = configURL
        rootURL = configURL.deletingLastPathComponent()
    }

    public func load() throws -> Configuration {
        try ensureDirectories()
        var configuration = Configuration()
        configuration.device = try loadDeviceSettings()
        configuration.profiles = try files().map(\.profile)
        if !configuration.profiles.contains(where: { $0.name == "default" }) {
            let profile = Self.defaultProfile()
            try save(profile)
            configuration.profiles.append(profile)
        }
        configuration.profiles.sort {
            if $0.name == "default" || $1.name == "default" { return $1.name != "default" }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        return configuration
    }

    private func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: profilesURL, withIntermediateDirectories: true)
    }

    /// Upstream filenames can be sanitized independently of the display name.
    private func files() throws -> [(url: URL, profile: Profile)] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: profilesURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        var names: Set<String> = []
        return try urls.filter { $0.pathExtension == "profile" }.map { url in
            let profile = try ProfileCodec.read(url)
            guard names.insert(profile.name.lowercased()).inserted else {
                throw ConfigStoreError.duplicate(profile.name)
            }
            return (url, profile)
        }
    }

    public func save(_ profile: Profile, replacing original: String? = nil) throws {
        guard Self.isValidProfileName(profile.name) else { throw ConfigStoreError.invalidProfileName }
        guard original != "default" || profile.name == "default" else { throw ConfigStoreError.protectedDefault }
        try ensureDirectories()
        let existing = try files()
        let old = existing.first { $0.profile.name == (original ?? profile.name) }
        let name = profile.name.lowercased()
        if existing.contains(where: { $0.profile.name.lowercased() == name && $0.url != old?.url }) {
            throw ConfigStoreError.duplicate(profile.name)
        }
        // Keep an existing file's path even on rename. One atomic write
        // commits the change without a delete-and-recreate window.
        var url = old?.url ?? profileURL(named: profile.name)
        if old == nil && FileManager.default.fileExists(atPath: url.path) {
            url = profilesURL.appendingPathComponent(UUID().uuidString + ".profile")
        }
        if old != nil { try backup(url) }
        try export(profile, to: url)
    }

    public func export(_ profile: Profile, to url: URL) throws {
        guard Self.isValidProfileName(profile.name) else { throw ConfigStoreError.invalidProfileName }
        try Data(ProfileCodec.render(profile).utf8).write(to: url, options: .atomic)
    }

    public func readProfile(from url: URL) throws -> Profile {
        try ProfileCodec.read(url)
    }

    public func deleteProfile(named name: String) throws {
        guard name != "default" else { throw ConfigStoreError.protectedDefault }
        if let file = try files().first(where: { $0.profile.name == name }) {
            try backup(file.url)
            try FileManager.default.removeItem(at: file.url)
        }
    }

    private func backup(_ url: URL) throws {
        let folder = rootURL.appendingPathComponent("backups").appendingPathComponent(url.lastPathComponent)
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = "\(Date().timeIntervalSince1970)-\(UUID().uuidString).profile"
        try manager.copyItem(at: url, to: folder.appendingPathComponent(file))
        let backups = try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "profile" && $0.lastPathComponent.first?.isNumber == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for stale in backups.dropFirst(5) { try manager.removeItem(at: stale) }
    }

    public func profileURL(named name: String) -> URL {
        profilesURL.appendingPathComponent(name + ".profile")
    }

    public static func isValidProfileName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count <= 220 && !name.hasPrefix(".")
            && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && name.rangeOfCharacter(from: CharacterSet(charactersIn: "/\\:[]#").union(.controlCharacters)) == nil
            && (name == "default" || name.lowercased() != "default")
    }

    public static func defaultProfile() -> Profile {
        var profile = Profile(name: "default")
        profile.mappings.merge([
            .side: "KEY_LEFTMETA", .top: "KEY_LEFTSHIFT", .tall: "KEY_LEFTALT", .short: "KEY_SPACE",
            .c1: "KEY_LEFTMETA+KEY_Z", .c2: "KEY_LEFTMETA+KEY_LEFTSHIFT+KEY_Z",
            .dpadUp: "KEY_E", .dpadDown: "KEY_S", .dpadLeft: "KEY_J", .dpadRight: "KEY_B",
            .tour: "KEY_INSERT", .scrollClick: "KEY_ZOOMRESET", .dialClick: "KEY_CONTEXT_MENU",
            .scrollUp: "REL_WHEEL:1", .scrollDown: "REL_WHEEL:-1", .knobCW: "KEY_LEFTMETA+KEY_EQUAL",
            .knobCCW: "KEY_LEFTMETA+KEY_MINUS", .dialCW: "REL_HWHEEL:1", .dialCCW: "REL_HWHEEL:-1"
        ]) { _, new in new }
        return profile
    }

    private func loadDeviceSettings() throws -> DeviceSettings {
        guard FileManager.default.fileExists(atPath: configURL.path) else { return DeviceSettings() }
        let ini = INIFile(contents: try String(contentsOf: configURL, encoding: .utf8))
        var settings = DeviceSettings()
        settings.controllerModel = ControllerModel(configValue: ini["device", "controller_model"])
        settings.connection = ConnectionMode(configValue: ini["device", "connection"])
        settings.usbPort = ini["device", "usb_port"].flatMap { $0.isEmpty ? nil : $0 }
        settings.modifierDelayMS = Int(ini["device", "modifier_delay"] ?? "") ?? 0
        settings.forceHaptics = ProfileCodec.isTrue(ini["device", "force_haptics"] ?? "")
        settings.controlKey = ControlKey(rawValue: ini["device", "ctrl_key"]?.lowercased() ?? "") ?? .left
        if let interval = Double(ini["device", "window_poll_interval"] ?? ""), interval.isFinite {
            settings.windowPollInterval = max(0.2, min(interval, 60))
        }
        return settings
    }

    public func saveControllerModel(_ model: ControllerModel) throws {
        try updateDevice(["controller_model": model.rawValue])
    }

    public func saveDevice(_ device: DeviceSettings) throws {
        try updateDevice([
            "controller_model": device.controllerModel.rawValue, "connection": device.connection.rawValue,
            "usb_port": device.usbPort ?? "", "modifier_delay": String(device.modifierDelayMS),
            "force_haptics": String(device.forceHaptics), "ctrl_key": device.controlKey.rawValue,
            "window_poll_interval": String(device.windowPollInterval)
        ])
    }

    private func updateDevice(_ changes: [String: String]) throws {
        try ensureDirectories()
        let contents =
            FileManager.default.fileExists(atPath: configURL.path)
            ? try String(contentsOf: configURL, encoding: .utf8) : ""
        let newline = contents.contains("\r\n") ? "\r\n" : "\n"
        var lines = contents.isEmpty ? [] : contents.components(separatedBy: newline)
        var inDevice = false
        var insertion: Int?
        var missing = Set(changes.keys)
        for index in lines.indices {
            let line = lines[index].trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("["), line.hasSuffix("]") {
                inDevice = line.lowercased() == "[device]"
                if inDevice { insertion = index + 1 }
            } else if inDevice, let separator = line.firstIndex(of: "=") {
                let key = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
                if let value = changes[key] {
                    lines[index] = "\(key) = \(value)"
                    missing.remove(key)
                }
            }
        }
        if insertion == nil { lines.append("[device]") }
        lines.insert(contentsOf: missing.sorted().map { "\($0) = \(changes[$0]!)" }, at: insertion ?? lines.count)
        var updated = lines.joined(separator: newline)
        if !updated.hasSuffix(newline) { updated += newline }
        try Data(updated.utf8).write(to: configURL, options: .atomic)
    }
}

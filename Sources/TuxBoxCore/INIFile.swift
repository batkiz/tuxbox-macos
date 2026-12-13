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
            if current == "comments" || (current == "profile" && key == "window_title") {
                sections[current, default: [:]][key] = value
                continue
            }
            let inline = value.indices.first { index in
                value[index] == "#" && (index == value.startIndex || value[value.index(before: index)].isWhitespace)
            }
            sections[current, default: [:]][key] = String(value[..<(inline ?? value.endIndex)]).trimmingCharacters(
                in: .whitespaces)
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
                let value = (sections[section]?[$0] ?? "").components(separatedBy: .newlines).joined(separator: "\\n")
                return "\($0) = \(value)"
            }
            return "[\(section)]\n" + pairs.joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }
}

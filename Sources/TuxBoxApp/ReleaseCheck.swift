import Foundation

enum ReleaseCheck {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"

    static func isNewer(_ release: String, than current: String) -> Bool {
        release.compare(current, options: .numeric) == .orderedDescending
    }

    static func latest() async throws -> String {
        struct Release: Decodable { let tag_name: String }
        let url = URL(string: "https://api.github.com/repos/batkiz/tuxbox-macos/releases/latest")!
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue("TuxBox/\(version)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let release = try JSONDecoder().decode(Release.self, from: data)
        return String(release.tag_name.drop(while: { $0 == "v" }))
    }
}

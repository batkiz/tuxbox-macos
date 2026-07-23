import Darwin
import Foundation

public struct DriverService {
    public static let label = "com.tuxbox.driver"
    private static var launchdTarget: String { "gui/\(getuid())/\(label)" }
    public static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }
    public static var pidURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TuxBox/driver.pid")
    }

    public init() {}

    public var processID: pid_t? {
        guard let text = try? String(contentsOf: Self.pidURL, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              kill(pid, 0) == 0 else {
            return nil
        }
        return pid
    }

    public var isRunning: Bool { processID != nil }

    public func reload() throws {
        guard let pid = processID else {
            try start()
            return
        }
        guard kill(pid, SIGHUP) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ESRCH)
        }
    }

    public func start() throws {
        if isLoaded {
            // `bootstrap` reports the opaque I/O error 5 when the job is
            // already loaded. `kickstart` is idempotent and makes sure a
            // loaded-but-not-running job gets another chance to start.
            _ = try runLaunchctl(["kickstart", Self.launchdTarget])
        } else {
            _ = try runLaunchctl(["bootstrap", "gui/\(getuid())", Self.launchAgentURL.path])
        }
    }

    public func stop() throws {
        guard isLoaded else { return }
        _ = try runLaunchctl(["bootout", Self.launchdTarget])
    }

    public func restart() throws {
        try stop()
        try start()
    }

    public func requestAccessibilityPermission() throws {
        _ = QuartzInputEmitter.requestAccessibilityPermission()
        if processID == nil {
            try start()
            for _ in 0..<20 where processID == nil {
                usleep(50_000)
            }
        }
        guard let pid = processID else {
            throw POSIXError(.ESRCH)
        }
        guard kill(pid, SIGUSR1) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .ESRCH)
        }
    }

    private var isLoaded: Bool {
        (try? runLaunchctl(["print", Self.launchdTarget])) != nil
    }

    private func runLaunchctl(_ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let text = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NSError(
                domain: "TuxBox.DriverService",
                code: Int(process.terminationStatus),
                userInfo: [NSLocalizedDescriptionKey: text.isEmpty ? "launchctl failed" : text]
            )
        }
        return text
    }
}

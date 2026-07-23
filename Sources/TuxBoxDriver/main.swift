import AppKit
import Darwin
import Foundation
import TuxBoxCore

let support = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/TuxBox", isDirectory: true)
do {
    try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try String(getpid()).write(to: DriverService.pidURL, atomically: true, encoding: .utf8)
} catch {
    fputs("Could not create PID file: \(error)\n", stderr)
}

signal(SIGHUP, SIG_IGN)
let reloadSignal = DispatchSource.makeSignalSource(signal: SIGHUP, queue: .main)
signal(SIGUSR1, SIG_IGN)
let accessibilitySignal = DispatchSource.makeSignalSource(signal: SIGUSR1, queue: .main)

do {
    let coordinator = try DriverCoordinator()
    coordinator.onStatus = { message in
        NSLog("[TuxBox] %@", message)
    }
    reloadSignal.setEventHandler { coordinator.reload() }
    reloadSignal.resume()
    accessibilitySignal.setEventHandler {
        let trusted = QuartzInputEmitter.requestAccessibilityPermission()
        NSLog(
            "[TuxBox] Accessibility permission %@",
            trusted ? "already granted" : "requested for TuxBox Driver"
        )
    }
    accessibilitySignal.resume()
    coordinator.start()

    atexit {
        try? FileManager.default.removeItem(at: DriverService.pidURL)
    }
    RunLoop.main.run()
} catch {
    fputs("TuxBox driver failed: \(error.localizedDescription)\n", stderr)
    try? FileManager.default.removeItem(at: DriverService.pidURL)
    exit(1)
}

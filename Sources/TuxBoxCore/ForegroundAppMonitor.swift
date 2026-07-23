import AppKit
import Foundation

public final class ForegroundAppMonitor {
    public var onChange: ((WindowInfo) -> Void)?
    private var observer: NSObjectProtocol?

    public init() {}

    public func start() {
        if let app = NSWorkspace.shared.frontmostApplication {
            onChange?(Self.info(for: app))
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            self?.onChange?(Self.info(for: app))
        }
    }

    public func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    private static func info(for app: NSRunningApplication) -> WindowInfo {
        WindowInfo(
            appID: app.bundleIdentifier ?? "",
            appName: app.localizedName ?? "",
            title: ""
        )
    }
}

import AppKit

/// NSWorkspace pushes application changes. Only title-based profiles need
/// polling, since focus can move between documents in the same application.
final class ForegroundAppMonitor {
    var onChange: ((WindowInfo) -> Void)?
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    private var last: WindowInfo?

    func start(configuration: Configuration) {
        stop()
        if configuration.profiles.contains(where: { $0.enabled && !$0.windowTitle.isEmpty && $0.name != "default" }) {
            let timer = Timer(timeInterval: configuration.device.windowPollInterval, repeats: true) { [weak self] _ in
                self?.refresh()
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        refresh()
    }

    func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        timer?.invalidate()
        timer = nil
        last = nil
    }

    private func refresh() {
        let info = Self.current(withTitle: timer != nil)
        if info != last {
            last = info
            onChange?(info)
        }
    }

    static func current(withTitle: Bool) -> WindowInfo {
        guard let app = NSWorkspace.shared.frontmostApplication else { return WindowInfo() }
        var info = WindowInfo(appID: app.bundleIdentifier ?? "", appName: app.localizedName ?? "")
        guard withTitle, app.processIdentifier != getpid(), AXIsProcessTrusted() else { return info }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.08)
        var window: CFTypeRef?
        var title: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXFocusedWindowAttribute as CFString, &window) == .success,
            let window, CFGetTypeID(window) == AXUIElementGetTypeID()
        {
            let focused = window as! AXUIElement
            AXUIElementSetMessagingTimeout(focused, 0.08)
            if AXUIElementCopyAttributeValue(focused, kAXTitleAttribute as CFString, &title) == .success {
                info.title = title as? String ?? ""
            }
        }
        return info
    }
}

import Darwin
import Foundation

public enum VirtualHIDState: Equatable, Sendable {
    case unavailable
    case connecting
    case ready

    public var description: String {
        switch self {
        case .unavailable: "Unavailable"
        case .connecting: "Connecting"
        case .ready: "Ready"
        }
    }
}

public protocol VirtualHIDReportSending: AnyObject {
    var state: VirtualHIDState { get }
    func sendKeyboardReport(modifiers: UInt8, keys: Set<UInt16>) -> Bool
    func sendConsumerReport(keys: Set<UInt16>) -> Bool
    func sendPointingReport(buttons: UInt32, vertical: Int8, horizontal: Int8) -> Bool
}

/// Client for TuxBox's narrow, per-user bridge to Karabiner's root-only
/// VirtualHIDDevice service.
public final class VirtualHIDHelperClient: VirtualHIDReportSending {
    public static let socketPath = "/Library/Application Support/TuxBox/virtualhid.sock"

    private let lock = NSLock()
    private var socketFD: Int32 = -1

    public init() {}

    deinit {
        lock.lock()
        disconnectLocked()
        lock.unlock()
    }

    public var state: VirtualHIDState {
        lock.lock()
        defer { lock.unlock() }
        guard connectLocked() else { return .unavailable }
        guard writeRequestLocked([0]), let response = readExactLocked(count: 1) else {
            disconnectLocked()
            return .unavailable
        }
        return response[0] == 1 ? .ready : .connecting
    }

    @discardableResult
    public func sendKeyboardReport(modifiers: UInt8, keys: Set<UInt16>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard keys.count <= 32, connectLocked() else { return false }

        var body: [UInt8] = [1, modifiers]
        let paddedKeys = Array(keys.sorted()) + Array(repeating: 0, count: 32 - keys.count)
        for key in paddedKeys {
            body.append(UInt8(truncatingIfNeeded: key))
            body.append(UInt8(truncatingIfNeeded: key >> 8))
        }
        return sendLocked(body)
    }

    @discardableResult
    public func sendConsumerReport(keys: Set<UInt16>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard keys.count <= 32, connectLocked() else { return false }

        var body: [UInt8] = [2]
        let paddedKeys = Array(keys.sorted()) + Array(repeating: 0, count: 32 - keys.count)
        for key in paddedKeys {
            body.append(UInt8(truncatingIfNeeded: key))
            body.append(UInt8(truncatingIfNeeded: key >> 8))
        }
        return sendLocked(body)
    }

    @discardableResult
    public func sendPointingReport(buttons: UInt32, vertical: Int8, horizontal: Int8) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard connectLocked() else { return false }

        let body: [UInt8] = [
            3,
            UInt8(truncatingIfNeeded: buttons),
            UInt8(truncatingIfNeeded: buttons >> 8),
            UInt8(truncatingIfNeeded: buttons >> 16),
            UInt8(truncatingIfNeeded: buttons >> 24),
            UInt8(bitPattern: vertical),
            UInt8(bitPattern: horizontal)
        ]
        return sendLocked(body)
    }

    private func connectLocked() -> Bool {
        if socketFD >= 0 { return true }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        configureClientSocket(fd)
        guard
            withUnixAddress(
                path: Self.socketPath,
                { address, length in
                    Darwin.connect(fd, address, length)
                }) == 0
        else {
            close(fd)
            return false
        }
        socketFD = fd
        return true
    }

    private func writeRequestLocked(_ body: [UInt8]) -> Bool {
        guard body.count <= Int(UInt16.max) else { return false }
        let length = UInt16(body.count)
        var packet = [
            UInt8(truncatingIfNeeded: length >> 8),
            UInt8(truncatingIfNeeded: length)
        ]
        packet.append(contentsOf: body)
        return writeAll(socketFD, bytes: packet)
    }

    private func sendLocked(_ body: [UInt8]) -> Bool {
        guard writeRequestLocked(body), let response = readExactLocked(count: 1) else {
            disconnectLocked()
            return false
        }
        return response[0] == 1
    }

    private func readExactLocked(count: Int) -> [UInt8]? {
        readExact(socketFD, count: count)
    }

    private func disconnectLocked() {
        guard socketFD >= 0 else { return }
        close(socketFD)
        socketFD = -1
    }
}

private func configureClientSocket(_ fd: Int32) {
    var enabled: Int32 = 1
    _ = setsockopt(
        fd,
        SOL_SOCKET,
        SO_NOSIGPIPE,
        &enabled,
        socklen_t(MemoryLayout.size(ofValue: enabled))
    )
    var timeout = timeval(tv_sec: 1, tv_usec: 0)
    _ = setsockopt(
        fd,
        SOL_SOCKET,
        SO_RCVTIMEO,
        &timeout,
        socklen_t(MemoryLayout.size(ofValue: timeout))
    )
    _ = setsockopt(
        fd,
        SOL_SOCKET,
        SO_SNDTIMEO,
        &timeout,
        socklen_t(MemoryLayout.size(ofValue: timeout))
    )
}

@inline(__always)
func writeAll(_ fd: Int32, bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBytes { rawBuffer in
        guard let base = rawBuffer.baseAddress else { return bytes.isEmpty }
        var offset = 0
        while offset < rawBuffer.count {
            let result = Darwin.write(fd, base.advanced(by: offset), rawBuffer.count - offset)
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { return false }
            offset += result
        }
        return true
    }
}

@inline(__always)
func readExact(_ fd: Int32, count: Int) -> [UInt8]? {
    var result = [UInt8](repeating: 0, count: count)
    let success = result.withUnsafeMutableBytes { rawBuffer in
        guard let base = rawBuffer.baseAddress else { return count == 0 }
        var offset = 0
        while offset < count {
            let received = Darwin.read(fd, base.advanced(by: offset), count - offset)
            if received < 0, errno == EINTR { continue }
            guard received > 0 else { return false }
            offset += received
        }
        return true
    }
    return success ? result : nil
}

@inline(__always)
func withUnixAddress<T>(
    path: String,
    _ body: (UnsafePointer<sockaddr>, socklen_t) -> T
) -> T? {
    let pathBytes = Array(path.utf8CString)
    guard pathBytes.count <= MemoryLayout.size(ofValue: sockaddr_un().sun_path) else {
        return nil
    }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let length = socklen_t(
        MemoryLayout<UInt8>.size + MemoryLayout<sa_family_t>.size + pathBytes.count
    )
    address.sun_len = UInt8(length)
    withUnsafeMutablePointer(to: &address.sun_path) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: pathBytes.count) { destination in
            _ = pathBytes.withUnsafeBufferPointer { source in
                memcpy(destination, source.baseAddress!, pathBytes.count)
            }
        }
    }
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            body($0, length)
        }
    }
}

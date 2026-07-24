import Darwin
import Foundation
import TuxBoxCore

private enum Constants {
    static let karabinerSocket =
        "/Library/Application Support/org.pqrs/tmp/rootonly/karabiner_virtual_hid_device_service.sock"
    static let bridgeSocket = VirtualHIDHelperClient.socketPath
    static let protocolVersion: UInt16 = 7
    static let maxFrameSize = 1024
}

private final class KarabinerVirtualHIDService {
    private let stateLock = NSLock()
    private let writeLock = NSLock()
    private var socketFD: Int32 = -1
    private var keyboardReady = false
    private var pointingReady = false
    private var requestID: UInt64 = 0
    private var heartbeatGeneration: UInt64 = 0

    var isReady: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return socketFD >= 0 && keyboardReady && pointingReady
    }

    func start() {
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            self?.connectionLoop()
        }
    }

    @discardableResult
    func postKeyboard(modifiers: UInt8, keys: [UInt16]) -> Bool {
        guard keyboardIsReady, keys.count <= 32 else { return false }
        var report: [UInt8] = [1, modifiers, 0]
        let padded = keys + Array(repeating: 0, count: 32 - keys.count)
        for key in padded {
            report.append(UInt8(truncatingIfNeeded: key))
            report.append(UInt8(truncatingIfNeeded: key >> 8))
        }
        return sendRequest(command: 6, data: report)
    }

    @discardableResult
    func postConsumer(keys: [UInt16]) -> Bool {
        guard keyboardIsReady, keys.count <= 32 else { return false }
        var report: [UInt8] = [2]
        let padded = keys + Array(repeating: 0, count: 32 - keys.count)
        for key in padded {
            report.append(UInt8(truncatingIfNeeded: key))
            report.append(UInt8(truncatingIfNeeded: key >> 8))
        }
        return sendRequest(command: 7, data: report)
    }

    @discardableResult
    func postPointing(buttons: UInt32, vertical: Int8, horizontal: Int8) -> Bool {
        guard pointingIsReady else { return false }
        var report: [UInt8] = []
        report.appendLittleEndian(buttons)
        report.append(0)  // x
        report.append(0)  // y
        report.append(UInt8(bitPattern: vertical))
        report.append(UInt8(bitPattern: horizontal))
        return sendRequest(command: 11, data: report)
    }

    private func connectionLoop() {
        while true {
            if connectToKarabiner() {
                NSLog("[TuxBox VirtualHID] Connected to Karabiner service")
                _ = initializeKeyboard()
                _ = initializePointing()
                readLoop()
            }
            setDisconnected()
            Thread.sleep(forTimeInterval: 1)
        }
    }

    private func connectToKarabiner() -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        disableSIGPIPE(fd)
        guard
            withUnixAddress(
                path: Constants.karabinerSocket,
                { address, length in
                    Darwin.connect(fd, address, length)
                }) == 0
        else {
            close(fd)
            return false
        }
        stateLock.lock()
        socketFD = fd
        keyboardReady = false
        pointingReady = false
        heartbeatGeneration &+= 1
        let generation = heartbeatGeneration
        stateLock.unlock()
        startHeartbeat(fd: fd, generation: generation)
        return true
    }

    private func startHeartbeat(fd: Int32, generation: UInt64) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            while true {
                // Karabiner 8.0 uses a 5-second per-read timeout and its
                // official client sends heartbeats every 3 seconds.
                Thread.sleep(forTimeInterval: 3)
                guard let self else { return }
                self.stateLock.lock()
                let stillConnected =
                    self.socketFD == fd && self.heartbeatGeneration == generation
                self.stateLock.unlock()
                guard stillConnected else { return }
                guard self.sendSimpleFrame(fd: fd, type: 0) else {
                    NSLog("[TuxBox VirtualHID] Heartbeat failed")
                    return
                }
            }
        }
    }

    private func initializeKeyboard() -> Bool {
        // virtual_hid_keyboard_parameters is three 64-bit strong typedefs:
        // vendor ID 0x16c0, product ID 0x27db, country code 0.
        var parameters: [UInt8] = []
        parameters.appendLittleEndian(UInt64(0x16c0))
        parameters.appendLittleEndian(UInt64(0x27db))
        parameters.appendLittleEndian(UInt64(0))
        return sendRequest(command: 0, data: parameters)
    }

    private func initializePointing() -> Bool {
        sendRequest(command: 3, data: [])
    }

    private var keyboardIsReady: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return socketFD >= 0 && keyboardReady
    }

    private var pointingIsReady: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return socketFD >= 0 && pointingReady
    }

    private func sendRequest(command: UInt8, data: [UInt8]) -> Bool {
        stateLock.lock()
        guard socketFD >= 0 else {
            stateLock.unlock()
            return false
        }
        let fd = socketFD
        requestID &+= 1
        let id = requestID
        stateLock.unlock()

        var payload: [UInt8] = []
        payload.appendLittleEndian(Constants.protocolVersion)
        payload.append(command)
        payload.append(contentsOf: data)
        return sendFrame(fd: fd, type: 4, requestID: id, payload: payload)
    }

    private func readLoop() {
        while true {
            stateLock.lock()
            let fd = socketFD
            stateLock.unlock()
            guard fd >= 0, let header = readExact(fd: fd, count: 4) else { return }
            let length = Int(header.bigEndianUInt32)
            guard length > 0, length <= Constants.maxFrameSize + 9,
                let body = readExact(fd: fd, count: length)
            else {
                return
            }
            switch body[0] {
            case 0:
                break
            case 2:
                _ = sendSimpleFrame(fd: fd, type: 3)
            case 4, 5:
                guard body.count >= 9 else { return }
                let id = body[1..<9].bigEndianUInt64
                let payload = Array(body.dropFirst(9))
                handleStatusPayload(payload)
                if body[0] == 4 {
                    _ = sendFrame(fd: fd, type: 5, requestID: id, payload: [])
                }
            default:
                NSLog("[TuxBox VirtualHID] Ignoring unknown Karabiner frame type %d", body[0])
            }
        }
    }

    private func handleStatusPayload(_ payload: [UInt8]) {
        guard payload.count.isMultiple(of: 2) else { return }
        for offset in stride(from: 0, to: payload.count, by: 2) {
            let type = payload[offset]
            let value = payload[offset + 1] != 0
            if type == 4 {
                stateLock.lock()
                let changed = keyboardReady != value
                keyboardReady = value
                stateLock.unlock()
                if changed {
                    NSLog("[TuxBox VirtualHID] Keyboard %@", value ? "ready" : "not ready")
                }
            } else if type == 5 {
                stateLock.lock()
                let changed = pointingReady != value
                pointingReady = value
                stateLock.unlock()
                if changed {
                    NSLog("[TuxBox VirtualHID] Pointing %@", value ? "ready" : "not ready")
                }
            } else if type == 3, value {
                NSLog("[TuxBox VirtualHID] Karabiner driver version mismatch")
            }
        }
    }

    private func sendSimpleFrame(fd: Int32, type: UInt8) -> Bool {
        sendSerialized(fd: fd, bytes: [0, 0, 0, 1, type])
    }

    private func sendFrame(fd: Int32, type: UInt8, requestID: UInt64, payload: [UInt8]) -> Bool {
        var frame: [UInt8] = []
        frame.appendBigEndian(UInt32(1 + 8 + payload.count))
        frame.append(type)
        frame.appendBigEndian(requestID)
        frame.append(contentsOf: payload)
        return sendSerialized(fd: fd, bytes: frame)
    }

    private func sendSerialized(fd: Int32, bytes: [UInt8]) -> Bool {
        writeLock.lock()
        defer { writeLock.unlock() }
        return writeAll(fd: fd, bytes: bytes)
    }

    private func setDisconnected() {
        stateLock.lock()
        let fd = socketFD
        socketFD = -1
        keyboardReady = false
        pointingReady = false
        heartbeatGeneration &+= 1
        stateLock.unlock()
        if fd >= 0 { close(fd) }
    }
}

private final class TuxBoxBridgeServer {
    private let allowedUID: uid_t
    private let karabiner: KarabinerVirtualHIDService
    private var listenFD: Int32 = -1

    init(allowedUID: uid_t, karabiner: KarabinerVirtualHIDService) {
        self.allowedUID = allowedUID
        self.karabiner = karabiner
    }

    func run() throws {
        let socketURL = URL(fileURLWithPath: Constants.bridgeSocket)
        try FileManager.default.createDirectory(
            at: socketURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        unlink(Constants.bridgeSocket)

        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenFD >= 0 else { throw POSIXError.current }
        guard
            withUnixAddress(
                path: Constants.bridgeSocket,
                { address, length in
                    Darwin.bind(listenFD, address, length)
                }) == 0
        else {
            throw POSIXError.current
        }
        guard chown(Constants.bridgeSocket, allowedUID, gid_t.max) == 0,
            chmod(Constants.bridgeSocket, S_IRUSR | S_IWUSR) == 0,
            listen(listenFD, 4) == 0
        else {
            throw POSIXError.current
        }
        NSLog("[TuxBox VirtualHID] Listening for uid %u", allowedUID)

        while true {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                throw POSIXError.current
            }
            var peerUID: uid_t = 0
            var peerGID: gid_t = 0
            guard getpeereid(client, &peerUID, &peerGID) == 0, peerUID == allowedUID else {
                NSLog("[TuxBox VirtualHID] Rejected peer uid %u", peerUID)
                close(client)
                continue
            }
            disableSIGPIPE(client)
            DispatchQueue.global(qos: .userInitiated).async { [karabiner] in
                let sentReports = self.handle(client)
                close(client)
                if sentReports {
                    _ = karabiner.postKeyboard(modifiers: 0, keys: [])
                    _ = karabiner.postConsumer(keys: [])
                    _ = karabiner.postPointing(buttons: 0, vertical: 0, horizontal: 0)
                }
            }
        }
    }

    private func handle(_ fd: Int32) -> Bool {
        var sentReport = false
        while let header = readExact(fd: fd, count: 2) {
            let length = Int(UInt16(header[0]) << 8 | UInt16(header[1]))
            guard length > 0, length <= 128,
                let body = readExact(fd: fd, count: length)
            else {
                return sentReport
            }
            let success: Bool
            switch body[0] {
            case 0:
                success = karabiner.isReady
            case 1:
                guard body.count == 66 else { return sentReport }
                let modifiers = body[1]
                var keys: [UInt16] = []
                for offset in stride(from: 2, to: 66, by: 2) {
                    let key = UInt16(body[offset]) | UInt16(body[offset + 1]) << 8
                    if key != 0 { keys.append(key) }
                }
                success = karabiner.postKeyboard(modifiers: modifiers, keys: keys)
                sentReport = sentReport || success
            case 2:
                guard body.count == 65 else { return sentReport }
                var keys: [UInt16] = []
                for offset in stride(from: 1, to: 65, by: 2) {
                    let key = UInt16(body[offset]) | UInt16(body[offset + 1]) << 8
                    if key != 0 { keys.append(key) }
                }
                success = karabiner.postConsumer(keys: keys)
                sentReport = sentReport || success
            case 3:
                guard body.count == 7 else { return sentReport }
                let buttons =
                    UInt32(body[1])
                    | UInt32(body[2]) << 8
                    | UInt32(body[3]) << 16
                    | UInt32(body[4]) << 24
                success = karabiner.postPointing(
                    buttons: buttons,
                    vertical: Int8(bitPattern: body[5]),
                    horizontal: Int8(bitPattern: body[6])
                )
                sentReport = sentReport || success
            default:
                return sentReport
            }
            guard writeAll(fd: fd, bytes: [success ? 1 : 0]) else { return sentReport }
        }
        return sentReport
    }
}

private extension POSIXError {
    static var current: POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}

private extension Array where Element == UInt8 {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        for offset in 0..<MemoryLayout<T>.size {
            append(UInt8(truncatingIfNeeded: value >> T(offset * 8)))
        }
    }

    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        for offset in (0..<MemoryLayout<T>.size).reversed() {
            append(UInt8(truncatingIfNeeded: value >> T(offset * 8)))
        }
    }

    var bigEndianUInt32: UInt32 {
        reduce(0) { ($0 << 8) | UInt32($1) }
    }
}

private extension ArraySlice where Element == UInt8 {
    var bigEndianUInt64: UInt64 {
        reduce(0) { ($0 << 8) | UInt64($1) }
    }
}

private func writeAll(fd: Int32, bytes: [UInt8]) -> Bool {
    bytes.withUnsafeBytes { buffer in
        guard let base = buffer.baseAddress else { return bytes.isEmpty }
        var offset = 0
        while offset < buffer.count {
            let result = Darwin.write(fd, base.advanced(by: offset), buffer.count - offset)
            if result < 0, errno == EINTR { continue }
            guard result > 0 else { return false }
            offset += result
        }
        return true
    }
}

private func disableSIGPIPE(_ fd: Int32) {
    var enabled: Int32 = 1
    _ = setsockopt(
        fd,
        SOL_SOCKET,
        SO_NOSIGPIPE,
        &enabled,
        socklen_t(MemoryLayout.size(ofValue: enabled))
    )
}

private func readExact(fd: Int32, count: Int) -> [UInt8]? {
    var result = [UInt8](repeating: 0, count: count)
    let success = result.withUnsafeMutableBytes { buffer in
        guard let base = buffer.baseAddress else { return count == 0 }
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

private func withUnixAddress<T>(
    path: String,
    _ body: (UnsafePointer<sockaddr>, socklen_t) -> T
) -> T? {
    let bytes = Array(path.utf8CString)
    guard bytes.count <= MemoryLayout.size(ofValue: sockaddr_un().sun_path) else { return nil }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let length = socklen_t(
        MemoryLayout<UInt8>.size + MemoryLayout<sa_family_t>.size + bytes.count
    )
    address.sun_len = UInt8(length)
    withUnsafeMutablePointer(to: &address.sun_path) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: bytes.count) { destination in
            _ = bytes.withUnsafeBufferPointer { source in
                memcpy(destination, source.baseAddress!, bytes.count)
            }
        }
    }
    return withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
    }
}

guard geteuid() == 0 else {
    fputs("TuxBoxVirtualHIDHelper must run as root.\n", stderr)
    exit(77)
}
guard let uidIndex = CommandLine.arguments.firstIndex(of: "--allowed-uid"),
    CommandLine.arguments.indices.contains(uidIndex + 1),
    let allowedUID = uid_t(CommandLine.arguments[uidIndex + 1])
else {
    fputs("Usage: TuxBoxVirtualHIDHelper --allowed-uid <uid>\n", stderr)
    exit(64)
}

private let karabiner = KarabinerVirtualHIDService()
karabiner.start()
do {
    try TuxBoxBridgeServer(allowedUID: allowedUID, karabiner: karabiner).run()
} catch {
    fputs("TuxBox VirtualHID helper failed: \(error.localizedDescription)\n", stderr)
    exit(1)
}

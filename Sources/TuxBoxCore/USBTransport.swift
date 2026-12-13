import Darwin
import Foundation

public final class USBTransport: TourBoxTransport {
    public weak var delegate: TourBoxTransportDelegate?
    public private(set) var state: TransportState = .stopped { didSet { delegate?.transport(self, didChange: state) } }

    private let configuredPath: String?
    private let discoverDevices: () -> [USBSerialDevice]
    private let queue = DispatchQueue.main
    private var pollTimer: DispatchSourceTimer?
    private var readSource: DispatchSourceRead?
    private(set) var isNeo = false
    private var descriptor: Int32 = -1
    private var unlockCompletion: DispatchWorkItem?
    private var initializing = false
    private var unlockResponseBytes = 0
    private var rejectedPaths: Set<String> = []
    private var usesAutomaticDiscovery: Bool { configuredPath?.isEmpty != false }

    public convenience init(path: String? = nil) {
        self.init(path: path, discoverDevices: USBDeviceDiscovery.serialDevices)
    }

    init(path: String?, discoverDevices: @escaping () -> [USBSerialDevice]) {
        configuredPath = path
        self.discoverDevices = discoverDevices
    }

    public func start() {
        guard pollTimer == nil else { return }
        state = .searching
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2)
        timer.setEventHandler { [weak self] in self?.discover() }
        pollTimer = timer
        timer.resume()
    }

    public func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        closePort()
        rejectedPaths.removeAll()
        state = .stopped
    }

    public func sendHaptics(_ config: HapticConfig) {
        let message = HapticMessageBuilder.message(for: config)
        guard descriptor >= 0, !initializing else { return }
        write(message)
    }

    private func write(_ data: Data) {
        let count = data.withUnsafeBytes { Darwin.write(descriptor, $0.baseAddress, $0.count) }
        if count != data.count {
            closePort()
            state = .failed("Serial write failed")
        }
    }

    private func discover() {
        guard descriptor < 0 else { return }
        let devices = discoverDevices()
        let paths: [String]
        if let configuredPath, !configuredPath.isEmpty {
            paths = [configuredPath]
        } else {
            let candidates = USBDeviceDiscovery.candidatePaths(in: devices)
            rejectedPaths.formIntersection(candidates)
            paths = candidates.filter { !rejectedPaths.contains($0) }
        }
        guard !paths.isEmpty else {
            if state != .searching { state = .searching }
            return
        }
        // One unavailable candidate must not hide other attached controllers.
        for path in paths {
            isNeo = devices.contains { $0.path == path && $0.vendorID == 0x2e3c && $0.productID == 0x5740 }
            openPort(path)
            if descriptor >= 0 { break }
        }
    }

    private func openPort(_ path: String) {
        state = .connecting(path)
        let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            state = .failed(String(cString: strerror(errno)))
            return
        }
        var options = termios()
        guard tcgetattr(fd, &options) == 0 else {
            Darwin.close(fd)
            state = .failed("Could not read serial settings")
            return
        }
        cfmakeraw(&options)
        _ = cfsetspeed(&options, speed_t(B115200))
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        guard tcsetattr(fd, TCSANOW, &options) == 0 else {
            Darwin.close(fd)
            state = .failed("Could not configure serial port")
            return
        }

        descriptor = fd
        initializing = true
        unlockResponseBytes = 0
        tcflush(fd, TCIFLUSH)
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { Darwin.close(fd) }
        readSource = source
        source.resume()
        write(TourBoxProtocol.unlockCommand)
        guard descriptor == fd else { return }
        // Consume the unlock response before enabling input, as the upstream
        // driver does. Reads can split the 26-byte reply across callbacks.
        let completion = DispatchWorkItem { [weak self] in
            guard let self, self.descriptor == fd else { return }
            self.readAvailable()
            guard self.descriptor == fd else { return }
            if self.usesAutomaticDiscovery && self.unlockResponseBytes < 20 {
                // Shared USB IDs are only candidates. Match upstream's minimum
                // unlock-reply length before promoting this port over Bluetooth.
                self.rejectedPaths.insert(path)
                self.closePort()
                self.state = .searching
                self.discover()
                return
            }
            self.initializing = false
            self.state = .connected(path)
        }
        unlockCompletion = completion
        queue.asyncAfter(deadline: .now() + 0.3, execute: completion)
    }

    private func readAvailable() {
        guard descriptor >= 0 else { return }
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        if count > 0 {
            if initializing {
                unlockResponseBytes += count
                return
            }
            // Match upstream's conservative response-frame heuristic. Serial
            // reads are not protocol frames; this is not a complete parser.
            guard !Self.isResponseRead(count: count) else {
                NSLog("[TuxBox] Discarded %d-byte USB device response", count)
                return
            }
            for byte in buffer.prefix(count) { delegate?.transport(self, didReceive: byte) }
        } else if count == 0 || errno != EAGAIN {
            closePort()
            state = .searching
        }
    }

    static func isResponseRead(count: Int) -> Bool { count >= 20 }

    private func closePort() {
        unlockCompletion?.cancel()
        unlockCompletion = nil
        initializing = false
        readSource?.cancel()
        readSource = nil
        descriptor = -1
    }

    deinit { stop() }
}

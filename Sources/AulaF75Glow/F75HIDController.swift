import AppKit
import Foundation
@preconcurrency import IOKit.hid

enum KeyboardTransport: String, Sendable {
    case wired = "USB 有线"
    case wireless = "2.4 GHz 接收器"
}

struct KeyboardDeviceInfo: Sendable, Equatable {
    let modelName: String
    let modelID: UInt8?
    let firmwareVersion: String
    let transport: KeyboardTransport
    let productName: String
    let manufacturer: String
}

enum F75HIDError: LocalizedError {
    case notConnected
    case cableRequired
    case permissionDenied
    case openFailed(IOReturn)
    case setReportFailed(IOReturn)
    case getReportFailed(IOReturn)
    case invalidConfigPage
    case forbiddenOffset(Int)
    case writeVerificationFailed(Int)

    var errorDescription: String? {
        switch self {
        case .notConnected: "未检测到狼蛛 F75 键盘"
        case .cableRequired: "读写板载设置需要通过 USB 线连接键盘"
        case .permissionDenied: "macOS 拦截了键盘灯控通道：请在「系统设置 → 隐私与安全性 → 输入监控」中开启 AULA F75 Glow，然后重启应用"
        case .openFailed(let r): "无法打开键盘 HID 通道 (0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .setReportFailed(let r): "写入灯光帧失败 (0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .getReportFailed(let r): "读取键盘状态失败 (0x\(String(UInt32(bitPattern: r), radix: 16)))"
        case .invalidConfigPage: "键盘返回的配置页校验失败，请重试"
        case .forbiddenOffset(let o): "已拦截不安全的配置偏移写入 (0x\(String(o, radix: 16)))"
        case .writeVerificationFailed(let o): "板载写入回读校验未生效 (0x\(String(o, radix: 16)))"
        }
    }
}

/// Manages macOS IOKit HID communication with the AULA F75 over wired USB or 2.4 GHz dongle.
final class F75HIDController: @unchecked Sendable {
    static let wiredVID = 0x258A
    static let wiredPID = 0x010C
    static let dongleVID = 0x3554
    static let donglePID = 0xFA09

    private let ioQueue = DispatchQueue(label: "com.aulaf75.glow.hid", qos: .userInteractive)
    private let manager: IOHIDManager
    private var wiredDevice: IOHIDDevice?
    private var wiredOpened = false
    private var dongleDevice: IOHIDDevice?
    private var dongleOpened = false

    private var streamingActivity: NSObjectProtocol?
    private var lastDongleReports: [[UInt8]] = []
    private var lastDongleSent = Date.distantPast
    private var yieldUntil = Date.distantPast

    var onConnectionChanged: (@Sendable (KeyboardDeviceInfo?) -> Void)?
    var onPermissionChanged: (@Sendable (Bool) -> Void)? // true = needs Input Monitoring permission

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [[String: Any]] = [
            [kIOHIDVendorIDKey as String: Self.wiredVID, kIOHIDProductIDKey as String: Self.wiredPID],
            [kIOHIDVendorIDKey as String: Self.dongleVID, kIOHIDProductIDKey as String: Self.donglePID],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, _ in
            guard let context else { return }
            Unmanaged<F75HIDController>.fromOpaque(context).takeUnretainedValue().refreshDevices()
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, _ in
            guard let context else { return }
            Unmanaged<F75HIDController>.fromOpaque(context).takeUnretainedValue().refreshDevices()
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.forceReconnect()
        }

        refreshDevices()
    }

    deinit {
        stopStreaming()
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    static func hasInputMonitoringAccess() -> Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    @discardableResult
    static func requestInputMonitoringAccess() -> Bool {
        IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    var currentTransport: KeyboardTransport? {
        if wiredDevice != nil { return .wired }
        if dongleDevice != nil { return .wireless }
        return nil
    }

    func forceReconnect() {
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.wiredOpened = false
            self.dongleOpened = false
            DispatchQueue.main.async {
                self.refreshDevices(forceReopen: true)
            }
        }
    }

    func refreshDevices(forceReopen: Bool = false) {
        let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
        func intProp(_ dev: IOHIDDevice, _ key: String) -> Int {
            IOHIDDeviceGetProperty(dev, key as CFString) as? Int ?? 0
        }

        let foundWired = devices.first { dev in
            intProp(dev, kIOHIDVendorIDKey) == Self.wiredVID
                && intProp(dev, kIOHIDMaxFeatureReportSizeKey) >= F75Protocol.wiredReportLength
        }
        let foundDongle = devices.first { dev in
            intProp(dev, kIOHIDVendorIDKey) == Self.dongleVID
                && intProp(dev, kIOHIDPrimaryUsagePageKey) >= 0xFF00
                && intProp(dev, kIOHIDMaxOutputReportSizeKey) >= F75Protocol.dongleReportLength
        }

        ioQueue.async { [weak self] in
            guard let self else { return }
            let changed = forceReopen || (foundWired !== self.wiredDevice) || (foundDongle !== self.dongleDevice)

            var denied = false

            if let foundWired {
                if forceReopen || foundWired !== self.wiredDevice || !self.wiredOpened {
                    self.wiredDevice = foundWired
                    let r = IOHIDDeviceOpen(foundWired, IOOptionBits(kIOHIDOptionsTypeNone))
                    self.wiredOpened = (r == kIOReturnSuccess)
                    if r == kIOReturnNotPermitted {
                        denied = true
                    }
                }
            } else {
                self.wiredDevice = nil
                self.wiredOpened = false
            }

            if let foundDongle {
                if forceReopen || foundDongle !== self.dongleDevice || !self.dongleOpened {
                    self.dongleDevice = foundDongle
                    let r = IOHIDDeviceOpen(foundDongle, IOOptionBits(kIOHIDOptionsTypeNone))
                    self.dongleOpened = (r == kIOReturnSuccess)
                    if r == kIOReturnNotPermitted {
                        denied = true
                    }
                }
            } else {
                self.dongleDevice = nil
                self.dongleOpened = false
            }

            if self.wiredOpened || self.dongleOpened {
                self.onPermissionChanged?(false)
            } else if denied || (!Self.hasInputMonitoringAccess() && (foundWired != nil || foundDongle != nil)) {
                self.onPermissionChanged?(true)
            }

            guard changed else { return }
            let info = self.buildDeviceInfoLocked()
            self.onConnectionChanged?(info)
        }
    }

    private func ensureWiredOpenLocked(_ dev: IOHIDDevice) throws {
        if wiredOpened { return }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        if r == kIOReturnSuccess {
            wiredOpened = true
            onPermissionChanged?(false)
            return
        }
        if r == kIOReturnNotPermitted {
            onPermissionChanged?(true)
            throw F75HIDError.permissionDenied
        }
        throw F75HIDError.openFailed(r)
    }

    private func ensureDongleOpenLocked(_ dev: IOHIDDevice) throws {
        if dongleOpened { return }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        if r == kIOReturnSuccess {
            dongleOpened = true
            onPermissionChanged?(false)
            return
        }
        if r == kIOReturnNotPermitted {
            onPermissionChanged?(true)
            throw F75HIDError.permissionDenied
        }
        throw F75HIDError.openFailed(r)
    }

    private func buildDeviceInfoLocked() -> KeyboardDeviceInfo? {
        guard let active = wiredDevice ?? dongleDevice, let transport = currentTransport else {
            return nil
        }
        func strProp(_ key: String) -> String {
            IOHIDDeviceGetProperty(active, key as CFString) as? String ?? ""
        }
        let verInt = IOHIDDeviceGetProperty(active, kIOHIDVersionNumberKey as CFString) as? Int ?? 0
        let major = (verInt >> 8) & 0xFF
        let minor = verInt & 0xFF
        let fw = String(format: "v%X.%02X", major, minor)

        var modelID: UInt8?
        var modelName = "AULA F75"
        if transport == .wired, let dev = wiredDevice, wiredOpened {
            if (try? sendFeatureLocked(dev, F75Protocol.readRequest(F75Protocol.infoArgs))) != nil {
                usleep(18_000)
                if let reply = try? getFeatureLocked(dev, reportID: F75Protocol.reportID),
                   reply.count > F75Protocol.modelIDOffset {
                    let mid = reply[F75Protocol.modelIDOffset]
                    modelID = mid
                    modelName = F75Protocol.modelIDs[mid] ?? "AULA F75 (0x\(String(format: "%02X", mid)))"
                }
            }
        }

        return KeyboardDeviceInfo(
            modelName: modelName,
            modelID: modelID,
            firmwareVersion: fw,
            transport: transport,
            productName: strProp(kIOHIDProductKey),
            manufacturer: strProp(kIOHIDManufacturerKey)
        )
    }

    func fetchDeviceInfo(completion: @escaping @Sendable (KeyboardDeviceInfo?) -> Void) {
        ioQueue.async { [weak self] in
            completion(self?.buildDeviceInfoLocked())
        }
    }

    func beginStreaming() {
        ioQueue.async { [weak self] in
            guard let self, self.streamingActivity == nil else { return }
            self.streamingActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Streaming real-time RGB frames to AULA F75"
            )
        }
    }

    func stopStreaming() {
        ioQueue.async { [weak self] in
            guard let self else { return }
            if let act = self.streamingActivity {
                ProcessInfo.processInfo.endActivity(act)
                self.streamingActivity = nil
            }
            self.lastDongleReports = []
        }
    }

    func yieldToKeyboard(seconds: Double = 3.5) {
        ioQueue.async { [weak self] in
            self?.yieldUntil = Date().addingTimeInterval(max(1.0, seconds))
        }
    }

    func sendDirectFrame(
        _ colors: [RGBColor],
        onSuccess: (@Sendable () -> Void)? = nil,
        onError: (@Sendable (F75HIDError) -> Void)? = nil
    ) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            if Date() < self.yieldUntil { return }
            do {
                if let dev = self.wiredDevice {
                    try self.ensureWiredOpenLocked(dev)
                    try self.sendFeatureLocked(dev, F75Protocol.directFrame(colors))
                    onSuccess?()
                } else if let dongle = self.dongleDevice {
                    try self.ensureDongleOpenLocked(dongle)
                    let reports = F75Protocol.dongleReports(colors)
                    if reports == self.lastDongleReports, Date().timeIntervalSince(self.lastDongleSent) < 0.25 {
                        return
                    }
                    for (idx, report) in reports.enumerated() {
                        if idx > 0 { usleep(11_000) }
                        try self.sendDongleLocked(dongle, report)
                    }
                    self.lastDongleReports = reports
                    self.lastDongleSent = Date()
                    onSuccess?()
                }
            } catch let err as F75HIDError {
                onError?(err)
            } catch {
                onError?(.setReportFailed(kIOReturnError))
            }
        }
    }

    func readOnboardState(completion: @escaping @Sendable (Result<OnboardState, Error>) -> Void) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            do {
                let page = try self.readConfigLocked()
                completion(.success(F75Protocol.decodeOnboard(page)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    func patchOnboardState(changes: [(offset: Int, value: UInt8)], completion: @escaping @Sendable (Result<OnboardState, Error>) -> Void) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            do {
                guard let dev = self.wiredDevice else { throw F75HIDError.cableRequired }
                try self.ensureWiredOpenLocked(dev)
                var page = try self.readConfigLocked()
                for (offset, value) in changes {
                    guard F75Protocol.isWritable(offset: offset, value: value) else {
                        throw F75HIDError.forbiddenOffset(offset)
                    }
                    page[offset] = value
                }
                guard F75Protocol.isValidConfig(page) else { throw F75HIDError.invalidConfigPage }

                usleep(20_000)
                let packet = F75Protocol.header(command: F75Protocol.configWrite, length: F75Protocol.configLength) + page
                try self.sendFeatureLocked(dev, packet)
                usleep(100_000)

                let verified = try self.readConfigLocked()
                for (offset, value) in changes where verified[offset] != value {
                    throw F75HIDError.writeVerificationFailed(offset)
                }
                completion(.success(F75Protocol.decodeOnboard(verified)))
            } catch {
                completion(.failure(error))
            }
        }
    }

    // MARK: - Low-level IOKit Calls (must run on ioQueue)

    private func readConfigLocked() throws -> [UInt8] {
        guard let dev = wiredDevice else { throw F75HIDError.cableRequired }
        try ensureWiredOpenLocked(dev)
        for attempt in 0..<4 {
            if attempt > 0 { usleep(70_000) }
            try sendFeatureLocked(dev, F75Protocol.header(command: F75Protocol.configRead, length: F75Protocol.configLength))
            usleep(20_000)
            let reply = try getFeatureLocked(dev, reportID: F75Protocol.reportID)
            guard reply.count >= F75Protocol.payloadOffset + F75Protocol.configLength,
                  reply[1] == F75Protocol.configRead else { continue }
            let page = Array(reply[F75Protocol.payloadOffset..<(F75Protocol.payloadOffset + F75Protocol.configLength)])
            if F75Protocol.isValidConfig(page) { return page }
        }
        throw F75HIDError.invalidConfigPage
    }

    private func sendFeatureLocked(_ dev: IOHIDDevice, _ bytes: [UInt8]) throws {
        var buf = bytes
        if buf.count < F75Protocol.wiredReportLength {
            buf += [UInt8](repeating: 0, count: F75Protocol.wiredReportLength - buf.count)
        }
        var r = buf.withUnsafeBufferPointer { ptr in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(buf[0]), ptr.baseAddress!, buf.count)
        }
        // Auto-recover if handle was closed after sleep/reconnect
        if r == kIOReturnNotOpen {
            wiredOpened = false
            let reopen = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            if reopen == kIOReturnSuccess {
                wiredOpened = true
                onPermissionChanged?(false)
                r = buf.withUnsafeBufferPointer { ptr in
                    IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(buf[0]), ptr.baseAddress!, buf.count)
                }
            } else if reopen == kIOReturnNotPermitted {
                onPermissionChanged?(true)
                throw F75HIDError.permissionDenied
            }
        }
        if r == kIOReturnNotPermitted {
            wiredOpened = false
            onPermissionChanged?(true)
            throw F75HIDError.permissionDenied
        }
        guard r == kIOReturnSuccess else { throw F75HIDError.setReportFailed(r) }
    }

    private func getFeatureLocked(_ dev: IOHIDDevice, reportID: UInt8) throws -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: F75Protocol.wiredReportLength)
        buf[0] = reportID
        var len = CFIndex(F75Protocol.wiredReportLength)
        let r = buf.withUnsafeMutableBufferPointer { ptr in
            IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(reportID), ptr.baseAddress!, &len)
        }
        if r == kIOReturnNotPermitted {
            wiredOpened = false
            onPermissionChanged?(true)
            throw F75HIDError.permissionDenied
        }
        guard r == kIOReturnSuccess else { throw F75HIDError.getReportFailed(r) }
        return Array(buf.prefix(Int(len)))
    }

    private func sendDongleLocked(_ dev: IOHIDDevice, _ bytes: [UInt8]) throws {
        var r = bytes.withUnsafeBufferPointer { ptr in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(bytes[0]), ptr.baseAddress!, bytes.count)
        }
        if r == kIOReturnNotOpen {
            dongleOpened = false
            let reopen = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
            if reopen == kIOReturnSuccess {
                dongleOpened = true
                r = bytes.withUnsafeBufferPointer { ptr in
                    IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(bytes[0]), ptr.baseAddress!, bytes.count)
                }
            } else if reopen == kIOReturnNotPermitted {
                onPermissionChanged?(true)
                throw F75HIDError.permissionDenied
            }
        }
        guard r == kIOReturnSuccess else { throw F75HIDError.setReportFailed(r) }
    }
}

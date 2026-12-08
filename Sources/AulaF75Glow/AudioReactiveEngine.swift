import Accelerate
import AppKit
import CoreAudio
import CoreMedia
import Foundation
@preconcurrency import ScreenCaptureKit

// MARK: - FFT Spectrum Analyzer (16 log-spaced bands, 40 Hz .. 16 kHz)

final class SpectrumAnalyzer {
    private let size = 2048
    private let hop = 1024
    private let log2n: vDSP_Length = 11
    private let fft: FFTSetup
    private let window: [Float]
    private let bandRanges: [Range<Int>]
    private let tilt: [Float]
    private let referenceFall: Float
    private var buffer: [Float] = []
    private var referenceDB: Float?
    private static let rangeDB: Float = 34

    init(bandCount: Int, sampleRate: Double) {
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
        referenceFall = Float(3.6 * Double(hop) / max(8000, sampleRate))

        let binHz = sampleRate / Double(size)
        // Focus on 50 Hz – 7.5 kHz where real musical energy lives across all 16 columns
        let low = 50.0
        let high = 7_500.0
        let edges = (0...bandCount).map { low * pow(high / low, Double($0) / Double(bandCount)) }
        bandRanges = (0..<bandCount).map { i in
            let start = max(1, Int(edges[i] / binHz))
            return start..<max(start + 1, Int(edges[i + 1] / binHz))
        }
        tilt = (0..<bandCount).map { i in
            Float(4.2 * log2(sqrt(edges[i] * edges[i + 1]) / low))
        }
    }

    deinit {
        vDSP_destroy_fftsetup(fft)
    }

    func push(_ samples: [Float]) -> [Float]? {
        buffer.append(contentsOf: samples)
        var latest: [Float]?
        while buffer.count >= size {
            latest = analyze(Array(buffer.prefix(size)))
            buffer.removeFirst(hop)
        }
        return latest
    }

    private func analyze(_ frame: [Float]) -> [Float] {
        if vDSP.rootMeanSquare(frame) < 0.00045 {
            return [Float](repeating: 0, count: bandRanges.count)
        }

        let windowed = vDSP.multiply(frame, window)
        var real = [Float](repeating: 0, count: size / 2)
        var imag = [Float](repeating: 0, count: size / 2)
        var magnitudes = [Float](repeating: 0, count: size / 2)

        real.withUnsafeMutableBufferPointer { realPtr in
            imag.withUnsafeMutableBufferPointer { imagPtr in
                var split = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                windowed.withUnsafeBufferPointer { input in
                    input.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(size / 2))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &magnitudes, 1, vDSP_Length(size / 2))
            }
        }

        let db = bandRanges.enumerated().map { i, range -> Float in
            let clamped = range.clamped(to: 0..<magnitudes.count)
            let slice = magnitudes[clamped]
            let mean = slice.isEmpty ? 0 : slice.reduce(0, +) / Float(slice.count)
            return 10 * log10(mean + 1e-12) + tilt[i]
        }

        let loudest = db.max() ?? -100
        let reference = max(loudest, (referenceDB ?? loudest) - referenceFall)
        referenceDB = reference
        let top = reference + 1.5
        return db.map { max(0, min(1, ($0 - (top - Self.rangeDB)) / Self.rangeDB)) }
    }
}

// MARK: - Core Audio System Process Tap (macOS 14.2+)

enum AudioTapError: LocalizedError {
    case osStatus(String, OSStatus)
    case missingOutputUID

    var errorDescription: String? {
        switch self {
        case .osStatus(let action, let code): "无法\(action) (OSStatus \(code))"
        case .missingOutputUID: "找不到默认音频输出设备"
        }
    }
}

@available(macOS 14.2, *)
final class SystemAudioTap: @unchecked Sendable {
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    func start(queue: DispatchQueue, onSamples: @escaping @Sendable ([Float]) -> Void) throws -> Double {
        stop()
        do {
            let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
            desc.uuid = UUID()
            desc.isPrivate = true
            desc.muteBehavior = .unmuted
            try check(AudioHardwareCreateProcessTap(desc, &tapID), "创建系统音频 Tap")

            var format = AudioStreamBasicDescription()
            var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
            var addr = Self.address(kAudioTapPropertyFormat)
            try check(AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &format), "读取音频格式")

            let outputUID = try Self.defaultOutputUID()
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "AULA F75 Glow Audio Tap",
                kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [[
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: desc.uuid.uuidString,
                ]],
            ]
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID), "创建聚合音频设备")

            try check(AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { _, input, _, _, _ in
                let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
                guard let buffer = buffers.first, let data = buffer.mData else { return }
                let channels = max(1, Int(buffer.mNumberChannels))
                let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                guard count > 0 else { return }
                let raw = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)
                if channels == 1 {
                    onSamples(Array(raw))
                } else {
                    let frames = count / channels
                    var mono = [Float](repeating: 0, count: frames)
                    let inv = 1.0 / Float(channels)
                    for f in 0..<frames {
                        var sum: Float = 0
                        for ch in 0..<channels {
                            sum += raw[f * channels + ch]
                        }
                        mono[f] = sum * inv
                    }
                    onSamples(mono)
                }
            }, "启动音频回调")

            try check(AudioDeviceStart(aggregateID, procID), "启动音频捕获")
            return format.mSampleRate > 0 ? format.mSampleRate : 48_000
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(aggregateID, procID)
                AudioDeviceDestroyIOProcID(aggregateID, procID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        procID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    static func observeOutputChanges(_ handler: @escaping @Sendable () -> Void) {
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { _, _ in
            handler()
        }
    }

    private static func defaultOutputUID() throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device), "查找默认输出设备")

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr = address(kAudioDevicePropertyDeviceUID)
        try check(AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid), "读取输出设备标识")
        guard let uid else { throw AudioTapError.missingOutputUID }
        return uid.takeRetainedValue() as String
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw AudioTapError.osStatus(action, status) }
    }

    private static func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw AudioTapError.osStatus(action, status) }
    }
}

// MARK: - Audio Reactive Engine

final class AudioReactiveEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let bandCount = 16
    private static let defaultSampleRate = 48_000.0

    private let queue = DispatchQueue(label: "com.aulaf75.glow.audio", qos: .userInteractive)
    private var tap: AnyObject?
    private var stream: SCStream?
    private var analyzer = SpectrumAnalyzer(bandCount: bandCount, sampleRate: defaultSampleRate)

    private var wanted = false
    private var starting = false
    private var retryTimer: Timer?
    private var watchdogTimer: Timer?
    private var lastSignalDate = Date.distantPast

    var onBands: (@Sendable ([Float]) -> Void)?
    var onStatus: (@Sendable (String, Bool) -> Void)? // (statusText, isError)

    override init() {
        super.init()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.connect()
            }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.restartCapture()
        }
        if #available(macOS 14.2, *) {
            SystemAudioTap.observeOutputChanges { [weak self] in
                self?.restartCapture()
            }
        }
    }

    func start() {
        DispatchQueue.main.async {
            guard !self.wanted else { return }
            self.wanted = true
            self.startWatchdog()
            self.connect()
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.wanted = false
            self.retryTimer?.invalidate()
            self.retryTimer = nil
            self.watchdogTimer?.invalidate()
            self.watchdogTimer = nil
            self.stopTap()
            let activeStream = self.stream
            self.stream = nil
            if let activeStream {
                Task { try? await activeStream.stopCapture() }
            }
            self.queue.async {
                self.analyzer = SpectrumAnalyzer(bandCount: Self.bandCount, sampleRate: Self.defaultSampleRate)
            }
        }
    }

    private func startWatchdog() {
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            guard let self, self.wanted else { return }
            if Date().timeIntervalSince(self.lastSignalDate) > 0.35 {
                self.onBands?([Float](repeating: 0, count: Self.bandCount))
            }
        }
    }

    private func connect() {
        guard wanted, tap == nil, stream == nil, !starting else { return }
        retryTimer?.invalidate()
        retryTimer = nil

        if #available(macOS 14.2, *), startCoreAudioTap() {
            return
        }

        // Fallback to ScreenCaptureKit audio stream
        starting = true
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first else {
                    throw AudioTapError.missingOutputUID
                }
                let config = SCStreamConfiguration()
                config.capturesAudio = true
                config.excludesCurrentProcessAudio = true
                config.sampleRate = Int(Self.defaultSampleRate)
                config.channelCount = 1
                config.width = 2
                config.height = 2
                config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let newStream = SCStream(filter: filter, configuration: config, delegate: self)
                try newStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                try await newStream.startCapture()

                DispatchQueue.main.async {
                    self.starting = false
                    guard self.wanted else {
                        Task { try? await newStream.stopCapture() }
                        return
                    }
                    self.stream = newStream
                    self.onStatus?("系统音频监听中 (ScreenCaptureKit)", false)
                }
            } catch {
                DispatchQueue.main.async {
                    self.starting = false
                    self.handleError(error)
                }
            }
        }
    }

    @available(macOS 14.2, *)
    private func startCoreAudioTap() -> Bool {
        let newTap = SystemAudioTap()
        do {
            let sr = try newTap.start(queue: queue) { [weak self] samples in
                self?.processSamples(samples)
            }
            self.tap = newTap
            queue.async {
                self.analyzer = SpectrumAnalyzer(bandCount: Self.bandCount, sampleRate: sr)
            }
            onStatus?("系统音频直采中 (Core Audio Tap)", false)
            return true
        } catch {
            return false
        }
    }

    private func stopTap() {
        if #available(macOS 14.2, *) {
            (tap as? SystemAudioTap)?.stop()
        }
        tap = nil
    }

    private func restartCapture() {
        guard wanted else { return }
        stopTap()
        if let activeStream = stream {
            stream = nil
            Task { try? await activeStream.stopCapture() }
        }
        connect()
    }

    private func handleError(_ error: Error) {
        guard wanted else { return }
        onStatus?("需要「录屏与系统录音」权限才能捕获系统音乐：\(error.localizedDescription)", true)
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            self?.connect()
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var samples: [Float] = []
        try? sampleBuffer.withAudioBufferList { list, _ in
            guard let first = list.first, let data = first.mData else { return }
            let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            samples = Array(UnsafeBufferPointer(start: data.bindMemory(to: Float.self, capacity: count), count: count))
        }
        if !samples.isEmpty {
            processSamples(samples)
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let stoppedID = ObjectIdentifier(stream)
        DispatchQueue.main.async {
            guard let current = self.stream, ObjectIdentifier(current) == stoppedID else { return }
            self.stream = nil
            self.handleError(error)
        }
    }

    private func processSamples(_ samples: [Float]) {
        guard let bands = analyzer.push(samples) else { return }
        DispatchQueue.main.async {
            self.lastSignalDate = Date()
            self.onBands?(bands)
        }
    }
}

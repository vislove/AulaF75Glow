import AppKit
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
@preconcurrency import ScreenCaptureKit

struct DisplayOption: Identifiable, Hashable, Sendable {
    let id: UInt32
    let name: String
    let width: Int
    let height: Int
}

struct ScreenSampleSnapshot: Sendable {
    /// 6 rows × 16 cols spatial color map
    let grid: [[RGBColor]]
    /// 16 columns sampled from the bottom edge of the screen
    let bottomStrip: [RGBColor]
    /// Most vibrant dominant color of the entire frame
    let dominant: RGBColor
    /// Average color of the center 40% focus area
    let center: RGBColor
    /// Top 4 extracted representative swatches for UI display
    let swatches: [RGBColor]

    static let empty = ScreenSampleSnapshot(
        grid: Array(repeating: Array(repeating: .black, count: 16), count: 6),
        bottomStrip: Array(repeating: .black, count: 16),
        dominant: .black,
        center: .black,
        swatches: [.black, .black, .black, .black]
    )
}

/// Captures a lightweight 32×18 downscaled screen buffer via ScreenCaptureKit (~20 FPS)
/// and extracts spatial grid, bottom edge, dominant vibrant color, and center focus colors.
final class ScreenAmbientEngine: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.aulaf75.glow.screen", qos: .userInitiated)
    private var stream: SCStream?
    private var wanted = false
    private var starting = false
    private var selectedDisplayID: UInt32 = 0
    private var retryTimer: Timer?

    var onSnapshot: (@Sendable (ScreenSampleSnapshot) -> Void)?
    var onDisplaysUpdated: (@Sendable ([DisplayOption]) -> Void)?
    var onStatus: (@Sendable (String, Bool) -> Void)? // (message, isError)

    override init() {
        super.init()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.reconnectIfNeeded()
            }
        }
    }

    func refreshDisplays() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let options = Self.mapDisplays(content.displays)
                DispatchQueue.main.async {
                    self.onDisplaysUpdated?(options)
                }
            } catch {
                DispatchQueue.main.async {
                    self.onStatus?("需要「屏幕录制」权限才能采样画面色彩", true)
                }
            }
        }
    }

    func start(displayID: UInt32 = 0) {
        DispatchQueue.main.async {
            let displayChanged = self.selectedDisplayID != displayID
            self.selectedDisplayID = displayID
            if self.wanted && !displayChanged && self.stream != nil {
                return
            }
            self.wanted = true
            self.stopStreamOnly()
            self.connect()
        }
    }

    func stop() {
        DispatchQueue.main.async {
            self.wanted = false
            self.retryTimer?.invalidate()
            self.retryTimer = nil
            self.stopStreamOnly()
        }
    }

    private func stopStreamOnly() {
        if let active = stream {
            stream = nil
            Task { try? await active.stopCapture() }
        }
    }

    private func reconnectIfNeeded() {
        guard wanted, stream == nil, !starting else { return }
        connect()
    }

    private func connect() {
        guard wanted, stream == nil, !starting else { return }
        retryTimer?.invalidate()
        retryTimer = nil
        starting = true

        let targetID = selectedDisplayID
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let options = Self.mapDisplays(content.displays)
                DispatchQueue.main.async {
                    self.onDisplaysUpdated?(options)
                }

                guard let display = content.displays.first(where: { $0.displayID == targetID }) ?? content.displays.first else {
                    throw NSError(domain: "AulaF75Glow", code: -1, userInfo: [NSLocalizedDescriptionKey: "未找到可用显示器"])
                }

                let config = SCStreamConfiguration()
                config.width = 32
                config.height = 18
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.minimumFrameInterval = CMTime(value: 1, timescale: 20)
                config.queueDepth = 2
                config.showsCursor = false
                config.capturesAudio = false

                let filter = SCContentFilter(display: display, excludingWindows: [])
                let newStream = SCStream(filter: filter, configuration: config, delegate: self)
                try newStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await newStream.startCapture()

                DispatchQueue.main.async {
                    self.starting = false
                    guard self.wanted else {
                        Task { try? await newStream.stopCapture() }
                        return
                    }
                    self.stream = newStream
                    let label = options.first(where: { $0.id == display.displayID })?.name ?? "主显示器"
                    self.onStatus?("正在实时采样画面：\(label)", false)
                }
            } catch {
                DispatchQueue.main.async {
                    self.starting = false
                    self.handleError(error)
                }
            }
        }
    }

    private func handleError(_ error: Error) {
        guard wanted else { return }
        onStatus?("需要授予「屏幕录制」权限后重新启动应用（\(error.localizedDescription)）", true)
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: false) { [weak self] _ in
            self?.connect()
        }
    }

    private static func mapDisplays(_ displays: [SCDisplay]) -> [DisplayOption] {
        let screens = NSScreen.screens
        return displays.enumerated().map { idx, disp in
            let matched = screens.first { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == disp.displayID
            }
            let title = matched?.localizedName ?? "显示器 \(idx + 1)"
            return DisplayOption(id: disp.displayID, name: title, width: disp.width, height: disp.height)
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        guard width >= 4, height >= 4 else { return }

        let ptr = baseAddr.assumingMemoryBound(to: UInt8.self)

        // 1. 6×16 spatial grid
        let rows = 6
        let cols = 16
        var grid = Array(repeating: Array(repeating: RGBColor.black, count: cols), count: rows)
        for r in 0..<rows {
            let y0 = r * height / rows
            let y1 = max(y0 + 1, (r + 1) * height / rows)
            for c in 0..<cols {
                let x0 = c * width / cols
                let x1 = max(x0 + 1, (c + 1) * width / cols)
                var sr = 0.0, sg = 0.0, sb = 0.0
                var count = 0.0
                for y in y0..<y1 {
                    let rowPtr = ptr + y * bytesPerRow
                    for x in x0..<x1 {
                        let px = rowPtr + x * 4
                        sb += Double(px[0])
                        sg += Double(px[1])
                        sr += Double(px[2])
                        count += 1
                    }
                }
                if count > 0 {
                    grid[r][c] = RGBColor(rf: sr / (count * 255.0), gf: sg / (count * 255.0), bf: sb / (count * 255.0))
                }
            }
        }

        // 2. Bottom strip (bottom 28% of screen across 16 columns)
        var bottomStrip = Array(repeating: RGBColor.black, count: cols)
        let by0 = Int(Double(height) * 0.72)
        for c in 0..<cols {
            let x0 = c * width / cols
            let x1 = max(x0 + 1, (c + 1) * width / cols)
            var sr = 0.0, sg = 0.0, sb = 0.0
            var count = 0.0
            for y in by0..<height {
                let rowPtr = ptr + y * bytesPerRow
                for x in x0..<x1 {
                    let px = rowPtr + x * 4
                    sb += Double(px[0])
                    sg += Double(px[1])
                    sr += Double(px[2])
                    count += 1
                }
            }
            if count > 0 {
                bottomStrip[c] = RGBColor(rf: sr / (count * 255.0), gf: sg / (count * 255.0), bf: sb / (count * 255.0))
            }
        }

        // 3. Vibrant dominant color (weighted toward saturated, non-black pixels)
        var dr = 0.0, dg = 0.0, db = 0.0, weightSum = 0.0
        var avgR = 0.0, avgG = 0.0, avgB = 0.0, totalPx = 0.0
        for y in 0..<height {
            let rowPtr = ptr + y * bytesPerRow
            for x in 0..<width {
                let px = rowPtr + x * 4
                let bf = Double(px[0]) / 255.0
                let gf = Double(px[1]) / 255.0
                let rf = Double(px[2]) / 255.0
                avgR += rf; avgG += gf; avgB += bf; totalPx += 1

                let maxC = max(rf, max(gf, bf))
                let minC = min(rf, min(gf, bf))
                let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0.0
                let w = (0.08 + sat * sat * 3.0) * (0.15 + maxC)
                dr += rf * w
                dg += gf * w
                db += bf * w
                weightSum += w
            }
        }
        let dominant: RGBColor = if weightSum > 0.001 {
            RGBColor(rf: dr / weightSum, gf: dg / weightSum, bf: db / weightSum)
        } else if totalPx > 0 {
            RGBColor(rf: avgR / totalPx, gf: avgG / totalPx, bf: avgB / totalPx)
        } else {
            .black
        }

        // 4. Center 40% focus region
        let cx0 = Int(Double(width) * 0.30)
        let cx1 = max(cx0 + 1, Int(Double(width) * 0.70))
        let cy0 = Int(Double(height) * 0.30)
        let cy1 = max(cy0 + 1, Int(Double(height) * 0.70))
        var cr = 0.0, cg = 0.0, cb = 0.0, cCount = 0.0
        for y in cy0..<cy1 {
            let rowPtr = ptr + y * bytesPerRow
            for x in cx0..<cx1 {
                let px = rowPtr + x * 4
                cb += Double(px[0])
                cg += Double(px[1])
                cr += Double(px[2])
                cCount += 1
            }
        }
        let center = cCount > 0
            ? RGBColor(rf: cr / (cCount * 255.0), gf: cg / (cCount * 255.0), bf: cb / (cCount * 255.0))
            : dominant

        // 5. Representative 4 swatches (left, center, right, dominant)
        let swatches = [
            grid[2][2],
            center,
            grid[2][13],
            dominant,
        ]

        let snapshot = ScreenSampleSnapshot(
            grid: grid,
            bottomStrip: bottomStrip,
            dominant: dominant,
            center: center,
            swatches: swatches
        )
        onSnapshot?(snapshot)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        let stoppedID = ObjectIdentifier(stream)
        DispatchQueue.main.async {
            guard let current = self.stream, ObjectIdentifier(current) == stoppedID else { return }
            self.stream = nil
            self.handleError(error)
        }
    }
}

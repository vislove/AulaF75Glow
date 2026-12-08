import AppKit
import Carbon
import Combine
import Foundation
import SwiftUI

@MainActor
final class LightingEngine: ObservableObject {
    // MARK: - Persisted Configuration
    @Published var config: AppConfig {
        didSet {
            saveConfig()
            handleConfigChanged(from: oldValue)
        }
    }

    // MARK: - Connection & Runtime State
    @Published var deviceInfo: KeyboardDeviceInfo?
    @Published var isPaused: Bool = false {
        didSet {
            updateSubsystems()
        }
    }
    @Published var fnYieldRemaining: Double = 0
    @Published var lastError: String?
    @Published var needsInputMonitoring: Bool = false

    // Live keyboard LED preview (126 slots)
    @Published var previewColors: [RGBColor] = Array(repeating: .black, count: F75Layout.ledSlots)

    // Music telemetry
    @Published var audioBands: [Float] = Array(repeating: 0, count: AudioReactiveEngine.bandCount)
    @Published var smoothedBands: [Double] = Array(repeating: 0, count: AudioReactiveEngine.bandCount)
    @Published var peakHold: [Double] = Array(repeating: 0, count: AudioReactiveEngine.bandCount)
    @Published var audioStatusMessage: String = "等待启动系统音频监听…"
    @Published var audioHasError: Bool = false
    @Published var audioSilentSeconds: Double = 0

    // QQ Music Album Artwork & Color Sync
    @Published var qqTrack: QQMusicTrackPalette?
    @Published var qqArtworkImage: NSImage?
    @Published var qqMusicStatus: String = "正在检测 QQ 音乐专辑封面…"

    // Smooth cross-faded music palette
    private var liveMusicPrimary: RGBColor = RGBColor(hex: 0x00E5FF)
    private var liveMusicSecondary: RGBColor = RGBColor(hex: 0xFF2A9D)
    private var liveMusicAccent: RGBColor = RGBColor(hex: 0x9B51FF)

    // Screen Ambient telemetry
    @Published var displays: [DisplayOption] = []
    @Published var latestScreenSnapshot: ScreenSampleSnapshot = .empty
    @Published var screenStatusMessage: String = "等待开启屏幕氛围采样…"
    @Published var screenHasError: Bool = false

    // AI Sync telemetry
    @Published var activeAIEvent: ActiveAIEvent?
    @Published var aiServerStatus: String = "正在启动 AI 监听服务…"
    @Published var aiServerHasError: Bool = false
    @Published var aiEventLog: [AIEventLogItem] = []
    @Published var aiHookMessage: String?
    @Published var hookStatus: (cli: Bool, antigravity: Bool, claude: Bool, codex: Bool, gemini: Bool) = (false, false, false, false, false)

    // AI Simulator controls in UI
    @Published var simAgent: AIAgentKind = .gemini
    @Published var simProgress: Double = 65

    // Input Source telemetry
    @Published var isChineseInput: Bool = false
    @Published var currentInputSourceName: String = "ABC"

    // Onboard Hardware Config
    @Published var onboardState: OnboardState?
    @Published var isReadingOnboard: Bool = false
    @Published var isSavingOnboard: Bool = false
    @Published var onboardMessage: String?

    // Per-key editor state
    @Published var selectedKeyLEDs: Set<Int> = []
    @Published var isEraserActive: Bool = false

    // MARK: - Subsystems
    private let hid = F75HIDController()
    private let audioEngine = AudioReactiveEngine()
    private let qqMonitor = QQMusicArtworkMonitor()
    private let screenEngine = ScreenAmbientEngine()
    private let aiSyncEngine = AISyncEngine()

    private var renderTimer: Timer?
    private var startTime = Date()
    private var smoothedFrame: [RGBColor] = Array(repeating: .black, count: F75Layout.ledSlots)
    private var inputObserver: NSObjectProtocol?

    private static let configStorageKey = "com.aulaf75.glow.config.v1"

    private static let progressKeyIDs = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "minus", "equal"]
    private static let fRowKeyIDs = ["f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12"]

    init() {
        var loaded: AppConfig?
        if let data = UserDefaults.standard.data(forKey: Self.configStorageKey),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            loaded = decoded
        }
        self.config = loaded ?? AppConfig()
        self.liveMusicPrimary = self.config.musicPrimaryColor
        self.liveMusicSecondary = self.config.musicSecondaryColor

        setupCallbacks()
        setupInputSourceObserver()
        refreshInputSource()
        refreshHookStatus()
        screenEngine.refreshDisplays()
        aiSyncEngine.start()
        updateSubsystems()
        startRenderLoop()

        hid.fetchDeviceInfo { [weak self] info in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.deviceInfo = info
                if info?.transport == .wired {
                    self.loadOnboardState()
                }
            }
        }
    }

    var isConnected: Bool { deviceInfo != nil }
    var isWired: Bool { deviceInfo?.transport == .wired }

    var activeRows: [[F75Key]] {
        F75Layout.rows(rightColumn: config.rightColumnPreset)
    }

    // MARK: - Setup

    private func setupCallbacks() {
        hid.onConnectionChanged = { [weak self] info in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.deviceInfo = info
                self.lastError = nil
                if info?.transport == .wired && !self.needsInputMonitoring {
                    self.loadOnboardState()
                }
                self.updateSubsystems()
            }
        }

        hid.onPermissionChanged = { [weak self] needsPerm in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.needsInputMonitoring = needsPerm
                if !needsPerm {
                    self.lastError = nil
                }
            }
        }

        audioEngine.onBands = { [weak self] bands in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.audioBands = bands
                if (bands.max() ?? 0) > 0.02 {
                    self.audioSilentSeconds = 0
                }
            }
        }

        audioEngine.onStatus = { [weak self] msg, isErr in
            Task { @MainActor [weak self] in
                self?.audioStatusMessage = msg
                self?.audioHasError = isErr
            }
        }

        qqMonitor.onUpdate = { [weak self] track, image in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.qqTrack = track
                self.qqArtworkImage = image
            }
        }

        qqMonitor.onStatus = { [weak self] msg in
            Task { @MainActor [weak self] in
                self?.qqMusicStatus = msg
            }
        }

        screenEngine.onSnapshot = { [weak self] snap in
            Task { @MainActor [weak self] in
                self?.latestScreenSnapshot = snap
            }
        }

        screenEngine.onDisplaysUpdated = { [weak self] list in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.displays = list
                if self.config.screenDisplayID == 0, let first = list.first {
                    self.config.screenDisplayID = first.id
                }
            }
        }

        screenEngine.onStatus = { [weak self] msg, isErr in
            Task { @MainActor [weak self] in
                self?.screenStatusMessage = msg
                self?.screenHasError = isErr
            }
        }

        aiSyncEngine.onEvent = { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.receiveAIEvent(event)
            }
        }

        aiSyncEngine.onClear = { [weak self] in
            Task { @MainActor [weak self] in
                self?.activeAIEvent = nil
            }
        }

        aiSyncEngine.onServerStatus = { [weak self] msg, isErr in
            Task { @MainActor [weak self] in
                self?.aiServerStatus = msg
                self?.aiServerHasError = isErr
            }
        }
    }

    private func setupInputSourceObserver() {
        inputObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshInputSource()
            }
        }
    }

    func refreshInputSource() {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return }
        let idStr = (TISGetInputSourceProperty(source, kTISPropertyInputSourceID).map {
            Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
        }) ?? ""
        let nameStr = (TISGetInputSourceProperty(source, kTISPropertyLocalizedName).map {
            Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String
        }) ?? idStr
        let langs = (TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages).map {
            Unmanaged<CFArray>.fromOpaque($0).takeUnretainedValue() as? [String] ?? []
        }) ?? []

        currentInputSourceName = nameStr
        let lower = (idStr + " " + nameStr).lowercased()
        let chineseByLang = langs.contains { $0.hasPrefix("zh") }
        let chineseByID = lower.contains("pinyin") || lower.contains("scim") || lower.contains("tcim")
            || lower.contains("wubi") || lower.contains("shuangpin") || lower.contains("sogou")
            || lower.contains("rime") || lower.contains("squirrel") || lower.contains("wechat")
            || lower.contains("中文") || lower.contains("拼音")
        isChineseInput = chineseByLang || chineseByID
    }

    // MARK: - AI Event Actions & Hook Installers

    private func receiveAIEvent(_ event: ActiveAIEvent) {
        var adjusted = event
        if event.state == .done {
            adjusted = ActiveAIEvent(
                agent: event.agent,
                state: event.state,
                progress: event.progress,
                title: event.title,
                receivedAt: event.receivedAt,
                expiresAt: event.receivedAt.addingTimeInterval(max(1.5, config.aiDoneDuration))
            )
        }
        activeAIEvent = adjusted
        aiEventLog.insert(
            AIEventLogItem(
                timestamp: event.receivedAt,
                agent: event.agent,
                state: event.state,
                progress: event.state == .progress ? event.progress : nil,
                title: event.title
            ),
            at: 0
        )
        if aiEventLog.count > 12 {
            aiEventLog = Array(aiEventLog.prefix(12))
        }
        updateSubsystems()
    }

    func triggerSimulatedAI(agent: AIAgentKind, state: AITaskState, progress: Double? = nil) {
        let now = Date()
        let prog = progress ?? (state == .done ? 100 : simProgress)
        let expiry: Date? = switch state {
        case .done: now.addingTimeInterval(max(2.0, config.aiDoneDuration))
        case .error: now.addingTimeInterval(4.5)
        case .working, .progress, .waiting: now.addingTimeInterval(120)
        case .idle: nil
        }
        if state == .idle {
            activeAIEvent = nil
            return
        }
        receiveAIEvent(ActiveAIEvent(
            agent: agent,
            state: state,
            progress: prog,
            title: "\(agent.displayName) · \(state.title)（预览测试）",
            receivedAt: now,
            expiresAt: expiry
        ))
    }

    func clearAIEvent() {
        activeAIEvent = nil
        updateSubsystems()
    }

    func refreshQQMusicCover() {
        qqMonitor.refreshNow()
    }

    func refreshHookStatus() {
        hookStatus = AISyncEngine.hookStatusSummary()
    }

    func installCLIOnly() {
        do {
            let path = try AISyncEngine.installCLIHelper()
            aiHookMessage = "已安装命令行工具：\(path)"
            refreshHookStatus()
        } catch {
            aiHookMessage = "安装失败：\(error.localizedDescription)"
        }
    }

    func installAntigravityHooks() {
        do {
            aiHookMessage = try AISyncEngine.installAntigravityHooks()
            refreshHookStatus()
        } catch {
            aiHookMessage = "配置 Antigravity Hooks 失败：\(error.localizedDescription)"
        }
    }

    func installClaudeHooks() {
        do {
            aiHookMessage = try AISyncEngine.installClaudeHooks()
            refreshHookStatus()
        } catch {
            aiHookMessage = "配置 Claude Hooks 失败：\(error.localizedDescription)"
        }
    }

    func installCodexNotify() {
        do {
            aiHookMessage = try AISyncEngine.installCodexNotify()
            refreshHookStatus()
        } catch {
            aiHookMessage = "配置 Codex 通知失败：\(error.localizedDescription)"
        }
    }

    func installGeminiHooks() {
        do {
            aiHookMessage = try AISyncEngine.installGeminiHooks()
            refreshHookStatus()
        } catch {
            aiHookMessage = "配置 Gemini Hooks 失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Lifecycle & Control

    private func handleConfigChanged(from old: AppConfig) {
        if old.mode != config.mode || old.musicColorSource != config.musicColorSource || old.aiOverlayEnabled != config.aiOverlayEnabled {
            audioSilentSeconds = 0
            updateSubsystems()
            if config.mode == .onboard && isWired && onboardState == nil {
                loadOnboardState()
            }
        }
        if config.mode == .screen && old.screenDisplayID != config.screenDisplayID && !isPaused {
            screenEngine.start(displayID: config.screenDisplayID)
        }
    }

    private func updateSubsystems() {
        let hasActiveOverlay = activeAIEvent != nil && config.aiOverlayEnabled
        let liveActive = !isPaused && (config.mode != .onboard || hasActiveOverlay)

        if !isPaused && config.mode == .music {
            audioEngine.start()
            qqMonitor.start()
        } else {
            audioEngine.stop()
            qqMonitor.stop()
        }

        if !isPaused && config.mode == .screen {
            screenEngine.start(displayID: config.screenDisplayID)
        } else {
            screenEngine.stop()
        }

        if liveActive && isConnected {
            hid.beginStreaming()
        } else {
            hid.stopStreaming()
        }
    }

    func yieldFnShortcuts() {
        hid.yieldToKeyboard(seconds: 3.5)
        fnYieldRemaining = 3.5
    }

    func retryPermissions() {
        if config.mode == .screen {
            screenEngine.stop()
            screenEngine.refreshDisplays()
            if !isPaused {
                screenEngine.start(displayID: config.screenDisplayID)
            }
        } else if config.mode == .music {
            audioEngine.stop()
            if !isPaused {
                audioEngine.start()
            }
        }
    }

    func openSystemPrivacy(audioOnly: Bool = false) {
        let urlString = audioOnly
            ? "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }

    func requestAndOpenInputMonitoring() {
        _ = F75HIDController.requestInputMonitoringAccess()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    func reconnectKeyboard() {
        lastError = nil
        hid.forceReconnect()
    }

    func shutdown() {
        renderTimer?.invalidate()
        renderTimer = nil
        audioEngine.stop()
        qqMonitor.stop()
        screenEngine.stop()
        aiSyncEngine.stop()
        hid.stopStreaming()
        if let obs = inputObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
        }
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configStorageKey)
        }
    }

    // MARK: - Render Loop (20 FPS)

    private func startRenderLoop() {
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func tick() {
        let dt = 0.05
        if fnYieldRemaining > 0 {
            fnYieldRemaining = max(0, fnYieldRemaining - dt)
        }

        // Auto-expire transient AI events (e.g. Done / Error celebration)
        if let active = activeAIEvent, let exp = active.expiresAt, Date() >= exp {
            activeAIEvent = nil
            updateSubsystems()
        }

        let elapsed = Date().timeIntervalSince(startTime)

        // Smoothly cross-fade music palette toward QQ Music album artwork (or custom colors)
        let targetP: RGBColor
        let targetS: RGBColor
        let targetA: RGBColor
        if config.musicColorSource == .qqMusicCover, let track = qqTrack {
            targetP = track.primary
            targetS = track.secondary
            targetA = track.accent
        } else {
            targetP = config.musicPrimaryColor
            targetS = config.musicSecondaryColor
            targetA = RGBColor.lerp(config.musicPrimaryColor, config.musicSecondaryColor, t: 0.5)
        }
        liveMusicPrimary = RGBColor.lerp(liveMusicPrimary, targetP, t: 0.09)
        liveMusicSecondary = RGBColor.lerp(liveMusicSecondary, targetS, t: 0.09)
        liveMusicAccent = RGBColor.lerp(liveMusicAccent, targetA, t: 0.09)

        // Update smoothed audio bands
        if config.mode == .music && !isPaused {
            let maxBand = audioBands.max() ?? 0
            if maxBand < 0.02 {
                audioSilentSeconds += dt
            }
            let attack = 0.78
            let decay = max(0.08, 1.0 - config.musicSmoothing * 0.85)
            for i in 0..<AudioReactiveEngine.bandCount {
                let target = min(1.0, Double(audioBands[i]) * config.musicSensitivity)
                let current = smoothedBands[i]
                smoothedBands[i] = target > current
                    ? current + (target - current) * attack
                    : current + (target - current) * decay
                if smoothedBands[i] >= peakHold[i] {
                    peakHold[i] = smoothedBands[i]
                } else {
                    peakHold[i] = max(0, peakHold[i] - 0.04)
                }
            }
        }

        // Compute base frame + AI overlay
        var rawFrame = renderBaseFrame(time: elapsed)
        let shouldOverlayAI = (activeAIEvent != nil && (config.aiOverlayEnabled || config.mode == .aiSync))
        if shouldOverlayAI, let event = activeAIEvent {
            rawFrame = compositeAIOverlay(base: rawFrame, event: event, time: elapsed, standalone: config.mode == .aiSync)
        }

        // Apply global brightness & LED gamma
        let brightness = config.globalBrightness
        let gamma = config.ledGamma
        var hardwareFrame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        for i in 0..<F75Layout.ledSlots {
            hardwareFrame[i] = rawFrame[i].scaled(by: brightness).gammaAdjusted(gamma)
        }

        previewColors = rawFrame.map { $0.scaled(by: max(0.18, brightness)) }

        let shouldStreamToHardware = !isPaused && isConnected && !needsInputMonitoring && (config.mode != .onboard || shouldOverlayAI)
        guard shouldStreamToHardware else { return }

        hid.sendDirectFrame(
            hardwareFrame,
            onSuccess: { [weak self] in
                Task { @MainActor [weak self] in
                    if self?.lastError != nil {
                        self?.lastError = nil
                    }
                }
            },
            onError: { [weak self] err in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .permissionDenied = err {
                        self.needsInputMonitoring = true
                        self.lastError = nil
                    } else {
                        self.lastError = err.localizedDescription
                    }
                }
            }
        )
    }

    private func renderBaseFrame(time t: Double) -> [RGBColor] {
        switch config.mode {
        case .music:
            return renderMusicFrame(time: t)
        case .screen:
            return renderScreenFrame()
        case .aiSync:
            return renderAIStandbyFrame(time: t)
        case .dynamic:
            return renderDynamicFrame(time: t)
        case .perKey:
            return renderPerKeyFrame()
        case .inputSource:
            return renderInputSourceFrame(time: t)
        case .onboard:
            return renderOnboardPreview(time: t)
        }
    }

    // MARK: - 1. Full-Keyboard Music Visualizer + QQ Music Cover Colors

    private func musicPaletteColor(pos: Double, heightRatio: Double, time t: Double) -> (floor: RGBColor, active: RGBColor) {
        switch config.musicColorSource {
        case .rainbow:
            let hue = (pos * 0.85 + t * 0.05).truncatingRemainder(dividingBy: 1.0)
            let floor = RGBColor(hue: hue + 0.14, saturation: 0.80, brightness: 1.0)
            let active = RGBColor(hue: hue, saturation: 0.96, brightness: 1.0)
            return (floor, active)
        case .qqMusicCover, .custom:
            let baseMix = RGBColor.lerp(liveMusicPrimary, liveMusicSecondary, t: pos)
            let peakMix = RGBColor.lerp(baseMix, liveMusicAccent, t: heightRatio * 0.72)
            return (baseMix, peakMix)
        }
    }

    private func interpolatedBand(at normPos: Double) -> Double {
        let clamped = max(0, min(1, normPos))
        let maxIdx = Double(AudioReactiveEngine.bandCount - 1)
        let f = clamped * maxIdx
        let i0 = Int(floor(f))
        let i1 = min(AudioReactiveEngine.bandCount - 1, i0 + 1)
        let frac = f - Double(i0)
        return smoothedBands[i0] * (1.0 - frac) + smoothedBands[i1] * frac
    }

    private func renderMusicFrame(time t: Double) -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        let floorLevel = config.musicIdleGlow
        let bass = (smoothedBands[0] + smoothedBands[1] + smoothedBands[2] + smoothedBands[3]) / 4.0
        let mid = (smoothedBands[5] + smoothedBands[6] + smoothedBands[7] + smoothedBands[8] + smoothedBands[9]) / 5.0

        switch config.musicStyle {
        case .mirrorFull:
            // Symmetric center-out full-keyboard burst + glowing album cover ambient floor
            for key in F75Layout.allKeys {
                let distX = abs(key.normX - 0.5) * 2.0 // 0 at center -> 1 at left/right edges
                let distY = abs(key.normY - 0.5) * 2.0
                let bandLevel = interpolatedBand(at: distX * 0.82)
                let energy = max(0, min(1, bandLevel * 1.32 - distY * 0.42))
                let (floorCol, activeCol) = musicPaletteColor(pos: distX, heightRatio: energy, time: t)
                let ambientWash = floorCol.scaled(by: max(0.08, floorLevel + bass * 0.28))
                let brightPeak = RGBColor.lerp(activeCol, .white, t: energy > 0.82 ? (energy - 0.82) * 1.4 : 0)
                frame[key.led] = RGBColor.lerp(ambientWash, brightPeak, t: energy)
            }

        case .fullSpectrum:
            // Full-width interpolated spectrum across all 80 keys + full-board floor wash
            for key in F75Layout.allKeys {
                let level = min(1.0, interpolatedBand(at: key.normX) * 1.25)
                let rowRatio = Double(5 - key.row) / 5.0
                let fill = max(0, min(1, (level * 1.18 - rowRatio) * 3.4 + 0.35))
                let (floorCol, activeCol) = musicPaletteColor(pos: key.normX, heightRatio: rowRatio, time: t)
                let ambient = floorCol.scaled(by: max(0.06, floorLevel * 0.85 + bass * 0.14))
                let colIdx = min(15, max(0, Int((key.normX * 15.0).rounded())))
                let peakRow = Int(min(5, floor(peakHold[colIdx] * 5.99)))
                if (5 - key.row) == peakRow && peakHold[colIdx] > 0.18 && fill < 0.45 {
                    frame[key.led] = RGBColor.lerp(activeCol, .white, t: 0.45)
                } else {
                    frame[key.led] = RGBColor.lerp(ambient, activeCol, t: fill)
                }
            }

        case .soundTide:
            // Whole-keyboard flowing cover palette + concentric beat shockwaves
            for key in F75Layout.allKeys {
                let dx = (key.normX - 0.5) * 2.0
                let dy = (key.normY - 0.5) * 2.0
                let dist = sqrt(dx * dx + dy * dy) / 1.414
                let ripple = 0.5 + 0.5 * sin(dist * 6.8 - t * 6.2)
                let wavePos = ((key.normX * 0.75 + key.normY * 0.25 + sin(t * 0.65) * 0.25) + 1.0).truncatingRemainder(dividingBy: 1.0)
                let (floorCol, activeCol) = musicPaletteColor(pos: wavePos, heightRatio: ripple, time: t)
                let intensity = max(floorLevel + 0.16, min(1.0, floorLevel + 0.22 + bass * 0.62 * ripple + mid * 0.28))
                let mixed = RGBColor.lerp(floorCol, activeCol, t: min(1.0, ripple * 0.6 + bass * 0.4))
                frame[key.led] = mixed.scaled(by: intensity)
            }

        case .heatBars:
            for key in F75Layout.allKeys {
                let level = min(1.0, interpolatedBand(at: key.normX) * 1.28)
                let rowRatio = Double(5 - key.row) / 5.0
                let fill = max(0, min(1, (level * 1.15 - rowRatio) * 3.5 + 0.3))
                let barColor: RGBColor = if rowRatio < 0.45 {
                    RGBColor.lerp(RGBColor(hex: 0x00E676), RGBColor(hex: 0xFFEA00), t: rowRatio / 0.45)
                } else {
                    RGBColor.lerp(RGBColor(hex: 0xFFEA00), RGBColor(hex: 0xFF1744), t: (rowRatio - 0.45) / 0.55)
                }
                let ambient = liveMusicPrimary.scaled(by: max(0.05, floorLevel * 0.55))
                frame[key.led] = RGBColor.lerp(ambient, barColor, t: fill)
            }

        case .horizontalRows:
            let rowBands: [Double] = [
                (smoothedBands[0] + smoothedBands[1] + smoothedBands[2]) / 3.0,
                (smoothedBands[3] + smoothedBands[4] + smoothedBands[5]) / 3.0,
                (smoothedBands[6] + smoothedBands[7] + smoothedBands[8]) / 3.0,
                (smoothedBands[9] + smoothedBands[10]) / 2.0,
                (smoothedBands[11] + smoothedBands[12] + smoothedBands[13]) / 3.0,
                (smoothedBands[14] + smoothedBands[15]) / 2.0,
            ]
            for key in F75Layout.allKeys {
                let bandIdx = max(0, min(5, 5 - key.row))
                let level = min(1.0, rowBands[bandIdx] * 1.28)
                let fill = max(0, min(1, (level * 1.12 - key.normX) * 5.0 + 0.4))
                let (floorCol, activeCol) = musicPaletteColor(pos: Double(bandIdx) / 5.0, heightRatio: key.normX, time: t)
                let ambient = floorCol.scaled(by: max(0.06, floorLevel * 0.75))
                frame[key.led] = RGBColor.lerp(ambient, activeCol, t: fill)
            }

        case .bassPulse:
            let treble = (smoothedBands[10] + smoothedBands[11] + smoothedBands[12] + smoothedBands[13]) / 4.0
            for key in F75Layout.allKeys {
                let dx = (key.normX - 0.5) * 2.0
                let dy = (key.normY - 0.5) * 2.0
                let dist = sqrt(dx * dx + dy * dy) / 1.414
                let wave = max(0, min(1, bass * 1.48 - dist * 0.35))
                let (floorCol, activeCol) = musicPaletteColor(pos: min(1, treble * 1.1 + dist * 0.45), heightRatio: wave, time: t)
                let mixed = RGBColor.lerp(floorCol, activeCol, t: wave)
                frame[key.led] = mixed.scaled(by: max(floorLevel + 0.1, wave))
            }
        }

        return frame
    }

    // MARK: - 2. AI Task Sync & Overlay Compositor

    private func agentPalette(_ agent: AIAgentKind) -> (c1: RGBColor, c2: RGBColor, c3: RGBColor) {
        switch agent {
        case .gemini:
            return (config.aiGeminiColor, agent.defaultSecondary, agent.defaultAccent)
        case .claude:
            return (config.aiClaudeColor, agent.defaultSecondary, agent.defaultAccent)
        case .codex:
            return (config.aiCodexColor, agent.defaultSecondary, agent.defaultAccent)
        case .custom:
            return (agent.defaultPrimary, agent.defaultSecondary, agent.defaultAccent)
        }
    }

    private func renderAIStandbyFrame(time t: Double) -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        let (c1, c2, _) = agentPalette(simAgent)
        for key in F75Layout.allKeys {
            let breath = 0.14 + 0.10 * sin(t * 1.6 + key.normX * 2.5)
            frame[key.led] = RGBColor.lerp(c1, c2, t: key.normX).scaled(by: breath)
        }
        return frame
    }

    private func compositeAIOverlay(base: [RGBColor], event: ActiveAIEvent, time t: Double, standalone: Bool) -> [RGBColor] {
        var frame = base
        let (c1, c2, c3) = agentPalette(event.agent)
        let elapsedSinceEvent = Date().timeIntervalSince(event.receivedAt)

        switch event.state {
        case .idle:
            return frame

        case .working:
            // High-contrast ping-pong laser comet on Row 0 (Esc + F1..F12) + vivid breathing side rails
            let pingPong = 0.5 - 0.5 * cos(t * 3.8) // Smooth back-and-forth 0 -> 1 -> 0
            let scanPos = pingPong * 12.0
            let sidePulse = 0.35 + 0.65 * (0.5 - 0.5 * cos(t * 4.2))
            let row0IDs = ["esc"] + Self.fRowKeyIDs
            for key in F75Layout.allKeys {
                if let idx = row0IDs.firstIndex(of: key.id) {
                    let d = Double(idx) - scanPos
                    let core = exp(-d * d * 0.42)
                    let halo = exp(-d * d * 0.14)
                    // Deep dark track so the bright comet pops unmistakably
                    let darkTrack = c1.scaled(by: 0.08)
                    let tailCol = RGBColor.lerp(darkTrack, c2, t: halo)
                    frame[key.led] = RGBColor.lerp(tailCol, .white, t: core * 0.95)
                } else if key.col == 0 || key.col == 15 {
                    // Vivid breathing left/right perimeter rails in AI brand color
                    let railColor = RGBColor.lerp(c1, c2, t: key.normY).scaled(by: sidePulse)
                    frame[key.led] = railColor
                } else if standalone || !config.aiWorkingTopRowOnly {
                    // Dramatic sweeping diagonal breathing wave across the full deck
                    let sweep = 0.5 + 0.5 * sin(key.normX * 4.5 - t * 3.4 + key.normY * 1.8)
                    let breath = 0.14 + 0.64 * sweep
                    let waveCol = RGBColor.lerp(c1, c3, t: sweep)
                    frame[key.led] = standalone ? waveCol.scaled(by: breath) : RGBColor.lerp(frame[key.led], waveCol, t: 0.55 * sweep)
                } else {
                    // Gently dim center slightly so top comet + side rails stand out clearly
                    frame[key.led] = frame[key.led].scaled(by: 0.58)
                }
            }

        case .progress:
            let filled = (max(0, min(100, event.progress)) / 100.0) * Double(Self.progressKeyIDs.count)
            let pingPong = 0.5 - 0.5 * cos(t * 3.4)
            let scanPos = pingPong * 12.0
            let row0IDs = ["esc"] + Self.fRowKeyIDs
            for key in F75Layout.allKeys {
                if let idx = row0IDs.firstIndex(of: key.id) {
                    // Subtle live comet on Esc..F12 so active progress feels alive
                    let d = Double(idx) - scanPos
                    let core = exp(-d * d * 0.45)
                    let halo = exp(-d * d * 0.16)
                    let tailCol = RGBColor.lerp(c1.scaled(by: 0.10), c2, t: halo * 0.85)
                    frame[key.led] = RGBColor.lerp(tailCol, .white, t: core * 0.85)
                } else if let pIdx = Self.progressKeyIDs.firstIndex(of: key.id) {
                    let slot = Double(pIdx)
                    if slot + 1.0 <= filled {
                        frame[key.led] = RGBColor.lerp(c1, c2, t: slot / 11.0)
                    } else if slot < filled {
                        let pulse = 0.5 + 0.5 * sin(t * 7.5)
                        frame[key.led] = RGBColor.lerp(c2, .white, t: pulse)
                    } else {
                        frame[key.led] = c1.scaled(by: 0.14)
                    }
                } else if key.id == "grave" || key.id == "backspace" {
                    frame[key.led] = c1.scaled(by: 0.45)
                } else if standalone || !config.aiWorkingTopRowOnly {
                    let ambient = RGBColor.lerp(c1, c2, t: key.normX).scaled(by: 0.18)
                    frame[key.led] = standalone ? ambient : RGBColor.lerp(frame[key.led], ambient, t: 0.45)
                }
            }

        case .done:
            let doneGreen = RGBColor(hex: 0x22E59B)
            let cycle = elapsedSinceEvent.truncatingRemainder(dividingBy: 2.2)
            for key in F75Layout.allKeys {
                let dx = (key.normX - 0.5) * 2.0
                let dy = (key.normY - 0.5) * 2.0
                let dist = sqrt(dx * dx + dy * dy) / 1.414
                let w1 = exp(-pow((dist - cycle * 1.45) * 4.5, 2))
                let w2 = exp(-pow((dist - (cycle - 0.55) * 1.45) * 4.5, 2))
                let ring = max(0, min(1, w1 + w2 * 0.85))
                let baseCol = RGBColor.lerp(doneGreen, c1, t: 0.28).scaled(by: 0.34)
                let peakCol = RGBColor.lerp(doneGreen, .white, t: 0.48)
                frame[key.led] = RGBColor.lerp(baseCol, peakCol, t: ring)
            }

        case .waiting:
            let pulse = 0.25 + 0.75 * (0.5 - 0.5 * cos(t * 3.6))
            let amber = RGBColor(hex: 0xFFB218)
            for key in F75Layout.allKeys {
                let isEdge = key.row == 0 || key.row == 5 || key.col == 0 || key.col == 15
                if isEdge {
                    frame[key.led] = amber.scaled(by: pulse)
                } else {
                    let center = RGBColor.lerp(c1, amber, t: 0.6).scaled(by: pulse * 0.45)
                    frame[key.led] = standalone ? center : RGBColor.lerp(frame[key.led], center, t: 0.65)
                }
            }

        case .error:
            let flash = pow(0.5 + 0.5 * sin(t * 10.5), 2)
            let red = RGBColor(hex: 0xFF2434)
            for key in F75Layout.allKeys {
                frame[key.led] = red.scaled(by: 0.22 + 0.78 * flash)
            }
        }

        return frame
    }

    // MARK: - 3. Screen Ambient Renderer

    private func renderScreenFrame() -> [RGBColor] {
        let snap = latestScreenSnapshot
        let alpha = max(0.06, 1.0 - config.screenSmoothing * 0.88)

        var targetFrame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        for key in F75Layout.allKeys {
            let raw: RGBColor
            switch config.screenStyle {
            case .spatialMap:
                let r = min(5, max(0, key.row))
                let c = min(15, max(0, Int((key.normX * 15.0).rounded())))
                raw = snap.grid[r][c]
            case .bottomEdge:
                let c = min(15, max(0, Int((key.normX * 15.0).rounded())))
                raw = snap.bottomStrip[c]
            case .dominantColor:
                raw = snap.dominant
            case .centerFocus:
                raw = snap.center
            }

            targetFrame[key.led] = raw.enhanced(
                saturationBoost: config.screenSaturation,
                warmth: config.screenWarmth,
                tintColor: config.screenTintColor,
                tintAmount: config.screenTintAmount,
                minBrightness: config.screenMinBrightness
            )
        }

        for i in 0..<F75Layout.ledSlots {
            smoothedFrame[i] = RGBColor.lerp(smoothedFrame[i], targetFrame[i], t: alpha)
        }
        return smoothedFrame
    }

    // MARK: - 4. Dynamic Effects Renderer

    private func renderDynamicFrame(time t: Double) -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        let speed = 0.25 + config.dynamicSpeed * 1.8
        let c1 = config.dynamicPrimaryColor
        let c2 = config.dynamicSecondaryColor
        let c3 = config.dynamicAccentColor

        switch config.dynamicEffect {
        case .staticColor:
            for key in F75Layout.allKeys { frame[key.led] = c1 }
        case .gradient:
            let rad = config.dynamicGradientAngle * .pi / 180.0
            let dx = cos(rad), dy = sin(rad)
            let phase = config.dynamicGradientAnimated ? t * speed * 0.35 : 0.0
            for key in F75Layout.allKeys {
                let proj = (key.normX - 0.5) * dx + (key.normY - 0.5) * dy + 0.5
                let u = ((proj + phase).truncatingRemainder(dividingBy: 1.0) + 1.0).truncatingRemainder(dividingBy: 1.0)
                let wave = 0.5 - 0.5 * cos(u * .pi * 2.0)
                frame[key.led] = RGBColor.lerp(c1, c2, t: wave)
            }
        case .breathing:
            let cycle = t * speed * 1.15
            let breath = 0.12 + 0.88 * (0.5 - 0.5 * cos(cycle))
            let colorMix = 0.5 - 0.5 * cos(cycle * 0.5)
            let color = RGBColor.lerp(c1, c2, t: colorMix).scaled(by: breath)
            for key in F75Layout.allKeys { frame[key.led] = color }
        case .aurora:
            for key in F75Layout.allKeys {
                let w1 = 0.5 + 0.5 * sin(key.normX * 4.2 - t * speed * 0.9 + sin(key.normY * 2.6 + t * 0.4))
                let w2 = 0.5 + 0.5 * cos(key.normX * 2.8 + key.normY * 3.1 + t * speed * 0.65)
                let base = RGBColor.lerp(c1, c2, t: w1)
                frame[key.led] = RGBColor.lerp(base, c3, t: w2 * 0.55)
            }
        case .rainbowWave:
            for key in F75Layout.allKeys {
                let hue = (key.normX * 0.85 + key.normY * 0.15 - t * speed * 0.25)
                frame[key.led] = RGBColor(hue: hue, saturation: 0.95, brightness: 1.0)
            }
        case .fireEmber:
            for key in F75Layout.allKeys {
                let n = 0.5 + 0.5 * sin(key.normX * 9.0 + t * speed * 2.4 + key.normY * 4.5) * cos(key.normX * 5.3 - t * speed * 1.7)
                let heat = max(0, min(1, (key.normY * 0.7 + 0.3) * (0.55 + 0.45 * n)))
                let col: RGBColor = if heat < 0.5 {
                    RGBColor.lerp(RGBColor(hex: 0x3D0800), RGBColor(hex: 0xFF3D00), t: heat * 2.0)
                } else {
                    RGBColor.lerp(RGBColor(hex: 0xFF3D00), RGBColor(hex: 0xFFD54F), t: (heat - 0.5) * 2.0)
                }
                frame[key.led] = col
            }
        }
        return frame
    }

    // MARK: - 5. Per-Key Custom Renderer

    private func renderPerKeyFrame() -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        for (led, color) in config.perKeyColors where (0..<F75Layout.ledSlots).contains(led) {
            frame[led] = color
        }
        return frame
    }

    func paintKey(led: Int) {
        if isEraserActive {
            config.perKeyColors.removeValue(forKey: led)
        } else {
            config.perKeyColors[led] = config.perKeyBrushColor
        }
    }

    func toggleKeyPaint(led: Int) {
        if isEraserActive {
            config.perKeyColors.removeValue(forKey: led)
        } else if config.perKeyColors[led] == config.perKeyBrushColor {
            config.perKeyColors.removeValue(forKey: led)
        } else {
            config.perKeyColors[led] = config.perKeyBrushColor
        }
    }

    func applyColorToSelection(_ color: RGBColor?) {
        let targets = selectedKeyLEDs.isEmpty ? Set(F75Layout.allKeys.map(\.led)) : selectedKeyLEDs
        for led in targets {
            if let color { config.perKeyColors[led] = color }
            else { config.perKeyColors.removeValue(forKey: led) }
        }
    }

    func applyPerKeyTemplate(_ template: String) {
        var map: [Int: RGBColor] = [:]
        switch template {
        case "gaming":
            let wasd: Set<String> = ["w", "a", "s", "d", "up", "down", "left", "right"]
            let mod: Set<String> = ["esc", "lshift", "lctrl", "space", "tab", "r", "f", "q", "e"]
            for k in F75Layout.allKeys {
                if wasd.contains(k.id) { map[k.led] = RGBColor(hex: 0xFF2A6D) }
                else if mod.contains(k.id) { map[k.led] = RGBColor(hex: 0x05D9E8) }
                else { map[k.led] = RGBColor(hex: 0x1A2238) }
            }
        case "coding":
            let mods: Set<String> = ["lwin", "lalt", "lctrl", "lshift", "rshift", "tab", "caps", "enter", "backspace", "esc"]
            let arrows: Set<String> = ["up", "down", "left", "right", "rcol1", "rcol2", "rcol3", "rcol4"]
            for k in F75Layout.allKeys {
                if k.row == 0 { map[k.led] = RGBColor(hex: 0x7C4DFF) }
                else if mods.contains(k.id) { map[k.led] = RGBColor(hex: 0x00C8FF) }
                else if arrows.contains(k.id) { map[k.led] = RGBColor(hex: 0x00E676) }
                else { map[k.led] = RGBColor(hex: 0xDCEEFF) }
            }
        case "sunset":
            for k in F75Layout.allKeys {
                map[k.led] = RGBColor.lerp(RGBColor(hex: 0xFF5E3A), RGBColor(hex: 0x8E2DE2), t: k.normX)
            }
        default:
            break
        }
        config.perKeyColors = map
    }

    // MARK: - 6. Input Source Sync Renderer

    private func renderInputSourceFrame(time t: Double) -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        let activeColor = isChineseInput ? config.inputChineseColor : config.inputEnglishColor
        let pulse = 0.85 + 0.15 * sin(t * 2.2)
        let accentKeys: Set<String> = ["esc", "caps", "space", "lshift", "rshift", "lwin", "enter"]

        for key in F75Layout.allKeys {
            if config.inputAccentOnly {
                frame[key.led] = accentKeys.contains(key.id) ? activeColor.scaled(by: pulse) : config.inputBaseColor
            } else {
                frame[key.led] = activeColor.scaled(by: pulse)
            }
        }
        return frame
    }

    // MARK: - 7. Onboard Preview & Hardware Read/Write

    private func renderOnboardPreview(time t: Double) -> [RGBColor] {
        var frame = [RGBColor](repeating: .black, count: F75Layout.ledSlots)
        guard let state = onboardState else { return frame }
        let eff = state.activeEffect
        if eff == 0 { return frame }
        let setting = state.settings[eff] ?? OnboardEffectSetting(brightness: 6, speed: 3, color: 7)
        let br = Double(setting.brightness) / 9.0
        let baseColor: RGBColor = if setting.color < 7 {
            OnboardEffectInfo.onboardColors[setting.color].rgb
        } else {
            RGBColor(hue: t * 0.12, saturation: 0.9, brightness: 1.0)
        }
        for key in F75Layout.allKeys {
            let c: RGBColor = if eff == 3 || eff == 15 || eff == 16 || eff == 17 || setting.color == 7 {
                RGBColor(hue: key.normX * 0.8 - t * 0.25, saturation: 0.9, brightness: br)
            } else if eff == 2 {
                baseColor.scaled(by: br * (0.2 + 0.8 * (0.5 - 0.5 * cos(t * 2.0))))
            } else {
                baseColor.scaled(by: br)
            }
            frame[key.led] = c
        }
        return frame
    }

    func loadOnboardState() {
        guard isWired else { return }
        isReadingOnboard = true
        onboardMessage = nil
        hid.readOnboardState { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isReadingOnboard = false
                switch result {
                case .success(let state):
                    self.onboardState = state
                    self.onboardMessage = nil
                case .failure(let err):
                    self.onboardMessage = err.localizedDescription
                }
            }
        }
    }

    func updateOnboardEffect(effectID: Int) {
        guard let current = onboardState else { return }
        var changes: [(Int, UInt8)] = [(F75Protocol.configEffect, UInt8(effectID))]
        if current.perKeyFlag && effectID != 21 {
            changes.append((F75Protocol.configPerKeyFlag, 0))
        }
        commitOnboardChanges(changes)
    }

    func updateOnboardEffectParams(effectID: Int, brightness: Int, speed: Int, color: Int) {
        guard effectID > 0 else { return }
        let at = F75Protocol.configEffectTable + (effectID - 1) * 2
        guard at + 1 < F75Protocol.configLength - 2 else { return }
        let bVal = UInt8(max(0, min(9, brightness)))
        let scVal = UInt8(((max(0, min(4, speed)) & 0x0F) << 4) | (max(0, min(7, color)) & 0x0F))
        commitOnboardChanges([(at, bVal), (at + 1, scVal)])
    }

    func updateOnboardSleep(value: UInt8) {
        commitOnboardChanges([(F75Protocol.configSleep, value)])
    }

    private func commitOnboardChanges(_ changes: [(Int, UInt8)]) {
        guard isWired else {
            onboardMessage = "请连接 USB 数据线后再写入板载灯光"
            return
        }
        isSavingOnboard = true
        onboardMessage = "正在写入键盘主板…"
        hid.stopStreaming()
        hid.patchOnboardState(changes: changes) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSavingOnboard = false
                switch result {
                case .success(let state):
                    self.onboardState = state
                    self.onboardMessage = "已保存到键盘主板"
                case .failure(let err):
                    self.onboardMessage = err.localizedDescription
                }
            }
        }
    }
}

import AppKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var engine: LightingEngine

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 210, ideal: 226, max: 255)
        } detail: {
            detailStudio
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 940, minHeight: 680)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            deviceBadgeCard
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)

            List(LightingMode.allCases, selection: Binding(
                get: { engine.config.mode },
                set: { engine.config.mode = $0 }
            )) { mode in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(mode.title)
                                .font(.system(size: 13, weight: .medium))
                            if mode == .aiSync && engine.activeAIEvent != nil {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        if mode == .music && engine.config.mode == .music && !engine.isPaused {
                            Text(engine.config.musicColorSource == .qqMusicCover ? "QQ 音乐封面联动中" : "实时频谱中")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if mode == .screen && engine.config.mode == .screen && !engine.isPaused {
                            Text("画面采样中")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else if mode == .aiSync {
                            Text(engine.config.aiOverlayEnabled ? "全局叠加已开启" : "仅手动预览")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                } icon: {
                    Image(systemName: mode.symbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(engine.config.mode == mode ? Color.accentColor : .secondary)
                }
                .tag(mode)
                .padding(.vertical, 3)
            }
            .listStyle(.sidebar)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("全局亮度", systemImage: "sun.max.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int((engine.config.globalBrightness * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $engine.config.globalBrightness, in: 0.05...1.0)
                        .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Button {
                        engine.isPaused.toggle()
                    } label: {
                        Label(engine.isPaused ? "恢复联动" : "暂停联动", systemImage: engine.isPaused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                    .tint(engine.isPaused ? .orange : .accentColor)

                    Button {
                        engine.yieldFnShortcuts()
                    } label: {
                        if engine.fnYieldRemaining > 0 {
                            Text(String(format: "Fn %.1fs", engine.fnYieldRemaining))
                                .monospacedDigit()
                        } else {
                            Text("Fn")
                        }
                    }
                    .help("临时停止推帧 3.5 秒，便于使用 Fn+B 查看电量等键盘原生快捷键")
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }
            .padding(12)
        }
    }

    private var deviceBadgeCard: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill((engine.isConnected ? Color.green : Color.orange).opacity(0.18))
                    .frame(width: 28, height: 28)
                Circle()
                    .fill(engine.isConnected ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(engine.deviceInfo?.modelName ?? "未检测到 F75")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let info = engine.deviceInfo {
                    Text("\(info.transport.rawValue) · \(info.firmwareVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("请通过 USB 线或 2.4G 连接")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Detail Studio

    private var detailStudio: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerRow
                if engine.needsInputMonitoring {
                    inputMonitoringCard
                }
                heroPreviewCard
                if let err = engine.lastError {
                    errorBanner(err)
                }
                modeInspector
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(engine.config.mode.title)
                    .font(.title2.weight(.semibold))
                Text(engine.config.mode.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            if let aiEvent = engine.activeAIEvent {
                HStack(spacing: 6) {
                    Image(systemName: aiEvent.agent.symbol)
                    Text("\(aiEvent.agent.displayName) · \(aiEvent.state.title)")
                    if aiEvent.state == .progress {
                        Text("\(Int(aiEvent.progress.rounded()))%")
                            .monospacedDigit()
                    }
                    Button {
                        engine.clearAIEvent()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.16), in: Capsule())
                .foregroundStyle(Color.accentColor)
            } else if engine.isPaused {
                Label("已暂停 · 显示键盘原生灯光", systemImage: "pause.circle.fill")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.orange.opacity(0.16), in: Capsule())
                    .foregroundStyle(.orange)
            } else if engine.fnYieldRemaining > 0 {
                Label(String(format: "Fn 通道已释放 %.1fs", engine.fnYieldRemaining), systemImage: "keyboard")
                    .font(.caption.weight(.medium).monospacedDigit())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.blue.opacity(0.16), in: Capsule())
                    .foregroundStyle(.blue)
            } else if engine.config.mode != .onboard && engine.isConnected {
                Label("20 FPS 内存直推 · 零闪存损耗", systemImage: "bolt.horizontal.fill")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.14), in: Capsule())
                    .foregroundStyle(.green)
            }
        }
    }

    private var heroPreviewCard: some View {
        VStack(spacing: 12) {
            KeyboardCanvasView(engine: engine)

            HStack(spacing: 12) {
                switch engine.config.mode {
                case .music:
                    liveSpectrumBar
                    Spacer()
                    Text(engine.config.musicColorSource == .qqMusicCover ? engine.qqMusicStatus : engine.audioStatusMessage)
                        .font(.caption)
                        .foregroundStyle(engine.audioHasError ? .orange : .secondary)
                        .lineLimit(1)

                case .screen:
                    HStack(spacing: 6) {
                        Text("实时提取色")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(Array(engine.latestScreenSnapshot.swatches.enumerated()), id: \.offset) { _, swatch in
                            Circle()
                                .fill(swatch.swiftUIColor)
                                .frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 1))
                        }
                    }
                    Spacer()
                    Text(engine.screenStatusMessage)
                        .font(.caption)
                        .foregroundStyle(engine.screenHasError ? .orange : .secondary)

                case .aiSync:
                    HStack(spacing: 6) {
                        Circle()
                            .fill(engine.aiServerHasError ? Color.orange : Color.green)
                            .frame(width: 8, height: 8)
                        Text(engine.aiServerStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                case .inputSource:
                    HStack(spacing: 8) {
                        Circle()
                            .fill((engine.isChineseInput ? engine.config.inputChineseColor : engine.config.inputEnglishColor).swiftUIColor)
                            .frame(width: 10, height: 10)
                        Text("当前输入法：\(engine.currentInputSourceName)（\(engine.isChineseInput ? "中文" : "英文")）")
                            .font(.caption.weight(.medium))
                    }
                    Spacer()

                case .perKey:
                    Label("点击或拖动涂色 · 按住 ⇧/⌘ 多选按键", systemImage: "hand.draw")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !engine.selectedKeyLEDs.isEmpty {
                        Text("已选 \(engine.selectedKeyLEDs.count) 键")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }

                case .dynamic:
                    Text("实时预览 · 色彩曲线 γ = \(String(format: "%.1f", engine.config.ledGamma))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()

                case .onboard:
                    Text("板载效果保存在键盘主板 Flash，断开电脑后依然生效")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Menu {
                    Picker("右侧按键丝印", selection: $engine.config.rightColumnPreset) {
                        ForEach(RightColumnPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                } label: {
                    Label("布局", systemImage: "keyboard")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .padding(.horizontal, 8)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var liveSpectrumBar: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<AudioReactiveEngine.bandCount, id: \.self) { idx in
                let h = max(3, CGFloat(engine.smoothedBands[idx]) * 18)
                let barColor: Color = if engine.config.musicColorSource == .qqMusicCover, let track = engine.qqTrack {
                    RGBColor.lerp(track.primary, track.secondary, t: Double(idx) / 15.0).swiftUIColor
                } else if engine.config.musicColorSource == .custom {
                    RGBColor.lerp(engine.config.musicPrimaryColor, engine.config.musicSecondaryColor, t: Double(idx) / 15.0).swiftUIColor
                } else {
                    RGBColor(hue: Double(idx) / 16.0, saturation: 0.85, brightness: 0.95).swiftUIColor
                }
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(barColor)
                    .frame(width: 4, height: h)
            }
        }
        .frame(height: 18, alignment: .bottom)
    }

    private var inputMonitoringCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text("需要开启「输入监控」权限才能向 F75 发送灯光")
                    .font(.subheadline.weight(.semibold))
                Text("狼蛛 F75 的 RGB 灯控通道与按键共用 USB 接口 1，macOS 默认会拦截未授权应用写入该通道（本应用不会记录任何按键）。点击右侧按钮在「隐私与安全性 → 输入监控」中勾选 AULA F75 Glow，然后重启本应用即可立即亮灯。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 6) {
                Button("开启输入监控权限") {
                    engine.requestAndOpenInputMonitoring()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)

                Button("已开启 · 重连键盘") {
                    engine.reconnectKeyboard()
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
            Spacer()
            Button("关闭") { engine.lastError = nil }
                .controlSize(.small)
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Mode Inspectors

    @ViewBuilder
    private var modeInspector: some View {
        switch engine.config.mode {
        case .music:
            musicInspector
        case .screen:
            screenInspector
        case .aiSync:
            aiSyncInspector
        case .dynamic:
            dynamicInspector
        case .perKey:
            perKeyInspector
        case .inputSource:
            inputSourceInspector
        case .onboard:
            onboardInspector
        }
    }

    // 1. Music Visualizer + QQ Music Cover Palette Inspector
    private var musicInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            if engine.audioHasError || engine.audioSilentSeconds > 5.0 {
                permissionCard(
                    title: engine.audioHasError ? "需要系统音频捕获权限" : "播放音乐后如果没有跳动？",
                    detail: "本应用直接监听 Mac 系统声音输出（不使用麦克风）。如未生效，请前往「系统设置 → 隐私与安全性 → 录屏与系统录音 → 仅系统录音」允许 AULA F75 Glow，然后重启。",
                    audioOnly: true
                )
            }

            // QQ Music Album Cover Sync Banner
            StudioSection(title: "律动色调来源与 QQ 音乐专辑封面") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("配色来源", selection: $engine.config.musicColorSource) {
                        ForEach(MusicColorSource.allCases) { src in
                            Text(src.title).tag(src)
                        }
                    }
                    .pickerStyle(.segmented)

                    if engine.config.musicColorSource == .qqMusicCover {
                        HStack(spacing: 14) {
                            Group {
                                if let nsImg = engine.qqArtworkImage {
                                    Image(nsImage: nsImg)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } else {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(Color.primary.opacity(0.08))
                                        Image(systemName: "music.note")
                                            .font(.title2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(width: 58, height: 58)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)

                            VStack(alignment: .leading, spacing: 4) {
                                if let track = engine.qqTrack {
                                    Text(track.title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .lineLimit(1)
                                    if !track.artist.isEmpty {
                                        Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    HStack(spacing: 10) {
                                        colorPill(label: "主色", rgb: track.primary)
                                        colorPill(label: "副色", rgb: track.secondary)
                                        colorPill(label: "高光", rgb: track.accent)
                                    }
                                    .padding(.top, 2)
                                } else {
                                    Text(engine.qqMusicStatus)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                    Text("切歌时自动从 QQ 音乐本地缓存提取封面主色调并平滑过渡（后台最小化也生效）")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            Button("刷新封面") {
                                engine.refreshQQMusicCover()
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }

            StudioSection(title: "全盘律动样式") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                    ForEach(MusicStyle.allCases) { style in
                        StyleTile(
                            title: style.title,
                            subtitle: style.hint,
                            selected: engine.config.musicStyle == style
                        ) {
                            engine.config.musicStyle = style
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                StudioSection(title: "全盘响应调校") {
                    VStack(spacing: 12) {
                        LabeledSlider(title: "律动灵敏度", value: $engine.config.musicSensitivity, range: 0.5...2.4, format: "%.2fx")
                        LabeledSlider(title: "平滑衰减", value: $engine.config.musicSmoothing, range: 0.1...0.9, format: "%.0f%%", multiplier: 100)
                        LabeledSlider(title: "全盘底光铺满度", value: $engine.config.musicIdleGlow, range: 0.05...0.65, format: "%.0f%%", multiplier: 100)
                    }
                }

                StudioSection(title: "自定义双色（当来源选「自定义双色」时）") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 16) {
                            RGBColorPickerField(title: "主色 / 低音", rgb: $engine.config.musicPrimaryColor)
                            RGBColorPickerField(title: "峰值 / 高音", rgb: $engine.config.musicSecondaryColor)
                        }
                        PaletteStrip { preset in
                            engine.config.musicColorSource = .custom
                            engine.config.musicPrimaryColor = preset.primary
                            engine.config.musicSecondaryColor = preset.secondary
                        }
                    }
                }
            }
        }
    }

    // 2. Screen Ambient Inspector
    private var screenInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            if engine.screenHasError {
                permissionCard(
                    title: "需要「屏幕录制」权限以实时采样画面",
                    detail: "屏幕氛围联动只读取极低分辨率（32×18 像素）色彩，不保存任何画面。请在「系统设置 → 隐私与安全性 → 录屏与系统录音」中开启 AULA F75 Glow，然后重新打开应用。",
                    audioOnly: false
                )
            }

            StudioSection(title: "采样模式") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 10)], spacing: 10) {
                    ForEach(ScreenSyncStyle.allCases) { style in
                        StyleTile(
                            title: style.title,
                            subtitle: style.hint,
                            selected: engine.config.screenStyle == style
                        ) {
                            engine.config.screenStyle = style
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                StudioSection(title: "色彩调校与过渡") {
                    VStack(spacing: 12) {
                        if !engine.displays.isEmpty {
                            HStack {
                                Text("同步显示器")
                                    .font(.subheadline)
                                Spacer()
                                Picker("同步显示器", selection: $engine.config.screenDisplayID) {
                                    ForEach(engine.displays) { d in
                                        Text("\(d.name) (\(d.width)×\(d.height))").tag(d.id)
                                    }
                                }
                                .labelsHidden()
                                .frame(maxWidth: 220)
                            }
                        }

                        LabeledSlider(title: "色彩饱和度增强", value: $engine.config.screenSaturation, range: 0.6...2.4, format: "%.2fx")
                        LabeledSlider(title: "画面平滑过渡", value: $engine.config.screenSmoothing, range: 0.05...0.95, format: "%.0f%%", multiplier: 100)
                        LabeledSlider(title: "暗场景最低底光", value: $engine.config.screenMinBrightness, range: 0.0...0.35, format: "%.0f%%", multiplier: 100)
                    }
                }

                StudioSection(title: "氛围色温与混合滤色") {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("色温偏移")
                                    .font(.subheadline)
                                Spacer()
                                Text(warmthLabel(engine.config.screenWarmth))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: $engine.config.screenWarmth, in: -1.0...1.0)
                        }

                        HStack(spacing: 12) {
                            RGBColorPickerField(title: "氛围叠色", rgb: $engine.config.screenTintColor)
                            Spacer()
                            Button("重置色彩") {
                                engine.config.screenSaturation = 1.45
                                engine.config.screenWarmth = 0
                                engine.config.screenTintAmount = 0
                                engine.config.screenMinBrightness = 0.08
                            }
                            .controlSize(.small)
                        }

                        LabeledSlider(title: "叠色混合强度", value: $engine.config.screenTintAmount, range: 0.0...0.75, format: "%.0f%%", multiplier: 100)

                        PaletteStrip { preset in
                            engine.config.screenTintColor = preset.primary
                            if engine.config.screenTintAmount < 0.15 {
                                engine.config.screenTintAmount = 0.25
                            }
                        }
                    }
                }
            }
        }
    }

    // 3. AI Agent Sync Inspector
    private var aiSyncInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                StudioSection(title: "全局叠加策略与品牌色") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("开启全局 AI 提醒叠加（可在音乐/屏幕等任意模式下自动触发）", isOn: $engine.config.aiOverlayEnabled)
                            .toggleStyle(.switch)

                        Toggle("执行中 / 进度条仅占顶行（F 区与数字行），不遮挡下方灯效", isOn: $engine.config.aiWorkingTopRowOnly)
                            .toggleStyle(.switch)

                        LabeledSlider(title: "完成涟漪持续时间", value: $engine.config.aiDoneDuration, range: 2.0...8.0, format: "%.1f 秒")

                        Divider()

                        HStack(spacing: 18) {
                            RGBColorPickerField(title: "Gemini", rgb: $engine.config.aiGeminiColor)
                            RGBColorPickerField(title: "Claude", rgb: $engine.config.aiClaudeColor)
                            RGBColorPickerField(title: "Codex", rgb: $engine.config.aiCodexColor)
                        }
                    }
                }

                StudioSection(title: "真机效果实时测试") {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("选择 AI 助手", selection: $engine.simAgent) {
                            ForEach(AIAgentKind.allCases) { agent in
                                Text(agent.displayName).tag(agent)
                            }
                        }
                        .pickerStyle(.segmented)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 8)], spacing: 8) {
                            Button("思考 / 执行中") { engine.triggerSimulatedAI(agent: engine.simAgent, state: .working) }
                            Button("任务进度条") { engine.triggerSimulatedAI(agent: engine.simAgent, state: .progress, progress: engine.simProgress) }
                            Button("任务完成") { engine.triggerSimulatedAI(agent: engine.simAgent, state: .done) }
                            Button("等待审批") { engine.triggerSimulatedAI(agent: engine.simAgent, state: .waiting) }
                            Button("执行报错") { engine.triggerSimulatedAI(agent: engine.simAgent, state: .error) }
                            Button("清除提醒") { engine.clearAIEvent() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("测试进度条（数字行 1–= 实时显示）")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(Int(engine.simProgress.rounded()))%")
                                    .font(.caption.monospacedDigit())
                            }
                            Slider(value: Binding(
                                get: { engine.simProgress },
                                set: { val in
                                    engine.simProgress = val
                                    if engine.activeAIEvent?.state == .progress {
                                        engine.triggerSimulatedAI(agent: engine.simAgent, state: .progress, progress: val)
                                    }
                                }
                            ), in: 0...100)
                        }
                    }
                }
            }

            StudioSection(title: "一键接入本机 AI 工具（Antigravity / Claude Code / Codex / Gemini CLI）") {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 152), spacing: 8)], alignment: .leading, spacing: 8) {
                        hookButton(title: "配置 Antigravity", installed: engine.hookStatus.antigravity) {
                            engine.installAntigravityHooks()
                        }
                        hookButton(title: "配置 Claude Code", installed: engine.hookStatus.claude) {
                            engine.installClaudeHooks()
                        }
                        hookButton(title: "配置 Codex CLI", installed: engine.hookStatus.codex) {
                            engine.installCodexNotify()
                        }
                        hookButton(title: "配置 Gemini CLI", installed: engine.hookStatus.gemini) {
                            engine.installGeminiHooks()
                        }
                        hookButton(title: "安装 aula-f75-glow 命令", installed: engine.hookStatus.cli) {
                            engine.installCLIOnly()
                        }
                    }

                    if let msg = engine.aiHookMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("任意脚本 / Agent / 终端可直接触发（支持 HTTP 或本地 CLI）：")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("~/.local/bin/aula-f75-glow done gemini   ·   ~/.local/bin/aula-f75-glow progress claude 70   ·   curl \"http://127.0.0.1:17575/ai?agent=codex&state=done\"")
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    if !engine.aiEventLog.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            Text("最近触发记录")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            ForEach(engine.aiEventLog.prefix(5)) { item in
                                HStack(spacing: 8) {
                                    Text(item.timestamp.formatted(date: .omitted, time: .standard))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Text(item.agent.displayName)
                                        .font(.caption.weight(.semibold))
                                    Text(item.state.title)
                                        .font(.caption)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.07), in: Capsule())
                                    if let p = item.progress {
                                        Text("\(Int(p.rounded()))%")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // 4. Dynamic Effects Inspector
    private var dynamicInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            StudioSection(title: "实时动态灯效") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
                    ForEach(DynamicEffectType.allCases) { eff in
                        StyleTile(title: eff.title, subtitle: nil, selected: engine.config.dynamicEffect == eff) {
                            engine.config.dynamicEffect = eff
                        }
                    }
                }
            }

            HStack(alignment: .top, spacing: 14) {
                StudioSection(title: "色彩搭配") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 14) {
                            RGBColorPickerField(title: "主色", rgb: $engine.config.dynamicPrimaryColor)
                            if engine.config.dynamicEffect != .staticColor && engine.config.dynamicEffect != .rainbowWave && engine.config.dynamicEffect != .fireEmber {
                                RGBColorPickerField(title: "副色", rgb: $engine.config.dynamicSecondaryColor)
                            }
                            if engine.config.dynamicEffect == .aurora {
                                RGBColorPickerField(title: "点缀色", rgb: $engine.config.dynamicAccentColor)
                            }
                        }
                        PaletteStrip { preset in
                            engine.config.dynamicPrimaryColor = preset.primary
                            engine.config.dynamicSecondaryColor = preset.secondary
                            engine.config.dynamicAccentColor = preset.accent
                        }
                    }
                }

                StudioSection(title: "速度与光感曲线") {
                    VStack(spacing: 12) {
                        if engine.config.dynamicEffect != .staticColor {
                            LabeledSlider(title: "流动速度", value: $engine.config.dynamicSpeed, range: 0.05...1.0, format: "%.0f%%", multiplier: 100)
                        }
                        if engine.config.dynamicEffect == .gradient {
                            LabeledSlider(title: "渐变角度", value: $engine.config.dynamicGradientAngle, range: 0...360, format: "%.0f°")
                            Toggle("渐变缓慢流动", isOn: $engine.config.dynamicGradientAnimated)
                                .toggleStyle(.switch)
                        }
                        LabeledSlider(title: "LED 色彩伽马", value: $engine.config.ledGamma, range: 1.0...2.4, format: "%.1f")
                    }
                }
            }
        }
    }

    // 5. Per-Key Custom Inspector
    private var perKeyInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                StudioSection(title: "画笔与选区操作") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            RGBColorPickerField(title: "画笔颜色", rgb: $engine.config.perKeyBrushColor)
                            Toggle(isOn: $engine.isEraserActive) {
                                Label("橡皮擦", systemImage: "eraser.fill")
                            }
                            .toggleStyle(.button)
                            .controlSize(.small)
                        }

                        HStack(spacing: 8) {
                            Button("填充\(engine.selectedKeyLEDs.isEmpty ? "全盘" : "所选")") {
                                engine.applyColorToSelection(engine.config.perKeyBrushColor)
                            }
                            Button("熄灭\(engine.selectedKeyLEDs.isEmpty ? "全盘" : "所选")") {
                                engine.applyColorToSelection(nil)
                            }
                            if !engine.selectedKeyLEDs.isEmpty {
                                Button("取消选择") {
                                    engine.selectedKeyLEDs.removeAll()
                                }
                            }
                        }
                        .controlSize(.small)

                        PaletteStrip { preset in
                            engine.isEraserActive = false
                            engine.config.perKeyBrushColor = preset.primary
                        }
                    }
                }

                StudioSection(title: "一键分区预设") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Button("电竞 WASD") { engine.applyPerKeyTemplate("gaming") }
                            Button("编程分区") { engine.applyPerKeyTemplate("coding") }
                            Button("落日渐变") { engine.applyPerKeyTemplate("sunset") }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Text("提示：在上方键盘图上直接点击或拖动即可涂色；按住 Shift 或 Command 点击可以框选多颗按键批量改色。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // 6. Input Source Sync Inspector
    private var inputSourceInspector: some View {
        StudioSection(title: "输入法自动变色配置") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 24) {
                    RGBColorPickerField(title: "英文输入法颜色", rgb: $engine.config.inputEnglishColor)
                    RGBColorPickerField(title: "中文输入法颜色", rgb: $engine.config.inputChineseColor)
                    if engine.config.inputAccentOnly {
                        RGBColorPickerField(title: "其余按键底色", rgb: $engine.config.inputBaseColor)
                    }
                }

                Toggle("仅高亮功能键区（Esc / Caps / Shift / 空格 / Enter）", isOn: $engine.config.inputAccentOnly)
                    .toggleStyle(.switch)

                Text("当你在 macOS 中切换中英文输入法时，键盘背光会立刻切换为对应颜色，不再打错中英文。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // 7. Onboard Hardware Lighting Inspector
    private var onboardInspector: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !engine.isWired {
                StudioSection(title: "需要 USB 有线连接") {
                    Text("读写键盘主板 Flash 内置灯效仅在 USB 有线连接下开放（避免无线丢包损坏配置）。当前请插上 USB 线后再编辑。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if let state = engine.onboardState {
                let currentID = state.activeEffect
                let currentMeta = OnboardEffectInfo.all.first(where: { $0.id == currentID })
                let currentSetting = state.settings[currentID] ?? OnboardEffectSetting(brightness: 5, speed: 3, color: 7)

                StudioSection(title: "主板保存的灯效（写入键盘内存）") {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            if engine.isSavingOnboard {
                                ProgressView().controlSize(.small)
                            }
                            if let msg = engine.onboardMessage {
                                Text(msg)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("重新读取主板") {
                                engine.loadOnboardState()
                            }
                            .controlSize(.small)
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                            ForEach(OnboardEffectInfo.all) { eff in
                                StyleTile(title: eff.name, subtitle: nil, selected: currentID == eff.id) {
                                    engine.updateOnboardEffect(effectID: eff.id)
                                }
                            }
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    if let meta = currentMeta, currentID > 0 && currentID != 21 {
                        StudioSection(title: "当前板载效果参数") {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("板载亮度 (\(currentSetting.brightness)/9)")
                                        .font(.subheadline.monospacedDigit())
                                    Spacer()
                                    Stepper("", value: Binding(
                                        get: { currentSetting.brightness },
                                        set: { engine.updateOnboardEffectParams(effectID: currentID, brightness: $0, speed: currentSetting.speed, color: currentSetting.color) }
                                    ), in: 0...9)
                                    .labelsHidden()
                                }

                                if meta.hasSpeed {
                                    HStack {
                                        Text("板载速度 (\(currentSetting.speed)/4)")
                                            .font(.subheadline.monospacedDigit())
                                        Spacer()
                                        Stepper("", value: Binding(
                                            get: { currentSetting.speed },
                                            set: { engine.updateOnboardEffectParams(effectID: currentID, brightness: currentSetting.brightness, speed: $0, color: currentSetting.color) }
                                        ), in: 0...4)
                                        .labelsHidden()
                                    }
                                }

                                if meta.hasColor {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text("板载配色")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        HStack(spacing: 8) {
                                            ForEach(OnboardEffectInfo.onboardColors, id: \.index) { item in
                                                Button {
                                                    engine.updateOnboardEffectParams(
                                                        effectID: currentID,
                                                        brightness: currentSetting.brightness,
                                                        speed: currentSetting.speed,
                                                        color: item.index
                                                    )
                                                } label: {
                                                    VStack(spacing: 3) {
                                                        Circle()
                                                            .fill(item.index == 7
                                                                ? AnyShapeStyle(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                                                                : AnyShapeStyle(item.rgb.swiftUIColor))
                                                            .frame(width: 20, height: 20)
                                                            .overlay(
                                                                Circle().strokeBorder(currentSetting.color == item.index ? Color.primary : Color.primary.opacity(0.2), lineWidth: currentSetting.color == item.index ? 2.2 : 1)
                                                            )
                                                        Text(item.name)
                                                            .font(.caption2)
                                                    }
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    StudioSection(title: "背光休眠时间") {
                        Picker("休眠时间", selection: Binding(
                            get: { state.sleepValue },
                            set: { engine.updateOnboardSleep(value: $0) }
                        )) {
                            ForEach(OnboardEffectInfo.sleepOptions, id: \.value) { opt in
                                Text(opt.label).tag(opt.value)
                            }
                        }
                        .pickerStyle(.radioGroup)
                    }
                }
            } else {
                StudioSection(title: "正在读取键盘主板配置") {
                    HStack(spacing: 10) {
                        if engine.isReadingOnboard {
                            ProgressView().controlSize(.small)
                        }
                        Text(engine.onboardMessage ?? "点击下方按钮读取当前板载灯光")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("读取") { engine.loadOnboardState() }
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func colorPill(label: String, rgb: RGBColor) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(rgb.swiftUIColor)
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.8))
            Text("\(label) \(rgb.hexString)")
                .font(.caption2.monospaced())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.primary.opacity(0.05), in: Capsule())
    }

    private func hookButton(title: String, installed: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: installed ? "checkmark.circle.fill" : "plus.circle")
                    .foregroundStyle(installed ? .green : .accentColor)
                Text(title)
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func permissionCard(title: String, detail: String, audioOnly: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: audioOnly ? "waveform.badge.exclamationmark" : "rectangle.dashed.badge.record")
                .font(.title3)
                .foregroundStyle(.orange)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 6) {
                Button("打开系统设置") {
                    engine.openSystemPrivacy(audioOnly: audioOnly)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)

                Button("重试连接") {
                    engine.retryPermissions()
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.orange.opacity(0.30), lineWidth: 1)
        )
    }

    private func warmthLabel(_ v: Double) -> String {
        if abs(v) < 0.05 { return "自然中性" }
        return v > 0 ? String(format: "偏暖 +%.0f%%", v * 100) : String(format: "偏冷 %.0f%%", v * 100)
    }
}

// MARK: - Reusable Native Components

private struct StudioSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

private struct StyleTile: View {
    let title: String
    let subtitle: String?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title)
                        .font(.system(size: 13, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.accentColor : .primary)
                    Spacer(minLength: 4)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String
    var multiplier: Double = 1.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value * multiplier))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
        }
    }
}

private struct RGBColorPickerField: View {
    let title: String
    @Binding var rgb: RGBColor

    var body: some View {
        HStack(spacing: 8) {
            ColorPicker(
                title,
                selection: Binding(
                    get: { rgb.swiftUIColor },
                    set: { rgb = RGBColor.fromSwiftUIColor($0) }
                ),
                supportsOpacity: false
            )
            .labelsHidden()

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption.weight(.medium))
                Text(rgb.hexString)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct PaletteStrip: View {
    let onSelect: (ColorPalettePreset) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("快捷主题色")
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                ForEach(ColorPalettePreset.presets) { preset in
                    Button {
                        onSelect(preset)
                    } label: {
                        HStack(spacing: 5) {
                            LinearGradient(
                                colors: [preset.primary.swiftUIColor, preset.secondary.swiftUIColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: 14, height: 14)
                            .clipShape(Circle())
                            Text(preset.name)
                                .font(.caption2)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

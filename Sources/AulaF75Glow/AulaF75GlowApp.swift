import AppKit
import SwiftUI

final class AppLifecycleDelegate: NSObject, NSApplicationDelegate {
    var onTerminate: (() -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the menu bar so live lighting / music / screen sync continues
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        onTerminate?()
    }
}

@main
struct AulaF75GlowApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycleDelegate.self) private var delegate
    @StateObject private var engine = LightingEngine()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("AULA F75 Glow", id: "main") {
            ContentView(engine: engine)
                .onAppear {
                    delegate.onTerminate = { [weak engine] in
                        Task { @MainActor in
                            engine?.shutdown()
                        }
                    }
                }
        }
        .defaultSize(width: 980, height: 690)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            menuBarContent
        } label: {
            Image(systemName: engine.isPaused ? "keyboard" : "sparkles")
        }
    }

    @ViewBuilder
    private var menuBarContent: some View {
        if let info = engine.deviceInfo {
            Text("\(info.modelName) · \(info.transport.rawValue)")
        } else {
            Text("AULA F75 · 未连接")
        }

        Divider()

        ForEach(LightingMode.allCases) { mode in
            Button {
                engine.isPaused = false
                engine.config.mode = mode
            } label: {
                if engine.config.mode == mode && !engine.isPaused {
                    Text("✓ \(mode.title)")
                } else {
                    Text(mode.title)
                }
            }
        }

        if let ai = engine.activeAIEvent {
            Divider()
            Button("清除 AI 提醒（\(ai.agent.displayName) · \(ai.state.title)）") {
                engine.clearAIEvent()
            }
        }

        Divider()

        Menu("亮度 (\(Int((engine.config.globalBrightness * 100).rounded()))%)") {
            ForEach([0.25, 0.50, 0.75, 1.0], id: \.self) { level in
                Button("\(Int(level * 100))%") {
                    engine.config.globalBrightness = level
                }
            }
        }

        Button(engine.isPaused ? "恢复实时联动" : "暂停（切回板载灯光）") {
            engine.isPaused.toggle()
        }

        Button("允许 Fn 快捷键 (3.5 秒)") {
            engine.yieldFnShortcuts()
        }

        Divider()

        Button("打开主控制面板") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }

        Button("退出 AULA F75 Glow") {
            engine.shutdown()
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }
}

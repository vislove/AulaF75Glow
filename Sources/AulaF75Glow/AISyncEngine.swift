import Foundation
import Network

enum AIAgentKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case gemini
    case claude
    case codex
    case custom

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .gemini: "Gemini"
        case .claude: "Claude"
        case .codex: "Codex"
        case .custom: "通用任务"
        }
    }

    var symbol: String {
        switch self {
        case .gemini: "sparkles"
        case .claude: "brain.head.profile"
        case .codex: "terminal.fill"
        case .custom: "bolt.circle.fill"
        }
    }

    var defaultPrimary: RGBColor {
        switch self {
        case .gemini: RGBColor(hex: 0x4285F4)
        case .claude: RGBColor(hex: 0xD97757)
        case .codex: RGBColor(hex: 0x10A37F)
        case .custom: RGBColor(hex: 0xA855F7)
        }
    }

    var defaultSecondary: RGBColor {
        switch self {
        case .gemini: RGBColor(hex: 0x24C1E0)
        case .claude: RGBColor(hex: 0xF5B041)
        case .codex: RGBColor(hex: 0x2DD4BF)
        case .custom: RGBColor(hex: 0xEC4899)
        }
    }

    var defaultAccent: RGBColor {
        switch self {
        case .gemini: RGBColor(hex: 0x9B72CB)
        case .claude: RGBColor(hex: 0xFF926B)
        case .codex: RGBColor(hex: 0x6EE7B7)
        case .custom: RGBColor(hex: 0x38BDF8)
        }
    }
}

enum AITaskState: String, CaseIterable, Identifiable, Codable, Sendable {
    case idle
    case working
    case progress
    case waiting
    case done
    case error

    var id: String { rawValue }

    var title: String {
        switch self {
        case .idle: "空闲"
        case .working: "思考 / 执行中"
        case .progress: "任务进度条"
        case .waiting: "等待审批 / 确认"
        case .done: "任务完成"
        case .error: "执行报错"
        }
    }
}

struct AIEventPayload: Codable, Sendable {
    var agent: String
    var state: String
    var progress: Double?
    var title: String?
    var duration: Double?
}

struct ActiveAIEvent: Identifiable, Equatable, Sendable {
    let id = UUID()
    let agent: AIAgentKind
    let state: AITaskState
    let progress: Double // 0...100
    let title: String
    let receivedAt: Date
    let expiresAt: Date?
}

struct AIEventLogItem: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let agent: AIAgentKind
    let state: AITaskState
    let progress: Double?
    let title: String
}

/// Hosts a localhost-only HTTP trigger server (127.0.0.1:17575), watches ~/.aula-f75-glow/ai_status.json,
/// and provides safe one-click hook installation for Claude Code, Codex CLI, Gemini CLI, and shell scripts.
final class AISyncEngine: @unchecked Sendable {
    static let port: UInt16 = 17575
    private let queue = DispatchQueue(label: "com.aulaf75.glow.aisync", qos: .utility)
    private var listener: NWListener?
    private var fileTimer: DispatchSourceTimer?
    private var lastStatusFileMod: Date?

    private let statusDir: URL
    private var statusFileURL: URL { statusDir.appendingPathComponent("ai_status.json") }

    var onEvent: (@Sendable (ActiveAIEvent) -> Void)?
    var onClear: (@Sendable () -> Void)?
    var onServerStatus: (@Sendable (String, Bool) -> Void)?

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        self.statusDir = home.appendingPathComponent(".aula-f75-glow", isDirectory: true)
        try? FileManager.default.createDirectory(at: statusDir, withIntermediateDirectories: true)
    }

    func start() {
        queue.async { [weak self] in
            self?.startHTTPServer()
            self?.startFileWatcher()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            self?.fileTimer?.cancel()
            self?.fileTimer = nil
        }
    }

    // MARK: - Localhost HTTP Listener (127.0.0.1:17575)

    private func startHTTPServer() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = NWEndpoint.hostPort(
                host: NWEndpoint.Host("127.0.0.1"),
                port: NWEndpoint.Port(rawValue: Self.port)!
            )
            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.onServerStatus?("本地监听已就绪 · http://127.0.0.1:\(Self.port)/ai", false)
                case .failed(let err):
                    self?.onServerStatus?("HTTP 端口 \(Self.port) 启动失败：\(err.localizedDescription)", true)
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            newListener.start(queue: queue)
            self.listener = newListener
        } catch {
            onServerStatus?("无法监听 127.0.0.1:\(Self.port)：\(error.localizedDescription)", true)
        }
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let responseBody: String
            let statusLine: String

            if let data, let raw = String(data: data, encoding: .utf8) {
                (statusLine, responseBody) = self.routeHTTPRequest(raw)
            } else {
                statusLine = "HTTP/1.1 400 Bad Request"
                responseBody = #"{"ok":false,"error":"empty request"}"#
            }

            let resp = "\(statusLine)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(responseBody.utf8.count)\r\nConnection: close\r\n\r\n\(responseBody)"
            conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in
                conn.cancel()
            })
        }
    }

    private func routeHTTPRequest(_ raw: String) -> (String, String) {
        let parts = raw.components(separatedBy: "\r\n\r\n")
        let head = parts.first ?? ""
        let body = parts.count > 1 ? parts.dropFirst().joined(separator: "\r\n\r\n") : ""
        let firstLine = head.components(separatedBy: "\r\n").first ?? ""
        let tokens = firstLine.split(separator: " ")
        guard tokens.count >= 2 else {
            return ("HTTP/1.1 400 Bad Request", #"{"ok":false}"#)
        }
        let target = String(tokens[1])

        if target.hasPrefix("/health") {
            return ("HTTP/1.1 200 OK", #"{"ok":true,"app":"AULA F75 Glow","port":17575}"#)
        }

        if target.hasPrefix("/ai/clear") {
            onClear?()
            return ("HTTP/1.1 200 OK", #"{"ok":true,"cleared":true}"#)
        }

        if target.hasPrefix("/ai") {
            // Try JSON body first, then query parameters
            if let bodyData = body.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
               !bodyData.isEmpty,
               let payload = try? JSONDecoder().decode(AIEventPayload.self, from: bodyData) {
                dispatchPayload(payload)
                return ("HTTP/1.1 200 OK", #"{"ok":true}"#)
            }
            if let comps = URLComponents(string: "http://127.0.0.1\(target)"),
               let items = comps.queryItems {
                let dict = Dictionary(uniqueKeysWithValues: items.compactMap { item -> (String, String)? in
                    guard let v = item.value else { return nil }
                    return (item.name, v)
                })
                let payload = AIEventPayload(
                    agent: dict["agent"] ?? "custom",
                    state: dict["state"] ?? "done",
                    progress: dict["progress"].flatMap(Double.init),
                    title: dict["title"],
                    duration: dict["duration"].flatMap(Double.init)
                )
                dispatchPayload(payload)
                return ("HTTP/1.1 200 OK", #"{"ok":true}"#)
            }
        }

        return ("HTTP/1.1 404 Not Found", #"{"ok":false,"error":"unknown route"}"#)
    }

    // MARK: - Status File Watcher (~/.aula-f75-glow/ai_status.json)

    private func startFileWatcher() {
        guard fileTimer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 0.5, repeating: 0.45, leeway: .milliseconds(100))
        t.setEventHandler { [weak self] in
            self?.checkStatusFile()
        }
        t.resume()
        fileTimer = t
    }

    private func checkStatusFile() {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: statusFileURL.path),
              let mtime = attrs[.modificationDate] as? Date else { return }
        if let prev = lastStatusFileMod, mtime <= prev { return }
        lastStatusFileMod = mtime
        guard let data = try? Data(contentsOf: statusFileURL),
              let payload = try? JSONDecoder().decode(AIEventPayload.self, from: data) else { return }
        dispatchPayload(payload)
    }

    private func dispatchPayload(_ payload: AIEventPayload) {
        let stateRaw = payload.state.lowercased()
        if stateRaw == "clear" || stateRaw == "idle" {
            onClear?()
            return
        }
        let agent = AIAgentKind(rawValue: payload.agent.lowercased()) ?? .custom
        let state = AITaskState(rawValue: stateRaw) ?? .done
        let progress = max(0, min(100, payload.progress ?? (state == .done ? 100 : 0)))
        let title = payload.title?.isEmpty == false ? payload.title! : "\(agent.displayName) · \(state.title)"
        let now = Date()

        let duration: Double? = if let explicit = payload.duration {
            explicit > 0 ? explicit : nil
        } else {
            switch state {
            case .done: 4.0
            case .error: 4.5
            case .working, .progress, .waiting: 180.0 // Auto-timeout safety after 3 min if finish hook missed
            case .idle: nil
            }
        }

        let event = ActiveAIEvent(
            agent: agent,
            state: state,
            progress: progress,
            title: title,
            receivedAt: now,
            expiresAt: duration.map { now.addingTimeInterval($0) }
        )
        onEvent?(event)
    }

    // MARK: - CLI & One-Click AI Hook Installers

    static var cliScriptURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/aula-f75-glow")
    }

    @discardableResult
    static func installCLIHelper() throws -> String {
        let binDir = cliScriptURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)

        let script = """
        #!/bin/zsh
        # AULA F75 Glow AI Sync Trigger CLI
        # Usage: aula-f75-glow <state> [agent] [progress] [title]
        # Example: aula-f75-glow done claude
        #          aula-f75-glow progress gemini 75 "Analyzing code"
        STATE="${1:-done}"
        AGENT="${2:-custom}"
        PROGRESS="${3:-}"
        TITLE="${4:-}"

        if [ "$STATE" = "clear" ] || [ "$STATE" = "idle" ]; then
          curl -fsS --max-time 0.6 "http://127.0.0.1:17575/ai/clear" >/dev/null 2>&1 || true
          exit 0
        fi

        PAYLOAD=$(/usr/bin/python3 -c '
        import json, sys
        d = {"state": sys.argv[1], "agent": sys.argv[2]}
        if sys.argv[3]:
            try: d["progress"] = float(sys.argv[3])
            except: pass
        if sys.argv[4]:
            d["title"] = sys.argv[4]
        print(json.dumps(d, ensure_ascii=False))
        ' "$STATE" "$AGENT" "$PROGRESS" "$TITLE")

        curl -fsS --max-time 0.6 -X POST -H "Content-Type: application/json" -d "$PAYLOAD" "http://127.0.0.1:17575/ai" >/dev/null 2>&1 || {
          mkdir -p "$HOME/.aula-f75-glow"
          printf '%s' "$PAYLOAD" > "$HOME/.aula-f75-glow/ai_status.json"
        }
        """
        try script.write(to: cliScriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cliScriptURL.path)
        return cliScriptURL.path
    }

    /// Safely installs non-destructive Claude Code hooks in ~/.claude/settings.json.
    static func installClaudeHooks() throws -> String {
        let cliPath = try installCLIHelper()
        let claudeDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let settingsURL = claudeDir.appendingPathComponent("settings.json")

        var root: [String: Any] = [:]
        if let existing = try? Data(contentsOf: settingsURL),
           let obj = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            root = obj
        }

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let mappings: [(event: String, cmd: String)] = [
            ("UserPromptSubmit", "\"\(cliPath)\" working claude"),
            ("Notification", "\"\(cliPath)\" waiting claude"),
            ("Stop", "\"\(cliPath)\" done claude"),
        ]

        for (eventName, cmd) in mappings {
            var entries = (hooks[eventName] as? [[String: Any]]) ?? []
            // Remove any previous aula-f75-glow entry to stay idempotent
            entries.removeAll { entry in
                guard let inner = entry["hooks"] as? [[String: Any]] else { return false }
                return inner.contains { ($0["command"] as? String)?.contains("aula-f75-glow") == true }
            }
            entries.append([
                "matcher": "",
                "hooks": [
                    ["type": "command", "command": cmd]
                ],
            ])
            hooks[eventName] = entries
        }

        root["hooks"] = hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: settingsURL, options: .atomic)
        return "已自动写入 Claude Code Hooks（~/.claude/settings.json）"
    }

    /// Safely installs Codex CLI notify hook in ~/.codex/config.toml (without clobbering existing settings).
    static func installCodexNotify() throws -> String {
        let cliPath = try installCLIHelper()
        let codexDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
        let configURL = codexDir.appendingPathComponent("config.toml")

        let notifyLine = #"notify = ["\#(cliPath)", "done", "codex"]"#
        var content = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""

        if content.contains("aula-f75-glow") {
            return "Codex CLI 已配置过 AULA F75 Glow 通知钩子"
        }

        if content.range(of: #"(?m)^\s*notify\s*="#, options: .regularExpression) != nil {
            return "检测到 ~/.codex/config.toml 已有自定义 notify，请手动加入：\(notifyLine)"
        }

        // Insert top-level notify before the first [section] so TOML stays valid
        if let firstSection = content.range(of: #"(?m)^\s*\["#, options: .regularExpression) {
            content.insert(contentsOf: "\(notifyLine)\n\n", at: firstSection.lowerBound)
        } else {
            if !content.isEmpty && !content.hasSuffix("\n") { content += "\n" }
            content += "\(notifyLine)\n"
        }

        try content.write(to: configURL, atomically: true, encoding: .utf8)
        return "已自动配置 Codex CLI 通知（~/.codex/config.toml）"
    }

    /// Safely installs Gemini CLI hooks in ~/.gemini/settings.json.
    static func installGeminiHooks() throws -> String {
        let cliPath = try installCLIHelper()
        let geminiDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini", isDirectory: true)
        try FileManager.default.createDirectory(at: geminiDir, withIntermediateDirectories: true)
        let settingsURL = geminiDir.appendingPathComponent("settings.json")

        var root: [String: Any] = [:]
        if let existing = try? Data(contentsOf: settingsURL),
           let obj = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            root = obj
        }

        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let mappings: [(event: String, cmd: String)] = [
            ("BeforeAgent", "\"\(cliPath)\" working gemini"),
            ("Notification", "\"\(cliPath)\" waiting gemini"),
            ("AfterAgent", "\"\(cliPath)\" done gemini"),
        ]

        for (eventName, cmd) in mappings {
            var entries = (hooks[eventName] as? [[String: Any]]) ?? []
            entries.removeAll { entry in
                guard let inner = entry["hooks"] as? [[String: Any]] else { return false }
                return inner.contains { ($0["command"] as? String)?.contains("aula-f75-glow") == true }
            }
            entries.append([
                "matcher": "*",
                "hooks": [
                    ["type": "command", "command": cmd, "name": "aula-f75-glow-\(eventName.lowercased())"]
                ],
            ])
            hooks[eventName] = entries
        }

        root["hooks"] = hooks
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: settingsURL, options: .atomic)
        return "已自动写入 Gemini CLI Hooks（~/.gemini/settings.json）"
    }

    static func hookStatusSummary() -> (cli: Bool, claude: Bool, codex: Bool, gemini: Bool) {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let cli = fm.isExecutableFile(atPath: cliScriptURL.path)
        let claude = ((try? String(contentsOf: home.appendingPathComponent(".claude/settings.json"), encoding: .utf8)) ?? "").contains("aula-f75-glow")
        let codex = ((try? String(contentsOf: home.appendingPathComponent(".codex/config.toml"), encoding: .utf8)) ?? "").contains("aula-f75-glow")
        let gemini = ((try? String(contentsOf: home.appendingPathComponent(".gemini/settings.json"), encoding: .utf8)) ?? "").contains("aula-f75-glow")
        return (cli, claude, codex, gemini)
    }
}

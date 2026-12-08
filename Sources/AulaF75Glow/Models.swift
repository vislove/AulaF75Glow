import Foundation
import SwiftUI

// MARK: - Color Model

struct RGBColor: Codable, Hashable, Sendable {
    var r: UInt8
    var g: UInt8
    var b: UInt8

    static let black = RGBColor(r: 0, g: 0, b: 0)
    static let white = RGBColor(r: 255, g: 255, b: 255)
    static let cyan = RGBColor(r: 0, g: 210, b: 255)
    static let magenta = RGBColor(r: 255, g: 45, b: 170)
    static let amber = RGBColor(r: 255, g: 165, b: 20)
    static let emerald = RGBColor(r: 24, g: 230, b: 140)
    static let violet = RGBColor(r: 138, g: 75, b: 255)
    static let coral = RGBColor(r: 255, g: 82, b: 82)
    static let sky = RGBColor(r: 56, g: 158, b: 255)
    static let warmWhite = RGBColor(r: 255, g: 214, b: 165)

    init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    init(rf: Double, gf: Double, bf: Double) {
        self.r = UInt8(clamping: Int((max(0, min(1, rf)) * 255.0).rounded()))
        self.g = UInt8(clamping: Int((max(0, min(1, gf)) * 255.0).rounded()))
        self.b = UInt8(clamping: Int((max(0, min(1, bf)) * 255.0).rounded()))
    }

    init(hex: UInt32) {
        self.r = UInt8((hex >> 16) & 0xFF)
        self.g = UInt8((hex >> 8) & 0xFF)
        self.b = UInt8(hex & 0xFF)
    }

    init(hue: Double, saturation: Double, brightness: Double) {
        let h = ((hue.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let s = max(0, min(1, saturation))
        let v = max(0, min(1, brightness))
        let i = Int(floor(h * 6.0))
        let f = h * 6.0 - Double(i)
        let p = v * (1.0 - s)
        let q = v * (1.0 - f * s)
        let t = v * (1.0 - (1.0 - f) * s)
        let (rr, gg, bb): (Double, Double, Double) = switch i % 6 {
        case 0: (v, t, p)
        case 1: (q, v, p)
        case 2: (p, v, t)
        case 3: (p, q, v)
        case 4: (t, p, v)
        default: (v, p, q)
        }
        self.init(rf: rr, gf: gg, bf: bb)
    }

    var swiftUIColor: Color {
        Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
    }

    var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    var hsv: (h: Double, s: Double, v: Double) {
        let rf = Double(r) / 255.0
        let gf = Double(g) / 255.0
        let bf = Double(b) / 255.0
        let maxC = max(rf, max(gf, bf))
        let minC = min(rf, min(gf, bf))
        let delta = maxC - minC
        var h = 0.0
        if delta > 1e-6 {
            if maxC == rf {
                h = ((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0)
            } else if maxC == gf {
                h = (bf - rf) / delta + 2.0
            } else {
                h = (rf - gf) / delta + 4.0
            }
            h /= 6.0
            if h < 0 { h += 1.0 }
        }
        let s = maxC > 1e-6 ? delta / maxC : 0.0
        return (h, s, maxC)
    }

    func scaled(by factor: Double) -> RGBColor {
        let f = max(0, min(1, factor))
        return RGBColor(
            rf: (Double(r) / 255.0) * f,
            gf: (Double(g) / 255.0) * f,
            bf: (Double(b) / 255.0) * f
        )
    }

    func gammaAdjusted(_ gamma: Double) -> RGBColor {
        guard gamma > 0.1 else { return self }
        return RGBColor(
            rf: pow(Double(r) / 255.0, gamma),
            gf: pow(Double(g) / 255.0, gamma),
            bf: pow(Double(b) / 255.0, gamma)
        )
    }

    static func lerp(_ a: RGBColor, _ b: RGBColor, t: Double) -> RGBColor {
        let f = max(0, min(1, t))
        return RGBColor(
            rf: (Double(a.r) + (Double(b.r) - Double(a.r)) * f) / 255.0,
            gf: (Double(a.g) + (Double(b.g) - Double(a.g)) * f) / 255.0,
            bf: (Double(a.b) + (Double(b.b) - Double(a.b)) * f) / 255.0
        )
    }

    /// Boost saturation, shift color temperature (-1 cool .. +1 warm), and optionally tint.
    func enhanced(
        saturationBoost: Double,
        warmth: Double,
        tintColor: RGBColor,
        tintAmount: Double,
        minBrightness: Double
    ) -> RGBColor {
        let (h, s, v) = hsv
        let boostedS = max(0, min(1, s * saturationBoost))
        let adjustedV = v < 0.02 ? minBrightness : max(minBrightness, v)
        var out = RGBColor(hue: h, saturation: boostedS, brightness: adjustedV)

        // Warmth adjustment
        if abs(warmth) > 0.005 {
            var rf = Double(out.r) / 255.0
            var gf = Double(out.g) / 255.0
            var bf = Double(out.b) / 255.0
            if warmth > 0 {
                rf = min(1.0, rf * (1.0 + warmth * 0.25))
                gf = min(1.0, gf * (1.0 + warmth * 0.06))
                bf = max(0.0, bf * (1.0 - warmth * 0.30))
            } else {
                let c = -warmth
                rf = max(0.0, rf * (1.0 - c * 0.28))
                gf = min(1.0, gf * (1.0 + c * 0.04))
                bf = min(1.0, bf * (1.0 + c * 0.28))
            }
            out = RGBColor(rf: rf, gf: gf, bf: bf)
        }

        if tintAmount > 0.005 {
            out = RGBColor.lerp(out, tintColor, t: tintAmount)
        }
        return out
    }

    static func fromSwiftUIColor(_ color: Color) -> RGBColor {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
        return RGBColor(
            rf: Double(nsColor.redComponent),
            gf: Double(nsColor.greenComponent),
            bf: Double(nsColor.blueComponent)
        )
    }
}

struct ColorPalettePreset: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let primary: RGBColor
    let secondary: RGBColor
    let accent: RGBColor

    static let presets: [ColorPalettePreset] = [
        ColorPalettePreset(id: "cyber", name: "赛博霓虹", primary: RGBColor(hex: 0x00E5FF), secondary: RGBColor(hex: 0xFF2A9D), accent: RGBColor(hex: 0x7B2CFF)),
        ColorPalettePreset(id: "aurora", name: "北极极光", primary: RGBColor(hex: 0x00F5A0), secondary: RGBColor(hex: 0x00B8FF), accent: RGBColor(hex: 0x9B51FF)),
        ColorPalettePreset(id: "sunset", name: "落日余晖", primary: RGBColor(hex: 0xFF5E3A), secondary: RGBColor(hex: 0xFF2D78), accent: RGBColor(hex: 0xFFB830)),
        ColorPalettePreset(id: "ocean", name: "深海微光", primary: RGBColor(hex: 0x005BFF), secondary: RGBColor(hex: 0x00E5D4), accent: RGBColor(hex: 0x61C0FF)),
        ColorPalettePreset(id: "sakura", name: "樱落粉紫", primary: RGBColor(hex: 0xFF7EB6), secondary: RGBColor(hex: 0xC678FF), accent: RGBColor(hex: 0xFFE3F1)),
        ColorPalettePreset(id: "amber", name: "暖调书桌", primary: RGBColor(hex: 0xFF9E3D), secondary: RGBColor(hex: 0xFF6B35), accent: RGBColor(hex: 0xFFE0A3)),
        ColorPalettePreset(id: "forest", name: "森系青翠", primary: RGBColor(hex: 0x16DB65), secondary: RGBColor(hex: 0x058C42), accent: RGBColor(hex: 0xA7F432)),
        ColorPalettePreset(id: "ice", name: "冰川冷白", primary: RGBColor(hex: 0xB8E8FF), secondary: RGBColor(hex: 0x4EA8FF), accent: RGBColor(hex: 0xFFFFFF)),
    ]
}

// MARK: - AULA F75 Key Layout

struct F75Key: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let col: Int
    let row: Int
    let led: Int
    let width: Double
    let gap: Double
    /// Normalized physical center position in [0, 1] x [0, 1] for spatial effects
    let normX: Double
    let normY: Double
}

enum RightColumnPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case delEndPgUpPgDn = "Del · End · PgUp · PgDn"
    case delPgUpPgDnEnd = "Del · PgUp · PgDn · End"
    case delHomePgUpPgDn = "Del · Home · PgUp · PgDn"
    case homePgUpPgDnEnd = "Home · PgUp · PgDn · End"

    var id: String { rawValue }

    var labels: [String] {
        switch self {
        case .delEndPgUpPgDn: ["Del", "End", "PgUp", "PgDn"]
        case .delPgUpPgDnEnd: ["Del", "PgUp", "PgDn", "End"]
        case .delHomePgUpPgDn: ["Del", "Home", "PgUp", "PgDn"]
        case .homePgUpPgDnEnd: ["Home", "PgUp", "PgDn", "End"]
        }
    }
}

enum F75Layout {
    static let ledSlots = 126
    static let totalWidthUnits: Double = 16.25

    private struct RawKey {
        let id: String
        let label: String
        let col: Int
        let row: Int
        let w: Double
        let gap: Double
    }

    private static let rawRows: [[RawKey]] = [
        [
            RawKey(id: "esc", label: "Esc", col: 0, row: 0, w: 1, gap: 0),
            RawKey(id: "f1", label: "F1", col: 2, row: 0, w: 1, gap: 0.5),
            RawKey(id: "f2", label: "F2", col: 3, row: 0, w: 1, gap: 0),
            RawKey(id: "f3", label: "F3", col: 4, row: 0, w: 1, gap: 0),
            RawKey(id: "f4", label: "F4", col: 5, row: 0, w: 1, gap: 0),
            RawKey(id: "f5", label: "F5", col: 6, row: 0, w: 1, gap: 0.35),
            RawKey(id: "f6", label: "F6", col: 7, row: 0, w: 1, gap: 0),
            RawKey(id: "f7", label: "F7", col: 8, row: 0, w: 1, gap: 0),
            RawKey(id: "f8", label: "F8", col: 9, row: 0, w: 1, gap: 0),
            RawKey(id: "f9", label: "F9", col: 10, row: 0, w: 1, gap: 0.35),
            RawKey(id: "f10", label: "F10", col: 11, row: 0, w: 1, gap: 0),
            RawKey(id: "f11", label: "F11", col: 12, row: 0, w: 1, gap: 0),
            RawKey(id: "f12", label: "F12", col: 13, row: 0, w: 1, gap: 0),
        ],
        [
            RawKey(id: "grave", label: "`", col: 0, row: 1, w: 1, gap: 0),
            RawKey(id: "1", label: "1", col: 1, row: 1, w: 1, gap: 0),
            RawKey(id: "2", label: "2", col: 2, row: 1, w: 1, gap: 0),
            RawKey(id: "3", label: "3", col: 3, row: 1, w: 1, gap: 0),
            RawKey(id: "4", label: "4", col: 4, row: 1, w: 1, gap: 0),
            RawKey(id: "5", label: "5", col: 5, row: 1, w: 1, gap: 0),
            RawKey(id: "6", label: "6", col: 6, row: 1, w: 1, gap: 0),
            RawKey(id: "7", label: "7", col: 7, row: 1, w: 1, gap: 0),
            RawKey(id: "8", label: "8", col: 8, row: 1, w: 1, gap: 0),
            RawKey(id: "9", label: "9", col: 9, row: 1, w: 1, gap: 0),
            RawKey(id: "0", label: "0", col: 10, row: 1, w: 1, gap: 0),
            RawKey(id: "minus", label: "-", col: 11, row: 1, w: 1, gap: 0),
            RawKey(id: "equal", label: "=", col: 12, row: 1, w: 1, gap: 0),
            RawKey(id: "backspace", label: "⌫", col: 13, row: 1, w: 2, gap: 0),
            RawKey(id: "rcol1", label: "Del", col: 15, row: 1, w: 1, gap: 0.25),
        ],
        [
            RawKey(id: "tab", label: "Tab", col: 0, row: 2, w: 1.5, gap: 0),
            RawKey(id: "q", label: "Q", col: 1, row: 2, w: 1, gap: 0),
            RawKey(id: "w", label: "W", col: 2, row: 2, w: 1, gap: 0),
            RawKey(id: "e", label: "E", col: 3, row: 2, w: 1, gap: 0),
            RawKey(id: "r", label: "R", col: 4, row: 2, w: 1, gap: 0),
            RawKey(id: "t", label: "T", col: 5, row: 2, w: 1, gap: 0),
            RawKey(id: "y", label: "Y", col: 6, row: 2, w: 1, gap: 0),
            RawKey(id: "u", label: "U", col: 7, row: 2, w: 1, gap: 0),
            RawKey(id: "i", label: "I", col: 8, row: 2, w: 1, gap: 0),
            RawKey(id: "o", label: "O", col: 9, row: 2, w: 1, gap: 0),
            RawKey(id: "p", label: "P", col: 10, row: 2, w: 1, gap: 0),
            RawKey(id: "lbracket", label: "[", col: 11, row: 2, w: 1, gap: 0),
            RawKey(id: "rbracket", label: "]", col: 12, row: 2, w: 1, gap: 0),
            RawKey(id: "backslash", label: "\\", col: 13, row: 2, w: 1.5, gap: 0),
            RawKey(id: "rcol2", label: "End", col: 15, row: 2, w: 1, gap: 0.25),
        ],
        [
            RawKey(id: "caps", label: "Caps", col: 0, row: 3, w: 1.75, gap: 0),
            RawKey(id: "a", label: "A", col: 1, row: 3, w: 1, gap: 0),
            RawKey(id: "s", label: "S", col: 2, row: 3, w: 1, gap: 0),
            RawKey(id: "d", label: "D", col: 3, row: 3, w: 1, gap: 0),
            RawKey(id: "f", label: "F", col: 4, row: 3, w: 1, gap: 0),
            RawKey(id: "g", label: "G", col: 5, row: 3, w: 1, gap: 0),
            RawKey(id: "h", label: "H", col: 6, row: 3, w: 1, gap: 0),
            RawKey(id: "j", label: "J", col: 7, row: 3, w: 1, gap: 0),
            RawKey(id: "k", label: "K", col: 8, row: 3, w: 1, gap: 0),
            RawKey(id: "l", label: "L", col: 9, row: 3, w: 1, gap: 0),
            RawKey(id: "semicolon", label: ";", col: 10, row: 3, w: 1, gap: 0),
            RawKey(id: "quote", label: "'", col: 11, row: 3, w: 1, gap: 0),
            RawKey(id: "enter", label: "Enter", col: 13, row: 3, w: 2.25, gap: 0),
            RawKey(id: "rcol3", label: "PgUp", col: 15, row: 3, w: 1, gap: 0.25),
        ],
        [
            RawKey(id: "lshift", label: "Shift", col: 0, row: 4, w: 2.25, gap: 0),
            RawKey(id: "z", label: "Z", col: 1, row: 4, w: 1, gap: 0),
            RawKey(id: "x", label: "X", col: 2, row: 4, w: 1, gap: 0),
            RawKey(id: "c", label: "C", col: 3, row: 4, w: 1, gap: 0),
            RawKey(id: "v", label: "V", col: 4, row: 4, w: 1, gap: 0),
            RawKey(id: "b", label: "B", col: 5, row: 4, w: 1, gap: 0),
            RawKey(id: "n", label: "N", col: 6, row: 4, w: 1, gap: 0),
            RawKey(id: "m", label: "M", col: 7, row: 4, w: 1, gap: 0),
            RawKey(id: "comma", label: ",", col: 8, row: 4, w: 1, gap: 0),
            RawKey(id: "period", label: ".", col: 9, row: 4, w: 1, gap: 0),
            RawKey(id: "slash", label: "/", col: 10, row: 4, w: 1, gap: 0),
            RawKey(id: "rshift", label: "Shift", col: 13, row: 4, w: 1.75, gap: 0),
            RawKey(id: "up", label: "↑", col: 14, row: 4, w: 1, gap: 0.25),
            RawKey(id: "rcol4", label: "PgDn", col: 15, row: 4, w: 1, gap: 0),
        ],
        [
            RawKey(id: "lctrl", label: "Ctrl", col: 0, row: 5, w: 1.25, gap: 0),
            RawKey(id: "lwin", label: "⌘", col: 1, row: 5, w: 1.25, gap: 0),
            RawKey(id: "lalt", label: "⌥", col: 2, row: 5, w: 1.25, gap: 0),
            RawKey(id: "space", label: "", col: 5, row: 5, w: 6.25, gap: 0),
            RawKey(id: "ralt", label: "⌥", col: 8, row: 5, w: 1, gap: 0),
            RawKey(id: "fn", label: "Fn", col: 9, row: 5, w: 1, gap: 0),
            RawKey(id: "rctrl", label: "Ctrl", col: 10, row: 5, w: 1, gap: 0),
            RawKey(id: "left", label: "←", col: 13, row: 5, w: 1, gap: 0.25),
            RawKey(id: "down", label: "↓", col: 14, row: 5, w: 1, gap: 0),
            RawKey(id: "right", label: "→", col: 15, row: 5, w: 1, gap: 0),
        ],
    ]

    static func rows(rightColumn: RightColumnPreset = .delEndPgUpPgDn) -> [[F75Key]] {
        let rightLabels = rightColumn.labels
        return rawRows.enumerated().map { rowIndex, rawRow in
            var cursor = 0.0
            let normY = Double(rowIndex) / 5.0
            return rawRow.map { rk in
                cursor += rk.gap
                let centerX = cursor + rk.w * 0.5
                cursor += rk.w
                let normX = max(0, min(1, centerX / totalWidthUnits))
                let label: String
                if rk.col == 15 && (1...4).contains(rk.row) {
                    label = rightLabels[rk.row - 1]
                } else {
                    label = rk.label
                }
                return F75Key(
                    id: rk.id,
                    label: label,
                    col: rk.col,
                    row: rk.row,
                    led: rk.col * 6 + rk.row,
                    width: rk.w,
                    gap: rk.gap,
                    normX: normX,
                    normY: normY
                )
            }
        }
    }

    static let allKeys: [F75Key] = rows().flatMap { $0 }
}

// MARK: - App Lighting Modes & Settings

enum LightingMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case music
    case screen
    case aiSync
    case dynamic
    case perKey
    case inputSource
    case onboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .music: "音乐律动"
        case .screen: "屏幕氛围"
        case .aiSync: "AI 联动"
        case .dynamic: "流光灯效"
        case .perKey: "单键涂色"
        case .inputSource: "输入法联动"
        case .onboard: "板载灯光"
        }
    }

    var subtitle: String {
        switch self {
        case .music: "全盘音频频谱跳动 · 支持 QQ 音乐专辑封面自动取色"
        case .screen: "采样屏幕色彩，打造桌面沉浸氛围光"
        case .aiSync: "Gemini / Claude / Codex 任务进度、完成与审批灯光提醒"
        case .dynamic: "纯色、双色渐变、呼吸与极光波浪"
        case .perKey: "自由为每一颗按键涂色与配色方案"
        case .inputSource: "中英文输入法切换自动变色提示"
        case .onboard: "直接读取和保存键盘主板内置灯效"
        }
    }

    var symbol: String {
        switch self {
        case .music: "waveform"
        case .screen: "sparkles.tv"
        case .aiSync: "cpu.fill"
        case .dynamic: "wand.and.stars"
        case .perKey: "paintbrush.pointed"
        case .inputSource: "globe"
        case .onboard: "memorychip"
        }
    }
}

enum MusicColorSource: String, CaseIterable, Identifiable, Codable, Sendable {
    case qqMusicCover
    case rainbow
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .qqMusicCover: "QQ 音乐封面色"
        case .rainbow: "霓虹彩虹"
        case .custom: "自定义双色"
        }
    }
}

enum MusicStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case mirrorFull
    case fullSpectrum
    case soundTide
    case heatBars
    case horizontalRows
    case bassPulse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mirrorFull: "全盘·中心对称"
        case .fullSpectrum: "全宽·均衡频谱"
        case .soundTide: "全盘·音浪潮汐"
        case .heatBars: "全盘·热力能量柱"
        case .horizontalRows: "全盘·横向音浪"
        case .bassPulse: "全盘·节拍脉冲"
        }
    }

    var hint: String {
        switch self {
        case .mirrorFull: "低音从键盘正中向左右对称爆发，四角铺满柔光底色"
        case .fullSpectrum: "核心音乐频段拉伸铺满整宽，左右每列都能跃升到 F 区"
        case .soundTide: "全盘持续流动封面氛围色，随鼓点从中心扩散能量波"
        case .heatBars: "从低到高爬升的能量热力柱，带顶点回落与底色铺满"
        case .horizontalRows: "6 行按频段从左向右律动推进，保留全盘呼吸底光"
        case .bassPulse: "整把键盘跟随低频鼓点与人声层次澎湃呼吸"
        }
    }
}

enum ScreenSyncStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case spatialMap
    case bottomEdge
    case dominantColor
    case centerFocus

    var id: String { rawValue }

    var title: String {
        switch self {
        case .spatialMap: "全屏逐区映射"
        case .bottomEdge: "屏幕底边氛围"
        case .dominantColor: "画面主色调"
        case .centerFocus: "中心焦点色彩"
        }
    }

    var hint: String {
        switch self {
        case .spatialMap: "将整个屏幕映射为 16×6 网格，每颗按键同步对应位置色彩"
        case .bottomEdge: "采样屏幕底部边缘，像氛围灯带自然延展到桌面键盘"
        case .dominantColor: "提取画面最具氛围感的主色统一渲染，柔和不花眼"
        case .centerFocus: "聚焦屏幕正中央区域，观影或游戏沉浸感更集中"
        }
    }
}

enum DynamicEffectType: String, CaseIterable, Identifiable, Codable, Sendable {
    case staticColor
    case gradient
    case breathing
    case aurora
    case rainbowWave
    case fireEmber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .staticColor: "纯色常亮"
        case .gradient: "双色流光渐变"
        case .breathing: "柔和呼吸"
        case .aurora: "极光漫游"
        case .rainbowWave: "彩虹波浪"
        case .fireEmber: "暖炉余烬"
        }
    }
}

struct OnboardEffectInfo: Identifiable, Sendable {
    let id: Int
    let name: String
    let hasSpeed: Bool
    let hasColor: Bool
    let supported: Bool

    static let all: [OnboardEffectInfo] = [
        OnboardEffectInfo(id: 1, name: "常亮", hasSpeed: false, hasColor: true, supported: true),
        OnboardEffectInfo(id: 2, name: "呼吸", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 3, name: "彩虹渐变", hasSpeed: true, hasColor: false, supported: true),
        OnboardEffectInfo(id: 4, name: "闪光扩散", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 5, name: "雨滴", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 7, name: "闪耀涟漪", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 8, name: "星星闪烁", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 9, name: "暗影消失", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 10, name: "复古贪吃蛇", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 11, name: "霓虹流", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 12, name: "触发反应", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 13, name: "正弦波", hasSpeed: true, hasColor: true, supported: true),
        OnboardEffectInfo(id: 15, name: "旋转风车", hasSpeed: true, hasColor: false, supported: true),
        OnboardEffectInfo(id: 16, name: "彩色瀑布", hasSpeed: true, hasColor: false, supported: true),
        OnboardEffectInfo(id: 17, name: "中央绽放", hasSpeed: true, hasColor: false, supported: true),
        OnboardEffectInfo(id: 21, name: "板载自定义", hasSpeed: false, hasColor: false, supported: true),
        OnboardEffectInfo(id: 0, name: "关闭背光", hasSpeed: false, hasColor: false, supported: true),
    ]

    static let onboardColors: [(index: Int, name: String, rgb: RGBColor)] = [
        (0, "红", RGBColor(r: 255, g: 30, b: 30)),
        (1, "绿", RGBColor(r: 30, g: 240, b: 70)),
        (2, "蓝", RGBColor(r: 30, g: 110, b: 255)),
        (3, "黄", RGBColor(r: 255, g: 225, b: 20)),
        (4, "品红", RGBColor(r: 255, g: 40, b: 220)),
        (5, "青", RGBColor(r: 0, g: 230, b: 255)),
        (6, "白", RGBColor(r: 255, g: 255, b: 255)),
        (7, "多色", RGBColor(r: 255, g: 135, b: 200)),
    ]

    static let sleepOptions: [(value: UInt8, label: String)] = [
        (0, "永不休眠"),
        (2, "1 分钟"),
        (4, "2 分钟"),
        (6, "3 分钟"),
        (10, "5 分钟"),
        (20, "10 分钟"),
        (40, "20 分钟"),
    ]
}

struct OnboardEffectSetting: Hashable, Sendable {
    var brightness: Int
    var speed: Int
    var color: Int
}

struct OnboardState: Sendable {
    var activeEffect: Int
    var perKeyFlag: Bool
    var sleepValue: UInt8
    var settings: [Int: OnboardEffectSetting]
    var rawPage: [UInt8]
}

// MARK: - Persisted App Config

struct AppConfig: Codable, Sendable {
    var mode: LightingMode = .music
    var globalBrightness: Double = 0.85
    var ledGamma: Double = 1.5
    var rightColumnPreset: RightColumnPreset = .delEndPgUpPgDn

    // Music Visualizer
    var musicStyle: MusicStyle = .mirrorFull
    var musicColorSource: MusicColorSource = .qqMusicCover
    var musicSensitivity: Double = 1.30
    var musicSmoothing: Double = 0.52
    var musicPrimaryColor: RGBColor = RGBColor(hex: 0x00E5FF)
    var musicSecondaryColor: RGBColor = RGBColor(hex: 0xFF2A9D)
    var musicIdleGlow: Double = 0.28

    // Screen Ambient
    var screenStyle: ScreenSyncStyle = .spatialMap
    var screenSaturation: Double = 1.45
    var screenSmoothing: Double = 0.65
    var screenWarmth: Double = 0.0
    var screenTintColor: RGBColor = RGBColor(hex: 0x00C8FF)
    var screenTintAmount: Double = 0.0
    var screenMinBrightness: Double = 0.08
    var screenDisplayID: UInt32 = 0

    // Dynamic Effects
    var dynamicEffect: DynamicEffectType = .aurora
    var dynamicPrimaryColor: RGBColor = RGBColor(hex: 0x00E5FF)
    var dynamicSecondaryColor: RGBColor = RGBColor(hex: 0x9B51FF)
    var dynamicAccentColor: RGBColor = RGBColor(hex: 0xFF2A9D)
    var dynamicSpeed: Double = 0.55
    var dynamicGradientAngle: Double = 0.0
    var dynamicGradientAnimated: Bool = true

    // Per-Key Custom
    var perKeyBrushColor: RGBColor = RGBColor(hex: 0x00E5FF)
    var perKeyColors: [Int: RGBColor] = [:]

    // Input Source Sync
    var inputEnglishColor: RGBColor = RGBColor(hex: 0x389EFF)
    var inputChineseColor: RGBColor = RGBColor(hex: 0xFF7B3B)
    var inputAccentOnly: Bool = false
    var inputBaseColor: RGBColor = RGBColor(hex: 0x1D283A)

    // AI Sync Overlay & Colors
    var aiOverlayEnabled: Bool = true
    var aiWorkingTopRowOnly: Bool = true
    var aiDoneDuration: Double = 4.0
    var aiGeminiColor: RGBColor = AIAgentKind.gemini.defaultPrimary
    var aiClaudeColor: RGBColor = AIAgentKind.claude.defaultPrimary
    var aiCodexColor: RGBColor = AIAgentKind.codex.defaultPrimary

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? c.decode(LightingMode.self, forKey: .mode)) ?? .music
        globalBrightness = (try? c.decode(Double.self, forKey: .globalBrightness)) ?? 0.85
        ledGamma = (try? c.decode(Double.self, forKey: .ledGamma)) ?? 1.5
        rightColumnPreset = (try? c.decode(RightColumnPreset.self, forKey: .rightColumnPreset)) ?? .delEndPgUpPgDn

        musicStyle = (try? c.decode(MusicStyle.self, forKey: .musicStyle)) ?? .mirrorFull
        musicColorSource = (try? c.decode(MusicColorSource.self, forKey: .musicColorSource)) ?? .qqMusicCover
        musicSensitivity = (try? c.decode(Double.self, forKey: .musicSensitivity)) ?? 1.30
        musicSmoothing = (try? c.decode(Double.self, forKey: .musicSmoothing)) ?? 0.52
        musicPrimaryColor = (try? c.decode(RGBColor.self, forKey: .musicPrimaryColor)) ?? RGBColor(hex: 0x00E5FF)
        musicSecondaryColor = (try? c.decode(RGBColor.self, forKey: .musicSecondaryColor)) ?? RGBColor(hex: 0xFF2A9D)
        musicIdleGlow = (try? c.decode(Double.self, forKey: .musicIdleGlow)) ?? 0.28

        screenStyle = (try? c.decode(ScreenSyncStyle.self, forKey: .screenStyle)) ?? .spatialMap
        screenSaturation = (try? c.decode(Double.self, forKey: .screenSaturation)) ?? 1.45
        screenSmoothing = (try? c.decode(Double.self, forKey: .screenSmoothing)) ?? 0.65
        screenWarmth = (try? c.decode(Double.self, forKey: .screenWarmth)) ?? 0.0
        screenTintColor = (try? c.decode(RGBColor.self, forKey: .screenTintColor)) ?? RGBColor(hex: 0x00C8FF)
        screenTintAmount = (try? c.decode(Double.self, forKey: .screenTintAmount)) ?? 0.0
        screenMinBrightness = (try? c.decode(Double.self, forKey: .screenMinBrightness)) ?? 0.08
        screenDisplayID = (try? c.decode(UInt32.self, forKey: .screenDisplayID)) ?? 0

        dynamicEffect = (try? c.decode(DynamicEffectType.self, forKey: .dynamicEffect)) ?? .aurora
        dynamicPrimaryColor = (try? c.decode(RGBColor.self, forKey: .dynamicPrimaryColor)) ?? RGBColor(hex: 0x00E5FF)
        dynamicSecondaryColor = (try? c.decode(RGBColor.self, forKey: .dynamicSecondaryColor)) ?? RGBColor(hex: 0x9B51FF)
        dynamicAccentColor = (try? c.decode(RGBColor.self, forKey: .dynamicAccentColor)) ?? RGBColor(hex: 0xFF2A9D)
        dynamicSpeed = (try? c.decode(Double.self, forKey: .dynamicSpeed)) ?? 0.55
        dynamicGradientAngle = (try? c.decode(Double.self, forKey: .dynamicGradientAngle)) ?? 0.0
        dynamicGradientAnimated = (try? c.decode(Bool.self, forKey: .dynamicGradientAnimated)) ?? true

        perKeyBrushColor = (try? c.decode(RGBColor.self, forKey: .perKeyBrushColor)) ?? RGBColor(hex: 0x00E5FF)
        perKeyColors = (try? c.decode([Int: RGBColor].self, forKey: .perKeyColors)) ?? [:]

        inputEnglishColor = (try? c.decode(RGBColor.self, forKey: .inputEnglishColor)) ?? RGBColor(hex: 0x389EFF)
        inputChineseColor = (try? c.decode(RGBColor.self, forKey: .inputChineseColor)) ?? RGBColor(hex: 0xFF7B3B)
        inputAccentOnly = (try? c.decode(Bool.self, forKey: .inputAccentOnly)) ?? false
        inputBaseColor = (try? c.decode(RGBColor.self, forKey: .inputBaseColor)) ?? RGBColor(hex: 0x1D283A)

        aiOverlayEnabled = (try? c.decode(Bool.self, forKey: .aiOverlayEnabled)) ?? true
        aiWorkingTopRowOnly = (try? c.decode(Bool.self, forKey: .aiWorkingTopRowOnly)) ?? true
        aiDoneDuration = (try? c.decode(Double.self, forKey: .aiDoneDuration)) ?? 4.0
        aiGeminiColor = (try? c.decode(RGBColor.self, forKey: .aiGeminiColor)) ?? AIAgentKind.gemini.defaultPrimary
        aiClaudeColor = (try? c.decode(RGBColor.self, forKey: .aiClaudeColor)) ?? AIAgentKind.claude.defaultPrimary
        aiCodexColor = (try? c.decode(RGBColor.self, forKey: .aiCodexColor)) ?? AIAgentKind.codex.defaultPrimary
    }
}

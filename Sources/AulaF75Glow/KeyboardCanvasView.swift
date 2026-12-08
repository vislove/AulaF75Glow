import AppKit
import SwiftUI

struct KeyboardCanvasView: View {
    @ObservedObject var engine: LightingEngine
    @State private var lastDraggedLED: Int?

    private let keySpacing: CGFloat = 5
    private let rowSpacing: CGFloat = 5
    private let padding: CGFloat = 16

    private var isInteractivePaint: Bool {
        engine.config.mode == .perKey
    }

    var body: some View {
        let rows = engine.activeRows
        let glowTint = averageGlowColor

        GeometryReader { geo in
            let availW = max(320, geo.size.width - padding * 2)
            let unit = computeUnit(availableWidth: availW)
            let deckW = unit * CGFloat(F75Layout.totalWidthUnits) + keySpacing * 15.25 + padding * 2
            let deckH = unit * 6 + rowSpacing * 5 + padding * 2 + 6

            ZStack {
                // Soft desk underglow halo synced with live keyboard colors
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(glowTint.opacity(engine.isPaused ? 0.05 : 0.24))
                    .frame(width: deckW - 12, height: deckH - 8)
                    .blur(radius: 26)

                // Machined dark-anodized AULA F75 chassis
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.13, green: 0.14, blue: 0.16),
                                    Color(red: 0.09, green: 0.10, blue: 0.12),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.18), Color.white.opacity(0.04)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 1
                                )
                        )
                        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)

                    // Recessed switch plate
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.black.opacity(0.48))
                        .padding(padding - 5)

                    // Keycap rows + iconic top-right volume knob
                    VStack(alignment: .leading, spacing: rowSpacing) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                            HStack(spacing: 0) {
                                ForEach(Array(row.enumerated()), id: \.element.id) { idx, key in
                                    let leadingGap: CGFloat = (idx == 0 ? 0 : keySpacing) + CGFloat(key.gap) * (unit + keySpacing)
                                    let keyW = CGFloat(key.width) * unit + CGFloat(max(0, key.width - 1)) * keySpacing
                                    let color = ledColor(key.led)
                                    let isSelected = engine.selectedKeyLEDs.contains(key.led)

                                    KeycapView(
                                        label: key.label,
                                        ledColor: color,
                                        width: keyW,
                                        height: unit,
                                        isSelected: isSelected,
                                        interactive: isInteractivePaint
                                    )
                                    .padding(.leading, leadingGap)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard isInteractivePaint else { return }
                                        handleKeyClick(key.led)
                                    }
                                    .background(
                                        GeometryReader { keyGeo in
                                            Color.clear.preference(
                                                key: KeyFramePreferenceKey.self,
                                                value: [key.led: keyGeo.frame(in: .named("f75Deck"))]
                                            )
                                        }
                                    )
                                }

                                // Top-right metallic rotary knob on row 0
                                if rowIdx == 0 {
                                    Spacer(minLength: 0)
                                    RotaryKnobView(size: unit * 0.96, accent: glowTint)
                                }
                            }
                            .frame(width: deckW - padding * 2, alignment: .leading)
                        }
                    }
                    .padding(padding)
                }
                .frame(width: deckW, height: deckH)
                .coordinateSpace(name: "f75Deck")
                .overlayPreferenceValue(KeyFramePreferenceKey.self) { frames in
                    if isInteractivePaint {
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 4, coordinateSpace: .named("f75Deck"))
                                    .onChanged { value in
                                        if let hit = frames.first(where: { $0.value.contains(value.location) })?.key {
                                            if lastDraggedLED != hit {
                                                lastDraggedLED = hit
                                                engine.paintKey(led: hit)
                                            }
                                        }
                                    }
                                    .onEnded { _ in
                                        lastDraggedLED = nil
                                    }
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 296)
    }

    private func computeUnit(availableWidth: CGFloat) -> CGFloat {
        let raw = (availableWidth - keySpacing * 15.25) / CGFloat(F75Layout.totalWidthUnits)
        return min(38, max(24, raw))
    }

    private func ledColor(_ led: Int) -> RGBColor {
        guard (0..<engine.previewColors.count).contains(led) else { return .black }
        return engine.previewColors[led]
    }

    private var averageGlowColor: Color {
        var r = 0.0, g = 0.0, b = 0.0, count = 0.0
        for key in F75Layout.allKeys {
            let c = ledColor(key.led)
            r += Double(c.r)
            g += Double(c.g)
            b += Double(c.b)
            count += 1
        }
        guard count > 0 else { return .cyan }
        return Color(red: r / (count * 255), green: g / (count * 255), blue: b / (count * 255))
    }

    private func handleKeyClick(_ led: Int) {
        let flags = NSEvent.modifierFlags
        if flags.contains(.shift) || flags.contains(.command) {
            if engine.selectedKeyLEDs.contains(led) {
                engine.selectedKeyLEDs.remove(led)
            } else {
                engine.selectedKeyLEDs.insert(led)
            }
        } else {
            engine.selectedKeyLEDs.removeAll()
            engine.toggleKeyPaint(led: led)
        }
    }
}

private struct KeyFramePreferenceKey: PreferenceKey {
    static let defaultValue: [Int: CGRect] = [:]
    static func reduce(value: inout [Int: CGRect], nextValue: () -> [Int: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct KeycapView: View {
    let label: String
    let ledColor: RGBColor
    let width: CGFloat
    let height: CGFloat
    let isSelected: Bool
    let interactive: Bool

    private var luminance: Double {
        (0.299 * Double(ledColor.r) + 0.587 * Double(ledColor.g) + 0.114 * Double(ledColor.b)) / 255.0
    }

    private var isLit: Bool {
        max(ledColor.r, max(ledColor.g, ledColor.b)) > 8
    }

    var body: some View {
        let glow = ledColor.swiftUIColor
        ZStack {
            // Keycap skirt + LED under-spill
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(red: 0.15, green: 0.16, blue: 0.19))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(glow.opacity(isLit ? 0.34 : 0.0))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.white : (isLit ? glow.opacity(0.82) : Color.white.opacity(0.08)),
                            lineWidth: isSelected ? 1.8 : 1.0
                        )
                )
                .shadow(color: isLit ? glow.opacity(0.55) : .clear, radius: 5, y: 1)

            // Slightly recessed sculpted keycap top
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.21, green: 0.22, blue: 0.25).opacity(0.92),
                            Color(red: 0.14, green: 0.15, blue: 0.18).opacity(0.96),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(glow.opacity(isLit ? 0.28 : 0.0))
                )
                .padding(2.5)

            // Shine-through legend
            if !label.isEmpty {
                Text(label)
                    .font(.system(size: label.count > 2 ? 8.5 : 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(
                        isLit
                            ? (luminance > 0.35 ? Color.white : glow.opacity(0.95))
                            : Color.white.opacity(0.45)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 2)
            }
        }
        .frame(width: width, height: height)
        .scaleEffect(isSelected ? 0.96 : 1.0)
        .animation(.easeOut(duration: 0.08), value: isSelected)
    }
}

private struct RotaryKnobView: View {
    let size: CGFloat
    let accent: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.6))
                .frame(width: size + 4, height: size + 4)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.34, green: 0.36, blue: 0.40),
                            Color(red: 0.16, green: 0.17, blue: 0.20),
                        ],
                        center: .topLeading,
                        startRadius: 2,
                        endRadius: size * 0.65
                    )
                )
                .frame(width: size, height: size)
                .overlay(
                    Circle()
                        .strokeBorder(accent.opacity(0.35), lineWidth: 1.2)
                )
                .shadow(color: .black.opacity(0.5), radius: 4, y: 2)

            Circle()
                .strokeBorder(Color.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
                .frame(width: size * 0.78, height: size * 0.78)
        }
    }
}

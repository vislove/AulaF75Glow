import Foundation

/// Verified AULA F75 (Sinowealth 0x258A:0x010C wired / 0x3554:0xFA09 2.4G dongle) HID protocol.
/// Only confirmed, safe opcodes are implemented here.
enum F75Protocol {
    static let reportID: UInt8 = 0x06
    static let wiredReportLength = 520

    static let modelIDs: [UInt8: String] = [
        0xCD: "AULA F75",
        0xC6: "AULA F75",
        0xA4: "AULA F99",
        0x0B: "AULA F87 Pro",
        0xA3: "LEOBOG Hi75C Pro",
    ]

    static let infoArgs: [UInt8] = [0x01, 0x00, 0x01, 0x00, 0x06]
    static let modelIDOffset = 13

    static func readRequest(_ args: [UInt8]) -> [UInt8] {
        [reportID, 0x82] + args
    }

    static func header(command: UInt8, length: Int) -> [UInt8] {
        [reportID, command, 0x00, 0x00, 0x01, 0x00, UInt8(length & 0xFF), UInt8(length >> 8)]
    }

    // Stored lighting page: 128 bytes ending in 0x5A 0xA5
    static let configRead: UInt8 = 0x84
    static let configWrite: UInt8 = 0x04
    static let configLength = 128
    static let payloadOffset = 8
    static let configPerKeyFlag = 0x09
    static let configEffect = 0x0A
    static let configSleep = 0x18
    static let configEffectTable = 0x3A
    static let sleepValues: Set<UInt8> = [0, 2, 3, 4, 6, 8, 10, 20, 30, 40]

    static func isValidConfig(_ page: [UInt8]) -> Bool {
        page.count == configLength && page[configLength - 2] == 0x5A && page[configLength - 1] == 0xA5
    }

    static func isWritable(offset: Int, value: UInt8) -> Bool {
        if offset == configPerKeyFlag { return value == 0 }
        if offset == configSleep { return sleepValues.contains(value) }
        return offset == configEffect || (configEffectTable..<(configLength - 2)).contains(offset)
    }

    static func decodeOnboard(_ page: [UInt8]) -> OnboardState {
        var settings: [Int: OnboardEffectSetting] = [:]
        for eff in OnboardEffectInfo.all where eff.id > 0 {
            let at = configEffectTable + (eff.id - 1) * 2
            if at + 1 < configLength - 2 {
                settings[eff.id] = OnboardEffectSetting(
                    brightness: Int(page[at]),
                    speed: Int(page[at + 1] >> 4),
                    color: Int(page[at + 1] & 0x0F)
                )
            }
        }
        return OnboardState(
            activeEffect: Int(page[configEffect]),
            perKeyFlag: page[configPerKeyFlag] == 1,
            sleepValue: page[configSleep],
            settings: settings,
            rawPage: page
        )
    }

    /// Volatile RAM direct RGB frame (zero Flash wear; auto-reverts to onboard effect ~1s after frames stop).
    static func directFrame(_ colors: [RGBColor]) -> [UInt8] {
        var buf = [UInt8](repeating: 0, count: wiredReportLength)
        buf[0x00] = reportID
        buf[0x01] = 0x08
        buf[0x04] = 0x01
        buf[0x06] = 0x7A // 378 = 126 * 3
        buf[0x07] = 0x01
        let count = min(colors.count, F75Layout.ledSlots)
        for i in 0..<count {
            let c = colors[i]
            let base = 0x08 + i * 3
            buf[base] = c.r
            buf[base + 1] = c.g
            buf[base + 2] = c.b
        }
        return buf
    }

    // MARK: - 2.4 GHz Dongle (20-byte Output Reports)

    static let dongleReportID: UInt8 = 0x13
    static let dongleCommand: UInt8 = 0x88
    static let dongleReportLength = 20
    static let dongleDataOffset = 5
    static let dongleDataPerReport = 14
    static let dongleMaxReports = 6

    private static func dongleChecksum(_ report: [UInt8]) -> UInt8 {
        UInt8(truncatingIfNeeded: report.prefix(19).reduce(0) { $0 + Int($1) })
    }

    static func dongleReports(_ colors: [RGBColor]) -> [[UInt8]] {
        let maxBytes = dongleMaxReports * dongleDataPerReport
        var step = 85
        var data: [UInt8] = []
        while true {
            var groups: [[UInt8]: [UInt8]] = [:]
            for (led, c) in colors.prefix(F75Layout.ledSlots).enumerated() where (c.r | c.g | c.b) != 0 {
                let raw = [c.r, c.g, c.b]
                var q = raw.map { UInt8(min(255, (Int($0) + step / 2) / step * step)) }
                if q == [0, 0, 0], let top = raw.max() {
                    q = raw.map { $0 == top ? UInt8(min(255, step)) : 0 }
                }
                groups[q, default: []].append(UInt8(led))
            }
            if groups.isEmpty { groups[[0, 0, 0]] = [0] }
            data = []
            for (rgb, leds) in groups.sorted(by: { $0.value.count > $1.value.count }) {
                data += rgb + [UInt8(leds.count)] + leds
            }
            if data.count <= maxBytes || step >= 256 { break }
            step *= 2
        }

        let chunks = stride(from: 0, to: min(data.count, maxBytes), by: dongleDataPerReport).map {
            Array(data[$0..<min($0 + dongleDataPerReport, data.count)])
        }
        return chunks.enumerated().map { seq, chunk in
            var r = [UInt8](repeating: 0, count: dongleReportLength)
            r[0] = dongleReportID
            r[1] = dongleCommand
            r[2] = UInt8(chunks.count)
            r[3] = UInt8(seq)
            r[4] = UInt8(0x10 + chunk.count)
            r.replaceSubrange(dongleDataOffset..<(dongleDataOffset + chunk.count), with: chunk)
            r[19] = dongleChecksum(r)
            return r
        }
    }
}

import AppKit
import Foundation
import SQLite3

struct QQMusicTrackPalette: Sendable, Equatable {
    let songID: Int64
    let title: String
    let artist: String
    let album: String
    let artKey: String
    let primary: RGBColor
    let secondary: RGBColor
    let accent: RGBColor
    let rawSwatches: [RGBColor]
}

/// Passively reads QQ Music for Mac's local cache (read-only SQLite) to track the currently
/// playing song, decode its album artwork, and extract an LED-vibrant 3-color palette.
/// Works even when QQ Music is minimized or in the background, requiring zero extra permissions.
final class QQMusicArtworkMonitor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.aulaf75.glow.qqmusic", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var lastArtKey: String = ""
    private var lastTrackKey: String = ""
    private var isRunning = false

    private let baseDir: String
    private var rrDBPath: String { "\(baseDir)/iRRCache/rrdbcache.sqlite" }
    private var songsDBPath: String { "\(baseDir)/qqmusic.sqlite" }

    var onUpdate: (@Sendable (QQMusicTrackPalette, NSImage?) -> Void)?
    var onStatus: (@Sendable (String) -> Void)?

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        self.baseDir = "\(home)/Library/Containers/com.tencent.QQMusicMac/Data/Library/Application Support/QQMusicMac"
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            self.isRunning = true
            self.poll(force: true)

            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now() + 1.5, repeating: 1.5, leeway: .milliseconds(300))
            t.setEventHandler { [weak self] in
                self?.poll(force: false)
            }
            t.resume()
            self.timer = t
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.isRunning = false
            self.timer?.cancel()
            self.timer = nil
        }
    }

    func refreshNow() {
        queue.async { [weak self] in
            self?.poll(force: true)
        }
    }

    private func poll(force: Bool) {
        guard FileManager.default.fileExists(atPath: rrDBPath) else {
            onStatus?("未检测到 QQ 音乐本地缓存（请先打开 QQ 音乐播放歌曲）")
            return
        }

        var db: OpaquePointer?
        guard sqlite3_open_v2(rrDBPath, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let db else {
            onStatus?("无法读取 QQ 音乐缓存库")
            return
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 120)

        // 1. Latest track key (<songID>.qrc or <songID>.taginfo)
        var trackKey = ""
        var songID: Int64 = 0
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(
            db,
            "SELECT keyId FROM Cache WHERE type = 3 AND (keyId LIKE '%.qrc' OR keyId LIKE '%.taginfo') ORDER BY accessTime DESC LIMIT 1",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW, let cstr = sqlite3_column_text(stmt, 0) {
                trackKey = String(cString: cstr)
                let digits = trackKey.split(separator: ".").first.map(String.init) ?? ""
                songID = Int64(digits) ?? 0
            }
        }
        sqlite3_finalize(stmt)

        // 2. Latest album artwork (type = 4, prefer 500x500 ~759KB over 1.9MB when same accessTime)
        var artKey = ""
        var artBlob: Data?
        if sqlite3_prepare_v2(
            db,
            "SELECT keyId, data, size FROM Cache WHERE type = 4 AND size >= 20000 ORDER BY accessTime DESC, size ASC LIMIT 3",
            -1,
            &stmt,
            nil
        ) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                let candidateKey = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? ""
                let bytes = sqlite3_column_blob(stmt, 1)
                let blobLen = Int(sqlite3_column_bytes(stmt, 1))
                if !candidateKey.isEmpty {
                    artKey = candidateKey
                    if blobLen > 1000, let bytes {
                        artBlob = Data(bytes: bytes, count: blobLen)
                    } else {
                        let fileURL = URL(fileURLWithPath: "\(baseDir)/iRRCache/\(candidateKey)")
                        if let diskData = try? Data(contentsOf: fileURL), diskData.count > 1000 {
                            artBlob = diskData
                        }
                    }
                    if artBlob != nil { break }
                }
            }
        }
        sqlite3_finalize(stmt)

        guard !artKey.isEmpty else {
            onStatus?("等待 QQ 音乐播放歌曲以提取专辑封面…")
            return
        }

        if !force && artKey == lastArtKey && trackKey == lastTrackKey {
            return
        }
        lastArtKey = artKey
        lastTrackKey = trackKey

        // 3. Look up song metadata from qqmusic.sqlite
        var title = "QQ 音乐当前曲目"
        var artist = ""
        var album = ""
        if songID > 0 {
            let meta = lookupTrackMetadata(songID: songID)
            if !meta.title.isEmpty { title = meta.title }
            artist = meta.artist
            album = meta.album
        }

        // 4. Decode NSImage and extract vibrant LED colors
        guard let blob = artBlob, let image = Self.decodeImage(from: blob) else {
            onStatus?("正在等待 QQ 音乐封面解码…")
            return
        }

        let (primary, secondary, accent, rawSwatches) = Self.extractPalette(from: image)
        let palette = QQMusicTrackPalette(
            songID: songID,
            title: title,
            artist: artist,
            album: album,
            artKey: artKey,
            primary: primary,
            secondary: secondary,
            accent: accent,
            rawSwatches: rawSwatches
        )
        let desc = artist.isEmpty ? "QQ 音乐：\(title)" : "QQ 音乐：\(title) · \(artist)"
        onStatus?(desc)
        onUpdate?(palette, image)
    }

    private func lookupTrackMetadata(songID: Int64) -> (title: String, artist: String, album: String) {
        var sdb: OpaquePointer?
        guard sqlite3_open_v2(songsDBPath, &sdb, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
              let sdb else {
            return ("", "", "")
        }
        defer { sqlite3_close(sdb) }
        sqlite3_busy_timeout(sdb, 80)

        var sstmt: OpaquePointer?
        defer { sqlite3_finalize(sstmt) }
        guard sqlite3_prepare_v2(sdb, "SELECT name, singer, album FROM SONGS WHERE id = ? LIMIT 1", -1, &sstmt, nil) == SQLITE_OK else {
            return ("", "", "")
        }
        sqlite3_bind_int64(sstmt, 1, songID)
        if sqlite3_step(sstmt) == SQLITE_ROW {
            let name = sqlite3_column_text(sstmt, 0).map { String(cString: $0) } ?? ""
            let singer = sqlite3_column_text(sstmt, 1).map { String(cString: $0) } ?? ""
            let album = sqlite3_column_text(sstmt, 2).map { String(cString: $0) } ?? ""
            return (name, singer, album)
        }
        return ("", "", "")
    }

    private static func decodeImage(from data: Data) -> NSImage? {
        if let direct = NSImage(data: data), direct.size.width > 0 {
            return direct
        }
        if let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) {
            unarchiver.requiresSecureCoding = false
            if let img = unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? NSImage,
               img.size.width > 0 {
                return img
            }
        }
        return nil
    }

    /// Extracts 3 distinct, LED-vibrant colors from an album cover image using 12-hue weighted clustering.
    private static func extractPalette(from image: NSImage) -> (RGBColor, RGBColor, RGBColor, [RGBColor]) {
        let w = 28
        let h = 28
        let cs = CGColorSpaceCreateDeviceRGB()
        var raw = [UInt8](repeating: 0, count: w * h * 4)

        guard let ctx = CGContext(
            data: &raw,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return (.cyan, .magenta, .violet, [.cyan, .magenta, .violet])
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        struct Bucket {
            var r = 0.0
            var g = 0.0
            var b = 0.0
            var weight = 0.0
        }
        var buckets = Array(repeating: Bucket(), count: 12)
        var avgR = 0.0, avgG = 0.0, avgB = 0.0
        let total = Double(w * h)

        for i in 0..<(w * h) {
            let rf = Double(raw[i * 4]) / 255.0
            let gf = Double(raw[i * 4 + 1]) / 255.0
            let bf = Double(raw[i * 4 + 2]) / 255.0
            avgR += rf; avgG += gf; avgB += bf

            let mx = max(rf, max(gf, bf))
            let mn = min(rf, min(gf, bf))
            let delta = mx - mn
            let sat = mx > 0.001 ? delta / mx : 0.0

            // Ignore near-black / pure gray pixels when finding vibrant cover hues
            if sat < 0.11 || mx < 0.11 { continue }

            var hue = 0.0
            if delta > 1e-6 {
                if mx == rf {
                    hue = ((gf - bf) / delta).truncatingRemainder(dividingBy: 6.0)
                } else if mx == gf {
                    hue = (bf - rf) / delta + 2.0
                } else {
                    hue = (rf - gf) / delta + 4.0
                }
                hue /= 6.0
                if hue < 0 { hue += 1.0 }
            }
            let idx = min(11, max(0, Int(hue * 12.0)))
            let weight = (0.18 + sat * sat * 3.4) * (0.25 + mx)
            buckets[idx].r += rf * weight
            buckets[idx].g += gf * weight
            buckets[idx].b += bf * weight
            buckets[idx].weight += weight
        }

        let ranked = buckets.enumerated()
            .filter { $0.element.weight > 0.15 }
            .sorted { $0.element.weight > $1.element.weight }

        var chosenIndices: [Int] = []
        var rawPicked: [RGBColor] = []

        func hueDistance(_ a: Int, _ b: Int) -> Int {
            let d = abs(a - b)
            return min(d, 12 - d)
        }

        // Pick top 3 well-separated hues so primary & secondary contrast nicely on the keyboard
        for (idx, bucket) in ranked {
            if chosenIndices.allSatisfy({ hueDistance($0, idx) >= 2 }) {
                chosenIndices.append(idx)
                rawPicked.append(RGBColor(
                    rf: bucket.r / bucket.weight,
                    gf: bucket.g / bucket.weight,
                    bf: bucket.b / bucket.weight
                ))
                if rawPicked.count == 3 { break }
            }
        }

        // Fill remaining slots if the album cover is monochromatic
        if rawPicked.isEmpty {
            let avg = RGBColor(rf: avgR / total, gf: avgG / total, bf: avgB / total)
            let (hVal, sVal, _) = avg.hsv
            if sVal < 0.12 {
                // Monochrome cover: icy pearl + soft sky blue + violet tint
                let p = RGBColor(hex: 0xD8EEFF)
                let s = RGBColor(hex: 0x56B4FF)
                let a = RGBColor(hex: 0x9B7BFF)
                return (p, s, a, [avg, s, a])
            }
            rawPicked.append(avg)
            rawPicked.append(RGBColor(hue: hVal + 0.12, saturation: min(1, sVal * 1.3), brightness: 0.9))
            rawPicked.append(RGBColor(hue: hVal + 0.5, saturation: min(1, sVal * 1.1), brightness: 0.9))
        } else {
            let baseHSV = rawPicked[0].hsv
            if rawPicked.count == 1 {
                rawPicked.append(RGBColor(hue: baseHSV.h + 0.14, saturation: max(0.65, baseHSV.s), brightness: 0.95))
            }
            if rawPicked.count == 2 {
                let secondHSV = rawPicked[1].hsv
                let midH = (baseHSV.h + secondHSV.h) * 0.5
                rawPicked.append(RGBColor(hue: midH + 0.08, saturation: max(0.6, baseHSV.s), brightness: 1.0))
            }
        }

        // Normalize vibrancy & luminance for glowing mechanical keyboard LEDs
        func ledVibrant(_ c: RGBColor, minSat: Double, targetVal: Double) -> RGBColor {
            let (hVal, sVal, vVal) = c.hsv
            let boostedS = max(minSat, min(1.0, sVal * 1.45))
            let boostedV = max(targetVal, min(1.0, vVal * 1.5 + 0.35))
            return RGBColor(hue: hVal, saturation: boostedS, brightness: boostedV)
        }

        let primary = ledVibrant(rawPicked[0], minSat: 0.62, targetVal: 0.92)
        let secondary = ledVibrant(rawPicked[1], minSat: 0.68, targetVal: 0.95)
        let accent = ledVibrant(rawPicked[2], minSat: 0.55, targetVal: 1.0)
        return (primary, secondary, accent, rawPicked)
    }
}

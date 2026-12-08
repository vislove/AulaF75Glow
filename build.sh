#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
EXEC_NAME="AulaF75Glow"
DISPLAY_NAME="AULA F75 Glow"
APP_BUNDLE="$(dirname "$ROOT_DIR")/${EXEC_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Building release binary..."
cd "$ROOT_DIR"
export TMPDIR="/tmp"
mkdir -p "/tmp/clang-module-cache" "/tmp/AulaF75GlowBuild"
BIN_PATH="/tmp/AulaF75GlowBuild/${EXEC_NAME}"
SDK_PATH="$(xcrun --show-sdk-path)"

swiftc \
  -O \
  -swift-version 6 \
  -parse-as-library \
  -target arm64-apple-macosx14.2 \
  -sdk "$SDK_PATH" \
  -module-cache-path "/tmp/clang-module-cache" \
  -framework AppKit \
  -framework SwiftUI \
  -framework IOKit \
  -framework CoreAudio \
  -framework ScreenCaptureKit \
  -framework Accelerate \
  -framework Carbon \
  -framework CoreMedia \
  -framework CoreVideo \
  -framework Network \
  -lsqlite3 \
  -o "$BIN_PATH" \
  Sources/AulaF75Glow/Models.swift \
  Sources/AulaF75Glow/F75Protocol.swift \
  Sources/AulaF75Glow/F75HIDController.swift \
  Sources/AulaF75Glow/AudioReactiveEngine.swift \
  Sources/AulaF75Glow/QQMusicArtworkMonitor.swift \
  Sources/AulaF75Glow/ScreenAmbientEngine.swift \
  Sources/AulaF75Glow/AISyncEngine.swift \
  Sources/AulaF75Glow/LightingEngine.swift \
  Sources/AulaF75Glow/KeyboardCanvasView.swift \
  Sources/AulaF75Glow/ContentView.swift \
  Sources/AulaF75Glow/AulaF75GlowApp.swift

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "${MACOS_DIR}/${EXEC_NAME}"

# Generate custom glowing AULA F75 keycap .icns icon
ICONSET_DIR="/tmp/${EXEC_NAME}.iconset"
BASE_PNG="/tmp/${EXEC_NAME}_1024.png"
rm -rf "$ICONSET_DIR" "$BASE_PNG"
mkdir -p "$ICONSET_DIR"

swift -module-cache-path "/tmp/clang-module-cache" - "$BASE_PNG" <<'SWIFT'
import AppKit

let outPath = CommandLine.arguments[1]
let s: CGFloat = 1024
let image = NSImage(size: NSSize(width: s, height: s))
image.lockFocus()

// Outer dark squircle chassis
let outer = NSRect(x: s * 0.08, y: s * 0.08, width: s * 0.84, height: s * 0.84)
let outerPath = NSBezierPath(roundedRect: outer, xRadius: s * 0.21, yRadius: s * 0.21)
let bgGrad = NSGradient(
    starting: NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.16, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0)
)!
bgGrad.draw(in: outerPath, angle: -90)

// Vivid RGB neon ring glow inside
let ringRect = NSRect(x: s * 0.16, y: s * 0.16, width: s * 0.68, height: s * 0.68)
let ringPath = NSBezierPath(roundedRect: ringRect, xRadius: s * 0.16, yRadius: s * 0.16)
let neonGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.00, green: 0.90, blue: 1.00, alpha: 1.0),
    NSColor(calibratedRed: 0.54, green: 0.28, blue: 1.00, alpha: 1.0),
    NSColor(calibratedRed: 1.00, green: 0.18, blue: 0.64, alpha: 1.0),
])!
neonGrad.draw(in: ringPath, angle: 35)

// Sculpted dark keycap top floating above the RGB underglow
let capRect = NSRect(x: s * 0.21, y: s * 0.22, width: s * 0.58, height: s * 0.58)
let capPath = NSBezierPath(roundedRect: capRect, xRadius: s * 0.12, yRadius: s * 0.12)
let capGrad = NSGradient(
    starting: NSColor(calibratedRed: 0.20, green: 0.21, blue: 0.26, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.17, alpha: 1.0)
)!
capGrad.draw(in: capPath, angle: -90)

// Subtle top highlight border on keycap
NSColor.white.withAlphaComponent(0.22).setStroke()
capPath.lineWidth = 6
capPath.stroke()

// Subtle "AULA" eyebrow legend
let subAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 64, weight: .semibold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.68),
    .kern: 10.0,
]
let subText = NSAttributedString(string: "AULA", attributes: subAttrs)
let subSize = subText.size()
subText.draw(at: NSPoint(x: (s - subSize.width) / 2, y: s * 0.665))

// Bold "F75" shine-through keycap legend
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 205, weight: .bold),
    .foregroundColor: NSColor.white,
]
let text = NSAttributedString(string: "F75", attributes: attrs)
let textSize = text.size()
text.draw(at: NSPoint(x: (s - textSize.width) / 2, y: (s - textSize.height) / 2 + 12))

// Glowing RGB equalizer spectrum bars underneath
let barColors: [NSColor] = [
    NSColor(calibratedRed: 0.00, green: 0.90, blue: 1.00, alpha: 1.0),
    NSColor(calibratedRed: 0.20, green: 0.85, blue: 0.65, alpha: 1.0),
    NSColor(calibratedRed: 0.58, green: 0.35, blue: 1.00, alpha: 1.0),
    NSColor(calibratedRed: 1.00, green: 0.22, blue: 0.64, alpha: 1.0),
    NSColor(calibratedRed: 1.00, green: 0.65, blue: 0.16, alpha: 1.0),
]
let barHeights: [CGFloat] = [34, 58, 76, 52, 30]
let barW: CGFloat = 34
let barGap: CGFloat = 22
let totalBarW = CGFloat(barColors.count) * barW + CGFloat(barColors.count - 1) * barGap
let startX = (s - totalBarW) / 2
for (i, col) in barColors.enumerated() {
    let h = barHeights[i]
    let x = startX + CGFloat(i) * (barW + barGap)
    let r = NSRect(x: x, y: s * 0.27, width: barW, height: h)
    let p = NSBezierPath(roundedRect: r, xRadius: 12, yRadius: 12)
    col.setFill()
    p.fill()
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to generate PNG\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outPath))
SWIFT

sips -z 16 16     "$BASE_PNG" --out "${ICONSET_DIR}/icon_16x16.png" >/dev/null
sips -z 32 32     "$BASE_PNG" --out "${ICONSET_DIR}/icon_32x32.png" >/dev/null
sips -z 64 64     "$BASE_PNG" --out "${ICONSET_DIR}/icon_64x64.png" >/dev/null
sips -z 128 128   "$BASE_PNG" --out "${ICONSET_DIR}/icon_128x128.png" >/dev/null
sips -z 256 256   "$BASE_PNG" --out "${ICONSET_DIR}/icon_256x256.png" >/dev/null
sips -z 512 512   "$BASE_PNG" --out "${ICONSET_DIR}/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$BASE_PNG" --out "${ICONSET_DIR}/icon_1024x1024.png" >/dev/null

python3 - "${ICONSET_DIR}" "${RESOURCES_DIR}/AppIcon.icns" <<'PY'
import os, struct, sys
iconset_dir, out_icns = sys.argv[1], sys.argv[2]
mapping = [
    (b"icp4", "icon_16x16.png"),
    (b"icp5", "icon_32x32.png"),
    (b"icp6", "icon_64x64.png"),
    (b"ic07", "icon_128x128.png"),
    (b"ic08", "icon_256x256.png"),
    (b"ic09", "icon_512x512.png"),
    (b"ic10", "icon_1024x1024.png"),
    (b"ic11", "icon_32x32.png"),
    (b"ic12", "icon_64x64.png"),
    (b"ic13", "icon_256x256.png"),
    (b"ic14", "icon_512x512.png"),
]
chunks = []
for ostype, fname in mapping:
    with open(os.path.join(iconset_dir, fname), "rb") as f:
        data = f.read()
    chunks.append(ostype + struct.pack(">I", 8 + len(data)) + data)
body = b"".join(chunks)
with open(out_icns, "wb") as f:
    f.write(b"icns" + struct.pack(">I", 8 + len(body)) + body)
PY

rm -rf "$ICONSET_DIR" "$BASE_PNG"

cat > "${CONTENTS_DIR}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>AulaF75Glow</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.aulaf75.glow</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AULA F75 Glow</string>
    <key>CFBundleDisplayName</key>
    <string>AULA F75 Glow</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.2</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSInputMonitoringUsageDescription</key>
    <string>AULA F75 Glow 需要访问狼蛛 F75 的 USB HID 灯光控制接口以驱动实时灯效（不会记录任何按键输入）。</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>AULA F75 Glow 需要捕获 Mac 系统音频频谱以驱动键盘音乐律动灯效（不使用麦克风，不录制音频）。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>AULA F75 Glow 需要极低分辨率采样屏幕画面主色调以驱动键盘屏幕氛围联动灯效（不保存任何屏幕画面）。</string>
</dict>
</plist>
PLIST

echo "==> Code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done: ${APP_BUNDLE}"

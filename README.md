<div align="center">
  <img src="./docs/icon.png" width="112" height="112" alt="AULA F75 Glow App Icon" />
  <h1>AULA F75 Glow</h1>
  <p><strong>专为狼蛛 AULA F75 打造的原生 macOS 桌面灯光联动工作室</strong></p>
  <p>纯 Swift 6 + SwiftUI 编写 · 约 1.8 MB 零依赖原生应用 · 20 FPS 内存直推（零 Flash 损耗）</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-14.2%2B%20(Apple%20Silicon)-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 14.2+" />
    <img src="https://img.shields.io/badge/Swift-6.0%20%2B%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift 6" />
    <img src="https://img.shields.io/badge/Hardware-AULA%20F75%20(USB%20%2F%202.4G)-00C8FF?style=flat-square" alt="AULA F75" />
    <img src="https://img.shields.io/badge/License-MIT-22C55E?style=flat-square" alt="MIT License" />
  </p>

  <br />
  <img src="./docs/screenshots/01-music-visualizer.png" alt="AULA F75 Glow 音乐律动与 QQ 音乐专辑封面联动" width="92%" />
</div>

---

## ✨ 为什么选择 AULA F75 Glow？

狼蛛 F75 官方驱动仅支持 Windows，而在 macOS 上使用 Electron 封装或第三方跨平台工具往往体积臃肿、缺少深度桌面联动。**AULA F75 Glow** 完全采用 macOS 原生底层框架从零构建：

| 特性维度 | AULA F75 Glow（原生 SwiftUI） | 常规 Windows 驱动 / Electron 方案 |
| :--- | :--- | :--- |
| **应用体积与占用** | **~1.8 MB** 原生二进制，极低 CPU/内存占用 | 200 MB+，后台常驻高内存 |
| **硬件安全性** | **20 FPS 内存直推（`0x06/0x08`）**，零主板 Flash 擦写损耗，退出 1 秒自动恢复原生灯效 | 频繁写入易损耗闪存或状态卡死 |
| **系统音频律动** | 原生 **Core Audio Process Tap** 直采系统输出，**无需 BlackHole 等虚拟声卡、不开麦克风** | 常需安装虚拟声卡或仅支持 Windows |
| **QQ 音乐封面取色** | 被动只读监听 QQ 音乐本地缓存，**后台最小化切歌也能自动提取封面主色调** | 不支持 |
| **屏幕氛围联动** | `ScreenCaptureKit` 32×18 超轻量采样，支持多显示器、分区映射、色温与叠色 | 极少支持 macOS 原生 Ambilight |
| **AI 助手联动** | 原生支持 **Antigravity / Claude Code / Codex CLI / Gemini CLI** 思考流星、12 格实时进度条、完成涟漪与等待确认提醒 | 无 |

---

## 🎯 核心功能与界面预览

### 1. 全盘音乐律动 × QQ 音乐专辑封面取色
- **全键盘铺满算法**：基于 Accelerate `vDSP` 2048 点 FFT，将频谱聚焦到人耳最敏感的 **`50 Hz – 7.5 kHz`** 核心音乐能量区，并按 80 键真实物理坐标全宽重映射，告别右侧高频暗区与顶行点不亮的问题。
- **6 种全盘律动样式**：`全盘·中心对称`、`全宽·均衡频谱`、`全盘·音浪潮汐`、`全盘·热力能量柱`、`全盘·横向音浪`、`全盘·节拍脉冲`，支持调节灵敏度、平滑衰减与全盘底光铺满度。
- **QQ 音乐专辑封面自动联动**：切歌时自动解析专辑封面，经 12 色相聚类与 LED 鲜艳度归一化提取「主色 / 副色 / 高光」三色，平滑过渡到键盘灯光（也可自由切回 `霓虹彩虹` 或 `自定义双色`）。

---

### 2. 屏幕氛围联动（macOS Ambilight）

<div align="center">
  <img src="./docs/screenshots/02-screen-ambient.png" alt="屏幕氛围联动 Ambilight" width="90%" />
</div>

- 通过 `ScreenCaptureKit` 以极低分辨率（`32×18 @ 20 FPS`）实时采样画面，几乎零性能开销，不保存任何画面数据。
- **4 种氛围模式**：
  - **全屏逐区映射**：将屏幕划为 16×6 网格逐键同步，观影与游戏沉浸感拉满；
  - **屏幕底边氛围**：采样显示器底部色带，像真实桌面灯条自然延展到键盘；
  - **画面主色调**：按饱和度与亮度加权提取最具氛围感的主色，统一柔和渲染；
  - **中心焦点色彩**：聚焦画面正中央 40% 区域。
- 支持 **多显示器切换**、**色彩饱和度增强**、**平滑过渡防频闪**、**冷暖色温偏移** 以及 **氛围叠色混合**。

---

### 3. AI 任务联动（Antigravity / Claude Code / Codex / Gemini CLI）

> **全局叠加层设计**：平时你可以照常开启音乐律动或屏幕氛围，AI 开始工作时仅在顶行叠加显示状态，任务完成或需要审批时全盘温柔提醒，随后自动无缝恢复原灯效。

<table>
  <tr>
    <td align="center" width="50%">
      <img src="./docs/screenshots/03-ai-sync-progress.png" alt="AI 任务进度条（数字行 1–= 12 格硬件进度）" />
      <br />
      <sub><strong>任务进度条（Progress 0–100%）</strong>：数字行 <code>1 2 3 4 5 6 7 8 9 0 - =</code> 化身 12 格真实硬件进度条</sub>
    </td>
    <td align="center" width="50%">
      <img src="./docs/screenshots/04-ai-sync-working.png" alt="AI 思考执行中（顶行往返流星 + 左右品牌呼吸边框）" />
      <br />
      <sub><strong>思考 / 执行中（Working）</strong>：顶行 <code>Esc–F12</code> 高对比往返流星 + 左右双侧品牌色呼吸边框</sub>
    </td>
  </tr>
</table>

- **5 种 AI 任务状态**：
  - `working`（思考 / 执行中）：顶行高对比往返流星 + 左右边框随 AI 品牌色呼吸脉冲；
  - `progress`（任务进度 `0–100%`）：数字行 `1–=` 逐键亮起，末端呼吸闪烁；
  - `done`（任务完成）：整盘从中心绽放 2 轮翡翠绿 + 品牌色完成涟漪，默认 4 秒后自动淡回原灯效；
  - `waiting`（等待审批 / 确认）：四周琥珀金温和呼吸，提醒切回窗口确认；
  - `error`（执行报错）：警示红急促双闪。
- **应用内一键接入**：点击按钮自动写入 **Antigravity Hooks**（`~/.gemini/config/hooks.json`，支持思考流星、`update_steps` 自动驱动 12 格进度条、`ask_question` 琥珀金等待提醒与完成/报错自动响应）、**Claude Code Hooks**（`~/.claude/settings.json`）、**Codex CLI**（`~/.codex/config.toml`）、**Gemini CLI Hooks**（`~/.gemini/settings.json`），并安装命令行工具 `~/.local/bin/aula-f75-glow`（直连本机端口，不受系统代理干扰）。

---

### 4. 单键涂色 · 流光灯效 · 输入法联动 · 板载硬件灯光

<div align="center">
  <img src="./docs/screenshots/05-per-key-custom.png" alt="单键自定义涂色与可视化 F75 画布" width="90%" />
</div>

- **可视化 F75 交互画布**：还原 80 键布局与右上角金属旋钮，支持点击/拖动连续涂色、按住 `⇧ Shift` / `⌘ Command` 框选批量改色、切换不同 F75 批次的右侧四键丝印，内置「电竞 WASD / 编程分区 / 落日渐变」一键预设。
- **6 种实时流光灯效**：纯色常亮、双色流光渐变（可调角度与流动）、柔和呼吸、极光漫游、彩虹波浪、暖炉余烬，支持独立 LED 伽马曲线调校。
- **输入法色彩联动**：监听 macOS 中英文输入法切换自动变色（可选全盘变色或仅高亮功能键区），告别打错中英文。
- **板载硬件灯光读写**：仅在 USB 有线模式下开放，严格校验 128 字节配置页末尾 `5A A5` 魔数、白名单偏移写入并回读验证，安全修改键盘 Flash 内置灯效、亮度、速度、配色与背光休眠时间。
- **菜单栏常驻 & Fn 通道释放**：关闭主窗口后自动在菜单栏后台运行；内置「Fn（3.5 秒）」一键释放通道，方便使用 `Fn+B` 查看电量等键盘原生快捷键。

---

## 🚀 快速开始

### 系统与硬件要求
- **系统**：macOS 14.2 及以上（Apple Silicon，需安装 Xcode Command Line Tools）
- **键盘**：**AULA F75（狼蛛 F75）**
  - USB 有线连接（`VID 0x258A / PID 0x010C`）：支持全部功能（20 FPS 全彩直推 + 板载灯光读写）
  - 2.4 GHz 接收器（`VID 0x3554 / PID 0xFA09`）：支持实时灯光流推送

### 从源码编译并打包 `.app`

```bash
git clone <your-repo-url> AulaF75Glow
cd AulaF75Glow
chmod +x build.sh
./build.sh
```

构建完成后会在上级目录生成已签名的 `AulaF75Glow.app`（约 1.8 MB），将其拖入 `/Applications`（应用程序）目录即可双击启动或通过 Spotlight 搜索打开。

### 首次运行权限说明

由于 macOS 隐私保护机制，请按需在 **「系统设置 → 隐私与安全性」** 中为 `AULA F75 Glow` 开启权限（应用内置一键跳转引导）：

| 系统权限项 | 用途说明 | 隐私承诺 |
| :--- | :--- | :--- |
| **输入监控**（必需） | 狼蛛 F75 的 RGB 灯控通道与按键共用 USB 接口 1，macOS 需要此权限才允许打开 HID 通道发送灯效帧 | **绝不监听或记录任何按键输入** |
| **录屏与系统录音**（按需） | 音乐律动直采系统音频输出；屏幕氛围采集 32×18 极低分辨率画面色块 | **不开启麦克风，不录制音频或保存任何画面** |

> **本地重编译小提示**：本地构建默认使用临时签名（ad-hoc）。如果你修改代码后重新执行 `./build.sh`，macOS 可能会把旧指纹留在权限列表里——只需在对应权限列表中选中旧条目点左下角 **`-`（减号）删除**，再点 **`+`** 重新添加新的 `AulaF75Glow.app` 并重启即可。

---

## 🤖 AI 联动 API 与 CLI 使用指南

应用启动后会在本机回环地址监听 **`http://127.0.0.1:17575`**（不对外网暴露，无通配 CORS），同时支持状态文件监听 `~/.aula-f75-glow/ai_status.json`。

### 方式一：使用内置命令行工具 `aula-f75-glow`
在应用的 **「AI 联动」** 页点击 **「安装 aula-f75-glow 命令」** 后即可直接调用：

```bash
# 标记 AI 开始思考 / 执行
~/.local/bin/aula-f75-glow working gemini

# 更新实时任务进度（数字行 1–= 自动亮起 75%）
~/.local/bin/aula-f75-glow progress claude 75 "重构核心模块"

# 触发任务完成涟漪（默认 4 秒后自动切回原灯效）
~/.local/bin/aula-f75-glow done codex

# 等待人工确认 / 审批（琥珀金呼吸提醒）
~/.local/bin/aula-f75-glow waiting claude

# 触发异常报错双闪
~/.local/bin/aula-f75-glow error custom

# 手动清除当前 AI 叠加提醒
~/.local/bin/aula-f75-glow clear
```

### 方式二：直接调用本地 HTTP 接口

```bash
# GET 快速触发
curl "http://127.0.0.1:17575/ai?agent=gemini&state=done&duration=4"

# POST JSON 触发进度条
curl -X POST http://127.0.0.1:17575/ai \
  -H "Content-Type: application/json" \
  -d '{"agent":"claude","state":"progress","progress":68,"title":"运行单元测试"}'

# 清除当前状态
curl "http://127.0.0.1:17575/ai/clear"
```

支持的字段：
- `agent`：`gemini` | `claude` | `codex` | `custom`
- `state`：`working` | `progress` | `waiting` | `done` | `error` | `clear`
- `progress`：`0`–`100`（`progress` 状态下有效）
- `duration`：持续秒数（可选；`done` 默认读取应用内设置的持续时间）

---

## 🏗️ 项目结构

```text
AulaF75Glow/
├── Package.swift                             # Swift Package 描述（macOS 14+）
├── build.sh                                  # 一键编译、生成 .icns 图标、打包与签名脚本
├── docs/
│   ├── icon.png                              # 应用图标
│   └── screenshots/                          # 宣传界面截图
└── Sources/AulaF75Glow/
    ├── AulaF75GlowApp.swift                  # 应用入口、主窗口与菜单栏 MenuBarExtra
    ├── ContentView.swift                     # 原生 macOS NavigationSplitView 工作室界面
    ├── KeyboardCanvasView.swift              # 80 键 AULA F75 交互画布（支持涂色、框选与旋钮）
    ├── LightingEngine.swift                  # 20 FPS 渲染主引擎、各模式着色器与 AI 叠加合成器
    ├── F75Protocol.swift                     # AULA F75 有线 (0x06/0x08) 与 2.4G (0x13/0x88) 协议实现
    ├── F75HIDController.swift                # IOKit HID 通信、热插拔检测、唤醒自动重连与 TCC 校验
    ├── AudioReactiveEngine.swift             # Core Audio Process Tap + ScreenCaptureKit 回退 + vDSP FFT
    ├── QQMusicArtworkMonitor.swift           # QQ 音乐本地缓存只读监控与 12 色相聚类封面取色
    ├── ScreenAmbientEngine.swift             # ScreenCaptureKit 32×18 屏幕氛围采样引擎
    ├── AISyncEngine.swift                    # 127.0.0.1:17575 HTTP 服务、文件监听与 AI Hook 安装器
    └── Models.swift                          # RGB/HSV 色彩算法、AULA F75 键位坐标与持久化配置
```

---

## ❓ 常见问题

<details>
<summary><strong>1. 实时联动会损耗键盘主板的 Flash 寿命吗？</strong></summary>
<p>不会。所有实时模式（音乐律动、屏幕氛围、AI 联动、流光灯效、单键涂色、输入法联动）均通过指令 <code>0x06 / 0x08</code> 将 RGB 帧直接写入主控易失性 RAM，完全不擦写 Flash。暂停或退出应用约 1 秒后键盘自动恢复原本保存的灯效。</p>
</details>

<details>
<summary><strong>2. 为什么已经开了「输入监控」，但仍提示无权限或写灯失败？</strong></summary>
<p>如果此前你安装并授权过旧版构建，重新编译后的 ad-hoc 签名指纹会发生变化。macOS 虽然仍把开关显示为打开状态，但底层会拦截新签名。请先退出应用，在「系统设置 → 隐私与安全性 → 输入监控」中选中旧条目点击 <code>-</code> 减号彻底删除，再点 <code>+</code> 重新添加 <code>/Applications/AulaF75Glow.app</code> 并重启即可。</p>
</details>

<details>
<summary><strong>3. 开启实时灯效后，如何用 <code>Fn + B</code> 查看键盘电量？</strong></summary>
<p>由于 <code>Fn</code> 组合键由键盘主控在内部处理，实时推帧期间会覆盖电量灯效。点击侧边栏左下角或顶部菜单栏里的 <strong>「Fn」</strong> 按钮，应用会临时停止推帧 3.5 秒，期间可正常使用 <code>Fn + B</code> 查看电量。</p>
</details>

<details>
<summary><strong>4. QQ 音乐没有切歌或封面颜色没更新？</strong></summary>
<p>请确认正在使用 macOS 原生版 QQ 音乐（<code>com.tencent.QQMusicMac</code>）播放歌曲。切歌后通常在 1–2 秒内自动提取新封面并平滑过渡；也可以在「音乐律动」页点击 <strong>「刷新封面」</strong> 立即重读。</p>
</details>

---

## 🙏 致谢与声明

- AULA F75（Sinowealth `0x258A:0x010C` / 2.4 GHz `0x3554:0xFA09`）HID 通信协议参考自开源社区（OpenRGB `SinowealthKeyboard10cController` 与相关 AULA F75 社区协议研究）。
- 本项目为独立开源工具，与狼蛛（AULA）及腾讯 QQ 音乐无任何官方关联。

## 📄 License

本项目基于 [MIT License](./LICENSE) 开源。

# ElevenSpoken for macOS

[![Platform](https://img.shields.io/badge/macOS-13.0%2B-000000?style=flat-square&logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org/)
[![Engine](https://img.shields.io/badge/Engine-ElevenLabs%20Scribe-111111?style=flat-square)](https://elevenlabs.io/speech-to-text)
[![App](https://img.shields.io/badge/Architecture-Native%20AppKit%20%2B%20SwiftUI-0A84FF?style=flat-square)](./ElevenSpokenApp.swift)

专为 macOS 设计的极简轻量级全局语音输入工具，交互体验灵感源自 **Spokenly**。调用 **ElevenLabs Scribe STT** 模型 API 实现高精度中英文及多语言语音转写，并通过全局快捷键与浮动毛玻璃胶囊（HUD），将识别结果直接键入任意应用的光标所在处。

> **🔐 安全提示**：本开源仓库**不包含任何预设的 API Key**。ElevenLabs API Key 默认留空，首次使用前请在应用「偏好设置」中填入您自己的密钥。

---

## 🌟 核心特性

- **灵动毛玻璃浮动胶囊（HUD）**：录音、转写与结果反馈悬浮于屏幕底部上方，不抢占当前输入框焦点，实时呈现音波脉冲与录音计时。
- **双右侧单键极速触发**：
  - 默认 **右侧 `Command (⌘)`**：语音原文识别并自动键入。
  - 默认 **右侧 `Option (⌥)`**：语音识别后自动翻译为英文并键入。
  - 同时支持**长按说话松手即输入**（按住 ≥ 0.45 秒）与**轻按切换启停**两种手势，亦可在设置中切换为 `⌥ Space`、`⌃ Space`、`⌘⇧ Space` 或 `F8`。
- **任意应用自动键入**：转写完成后自动写入剪贴板并模拟 `Cmd + V` 贴入微信、飞书、Obsidian、VS Code、终端、浏览器等当前光标位置；未开启辅助功能权限时自动保留到剪贴板。
- **语音文本智能清洗**：请求中关闭音频事件标注（`tag_audio_events = false`），并在客户端自动过滤 `[音乐]`、`(提示音)` 等环境音标注及首尾残余多余标点。
- **纯原生零依赖架构**：纯 Swift（`SwiftUI` + `AppKit` + `Carbon` + `AVFoundation` + `ApplicationServices`）编译，无需 Python 或第三方依赖库；常驻顶部菜单栏，不占 Dock 栏图标。
- **本地历史记录**：自动保存最近 50 条语音输入记录，点击菜单栏波形图标即可查看最近 6 条并一键复制。
- **本地隐私保护**：API Key 仅保存在本机 `UserDefaults` 或环境变量中；每次录音生成的临时音频会在转写完成后自动删除。

---

## 🚀 快速开始（源码编译）

### 环境要求

- **系统版本**：macOS 13.0 (Ventura) 及以上
- **编译工具**：已安装 Xcode 或 Xcode Command Line Tools（`xcode-select --install`）
- **API 密钥**：一个有效的 [ElevenLabs API Key](https://elevenlabs.io/app/settings/api-keys)

### 1. 克隆仓库并构建

```bash
git clone https://github.com/kinson5/ElevenSpoken.git
cd ElevenSpoken
chmod +x build.sh
./build.sh
```

编译脚本会使用 `swiftc` 生成原生应用包 `ElevenSpoken.app` 并执行本地自签名。

### 2. 启动应用

```bash
open ElevenSpoken.app
```

您也可以将生成的 `ElevenSpoken.app` 拖入 `/Applications` 文件夹以便日常启动使用。启动后，屏幕右上角菜单栏会出现波形图标 `waveform`。

---

## 🔑 配置 API Key（需自行填写）

出于安全考虑，软件内不附带任何密钥，首次录音前请按以下任一方式配置您的 ElevenLabs API Key：

### 方式一：通过偏好设置界面填写（推荐）

1. 点击顶部菜单栏中的 **波形图标** → 选择 **「⚙️ 偏好设置...」**（首次未填 Key 直接按录音热键也会自动弹出提示并打开设置窗口）。
2. 在 **「ElevenLabs API 配置」** 中粘贴您的 API Key（以 `sk_` 开头）。
3. 点击 **「测试 API 连接」** 验证可用性，也可点击旁边的 **「获取 API Key ↗」** 前往 ElevenLabs 控制台创建密钥。
4. 按需选择转写模型：
   - `scribe_v1`（多语言支持，推荐）
   - `scribe_v1_base`（基础版）

### 方式二：通过环境变量传入

```bash
export ELEVENLABS_API_KEY="sk_your_api_key_here"
open ElevenSpoken.app
```

> **💡 关于右 `⌥` 英译输入模式**：默认会优先调用本机配置的硅基流动（SiliconFlow）`Qwen/Qwen2.5-7B-Instruct` 进行流畅英译，若未配置则自动回退到免 Key 的 MyMemory 公共翻译接口。如需使用硅基流动翻译，可在终端运行：
> ```bash
> defaults write com.gemini.ElevenSpoken SiliconFlow_API_KEY "your_siliconflow_api_key"
> ```

---

## ⌨️ 快捷键与操作指南

| 触发方式 | 按键动作 | 功能说明 |
| :--- | :--- | :--- |
| **🎙️ 原文语音输入** | **右 `Command (⌘)`** | 识别所说语言原文并自动键入光标处 |
| **🌐 语音英译输入** | **右 `Option (⌥)`** | 识别语音后自动翻译为英文并键入光标处 |
| **💡 长按说话（Push-to-Talk）** | 按住热键说话（≥ 0.45s），说完松开 | 松手瞬间立即停止录音、转写并自动键入 |
| **🔄 轻按切换（Toggle）** | 轻按一下开始，说完再轻按一下结束 | 适合较长段落口述，无需一直按住按键 |
| **⚙️ 自定义组合键** | 偏好设置 → 全局唤醒快捷键 | 支持仅右 `⌘`、`⌥ Space`、`⌃ Space`、`⌘⇧ Space`、`F8` |

---

## 🔐 系统权限说明

为保证正常录音与自动键入，首次使用请在 macOS 中授予以下权限：

1. **麦克风权限（Microphone）**
   - 用途：录制语音音频。
   - 开启方式：首次触发录音时在系统弹窗点击 **「好 / 允许」**，或在 **系统设置 → 隐私与安全性 → 麦克风** 中勾选 `ElevenSpoken`。
2. **辅助功能权限（Accessibility）**
   - 用途：转写完成后自动模拟 `Cmd + V` 将文本键入当前光标位置。
   - 开启方式：**系统设置 → 隐私与安全性 → 辅助功能**，添加或勾选 `ElevenSpoken`。
   - *注：若暂不授予辅助功能权限，软件仍会将结果自动复制到剪贴板，手动按 `Cmd + V` 即可粘贴。*

---

## 🛠️ 项目源码结构

```text
ElevenSpoken/
├── ElevenSpokenApp.swift   # 应用入口、菜单栏控制器与 SwiftUI 偏好设置界面
├── ElevenLabsClient.swift  # ElevenLabs Scribe STT API 客户端与文本清洗
├── Translator.swift        # 语音英译模块（SiliconFlow Qwen / MyMemory 回退）
├── HotKeyManager.swift     # Carbon 全局快捷键与右侧修饰键按压/长按监听
├── AudioRecorder.swift     # AVFoundation 16kHz AAC 麦克风录音与音量波形采集
├── FloatingHUD.swift       # 非激活态毛玻璃浮动胶囊 HUD 面板
├── TextInjector.swift      # 剪贴板写入、Cmd+V 粘贴事件模拟与提示音播放
├── HistoryStore.swift      # 本地最近 50 条语音输入历史持久化存储
├── Info.plist              # 应用 Bundle 配置、Menu Bar 模式与麦克风权限描述
├── build.sh                # 零依赖 Swift 6 原生编译打包脚本
├── AppIcon.icns            # 应用图标资源
└── start_tone.wav          # 开始录音提示音
```

---

## ❓ 常见问题

- **Q：自行编译的 `ElevenSpoken.app` 无法打开或提示来自身份不明开发者怎么办？**
  `build.sh` 已内置本地自签名（`codesign --force --deep -s -`）。若从其它位置迁移后被 Gatekeeper 拦截，可执行 `xattr -cr ElevenSpoken.app` 后再打开。
- **Q：重新运行 `./build.sh` 编译后，自动粘贴失效了怎么办？**
  由于采用本地自签名，每次重新编译会刷新签名标识。请在 **系统设置 → 隐私与安全性 → 辅助功能** 中将旧的 `ElevenSpoken` 移出（`-`）后再重新勾选授权即可。

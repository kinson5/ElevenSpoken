#!/bin/bash
# ----------------------------------------------------------
# 构建 Native macOS ElevenSpoken 语音输入法 (.app)
# ----------------------------------------------------------

set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
cd "$DIR"

APP_NAME="ElevenSpoken"
BUNDLE="${APP_NAME}.app"

echo "🔨 正在使用 macOS 原生 Swift 编译器 (swiftc) 编译 ${APP_NAME}..."

# 1. 创建 App Bundle 目录结构
rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS"
mkdir -p "${BUNDLE}/Contents/Resources"
mkdir -p .module_cache

# 2. 拷贝 Info.plist
cp Info.plist "${BUNDLE}/Contents/Info.plist"

# 3. 拷贝应用图标与提示音到 Resources
if [ -f "AppIcon.icns" ]; then
    cp "AppIcon.icns" "${BUNDLE}/Contents/Resources/AppIcon.icns"
fi

if [ -f "start_tone.wav" ]; then
    cp "start_tone.wav" "${BUNDLE}/Contents/Resources/start_tone.wav"
fi

# 4. 编译 Swift 源码
swiftc -O -parse-as-library \
    -module-cache-path ./.module_cache \
    -framework Carbon \
    -framework AppKit \
    -framework SwiftUI \
    -framework AVFoundation \
    -framework ApplicationServices \
    ElevenLabsClient.swift \
    Translator.swift \
    AudioRecorder.swift \
    HotKeyManager.swift \
    TextInjector.swift \
    HistoryStore.swift \
    FloatingHUD.swift \
    ElevenSpokenApp.swift \
    -o "${BUNDLE}/Contents/MacOS/${APP_NAME}"

chmod +x "${BUNDLE}/Contents/MacOS/${APP_NAME}"

# 5. 清除扩展属性并使用本地签名封包，确保 macOS TCC 权限唯一稳定识别
xattr -cr "${BUNDLE}"
codesign --force --deep -s - "${BUNDLE}"

echo "============================================================"
echo "✅ 成功构建 macOS 原生语音输入应用: ${DIR}/${BUNDLE}"
echo "🚀 可以直接运行: open ${DIR}/${BUNDLE}"
echo "============================================================"

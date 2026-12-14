#!/bin/bash
# 编译并打包成 build/AgentDock.app
set -euo pipefail
cd "$(dirname "$0")/.."

# UNIVERSAL=1：同时编 Apple 芯片和 Intel（发布用）；默认只编本机架构，快
if [ "${UNIVERSAL:-0}" = "1" ]; then
  # 分别编两个架构再合并（只装了 Command Line Tools 也能用）
  # 两个架构各用独立的构建目录，避免缓存互相干扰
  BINS=()
  for T in arm64-apple-macosx14.0 x86_64-apple-macosx14.0; do
    swift build -c release --triple "$T" --scratch-path ".build/u-${T%%-*}"
    BINS+=("$(swift build -c release --triple "$T" --scratch-path ".build/u-${T%%-*}" --show-bin-path)/AgentDock")
  done
  BIN=.build/AgentDock-universal
  lipo -create -output "$BIN" "${BINS[@]}"
else
  swift build -c release
  BIN=.build/release/AgentDock
fi

APP="build/AgentDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AgentDock"
[ -f Resources/AppIcon.icns ] || { echo "缺少 Resources/AppIcon.icns（来自 docs/brand 品牌包）"; exit 1; }
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.agentdock</string>
  <key>CFBundleName</key><string>AgentDock</string>
  <key>CFBundleDisplayName</key><string>Agent 监控</string>
  <key>CFBundleExecutable</key><string>AgentDock</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.3.1</string>
  <key>CFBundleVersion</key><string>9</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>local.agentdock.connect</string>
      <key>CFBundleURLSchemes</key><array><string>agentdock</string></array>
    </dict>
  </array>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "已生成 $(pwd)/$APP"

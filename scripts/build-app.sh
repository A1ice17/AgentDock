#!/bin/bash
# 编译并打包成 build/AgentDock.app
set -euo pipefail
cd "$(dirname "$0")/.."

# UNIVERSAL=1：同时编 Apple 芯片和 Intel（发布用）；默认只编本机架构，快
if [ "${UNIVERSAL:-0}" = "1" ]; then
  # 分别编两个架构再合并（只装了 Command Line Tools 也能用）
  swift build -c release --triple arm64-apple-macosx14.0
  swift build -c release --triple x86_64-apple-macosx14.0
  BIN=.build/AgentDock-universal
  lipo -create -output "$BIN" .build/arm64-apple-macosx/release/AgentDock .build/x86_64-apple-macosx/release/AgentDock
else
  swift build -c release
  BIN=.build/release/AgentDock
fi

APP="build/AgentDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AgentDock"
[ -f Resources/AppIcon.icns ] || bash scripts/make-icon.sh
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
  <key>CFBundleShortVersionString</key><string>0.2.0</string>
  <key>CFBundleVersion</key><string>2</string>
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

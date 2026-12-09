#!/bin/bash
# 编译并打包成 build/AgentDock.app
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP="build/AgentDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AgentDock "$APP/Contents/MacOS/AgentDock"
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
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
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

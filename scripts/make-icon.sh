#!/bin/bash
# 重新生成 Resources/AppIcon.icns（改了 Logo.swift 或图标设计时运行一次）
set -euo pipefail
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
swiftc -parse-as-library -o "$TMP/make-icon" scripts/make-icon.swift Sources/AgentDock/Logo.swift
"$TMP/make-icon" "$TMP/AppIcon.iconset"
mkdir -p Resources
iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
cp "$TMP/AppIcon.iconset/icon_512x512@2x.png" Resources/AppIcon-1024.png
rm -rf "$TMP"
echo "已生成 $(pwd)/Resources/AppIcon.icns"

#!/bin/bash
# AgentDock 一键安装（macOS）—— 人可以运行，AI agent 也可以代你运行。
#
#   curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash -s -- --connect auto --mcp
#
# 参数：
#   --connect none|auto|claude,codex,...   接入哪些 agent（默认 none：只安装，打开后在引导里选）
#                                          auto = 本机已安装的全部 agent
#   --mcp                                  同时接入进度汇报工具（report_progress）
#   --dir <目录>                            安装到哪里（默认 /Applications，没有写权限就用 ~/Applications）
#   --version <标签>                        安装指定版本，例如 v0.2.0（默认最新版）
#   --from <zip>                           用本地的安装包，不下载
#   --no-open                              装完不打开
#
# 修改 agent 的配置前，AgentDock 会先备份（文件名后缀 .agentdock-backup-<时间>），断开时会恢复。
set -euo pipefail

REPO="A1ice17/AgentDock"
ASSET="AgentDock-macos-universal.zip"
CONNECT="none"; MCP=0; OPEN=1; DIR=""; VERSION=""; FROM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --connect) CONNECT="${2:-}"; shift 2 ;;
    --mcp) MCP=1; shift ;;
    --no-open) OPEN=0; shift ;;
    --dir) DIR="${2:-}"; shift 2 ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --from) FROM="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,18p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "未知参数：$1" >&2; exit 2 ;;
  esac
done

say() { printf '\033[1m==>\033[0m %s\n' "$*"; }
die() { printf '\033[31m错误：\033[0m%s\n' "$*" >&2; exit 1; }

[ "$(uname -s)" = "Darwin" ] || die "这个脚本只用于 macOS。Windows 请用 scripts/install.ps1。"
MAJOR=$(sw_vers -productVersion | cut -d. -f1)
[ "$MAJOR" -ge 14 ] || die "需要 macOS 14 或更高版本（当前 $(sw_vers -productVersion)）。"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# 1. 下载：装了 gh 并已登录就用 gh（私有仓库也能下），否则走公开下载地址
if [ -n "$FROM" ]; then
  [ -f "$FROM" ] || die "找不到 $FROM"
  cp "$FROM" "$TMP/$ASSET"
elif say "下载 AgentDock ${VERSION:-（最新版）}" && command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1 \
   && gh release download ${VERSION:+"$VERSION"} --repo "$REPO" --pattern "$ASSET" --dir "$TMP" >/dev/null 2>&1; then
  :
else
  if [ -n "$VERSION" ]; then URL="https://github.com/$REPO/releases/download/$VERSION/$ASSET"
  else URL="https://github.com/$REPO/releases/latest/download/$ASSET"; fi
  curl -fsSL "$URL" -o "$TMP/$ASSET" || die "下载失败：$URL
如果仓库是私有的，先安装 GitHub CLI 并登录（brew install gh && gh auth login），再运行一次。"
fi

# 2. 安装
if [ -z "$DIR" ]; then
  if [ -w /Applications ]; then DIR=/Applications; else DIR="$HOME/Applications"; fi
fi
mkdir -p "$DIR"
APP="$DIR/AgentDock.app"
ditto -x -k "$TMP/$ASSET" "$TMP/unzip"
[ -d "$TMP/unzip/AgentDock.app" ] || die "安装包里没有 AgentDock.app"
# 只退出界面那个进程；agent 启动的进度汇报进程（--mcp）不动
osascript -e 'tell application id "local.agentdock" to quit' >/dev/null 2>&1 || true
sleep 1
rm -rf "$APP"
ditto "$TMP/unzip/AgentDock.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
BIN="$APP/Contents/MacOS/AgentDock"
say "已安装到 ${APP}（$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")）"

# 3. 接入 agent
STATUS=$("$BIN" --status 2>/dev/null || true)
case "$CONNECT" in
  none|"") LIST="" ;;
  auto) LIST=$(printf '%s\n' "$STATUS" | awk -F'\t' '$2=="installed=true"{print $1}' | paste -sd, -) ;;
  *) LIST="$CONNECT" ;;
esac
if [ -n "$LIST" ]; then
  IFS=',' read -r -a AGENTS <<< "$LIST"
  for a in "${AGENTS[@]}"; do
    a=$(echo "$a" | tr -d ' ')
    [ -n "$a" ] || continue
    say "接入 $a"
    "$BIN" --connect "$a" || echo "  （$a 的会话状态接入失败，见上面的提示）"
    if [ "$MCP" = 1 ]; then "$BIN" --connect-mcp "$a" || echo "  （$a 的进度汇报接入失败）"; fi
  done
  # 已经用命令行接好了，就不再弹欢迎引导
  defaults write local.agentdock onboarded -bool true
fi

# 4. 打开
if [ "$OPEN" = 1 ]; then open "$APP"; fi

echo
say "当前状态"
"$BIN" --status 2>/dev/null | awk -F'\t' '{printf "  %-12s %-16s %-12s %s\n", $1, $2, $3, $4}'
echo
if [ -n "$LIST" ]; then
  echo "完成。已接入的 agent 需要完全退出再重新打开，才会开始向 AgentDock 汇报。"
else
  echo "完成。打开 AgentDock 后会有欢迎引导，帮你选择要接入的 agent。"
fi

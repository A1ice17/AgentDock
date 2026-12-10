#!/bin/bash
# AgentDock hook：把各家 agent 的 hook 事件转发给本机的 AgentDock。
# 用法：agentdock-hook.sh <agent>   agent = claude | codex | gemini | kimi | qwen | workbuddy | zcode | cursor | copilot …
# 设计原则：永远不阻塞、不影响 agent 的正常流程；除了 Cursor 要求的空回复，不输出任何东西。
# AgentDock 没在运行时，curl 会在 1 秒内静默失败。

agent="${1:-claude}"
payload="$(cat)"
term="${__CFBundleIdentifier:-$TERM_PROGRAM}"

# 权限请求（Claude Code / Codex / Qwen Code / WorkBuddy / ZCode）：挂着等你在 AgentDock 里点「批准 / 拒绝」，最多 30 秒。
# 没点、点了「去终端处理」、或 AgentDock 没开，都不输出任何东西，照常在终端里问你。
case "$agent" in claude|codex|qwen|workbuddy|zcode)
  if printf '%s' "$payload" | grep -q '"hook_event_name" *: *"PermissionRequest"'; then
    printf '%s' "$payload" | curl -s -m 35 \
      -X POST -H 'Content-Type: application/json' \
      -H "X-AgentDock-Term: ${term}" \
      -H "X-AgentDock-Agent: ${agent}" \
      --data-binary @- \
      http://127.0.0.1:47321/decide 2>/dev/null &
    pid=$!
    # 你在 agent 自己的界面里先批准 / 拒绝了，agent 会停掉这个 hook：连 curl 一起停，AgentDock 才知道该收起弹窗
    trap 'kill "$pid" 2>/dev/null; exit 0' TERM INT HUP
    wait "$pid"
    exit 0
  fi
esac

printf '%s' "$payload" | curl -s -m 1 -o /dev/null \
  -X POST -H 'Content-Type: application/json' \
  -H "X-AgentDock-Term: ${term}" \
  -H "X-AgentDock-Agent: ${agent}" \
  --data-binary @- \
  http://127.0.0.1:47321/event >/dev/null 2>&1 &

# Cursor 要求 hook 在标准输出回一个 JSON；回空对象表示「照常继续」
if [ "$agent" = cursor ]; then
  if printf '%s' "$payload" | grep -q '"hook_event_name" *: *"beforeSubmitPrompt"'; then
    echo '{"continue":true}'
  else
    echo '{}'
  fi
fi

exit 0


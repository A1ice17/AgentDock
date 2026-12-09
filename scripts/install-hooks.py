#!/usr/bin/env python3
"""把 AgentDock 接入 Claude Code（或断开）。

用法：
  python3 scripts/install-hooks.py              # 预览将要做的改动，不写文件
  python3 scripts/install-hooks.py --apply      # 接入
  python3 scripts/install-hooks.py --uninstall  # 断开

接入会：
  1. 把 hooks/agentdock-hook.sh 复制到 ~/.agentdock/agentdock-hook.sh
  2. 备份 ~/.claude/settings.json，然后为 8 个事件各加一条 hook，指向上面的脚本
只会增删带 agentdock-hook 标记的条目，你自己的其他 hook 不受影响。
"""
import json
import os
import shutil
import sys
import time
from pathlib import Path

EVENTS = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
          "PermissionRequest", "Notification", "Stop", "SessionEnd"]
TOOL_EVENTS = {"PreToolUse", "PostToolUse", "PermissionRequest"}
MARK = "agentdock-hook"

repo = Path(__file__).resolve().parent.parent
config_dir = Path(os.environ.get("CLAUDE_CONFIG_DIR", Path.home() / ".claude"))
settings_path = config_dir / "settings.json"
hook_dst = Path.home() / ".agentdock" / "agentdock-hook.sh"


def strip_ours(hooks: dict) -> dict:
    cleaned = {}
    for event, groups in hooks.items():
        kept = []
        for group in groups:
            inner = [h for h in group.get("hooks", []) if MARK not in h.get("command", "")]
            if inner:
                kept.append({**group, "hooks": inner})
        if kept:
            cleaned[event] = kept
    return cleaned


def main() -> None:
    apply = "--apply" in sys.argv
    uninstall = "--uninstall" in sys.argv

    settings = json.loads(settings_path.read_text()) if settings_path.exists() else {}
    hooks = strip_ours(settings.get("hooks", {}))

    if not uninstall:
        for event in EVENTS:
            group = {"hooks": [{"type": "command", "command": str(hook_dst), "timeout": 5}]}
            if event in TOOL_EVENTS:
                group = {"matcher": "*", **group}
            hooks.setdefault(event, []).append(group)

    new_settings = dict(settings)
    if hooks:
        new_settings["hooks"] = hooks
    else:
        new_settings.pop("hooks", None)

    action = "断开" if uninstall else "接入"
    print(f"将{action} AgentDock：")
    print(f"  设置文件：{settings_path}")
    if not uninstall:
        print(f"  hook 脚本：{hook_dst}")
        print(f"  事件：{', '.join(EVENTS)}")

    if not (apply or uninstall):
        print("\n这是预览，没有写入任何文件。确认后加 --apply 运行。")
        return

    if settings_path.exists():
        backup = settings_path.with_name(f"settings.json.agentdock-backup-{int(time.time())}")
        shutil.copy2(settings_path, backup)
        print(f"  已备份原设置到：{backup}")

    if not uninstall:
        hook_dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(repo / "hooks" / "agentdock-hook.sh", hook_dst)
        hook_dst.chmod(0o755)

    settings_path.parent.mkdir(parents=True, exist_ok=True)
    settings_path.write_text(json.dumps(new_settings, indent=2, ensure_ascii=False) + "\n")
    print(f"完成。新开的 claude 会话会开始向 AgentDock 汇报。")


if __name__ == "__main__":
    main()

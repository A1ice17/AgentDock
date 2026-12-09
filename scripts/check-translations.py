#!/usr/bin/env python3
"""检查界面文字的翻译是否齐全。

源码里界面文字都写成 L("中文原文")，英文 / 日文在 Sources/AgentDock/Translations.swift。
这个脚本列出还没有翻译的 key，以及表里已经没人用的 key。

用法：python3 scripts/check-translations.py
"""
import glob
import re
import sys

KEY = re.compile(r'\bL\("((?:[^"\\]|\\.)*)"')
ROW = re.compile(r'^\s*"((?:[^"\\]|\\.)*)": \(', re.M)

used = []
for path in sorted(glob.glob("Sources/AgentDock/*.swift")):
    if path.endswith("Translations.swift"):
        continue
    used += KEY.findall(open(path, encoding="utf-8").read())
used = list(dict.fromkeys(used))
table = set(ROW.findall(open("Sources/AgentDock/Translations.swift", encoding="utf-8").read()))

missing = [k for k in used if k not in table]
unused = sorted(table - set(used))
print(f"界面文字 {len(used)} 条，已翻译 {len(used) - len(missing)} 条")
for k in missing:
    print("  缺翻译：", k)
for k in unused:
    print("  没在用：", k)
sys.exit(1 if missing else 0)

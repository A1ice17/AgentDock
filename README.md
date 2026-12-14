<p align="center"><img src="Resources/AppIcon-1024.png" width="128" alt="AgentDock 图标"></p>

<h1 align="center">AgentDock</h1>

<p align="center">macOS 菜单栏 / Windows 托盘小组件：一眼看清本机所有 AI 编程 agent 的状态<br>谁在工作、做到哪了、谁在等你批准</p>

<p align="center">中文 · <a href="README.en.md">English</a> · <a href="README.ja.md">日本語</a></p>

<p align="center"><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4"><img src="docs/reel.webp" width="800" alt="AgentDock 宣传片预览"></a><br><sub><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4">▶ 点击观看高清完整版（34 秒 MP4）</a></sub></p>

---

同时开着好几个 Claude Code、Codex、Gemini CLI……的会话时，很难知道哪个在等你确认、哪个已经干完了。AgentDock 把它们汇总在菜单栏和一个置顶小浮窗里：

- **需要你**：香槟色高亮 + 菜单栏图标跳动 + 弹窗 + 提示音，部分 agent 可以直接在弹窗里点「批准 / 拒绝」
- **工作中**：白色，卡片底部一条细进度条跟着步数往前走，显示正在做的步骤
- **完成**：一条小横幅，4 秒后自动消失
- 点任何一张卡片，跳回这个会话所在的终端

一切只在本机运行：agent 通过 hook 把事件发到 `127.0.0.1:47321`，不联网、不上传任何数据。

## 支持的 agent

| Agent | 会话状态 | 进度汇报 | 在 AgentDock 里批准 |
|---|:-:|:-:|:-:|
| Claude Code | ✓ | ✓ | ✓ |
| Codex（CLI 和 ChatGPT 桌面版） | ✓ | ✓ | ✓ |
| Qwen Code | ✓ | ✓ | ✓ |
| Gemini CLI | ✓ | ✓ | |
| Kimi Code | ✓ | ✓ | |
| DeepSeek Harness | ✓ | ✓ | |
| Google Antigravity | ✓ | ✓ | |
| Cursor | ✓ | ✓ | |
| GitHub Copilot CLI | ✓ | ✓ | |
| OpenCode | ✓ | ✓ | |
| WorkBuddy（腾讯） | ✓ | ✓ | ✓ |
| ZCode（智谱） | ✓ | ✓ | ✓ |
| 你自己的 agent / harness | ✓ | ✓ | |

- **会话状态**：通过各家官方的 hook 机制拿到「开始、调用工具、等你确认、结束」等事件
- **进度汇报**：给 agent 装一个本地 MCP 工具 `report_progress`，让它主动报告「第几步 / 共几步」
- Cursor、Copilot CLI、Qwen Code、OpenCode、Antigravity、WorkBuddy、ZCode 的接入是按官方文档实现的，已用模拟事件测试，还没在真实会话里大量验证。遇到问题欢迎提 issue

## 安装

### 让 agent 帮你安装

把下面这句话发给 Claude Code、Codex 等任意一个编程 agent：

```
帮我安装 AgentDock：按 https://github.com/A1ice17/AgentDock/blob/main/docs/install-with-agent.md 的步骤操作。
```

agent 会先问你要接入哪些 agent，然后下载、安装、接入，最后告诉你结果。

也可以自己运行一行命令（`--connect auto` 表示接入本机已安装的全部 agent，`--mcp` 表示同时接入进度汇报；不加参数就只安装）：

```bash
# macOS
curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash -s -- --connect auto --mcp
```

```powershell
# Windows（PowerShell）
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1))) -Connect auto -Mcp
```

### 手动安装

**直接下载**：在 [Releases](https://github.com/A1ice17/AgentDock/releases) 下载 `AgentDock-<版本>-macos-universal.zip`（Apple 芯片和 Intel 通用），解压后把 `AgentDock.app` 拖进「应用程序」。需要 macOS 14 或更高版本。

app 没有经过苹果公证，第一次打开时 macOS 会提示「无法验证开发者」。这不是检测到病毒，只是苹果不认识开发者：
- **macOS 15 及以上**：先双击一次让它被拦，然后打开「系统设置 → 隐私与安全性」，在页面下方点「仍要打开」，输入密码确认
- **macOS 14**：在访达里右键 `AgentDock.app` → 打开，在弹窗里再点「打开」

用上面的一行命令安装不会出现这个提示。只有确认 app 是从本仓库的 Releases 下载的，才这样放行。

**自己编译**：需要 macOS 14 或更高版本，以及 Xcode 或 Command Line Tools（Swift 5.10+）。

```bash
git clone https://github.com/A1ice17/AgentDock.git
cd AgentDock
./scripts/build-app.sh          # 生成 build/AgentDock.app
open build/AgentDock.app
```

第一次打开会有一个欢迎引导：选界面语言、勾选要接入的 agent、选提醒方式，一分钟就能用起来。之后可以在「设置 → 关于 → 欢迎引导」里再打开。

想长期使用，可以把 `build/AgentDock.app` 拖进「应用程序」文件夹，再在 AgentDock 的设置里打开「开机自动启动」。

> app 使用本地 ad-hoc 签名。如果从别人那里拿到编译好的 app，第一次打开时 macOS 可能拦截，按上面「直接下载」里的步骤放行即可。

## Windows 版

`windows/` 目录里是 Windows x64 版（Electron），功能和 Mac 版一致：托盘图标 + 托盘面板、置顶浮窗、需要你时的弹窗（贴着任务栏角落）、主窗口、首次引导、三种语言、提示音、在 AgentDock 里批准 / 拒绝、进度汇报工具、自定义 agent（`agentdock://` 链接）。

**下载**：在 GitHub 的 Releases（或 Actions 里最新一次「Windows build」的产物）下载：

- `AgentDock-<版本>-win-x64-setup.exe`：安装版，装在当前用户下，不需要管理员权限
- `AgentDock-<版本>-win-x64-portable.exe`：免安装版，双击就能用

安装包没有代码签名，第一次打开时 SmartScreen 可能提示「Windows 已保护你的电脑」，点「更多信息 → 仍要运行」即可。需要 Windows 10 1803 或更高版本（要用系统自带的 `curl.exe`）。

**自己编译**（需要 Node.js 20+，在 macOS / Linux 上也能交叉编译）：

```bash
cd windows
npm ci
npm test            # 自检：在临时目录里接入 / 断开每个 agent，模拟事件和批准
npm run dist        # 生成 dist/ 里的安装版和免安装版
```

和 Mac 版的区别：

- 菜单栏换成任务栏托盘：左键打开面板，右键是菜单。托盘图标被收进「^」里时，可以在任务栏设置里把它固定出来
- hook 转发脚本是 `%USERPROFILE%\.agentdock\agentdock-hook.cmd`（用 Windows 自带的 `curl.exe`）；进度汇报工具由 `AgentDock.exe` 直接运行
- 点卡片会把会话所在的终端窗口提到最前（Windows Terminal、VS Code、Cursor、WezTerm、Git Bash 等）
- 命令行：`AgentDock.exe --status`、`--connect <agent>`、`--disconnect <agent>`、`--connect-mcp <agent>`、`--connect-custom "agentdock://connect?..."`

> Windows 版是从 Mac 版移植过来的，自检和界面都在 macOS 上测过，还没在真实的 Windows 电脑上大量验证。遇到问题欢迎提 issue。

## 使用手册

### 1. 接入 agent

点菜单栏图标，在下拉面板右上角的菜单里选「接入 Agent…」（会打开主窗口的接入页）：

1. 列表里会标出本机装了哪些 agent
2. 点「接入」，先看预览：会改哪个配置文件、加哪几条
3. 确认后 AgentDock 会**先备份原文件**（`<原文件>.agentdock-backup-<时间>`），再只添加带 `agentdock` 标记的条目，你自己的配置不受影响
4. 下面的「通用接入 · 进度汇报」要单独接入，接入后 agent 会主动报告做到第几步

接入后**新开**的会话才会出现（已经开着的会话不会重新读配置）。Codex 桌面版需要 ⌘Q 退出后重开。

随时可以点「断开」，AgentDock 会删掉自己加的条目，别的不动。

### 2. 看状态

| 位置 | 内容 |
|---|---|
| 菜单栏图标 | 正在活动的 agent 的 logo 叠在一起；有人等你时那个 logo 跳动、带数字 |
| 菜单栏下拉面板 | 所有会话，按「需要你 → 工作中 → 完成」排序 |
| 置顶浮窗 | 可拖动、始终在最前。每个 agent 平台一行，鼠标放上去看它的各个会话；也可以缩成贴边竖条 |
| 主窗口 | 主页（等你处理的卡片、工作中、最近动态）、全部会话、接入、设置；侧栏可以收成左边一条胶囊 |

<p align="center"><img src="docs/manual-main.png" width="800" alt="AgentDock 主窗口：主页"></p>

**侧栏收成胶囊**：点主窗口左上角「AgentDock」旁边的 ‹，侧栏收成左边一条细胶囊，给主页和会话留出更多空间。胶囊里保留主页、全部会话、接入、设置四个入口，下面是每家 agent 的状态环：

- 白色环：工作中，环走多远就做了多少
- 香槟色细圈加右上角圆点：在等你
- 变淡：已完成

点某家 agent 会打开它最紧急的那个会话；点胶囊底部的 ›（或顶上的图标）展开。AgentDock 会记住你上次是收起还是展开。

<p align="center"><img src="docs/manual-sidebar-collapsed.png" width="800" alt="侧栏收起成胶囊"></p>

**置顶浮窗**：每家 agent 一行，点右上角的竖条按钮可以缩成贴边的一列状态环，鼠标放上去再展开。

<p align="center"><img src="docs/manual-floating.png" width="370" alt="置顶浮窗和贴边竖条"></p>

进度：大多数 agent 不报告真实进度，AgentDock 按步数估算，用卡片底部一条白色细进度条表示（头上有一颗发光的点），不显示百分比。打开「进度汇报」后会显示 agent 自己报告的「4 / 7」。

### 3. 批准 / 拒绝

Claude Code、Codex、Qwen Code、WorkBuddy、ZCode 请求权限时，AgentDock 会弹出卡片，显示要执行的命令：

- 点 **批准** 或 **拒绝**，结果直接回给 agent，不用切回终端
- 点 **去终端处理**，或在等待时长内（默认 30 秒，可在设置里改）没操作，就交回终端，agent 照常在终端里问你
- AgentDock 没在运行时，不影响 agent 的正常流程

其他 agent 需要你时也会弹窗和响提示音，但要回终端处理。

### 4. 接入自己的 agent

如果你的 agent 支持 Claude Code 格式的 hook（JSON）或 MCP，可以在「接入 Agent → 自定义 agent → 添加」里填写，或者给用户一条命令一键接入：

```bash
open "agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json&rules=~/.myagent/AGENTS.md&app=com.example.myagent"
```

| 参数 | 说明 |
|---|---|
| `name` | 必填，显示名 |
| `id` | 可选，默认由 name 生成 |
| `hooks` | Claude Code 格式的 hook 配置文件（JSON） |
| `mcp` | MCP 配置文件：`.json` 写入 `mcpServers.agentdock`，`.toml` 写入 `[mcp_servers.agentdock]` |
| `rules` | 全局规则文件（Markdown），会加一段「请汇报进度」的提醒 |
| `app` | 用哪个 app 的图标：bundle id 或 `.app` 路径 |

`hooks` 和 `mcp` 至少填一个。打开链接时 AgentDock 会弹框列出要改的文件，你确认后才会写入。路径必须在家目录里。

没有 hook 机制的程序也可以直接发事件：

```bash
curl -X POST http://127.0.0.1:47321/event \
  -H 'X-AgentDock-Agent: myagent' -H 'Content-Type: application/json' \
  -d '{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/path/to/project","prompt":"修复登录"}'
```

事件格式和 Claude Code 的 hook 一致（`SessionStart`、`UserPromptSubmit`、`PreToolUse`、`PostToolUse`、`Notification`、`Stop`、`SessionEnd`）。

### 5. 设置

| 分组 | 选项 |
|---|---|
| 通用 | 界面语言（跟随系统 / 中文 / English / 日本語，切换后立刻生效）、开机自动启动、启动时打开主窗口 |
| 置顶浮窗 | 显示 / 隐藏、启动时显示、鼠标放在 agent 上时会话的显示方式（侧边弹出 / 原地展开） |
| 提醒与声音 | 提醒方式（AgentDock 弹窗 / 系统通知 / 不弹出）、完成时是否提醒、批准等待时长（10 / 20 / 30 秒）、提示音（清脆 / 系统 / 关闭，可试听） |
| 隐私与数据 | 清空已完成的会话和最近动态、在访达中打开 `~/.agentdock` |
| 关于 | 版本、GitHub、重新打开欢迎引导 |

### 6. 命令行

```bash
APP=build/AgentDock.app/Contents/MacOS/AgentDock
$APP --status                          # 各家 agent 的安装和接入状态
$APP --connect claude                  # 接入会话状态（hook）
$APP --disconnect claude
$APP --connect-mcp codex               # 接入进度汇报（MCP）
$APP --disconnect-mcp codex
$APP --connect-custom "agentdock://connect?name=..."
$APP --disconnect-custom <id>
```

agent 名：`claude` `codex` `gemini` `kimi` `deepseek` `antigravity` `cursor` `copilot` `qwen` `opencode` `workbuddy` `zcode`。

## 卸载

1. 在「接入 Agent」里把每个 agent 都断开（或用 `--disconnect` / `--disconnect-mcp`）
2. 退出 AgentDock，删除 app
3. 删除 `~/.agentdock/`（hook 脚本、MCP 启动脚本、自定义 agent 登记）
4. 想连设置一起清掉：`defaults delete local.agentdock`

接入时留下的 `.agentdock-backup-*` 备份文件可以按需删除。

## 常见问题

**菜单栏看不到图标？** 刘海屏 Mac 菜单栏图标太多时，系统会把一部分藏在刘海后面。用置顶浮窗代替，或者按住 ⌘ 拖动菜单栏图标调整位置。

**接入了但没有会话出现？** 只有接入后新开的会话才会出现。Codex 桌面版要完全退出（⌘Q）再打开。Gemini CLI 在没被信任的文件夹里会停用 MCP 工具，这是它自己的机制。

**会影响 agent 的速度吗？** hook 脚本在后台发请求、最多等 1 秒；AgentDock 没运行时会立刻静默失败。只有权限请求会等 AgentDock 的结果（最多 30 秒，超时就交回终端）。

## 工作原理

```
agent 的 hook ─► ~/.agentdock/agentdock-hook.sh <agent> ─► POST 127.0.0.1:47321/event
agent 的 MCP  ─► AgentDock --mcp <agent>（report_progress）─┘
                                                            ▼
                              AgentDock：会话状态 → 菜单栏 / 浮窗 / 弹窗 / 主窗口
```

源码结构、各家 agent 的接入细节和踩过的坑见 [DEVNOTES.md](DEVNOTES.md)。

## 参与贡献

用着有问题或有想法，欢迎 [提 issue](https://github.com/A1ice17/AgentDock/issues/new/choose)（有现成模板，几行就能填完）。也欢迎 PR，尤其是：

- 在真实会话里验证 Cursor、Copilot CLI、Qwen Code、OpenCode、Antigravity、WorkBuddy、ZCode 的接入
- 接入更多 agent
- 改进英文 / 日文翻译（`Sources/AgentDock/Translations.swift`，改完跑 `python3 scripts/check-translations.py`）

改动前建议先读 [DEVNOTES.md](DEVNOTES.md)。接入新 agent 时请遵守同样的原则：改配置前先备份，只增删带 `agentdock` 标记的条目。

## 宣传海报

英文 A4 海报（正反面），可以直接双面打印：[PDF](docs/poster/AgentDock-poster-en.pdf) · [正面](docs/poster/AgentDock-poster-en-front.png) · [背面](docs/poster/AgentDock-poster-en-back.png)

## 许可证

[MIT](LICENSE)

界面里显示的各家 agent 图标是从你本机已安装的 app 中读取的，仓库里不包含这些图标。它们的商标归各自所有者。

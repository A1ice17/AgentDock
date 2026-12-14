# AgentDock 开发笔记

最后更新：2026-12-09。给开发者看的：架构、各家 agent 的接入细节、踩过的坑和下一步。使用说明见 README.md。

---

## 1. 产品是什么

macOS 屏幕右上角的小组件，汇总本机各个 AI agent（Claude Code、Codex、Gemini CLI、Kimi Code…）的状态：
谁在工作、在做什么、做到哪、谁需要我批准。以「插件 / hook」的方式授权接入各家 agent。

设计原则：
- 用各家官方 logo，不做原创 IP / 吉祥物
- 进度用**卡片背景铺色**表示，不用单独的进度条
- 使用上要简单，不要「AI 感」太重
- 配色：香槟色 `#e3bf7e` = 需要你；薄荷绿 `#74d3ad` = 工作中；窗口底 `#0d0d0f`

下文提到的「设计稿 ①–⑨」是作者本地的设计稿编号（不在仓库里）：
① 菜单栏展开面板 ② 会话详情 ③ 接入授权 ④ 菜单栏图标状态 / 通知 ⑤ 收起时的弹窗 + 置顶缩略浮窗 / 贴边竖条 ⑥ App 主页 ⑦ 品牌 ⑧ 浮窗按平台分组 ⑨ 通知从浮窗弹出（已放弃）

---

## 2. 构建与运行

- 工具链：Swift 6.1（Command Line Tools），SwiftPM tools 5.10，目标 macOS 14
- `./scripts/build-app.sh` → `build/AgentDock.app`（bundle id `local.agentdock`，LSUIElement，ad-hoc 签名）
- `open build/AgentDock.app`
- 命令行：`build/AgentDock.app/Contents/MacOS/AgentDock --status | --connect <agent> | --disconnect <agent> | --connect-mcp <agent> | --disconnect-mcp <agent> | --connect-custom <链接> | --disconnect-custom <id>`
  （agent = claude / codex / gemini / kimi / deepseek / antigravity / cursor / copilot / qwen / opencode；执行完就退出，不启动界面）
- `scripts/install-hooks.py` 是第一版留下的、只接 Claude Code 的脚本，现在推荐用 app 里的「接入 Agent」或上面的命令行
- 注意：直接跑 `.build/debug/AgentDock`（不在 .app 里）会因为通知 API 崩溃，要用打包后的 app 调试
- 窗口的进程名显示为「Agent 监控」（截图找窗口时按这个名字找）

---

## 3. 架构

```
agent 的 hook ──> ~/.agentdock/agentdock-hook.sh <agent>
                    │  普通事件：后台 curl POST 127.0.0.1:47321/event（-m 1，不阻塞）
                    │  权限请求（仅 claude / codex）：同步 POST /decide，最多等 35 秒，把返回的 JSON 打到 stdout
                    ▼
EventServer（NWListener，只监听 127.0.0.1:47321）
                    ▼
SessionStore（@MainActor，ObservableObject）
  ├─ 各家事件名统一成 Claude 的叫法（normalize）
  ├─ 会话状态：idle / working / waiting / done
  ├─ 挂起的批准请求（decisionReplies），30 秒没处理交回终端
  ├─ 菜单栏图标渲染（ImageRenderer，等你时 0.5 秒跳一次）
  └─ onAlert → PopupController（弹窗）
                    ▼
界面：StatusItemController（菜单栏 + 下拉面板 PanelView）
      FloatingPanelController（置顶浮窗 / 贴边竖条）
      PopupController（等你卡片 / 完成横幅）
      MainWindowController（主窗口：主页、全部会话、接入 Agent、设置）
```

### 源文件

| 文件 | 作用 |
|---|---|
| `AgentDockApp.swift` | 入口、AppDelegate、命令行模式、启动时升级旧 hook 配置、AppActions 接线 |
| `EventServer.swift` | 本机 HTTP：`/event`（204）、`/decide`（挂起连接直到有结果）；`Once` 保证只回一次 |
| `SessionStore.swift` | 事件处理、批准 / 拒绝、弹窗触发、菜单栏图标、文案（describe / editedPaths 兼容各家工具名） |
| `HookInstaller.swift` | `AgentKind`（各家配置路径、事件、接入 / 断开）、`JSONHooks`、`KimiHooks`（TOML）、`CodexTrust`（hook 信任）、hook 脚本内容 |
| `Models.swift` | `AgentSession`（含 `waitingCommand`、`canDecide`）、`FeedItem` 等 |
| `PanelView.swift` | 菜单栏下拉面板（设计稿 ①） |
| `FloatingPanel.swift` | 置顶浮窗：列表 / 贴边竖条，悬停展开（设计稿 ⑤） |
| `Popup.swift` | 收起时的弹窗：等你卡片（30 秒倒计时、叠放）、完成横幅（4 秒） |
| `WidgetParts.swift` | 共用部件：`AppActions`、`RowFill`（背景进度）、`Hop`、`RingLogo`、`DecisionButtons`、`CommandBlock`、`stepProgress` |
| `HomeView.swift` | 主窗口侧栏 + 主页（卡片叠放舞台、需要你、工作中、最近动态） |
| `MainWindow.swift` | 主窗口、会话列表 / 详情、接入页 `ConnectView`、设置页 |
| `Theme.swift` | 配色、`AgentIcons`（从已安装 app 取官方 logo，取不到用字母方块）、`MenuBarLabel` |
| `StatusItemController.swift` | 菜单栏图标位置（刘海屏首选位置）、popover |
| `SettingsView.swift` | 设置页、`Prefs`（偏好键和默认值）、`AlertStyle` |
| `Onboarding.swift` | 首次使用引导窗口 |
| `Loc.swift` / `Translations.swift` | 多语言：`L()`、`AppLanguage`、`LanguageRoot`；英文 / 日文翻译表 |
| `CustomAgents.swift` / `MoreAgents.swift` / `DeepSeekHarness.swift` / `AntigravityPlugin.swift` | 自定义 agent；Cursor / Copilot / OpenCode；DeepSeek Harness；Antigravity 插件 |
| `MCPServer.swift` / `MCPInstaller.swift` | 进度汇报 MCP 服务；各家 MCP 配置的接入 / 断开 |
| `Sounds.swift` / `Logo.swift` | 合成提示音；AgentDock 标志 |

---

## 4. 各家 agent 的接入方式（已实测 / 已从源码确认）

所有接入都只增删命令里带 `agentdock-hook` 的条目，改文件前先备份为 `<原文件>.agentdock-backup-<时间戳>`。

| Agent | 配置文件 | 格式 | 备注 |
|---|---|---|---|
| Claude Code | `~/.claude/settings.json`（或 `$CLAUDE_CONFIG_DIR`） | `hooks.<事件>[{matcher?, hooks:[{type,command,timeout}]}]` | 8 个事件；PermissionRequest 超时 45 秒（为了能在 AgentDock 里批准） |
| Codex | `~/.codex/hooks.json`（或 `$CODEX_HOME`） | 和 Claude 相同；payload 字段也和 Claude 一致（已实测） | **只运行被信任的 hook**：信任记录写在 `~/.codex/config.toml` 的 `[hooks.state."<key>"] trusted_hash = "sha256:…"`；key 和 hash 通过 `codex app-server` 的 JSON-RPC `hooks/list` 拿（`CodexTrust`）。SessionEnd 超时上限 3 秒。**Codex app（ChatGPT.app 里）只在启动时读 hook，接入后要 ⌘Q 重开**。不要动 config.toml 里已有的 `notify` |
| Gemini CLI | `~/.gemini/settings.json` 的 `hooks` | 同 JSON 结构，超时单位是**毫秒** | 事件名不同：BeforeAgent→UserPromptSubmit、BeforeTool→PreToolUse、AfterTool→PostToolUse、AfterAgent→Stop、Notification(ToolPermission)→等你。字段和 Claude 一样（session_id/cwd/tool_name/tool_input/prompt）。不支持在 AgentDock 里批准。VS Code 里的 Gemini Code Assist agent 用的也是这套（源码里有 hook 系统，未实测） |
| Kimi Code | `~/.kimi-code/config.toml`（或 `$KIMI_CODE_HOME`） | TOML `[[hooks]]`：event / matcher? / command / timeout(1–600 秒，严格 schema) | 在文件末尾追加一段，用 `# >>> agentdock-hook` / `# <<< agentdock-hook` 包住，断开时整段删除。payload 由 camelCase 转成 snake_case，字段名和 Claude 一致。本机 Kimi 未登录，没实测 |

不同 agent 的会话 id 可能重复，非 Claude 的会话 id 加前缀 `<agent>:`。
hook 脚本通过请求头 `X-AgentDock-Agent` 告诉 app 事件来自谁（`X-AgentDock-Term` 是终端 app，用来点卡片跳回终端）。

### 在 AgentDock 里批准 / 拒绝

- 只对 Claude Code、Codex 的 PermissionRequest 生效：hook 脚本同步请求 `/decide`，AgentDock 挂起连接
- 用户点批准 → 返回 `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}`；拒绝 → `behavior: deny` + message（Codex 的 schema 也是 allow/deny + message/interrupt）
- 30 秒没处理 / 点「去终端处理」/ AgentDock 没开 → 返回空，agent 照常在终端里问
- 代价：这 30 秒里终端暂时不弹确认
- 已用模拟请求验证整条链路（弹窗点批准，hook 收到 allow）；**还没在真实 Claude / Codex 会话里试过**

---

## 5. 还没接入、调研过的

| 应用 | 结论 |
|---|---|
| OpenMausBot | 能接，方式不同：本机服务 `127.0.0.1:8799`，`GET /api/events?screens=off` 是事件流（有 needs-you 之类状态），本机访问不需要 token。可以让 AgentDock 订阅，不改它的配置。事件格式还要读 |
| Grok Bot | 不支持，见 6.4.1c |
| VS Code | 不单独做：它本身没有 agent。Copilot agent 读 `~/.copilot/hooks`（接入 Copilot CLI 即覆盖），Gemini Code Assist 走 Gemini CLI 的 hook，Claude Code / Codex 插件共用各自 CLI 的配置 |

DeepSeek Harness 已正式支持，见 6.4.1。

---

## 6. 界面实现要点和踩过的坑

- **刘海屏菜单栏图标被藏**：给 NSStatusItem 设首选位置 UserDefault `NSStatusItem Preferred Position AgentDockStatusItem = 260`（靠右）；另外提供置顶浮窗兜底
- **菜单栏图标**：已接入 + 有会话的 agent logo 叠放（最多 4 个），按 等你 → 工作中 → 空闲 排序；等你时那个 logo 跳动 + 香槟描边 + 数字 + 浅底
- **按钮焦点蓝框溢出**：给面板 / 浮窗 / 弹窗根视图加 `.focusEffectDisabled()`
- **进度**：agent 不报真实进度，用 `1 - exp(-步数/14)`（0.06–0.92）估，只铺背景，显示「N 步」，不显示百分比
- **浮窗阴影 / 方角问题（花了好几轮）**：
  1. 系统窗口阴影按窗口矩形算，切换形态后露出方角 → `hasShadow = false`
  2. 交叉淡入淡出时窗口已经缩小，旧形态被切出方块
  3. 动画中途改窗口尺寸，内容会跳动（「漂移」）
  - **最终方案**：窗口透明、`sizingOptions = []` 自己管尺寸；竖条模式下窗口一直是「列表大小 ∪ 竖条大小」，内容贴右上角；展开 / 收起只在窗口内部用 `matchedGeometryEffect` 让底板变形，列表 / 竖条内容 `.transaction { $0.animation = nil }` 只整体淡入淡出；窗口只在会话数量变化时改尺寸
  - 尺寸测量：`GeometryReader` + PreferenceKey 在这个层级里一直报 0，改用 `.onGeometryChange(for: CGSize.self)` 才正常
  - 窗口刚创建时内容就报尺寸，那时 `panel` 还是 nil → 先存下来，建好后再应用
  - 未验证：竖条左侧透明区域是否点击穿透
- **弹窗**：`.statusBar` 层级的 nonactivating NSPanel，贴屏幕右上角菜单栏下方；菜单栏面板开着时不弹
- **主页舞台**：卡片叠放（`rotation3DEffect` 扇形、`keyframeAnimator` 插入动画）、拖动 / 触控板横扫切换（NSEvent 监听滚轮）、新的等你会话自动推到最前；水印 logo 在右侧；底部 12 小时活跃度波形

### 调试小技巧
- 发模拟事件：`echo '{"session_id":"x","cwd":"/path","hook_event_name":"UserPromptSubmit","prompt":"…"}' | ~/.agentdock/agentdock-hook.sh codex`
- 按窗口 ID 截图（只截 app 窗口，不截用户屏幕）：用 `CGWindowListCopyWindowInfo` 找 owner「Agent 监控」的窗口，再 `screencapture -x -o -l <id>`
- 想测展开 / 收起动画：临时在 MiniPanelView 加一个定时 toggle `hovering` 的 `.task`，连拍几十帧拼图检查（已删掉）
- 隔离测试接入：设 `CLAUDE_CONFIG_DIR` / `CODEX_HOME` / `KIMI_CODE_HOME` 指到临时目录再跑 `--connect`

---

## 6.4 通用接入（MCP 进度汇报）

- `MCPServer.swift`：`AgentDock --mcp [agent]` 以 stdio MCP 服务运行，只有一个工具 `report_progress(task, step, done, total, status, message)`，转成 `AgentDockReport` 事件 POST 到 `/event`；没传 agent 时按 `clientInfo.name` 识别（Cursor、VS Code 等未知 agent 用自己的名字显示）
- `MCPInstaller.swift`：启动脚本 `~/.agentdock/agentdock-mcp`（app 启动时刷新路径）；Claude 用 `claude mcp add --scope user` + `permissions.allow` 免确认；Codex `[mcp_servers.agentdock]` 标记块；Gemini `mcpServers.agentdock`（trust）；Kimi `~/.kimi-code/mcp.json`
- 只装工具模型不会主动调；还会在全局规则文件（CLAUDE.md / AGENTS.md / GEMINI.md / ~/.kimi-code/AGENTS.md）加一段英文强制规则（HTML 注释标记块）。语气弱的版本实测 Codex 0 次调用，强硬版本 3 次
- SessionStore：汇报与同 agent + 同目录的 hook 会话合并；hook 报的 report_progress 工具调用不计步；有 total 时进度条和「4 / 7」用真实值
- CLI：`--connect-mcp <agent>` / `--disconnect-mcp <agent>`；`--status` 多了 mcp 列
- 已验证（普通任务、没提 AgentDock）：Claude Code 主动汇报 3–4 次、Codex 2 次，都并进了 hook 建的同一条会话；汇报工具本身的调用不计步
- Gemini：`gemini mcp list` 在信任过的文件夹里显示 Connected；没信任的文件夹里 Gemini 会停用所有 MCP 工具（它自己的机制）。命令行没登录，没跑过真实任务
- Kimi：hook 实测正常（SessionStart / UserPromptSubmit / SessionEnd 都收到）；测试账号没有 Kimi Code 权限（403），模型没开始工作，进度汇报没法验证
- 未验证：Cursor 等手动粘贴配置

## 6.4.1 DeepSeek Harness（第五家，正式支持）

- `AgentKind.deepseek` + `DeepSeekHarness.swift`；配置文件 `~/.dsh/profiles/desktop/cordis.patch.yml`（YAML 列表，`- insert:` 插入插件；可用 `DSH_HOME` 换位置）
- hook：插入 `@deepseek-ai/dsh-hooks-claude-code`（id `agentdock-hooks`），`configPath` 指向 AgentDock 生成的 `~/.agentdock/dsh-hooks.json`（Claude 格式，命令带 `deepseek`）。不能直接指向 `~/.claude/settings.json`，否则会被认成 Claude。只支持 SessionStart / UserPromptSubmit / PreToolUse / PostToolUse / Stop，没有权限请求
- 进度汇报：插入 `@deepseek-ai/dsh-mcp-client`（id `agentdock-mcp`，`transport: stdio`）。DSH 没有全局规则文件，靠 MCP 工具自带的 `instructions`（已改成强硬写法）
- 两段都在 `# >>> agentdock-hook` / `# >>> agentdock-mcp` 标记块里，断开整块删除；接入 / 断开时会顺手删掉早期手工加的「# AgentDock hook 桥接」段落
- 验证：副本上接入 → 断开和原文件一致；`dsh headless --patch <两段> --dump-config` 能正确组合。`desktop` 配置只能由桌面 app 读，headless 要 API Key，所以真实会话还没跑过
- `HookInstaller.backup` 同一秒多次备份时加序号（之前会重名报错）

## 6.4.1b Google Antigravity（第六家）

- 全局配置目录 `~/.gemini/config`（不是 Gemini CLI 的 `~/.gemini/settings.json`）；支持插件 `plugins/<name>/`，默认启用，可放 `plugin.json`、`hooks.json`、`mcp_config.json`、`rules/AGENTS.md`
- 接入 = 放 AgentDock 自己的插件 `~/.gemini/config/plugins/agentdock/`，不改用户任何已有文件；断开删自己的文件，空了删整个文件夹（`AntigravityPlugin.swift`）
- hook：插件内 hook 命令只能是 `./` 路径 → 转发脚本 `./agentdock-hook`（调 `agentdock-hook.sh antigravity`，最后输出 `{}`：Antigravity 要求 stdout 是 JSON）。事件 SessionStart / PreInvocation / PreToolUse / PostToolUse / Stop，没有权限请求
- 数据是驼峰写法：`hookEventName`、`conversationId`、`lastUserInput`、`toolCall{name,args}`，参数名 `CommandLine` / `TargetFile`。`SessionStore.translateAntigravity` 转成 Claude 格式；PreInvocation 每次调模型都会触发，`lastUserInput` 变了才算新一轮；`ask_question` / `notify_user` 当成「需要你」；MCP 工具统一叫 `mcp_tool`
- 文档来源：Antigravity 自带的 language_server 里内嵌的 hooks 指南（`Lifecycle Hooks (hooks.json)`）
- 验证：模拟事件转换正确、断开删干净；还没在真实 Antigravity 对话里跑过（工具名映射是按它的步骤类型推的，可能有出入）

## 6.4.1c 不支持：Grok Bot

- Grok Bot（`com.anysphere.sand`，基于 Cursor）的 agent 跑在它的云端沙盒（「Grok Bot's computer」），本机只有一个本地执行守护进程
- 自定义连接器（自定义 MCP）可以填命令，但命令在云端执行：2026-12-09 实测填 `~/.agentdock/agentdock-mcp grok`，一直「启动中」，本机没有进程、守护进程日志里也没有记录
- 唯一办法是给 MCP 工具加 Streamable HTTP + 内网穿透（ngrok / Cloudflare Tunnel）+ Bearer Token。它是云端的 personal agent，不在「本机 agent」的定位里，决定不做
- 同一次检查里看到 `AgentDock --mcp deepseek` 进程由 DeepSeek Harness 桌面版启动，说明 DSH 的 MCP 接入已生效

## 6.4.1d Cursor / Copilot CLI / Qwen Code / OpenCode（2026-12-09）

本机都没装，格式按各家官方文档 + 安装包里的类型定义/自带文档核对；事件转换用模拟事件实测过，真实会话未测。代码在 `MoreAgents.swift`。

| Agent | 会话状态 | 进度汇报（MCP） | 规则 |
|---|---|---|---|
| Cursor | `~/.cursor/hooks.json`（`{"version":1,"hooks":{事件:[{command,timeout}]}}`，和用户的条目共存） | `~/.cursor/mcp.json` | 无文件（全局规则只能在设置界面填），靠 MCP instructions |
| Copilot CLI | 自己的文件 `~/.copilot/hooks/agentdock.json`（`COPILOT_HOME` 可改） | `~/.copilot/mcp-config.json`（`tools: ["*"]`） | `~/.copilot/copilot-instructions.md` |
| Qwen Code | `~/.qwen/settings.json`，格式和 Claude Code 完全一样，timeout 单位秒 | 同文件 `mcpServers`（trust） | `~/.qwen/QWEN.md` |
| OpenCode | 自己的插件 `~/.config/opencode/plugins/agentdock.js`，在它进程里直接 POST 到 /event | `opencode.json` 的 `mcp.agentdock`（`type: local`，command 数组，`enabled`）；只有 `.jsonc` 时不改、报错让用户手动加 | 无：OpenCode 没有自己的 AGENTS.md 时会读 `~/.claude/CLAUDE.md`，新建反而会让它不读 |
| WorkBuddy（腾讯，内置 CodeBuddy Code 引擎） | `~/.workbuddy/settings.json`（`WORKBUDDY_CONFIG_DIR` 可改），格式同 Claude Code，含 PermissionRequest | `~/.workbuddy/.mcp.json` 的 `mcpServers.agentdock`；规则 `~/.workbuddy/CODEBUDDY.md` | 有：PermissionRequest 回 `decision.behavior`（从 app 内置 CLI 源码确认）。配置目录是从 WorkBuddy 5.9.3 的 app.asar 里查到的，官方文档只写了 `~/.codebuddy` |
| ZCode（智谱） | `~/.zcode/cli/config.json` 的 `hooks.events.<事件>`（比 Claude Code 多一层 `events`，超时字段 `timeoutMs`）；事件少：无 SessionEnd / Notification | 同一文件 `mcp.servers.agentdock`（`setJSONServer` 支持两层 key） | 有：PermissionRequest 回 `decision.behavior`（按官方文档 zcode.z.ai/cn/docs/hooks）。本机没装，只在临时 home 里测了接入 / 断开 |

- **Cursor**：`preToolUse` / `beforeShellExecution` 要求输出 allow/deny，输出不合规会挡住操作，所以不用；只用 `postToolUse`，在 `SessionStore.translateCursor` 里拆成 PreToolUse + PostToolUse 两条。hook 必须在 stdout 回 JSON：hook 脚本对 cursor 回 `{"continue":true}`（beforeSubmitPrompt）或 `{}`。会话 id 用 `conversation_id`，目录用 `workspace_roots[0]`。`isInstalled` 不看 `~/.cursor`（Grok Bot 也会建这个目录）。cursor.com 的 hooks 文档现在 308 跳到 docs.grok.com（Agents Window）
- **Copilot CLI**：事件名用大驼峰时 payload 是 Claude 格式（snake_case、工具名 Bash/Read/Edit），不用转换。不接 PermissionRequest（文档没给它的输入格式）。命令 hook 非 0 退出会「拒绝」工具调用，我们的脚本永远 exit 0。VS Code 的 Copilot agent 也读 `~/.copilot/hooks`
- **Qwen Code**：PermissionRequest 的输出格式和 Claude 一致，已加入 hook 脚本的 `/decide` 分支（claude|codex|qwen），可以在 AgentDock 里批准，未实测
- **OpenCode**：插件用 V1 对象写法（1.18.29+ 支持）：`chat.message`→UserPromptSubmit，`tool.execute.before/after`，`event`：session.created/idle/error/deleted、permission.updated/asked/replied。用 Node 加载插件模拟调用实测通过
- **测试坑**：`FileManager.homeDirectoryForCurrentUser` 不认 `HOME` 环境变量，`HOME=临时目录 AgentDock --connect x` 会改到真实家目录。这次就这样误写过一次，已用断开 + 手动清理恢复。要隔离测试得另加覆盖参数
- 断开后 JSON 配置只剩空对象（或只剩我们加的 `$schema`）时，直接删文件，不留空壳

## 6.4.1e 自定义 agent（一行命令接入，2026-12-09）

给自己的 agent / harness 用，代码在 `CustomAgents.swift`：

```bash
open "agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json&rules=~/.myagent/AGENTS.md&app=com.example.myagent"
```

- 参数：`name`（必填）、`id`（可选，默认由 name 生成，用于事件来源 `X-AgentDock-Agent` 和会话 id）、`hooks`（Claude Code 格式 JSON）、`mcp`（`.json` → `mcpServers.agentdock`；`.toml` → `[mcp_servers.agentdock]` 标记块）、`rules`（Markdown，加汇报提醒）、`app`（logo：bundle id 或 .app 路径）。hooks / mcp 至少一个
- 打开链接 → 弹 NSAlert 确认框列出要改的文件（附「不是你发起的就取消」）→ 确认后备份再写。实测：不点按钮就什么都不写
- 校验：路径必须在家目录里、不能有 `..`、不能指向 `~/.agentdock`、扩展名限定；id 不能和内置 agent 重名
- 登记信息 `~/.agentdock/custom-agents.json`；接入页「自定义 agent」一栏可添加（表单 → 预览改动和等效命令 → 接入）、复制命令、断开
- 命令行：`AgentDock --connect-custom "<链接>"`、`--disconnect-custom <id>`（不弹框，等同于用户自己执行），`--status` 末尾列出自定义 agent
- hook 事件：SessionStart / UserPromptSubmit / PreToolUse / PostToolUse / Notification / Stop / SessionEnd，不接 PermissionRequest（不知道对方怎么处理输出）
- 坑：链接里有中文路径时，`URL(string:)` 和 `open` 命令都会把 `%` 再编码一次（`%20` → `%2520`）；解析时值里还剩 `%xx` 就再解码一次，命令行入口只编码非法字符
- Info.plist 加了 `CFBundleURLTypes`（scheme `agentdock`），`build-app.sh` 生成；挪动 app 后系统会自动重新登记
- 没有 hook / MCP 的 app 也可以直接 POST 到 `http://127.0.0.1:47321/event`（Claude Code hook 格式 + 请求头 `X-AgentDock-Agent: <id>`），登记过的 id 会显示登记的名字

## 6.4.2 浮窗按平台分组（设计稿 ⑧ 方案 B）

- 列表：一个 agent 平台一行（`AgentGroup` / `PlatformRow`），排序：需要你 → 工作中 → 只有已完成 → 接入了但空闲；圆点 = 每个会话的状态，底色 = 工作中会话的平均进度
- 悬停平台行：左侧弹出子栏 `AgentFlyout`，复用 `MiniRow`（含批准按钮）；离开 0.3 秒后收起，从行移到子栏中间的空隙不会收
- 竖条：一个平台一个圆环（`GroupRing`），多于 1 个会话时右下角显示数字
- 窗口宽度固定 = 268 + 8 + 250（子栏不显示时左边透明），弹子栏不改宽度；高度取列表和子栏底部的较大值，只往下长
- 设置里可选展开方式（`@AppStorage("floatingExpandStyle")`：`side` 侧边弹出 = 默认 / `inline` 原地展开）；原地展开时窗口不加子栏宽度，列表自己变高；平台行和它展开的会话是同一个悬停区域
- 平台下的会话行用 `MiniRow(compact: true)`：状态小圆点代替重复的平台 logo
- 调试：`AGENTDOCK_DEBUG_FLYOUT=DeepSeek` 启动时子栏直接停在该平台，方便截图
- 未验证：窗口左边透明那块会不会挡住下面窗口的点击

## 6.4.2b 主窗口侧边栏（2026-12-09，按画布 ⑥ 的评论改）

- 「进行中」改成两级：平台（大类）→ 会话（小类）。平台行直接复用浮窗的 `PlatformRow`（加了 `onTap` / `chevronCollapsed` 参数），分组复用 `AgentGroup.build`（从浮窗里抽出来的静态方法）
- 默认展开：有需要你或工作中的平台；只剩完成的收起。点平台行切换，手动状态存在 `expandOverride`
- 会话行 `SidebarChildRow`：状态圆点 + 项目名 + 右边「等你」标签或进度（`progressLabel`），工作中铺 `RowFill` 进度底色；左边一条细线连着平台
- 坑：logo 展开后一排比侧边栏宽，会把整列撑宽、往左偏、左边被裁掉。现在底部这块固定宽度 `AppSidebar.contentWidth`，叠放 / 展开的间距按宽度算（放不下就叠得更紧），展开时不显示「N 需要你」文字。调试用 `AGENTDOCK_DEBUG_SPREAD=1` 让它一直保持展开，方便截图检查
- 底部「已接入」不写标题：logo 叠成一叠（间距 -11），外圈 = 状态（香槟 / 薄荷绿 / 无圈且变灰），需要你的排最上、`.hop` 跳动、数字角标；鼠标移上去整排展开（间距 6），单张抬起 3pt；右边一行「N 需要你」/「N 家在工作」，再是虚线 ＋（去接入页）

## 6.4.2c 试过又撤掉：通知从浮窗旁边弹出（2026-12-09）

- 做过一版：设置里选「右上角 / 浮窗旁边（自动、左、右）」，弹窗贴着置顶浮窗、尖角指着那个平台
- 用户试了觉得效果一般，已整个撤回，弹窗仍只从右上角弹。设计稿 ⑨，代码没有保留
- 再做时注意：多块屏幕要按浮窗所在的屏幕算空间（不能用 NSScreen.main）；竖条悬停会变宽，弹窗要跟着挪；尖角要和卡片画成同一条路径，否则有接缝

## 6.4.3 Logo

- `Logo.swift`：`DockMarkDrawing` 用 CoreGraphics 按 logo 包的 SVG 坐标画标志（完整版 + 方形变体），`DockMark` 是界面里用的 SwiftUI 视图；深色界面底座提亮到 0.14–0.16 灰
- 用在：主页侧边栏「AgentDock」前、菜单栏面板标题「Agent 监控」前
- App 图标：`Resources/AppIcon.icns` 和 `AppIcon-1024.png` 直接来自品牌包（黑白版，源文件在 `docs/brand/`）；Windows 的 `build/icon.ico` 用 `cd windows && npm run icon` 从 1024 png 生成，`src/assets/icon.png` 是它的 256px 缩小版。界面里的小标志 `DockMark`（Logo.swift / core.js）照 `docs/brand/02-Symbol` 的路径用代码画
- 菜单栏用 logo 表示状态（设计稿 ⑦ 的可选方案）还没做

## 6.4.4 提示音（2026-12-09）

- `Sounds.swift`：在 app 里现场合成 16 位 WAV，用 NSSound 播放，不带任何音效文件（没有版权问题，开源也干净）
- 音色是「小玻璃铃」：2.5 ms 起音 + 基音 / 2.76 倍 / 5.40 倍不协和泛音（衰减依次更快）+ 开头 4 ms 高通噪声的「嗒」，负责清脆感
- 请你批准（权限请求，`waitingCommand` 不为空）：「嗒嗒-叮」，两下 B6 短敲（衰减 50 ms，间隔 85 ms）+ 190 ms 处一声 E7；系统音效模式下用 Ping
- 需要你：E6 → B6 上行两声，间隔 110 ms；完成：G6 一声，叠一点 D7，更轻（提问、通知等）
- 在 `SessionStore.alertIfNeeded` 里响（和弹窗同一时机，主面板开着也响），1.2 秒内只响一次，避免事件挤在一起时连响
- 设置页「提示音」：清脆（默认）/ 系统（Glass / Tink）/ 关闭，带试听按钮；偏好键 `alertSound`
- 想调音色：改 `waitingSamples()` / `doneSamples()` 里的频率、gain、decay

## 6.4.5 多语言（中文 / English / 日本語）

- 界面文字一律写成 `L("中文原文")`，中文原文就是 key；`{0}` `{1}` 是参数位置，各语言可以换顺序（`Loc.swift`）
- 英文 / 日文在 `Translations.swift`（一个 `[中文: (en, ja)]` 字典）。查不到就显示中文原文。新增界面文字后跑 `python3 scripts/check-translations.py`，列出缺翻译和没人用的 key
- 语言设置存在偏好键 `appLanguage`（system / zh / en / ja）；跟随系统时按系统首选语言，不是中 / 日就用英文
- 切换立刻生效：各窗口根视图包一层 `LanguageRoot`（`.id(language)` 整棵重建）；主窗口只重建内容，当前页面（`page` 状态在外层）不变；引导窗口的步骤放在 `OnboardingModel` 里
- 不翻译的：写进各家配置文件的标记行（`# >>> agentdock-hook (AgentDock 自动添加…)` 要靠它找回自己的条目）、插件 / 脚本文件内容、命令行输出
- 已知限制：会话里已经生成的文字（比如「想编辑 a.md」）是在收到事件时按当时的语言生成的，切换语言后旧会话不变；`static let` 里的文字只在启动时取一次
- 调试：`AGENTDOCK_DEBUG_PAGE=settings` 直接打开设置页

## 6.4.6 设置页和首次使用引导（2026-12-09）

- 设置页（`SettingsView.swift`）分组：通用（语言、开机启动、启动时打开主窗口）/ 置顶浮窗 / 提醒与声音 / 隐私与数据 / 关于
- 新偏好：`alertStyle`（popup / system / none）、`alertOnDone`、`decisionWait`（10 / 20 / 30 秒）、`onboarded`，默认值在 `Prefs.register()`
- 提醒方式在 `SessionStore.alertIfNeeded` 里分流：弹窗走 `onAlert`，系统通知走 `notifyIfNeeded`；提示音不受影响（单独设置）
- 批准等待时长上限 30 秒：hook 脚本 `curl -m 35`、PermissionRequest 的 hook 超时 45 秒。想支持更长要同时改这两处，并让已接入的配置升级（`needsUpgrade`）
- 首次使用引导（`Onboarding.swift`）：欢迎 + 选语言 → 勾选本机装了的 agent 一键接入（可同时装进度汇报工具）→ 提醒方式 / 提示音 / 浮窗 → 提示。关掉窗口也算看过；设置「关于」里可以重新打开
- 调试：`defaults delete local.agentdock onboarded` 让引导再出现；`AGENTDOCK_DEBUG_ONBOARD_STEP=2` 直接停在某一步

## 6.4.7 国内 agent（2026-12-09）

- 接了 WorkBuddy（腾讯）和 ZCode（智谱）；Qwen Code 之前已支持
- 豆包桌面版（`com.bot.pc.doubao`）是聊天助手，没找到 hook / MCP / 插件接口，暂时接不了。等它出编程 agent 或开放 MCP 再看
- 测试方法：`CFFIXED_USER_HOME=<临时目录> HOME=<临时目录> AgentDock --connect zcode`，Foundation 的家目录会指过去，不碰真实配置

## 6.4.8 Windows 版（`windows/`，Electron，2026-12-09）

和 Mac 版功能一致的 x64 移植，放在同一个仓库，翻译表共用。

- **技术**：Electron 38 + 纯 JS（不用打包器）。界面用 preact + htm（`src/renderer/vendor/preact-htm.js`，从 htm 包复制来的单文件）。主进程和界面只通过 `preload.js` 暴露的 `ad.call / ad.on` 通信，界面开了 sandbox + contextIsolation
- **源文件**：`src/main/` 里 `base.js`（路径、偏好、翻译、配置读写和备份）、`agents.js`（12 家 hook 接入，对应 HookInstaller / MoreAgents / Antigravity / DeepSeek）、`mcp.js` + `mcp-server.js`（进度汇报）、`custom.js`（自定义 agent）、`store.js`（SessionStore 逐行移植）、`server.js`、`terminal.js`、`icons.js`、`main.js`（托盘、窗口、IPC、命令行）；`src/renderer/` 里 `app.js`（托盘面板 / 浮窗 / 弹窗）、`main-window.js`、`onboarding.js`、`bg.js`（提示音合成 + 画托盘图标）
- **翻译**：`npm run i18n` 从 `Sources/AgentDock/Translations.swift` 生成 `src/i18n.json`，再合并 `scripts/i18n-extra.tsv`（Windows 版才有的文字），并检查源码里 `L('…')` 有没有漏翻。新加 Mac 版文字后两边都要跑一下
- **hook 转发**：`%USERPROFILE%\.agentdock\agentdock-hook.cmd <agent>`，用系统自带的 `curl.exe` 把 stdin 发到 `POST /hook`。和 Mac 版不同，事件一律发到同一个地址，由 AgentDock 决定：能批准的 agent 的 PermissionRequest 挂着等（最多 30 秒），其他立刻回；Cursor / Antigravity 要的 stdout JSON 也由 AgentDock 回（`beforeSubmitPrompt` 回 `{"continue":true}`），AgentDock 没开时脚本自己回兜底。写进配置的命令用正斜杠路径，没有空格时不加引号，cmd / Git Bash / PowerShell 都能跑
- **进度汇报**：MCP 配置写 `command = AgentDock.exe`、`args = [~/.agentdock/agentdock-mcp.js, <agent>]`、`env ELECTRON_RUN_AS_NODE=1`（让 exe 当 Node 用，不开界面）。不支持 env 的 agent：`main.js` 一开头看到参数里有 agentdock-mcp.js 也会直接进 MCP 模式。Claude Code 的 MCP 直接写 `~/.claude.json` 的 `mcpServers`（Windows 上不依赖 claude 命令）
- **跳回终端**：hook 带上 `TERM_PROGRAM`（Windows Terminal 用 `WT_SESSION` 判断），用 PowerShell 找到对应进程的主窗口，还原 + `AppActivate` + `SetForegroundWindow`
- **logo**：`app.getFileIcon` 读本机装好的官方 exe 图标（Claude 桌面版、Cursor、Antigravity、WorkBuddy、ZCode、VS Code…），读不到就是字母方块；托盘图标用标志的方形变体，颜色表示状态，需要你时跳动并带数字（16 / 32px，在后台窗口用 canvas 画）
- **跟 Mac 版的取舍**：去掉了「旧配置自动升级」（Windows 没有旧版本）；`agentdock://` 只在 Windows 上登记（在 Mac 上调试不会抢走 Mac 版的链接）
- **自检**：`npm test`（`scripts/selftest.js`）在临时家目录里接入 / 断开 12 家的 hook 和 MCP、检查用户原有配置原样保留，再模拟一轮会话、Cursor 回复、网页来源拦截、批准流程、MCP stdio。CI 在 windows-latest 上跑一遍（真实 Windows 路径）
- **在 Mac 上看界面**：`HOME=<临时目录> CFFIXED_USER_HOME=<临时目录> AGENTDOCK_USER_DATA=<临时目录>/ud AGENTDOCK_PORT=47397 AGENTDOCK_DEMO=1 AGENTDOCK_SNAPSHOT_DIR=<输出目录> npx electron .`：塞演示会话，依次打开各窗口，把自己的窗口截图存下来后退出（`src/main/debug.js`，不打进安装包）。一定要换 HOME 和端口，否则会读到本机真实配置、和 Mac 版抢 47321
- **打包**：`npm run dist` → `dist/AgentDock-<版本>-win-x64-setup.exe`（NSIS，当前用户安装）和 `-portable.exe`。在 Mac 上交叉编译不需要 wine：`signAndEditExecutable: false`，改由 `scripts/after-pack.js` 用纯 JS 的 resedit 写图标和版本信息。`build/icon.ico` 由 `npm run icon` 从 `Resources/AppIcon-1024.png` 生成
- **浮窗**：窗口固定 548 宽、透明，卡片在里面变形（竖条 ↔ 列表、侧边弹出、原地展开都是 CSS 动画）。界面把 `.hit` 卡片的位置报给主进程（`floatRects`），主进程每 40ms 查一次鼠标位置来切换 `setIgnoreMouseEvents`。不要用 `{forward:true}`：Windows 上它是全系统鼠标钩子，拖别的窗口会闪烁。不要用 `-webkit-app-region: drag`：在 Windows 上拖动区域收不到悬停事件（竖条曾因此展不开），拖动改为 `Grip` 组件 + `dragFloating` IPC 自己移窗口，位置存成右上角锚点 `floatingAnchor`
- **踩坑**：Node 26 下 electron 的 postinstall 解压会静默失败（dist 里只有 LICENSES），手动 `ditto -x -k ~/Library/Caches/electron/*/electron-*.zip node_modules/electron/dist` 并写 `path.txt` 即可；`document.body` 加的 class 不能和组件 class 同名（`panel` 撞了）；Electron 里 `fetch('file://…')` 不行，翻译表走 IPC
- **没在真机验证的**：Git Bash 下执行 `.cmd` hook、Codex 在 Windows 上的 hooks/信任流程（`codex app-server`）、Antigravity 插件里 `./agentdock-hook.cmd`、各家 Windows 安装目录（logo 查找）、托盘面板贴任务栏的位置

## 6.4.9 一键安装 / 让 agent 安装（0.2.1，2026-12-09）

- `scripts/install.sh`（macOS）、`scripts/install.ps1`（Windows）：下载最新 Release → 安装 → 按 `--connect none|auto|列表` 和 `--mcp` 接入 → 打开。下载顺序：`--from` 本地文件 → 已登录的 `gh`（私有仓库也能下）→ `releases/latest/download/` 公开地址。所以 Release 里每个安装包都要再传一份**固定文件名**（`AgentDock-macos-universal.zip`、`AgentDock-win-x64-setup.exe`），CI 已经会传
- **发版（0.3.0 起 Mac / Windows 分开）**：Mac 打 `v*` 标签（如 `v0.3.0`），Windows 打 `win-v*` 标签（如 `win-v0.3.0-beta.4`，带 `-` 的自动标成预发布）。两个安装脚本都从「最新正式版」下载固定文件名，所以：
  - Mac 正式版的 Release 里也要放一份当前 Windows 正式版的 `AgentDock-win-x64-setup.exe`（以及带版本号的那份），否则 Windows 一键安装会下载失败；Windows 发正式版时同理放一份当前 Mac 的 zip
  - **两边一起发同一个版本**（如 0.3.1）：只打 `v*` 标签、不打 `win-v*`。先推 main（windows.yml 在 main 上会打包成 artifact），用 `gh run download <run> -n AgentDock-windows-x64` 取回安装包；先 `gh release create v0.3.1 --latest` 写好说明，再推标签让 macos.yml 附上 zip，最后把 Windows 的 setup / portable 和固定名 `AgentDock-win-x64-setup.exe` 传上去
  - 每个正式版 Release 都要带 `AgentDock-reel.mp4`：README 的宣传片链接指向 `releases/latest/download/AgentDock-reel.mp4`，漏了就 404（0.3.0 漏过）
  - 仓库 2026-12-14 起公开，GitHub 的 Mac 机器不再收费，Mac CI 正常跑。要在本机打包：`UNIVERSAL=1 ./scripts/build-app.sh`，按 macos.yml 的步骤打 zip 后 `gh release upload`；改过项目路径后要先删 `.build/u-arm64`、`.build/u-x86_64`，否则编译缓存路径对不上
- `docs/install-with-agent.md` 是写给 agent 看的步骤（先问用户接哪些、跑脚本、看状态表、提醒重启 agent），README 里给用户一句可以复制给 agent 的话
- **install.ps1 必须保持纯 ASCII**：`irm | iex` 会保留 UTF-8 BOM（BOM 会让 `param()` 解析失败），而 Windows PowerShell 5.1 用 `-File` 运行时把不带 BOM 的文件当 ANSI 读（中文会破坏引号）。只有 ASCII 两种方式都行
- install.sh 里变量后面紧跟中文时要写 `${VAR}`，否则在部分 locale 下 bash 会把中文字节当成变量名的一部分（`set -u` 直接报错）
- **0.2.1 修的坑**：重新标记 Codex hook 信任时，删除旧 `[hooks.state.*]` 表会把紧跟其后的 `# >>> agentdock-mcp` 注释一起删掉；下次接入进度汇报找不到开头标记，又追加一整块 → `[mcp_servers.agentdock]` 重复 → Codex 整份 config.toml 读不进去（hooks/list 返回 `duplicate key`）。修法：删表遇到注释行就停；写入带标记的块时，发现只剩结尾标记的残缺块，就连同上方紧挨着的内容一起删掉再写（已坏的配置会被自动修好）。两个平台都改了，selftest 有回归用例

## 6.5 设计稿

- 设计稿（Illustrator 文件、PDF、画布源文件）只留在作者本地，不放进仓库：里面有各家 agent 的官方 logo 图片
- 界面里的各家 logo 是运行时从用户本机已安装的 app 里读取的（`Theme.swift` 的 `AgentIcons`），仓库不包含第三方商标图片

## 7. 下一步

0. 在真实 Windows 电脑上走一遍 Windows 版（见 6.4.8 末尾「没在真机验证的」）
1. 在真实会话里验证 Cursor / Copilot CLI / Qwen Code / OpenCode / Antigravity 的接入，以及 Qwen Code 的「在 AgentDock 里批准」
2. 接入 OpenMausBot（订阅它的 /api/events）
3. 确认 Kimi 的 PermissionRequest 是否接受决定输出
4. 设计稿里还没做的：「卡住了」状态（可从 StopFailure / 工具失败推断）、AI 风险评估、LLM 进度摘要、菜单栏用 logo 表示状态
5. 设置项：批准等待时长、是否用系统通知代替弹窗
6. 批准等待时长支持更长（要改 hook 超时并升级已接入的配置）

## 6.4.10 Antigravity 插件拦下所有工具调用（0.2.2，2026-12-10）
- 现象：Antigravity 2.39 里每次工具调用都报 `tool call denied by pre-tool hook: `（原因为空）
- 原因：Antigravity 的 PreToolUse hook 必须在 stdout 回 `{"decision": "allow|deny|ask|force_ask"}`，我们回的 `{}` 被插件 hook 当成拒绝（官方文档说用户级 hook 会 fail open，插件里实际不是）
- 修法：Antigravity 不再接 PreToolUse，只用 PostToolUse；也不回 `allow`，以免绕过它自己的权限确认。代价是 Antigravity 提问（ask_question / notify_user）不再显示成「需要你」
- 旧版装的插件：Mac 在启动时 `needsUpgrade` → 重新 connect；Windows `antigravityRefreshIfInstalled()`。selftest 有回归用例
- 已在真实的 Antigravity 2.39 会话里验证：修复后工具调用全部正常

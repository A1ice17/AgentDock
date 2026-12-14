<p align="center"><img src="Resources/AppIcon-1024.png" width="128" alt="AgentDock icon"></p>

<h1 align="center">AgentDock</h1>

<p align="center">A macOS menu bar / Windows tray widget that shows every local AI coding agent at a glance<br>who's working, how far along they are, and who's waiting for your approval</p>

<p align="center"><a href="README.md">中文</a> · English · <a href="README.ja.md">日本語</a></p>

<p align="center"><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4"><img src="docs/reel.webp" width="800" alt="AgentDock promo preview"></a><br><sub><a href="https://github.com/A1ice17/AgentDock/releases/latest/download/AgentDock-reel.mp4">▶ Click to watch the full HD version (34 s MP4)</a></sub></p>

---

With several Claude Code, Codex, Gemini CLI… sessions open at once, it's hard to tell which one is waiting for you and which one has finished. AgentDock gathers them in the menu bar and a small always-on-top window:

- **Needs you**: champagne highlight, a bouncing menu bar icon, a popup and a sound. For some agents you can click **Approve / Deny** right in the popup
- **Working**: white; a thin progress line along the bottom of the card moves forward with each step, and the card shows the current step
- **Done**: a small banner that disappears after 4 seconds
- Click any card to jump back to the terminal that session is running in

Everything runs locally: agents send events through hooks to `127.0.0.1:47321`. No network access, nothing is uploaded.

## Supported agents

| Agent | Session status | Progress reporting | Approve in AgentDock |
|---|:-:|:-:|:-:|
| Claude Code | ✓ | ✓ | ✓ |
| Codex (CLI and desktop app) | ✓ | ✓ | ✓ |
| Qwen Code | ✓ | ✓ | ✓ |
| Gemini CLI | ✓ | ✓ | |
| Kimi Code | ✓ | ✓ | |
| DeepSeek Harness | ✓ | ✓ | |
| Google Antigravity | ✓ | ✓ | |
| Cursor | ✓ | ✓ | |
| GitHub Copilot CLI | ✓ | ✓ | |
| OpenCode | ✓ | ✓ | |
| WorkBuddy (Tencent) | ✓ | ✓ | ✓ |
| ZCode (Zhipu) | ✓ | ✓ | ✓ |
| Your own agent / harness | ✓ | ✓ | |

- **Session status**: events such as "started", "tool call", "waiting for you" and "finished" come from each agent's official hook mechanism
- **Progress reporting**: a local MCP tool `report_progress` lets the agent report "step X of Y" itself
- Cursor, Copilot CLI, Qwen Code, OpenCode, Antigravity, WorkBuddy and ZCode support follows their official docs and has been tested with simulated events, but not yet extensively in real sessions. Issues are welcome

## Installation

### Let an agent install it

Send this to Claude Code, Codex or any other coding agent:

```
Install AgentDock for me: follow the steps in https://github.com/A1ice17/AgentDock/blob/main/docs/install-with-agent.md
```

The agent asks which agents to connect, then downloads, installs, connects and reports back.

Or run one line yourself (`--connect auto` connects every agent installed on this computer, `--mcp` also connects the progress tool; with no options it only installs):

```bash
# macOS
curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash -s -- --connect auto --mcp
```

```powershell
# Windows (PowerShell)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1))) -Connect auto -Mcp
```

### Manual install

**Download** `AgentDock-<version>-macos-universal.zip` (Apple silicon and Intel) from [Releases](https://github.com/A1ice17/AgentDock/releases), unzip it and drag `AgentDock.app` into Applications. Requires macOS 14 or later.

The app isn't notarized, so the first time macOS says it can't verify the developer. That isn't a malware warning; Apple just doesn't know who made it:
- **macOS 15 and later**: double-click once so it's blocked, then open **System Settings → Privacy & Security**, click **Open Anyway** near the bottom and confirm with your password
- **macOS 14**: right-click `AgentDock.app` in Finder → **Open**, then **Open** again in the dialog

Installing with the one-line command above skips this prompt. Only allow it if you downloaded the app from this repo's Releases.

**Build it yourself**: requires macOS 14 or later and Xcode or the Command Line Tools (Swift 5.10+).

```bash
git clone https://github.com/A1ice17/AgentDock.git
cd AgentDock
./scripts/build-app.sh          # builds build/AgentDock.app
open build/AgentDock.app
```

On first launch a welcome guide walks you through choosing a language, picking the agents to connect and choosing how you want to be alerted. You can reopen it later from **Settings → About → Welcome Guide**.

To keep using it, drag `build/AgentDock.app` into your Applications folder and turn on **Launch at login** in AgentDock's settings.

> The app is ad-hoc signed locally. If you got a prebuilt copy from someone else, macOS may block it the first time; allow it with the steps under **Download** above.

## Windows version

The `windows/` folder holds the Windows x64 version (Electron), with the same features as the Mac app: a tray icon and tray panel, the floating window, popups when an agent needs you (by the taskbar corner), the main window, the first-run guide, three languages, chimes, Approve / Deny from AgentDock, the progress tool, and custom agents (`agentdock://` links).

**Download** from GitHub Releases (or the artifacts of the latest "Windows build" run under Actions):

- `AgentDock-<version>-win-x64-setup.exe`: installer, installs for the current user, no admin rights needed
- `AgentDock-<version>-win-x64-portable.exe`: portable, just run it

The builds aren't code-signed, so SmartScreen may say "Windows protected your PC" the first time. Click "More info → Run anyway". Requires Windows 10 1803 or later (for the built-in `curl.exe`).

**Build it yourself** (Node.js 20+; cross-compiling from macOS / Linux works too):

```bash
cd windows
npm ci
npm test            # self-test: connects / disconnects every agent in a temp folder, simulates events and approvals
npm run dist        # writes the installer and the portable exe to dist/
```

Differences from the Mac app:

- The menu bar becomes the system tray: left-click opens the panel, right-click shows the menu. If the icon is hidden under "^", pin it in the taskbar settings
- The hook forwarder is `%USERPROFILE%\.agentdock\agentdock-hook.cmd` (using Windows' built-in `curl.exe`); the progress tool runs from `AgentDock.exe` itself
- Clicking a card brings the session's terminal window to the front (Windows Terminal, VS Code, Cursor, WezTerm, Git Bash, …)
- Command line: `AgentDock.exe --status`, `--connect <agent>`, `--disconnect <agent>`, `--connect-mcp <agent>`, `--connect-custom "agentdock://connect?..."`

> The Windows version is ported from the Mac app. Its self-test and UI have been checked on macOS but not yet widely on real Windows PCs. Issues are welcome.

## User guide

### 1. Connect agents

Click the menu bar icon and choose **Connect Agents…** from the menu in the top-right corner of the panel (this opens the Connect page in the main window):

1. The list shows which agents are installed on your Mac
2. Click **Connect** to preview exactly which config file will change and what will be added
3. After you confirm, AgentDock **backs up the original file** (`<file>.agentdock-backup-<time>`) and only adds entries marked `agentdock`. Your own settings are left alone
4. **Progress Reporting (MCP)** further down is connected separately; once installed, the agent reports which step it's on

Only sessions started **after** connecting show up (running sessions don't re-read their config). Quit the Codex desktop app with ⌘Q and reopen it.

Click **Disconnect** at any time and AgentDock removes only the entries it added.

### 2. Watch the status

| Where | What |
|---|---|
| Menu bar icon | Logos of active agents stacked together; the one waiting for you bounces and shows a count |
| Menu bar panel | All sessions, sorted by "needs you → working → done" |
| Floating window | Draggable and always on top. One row per agent platform; hover to see its sessions. Can shrink to an edge strip |
| Main window | Home (cards waiting for you, working, recent activity), All Sessions, Connect Agents, Settings. The sidebar can collapse into a slim capsule |

<p align="center"><img src="docs/manual-main.png" width="800" alt="AgentDock main window: Home"></p>

**Collapse the sidebar into a capsule**: click ‹ next to "AgentDock" in the top-left of the main window and the sidebar shrinks into a slim capsule on the left, leaving more room for Home and your sessions. The capsule keeps the Home, All Sessions, Connect Agents and Settings buttons, and below them a status ring for each agent:

- White ring: working; the ring fills as the work progresses
- Thin champagne ring with a dot in the corner: waiting for you
- Faded: done

Click an agent to open its most urgent session. Click › at the bottom of the capsule (or the icon at the top) to expand it again. AgentDock remembers whether you left it collapsed or expanded.

<p align="center"><img src="docs/manual-sidebar-collapsed.png" width="800" alt="Sidebar collapsed into a capsule"></p>

**Floating window**: one row per agent. Click the strip button in the top-right to shrink it into a column of status rings along the edge; hover to expand it again.

<p align="center"><img src="docs/manual-floating.png" width="370" alt="Floating window and edge strip"></p>

Progress: most agents don't report real progress, so AgentDock estimates it from the number of steps and shows it as a thin white line along the bottom of the card (with a glowing dot at its tip), never as a percentage. With progress reporting installed, it shows the agent's own "4 / 7".

### 3. Approve / Deny

When Claude Code, Codex, Qwen Code, WorkBuddy or ZCode asks for permission, AgentDock pops up a card showing the command:

- Click **Approve** or **Deny** and the answer goes straight back to the agent, no need to switch to the terminal
- Click **Handle in Terminal**, or do nothing within the wait time (30 seconds by default, adjustable in Settings), and it's handed back to the terminal where the agent asks you as usual
- If AgentDock isn't running, the agent works exactly as before

Other agents also trigger a popup and a sound when they need you, but you answer them in the terminal.

### 4. Connect your own agent

If your agent supports Claude Code–style hooks (JSON) or MCP, add it under **Connect Agents → Custom Agents → Add**, or give your users a one-line command:

```bash
open "agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json&rules=~/.myagent/AGENTS.md&app=com.example.myagent"
```

| Parameter | Description |
|---|---|
| `name` | Required. Display name |
| `id` | Optional. Derived from the name by default |
| `hooks` | Hook config file in Claude Code format (JSON) |
| `mcp` | MCP config file: `.json` gets `mcpServers.agentdock`, `.toml` gets `[mcp_servers.agentdock]` |
| `rules` | Global rules file (Markdown); a short "please report progress" note is appended |
| `app` | Which app's icon to use: a bundle id or a `.app` path |

At least one of `hooks` and `mcp` is required. When the link is opened, AgentDock shows a dialog listing the files it will change and writes nothing until you confirm. Paths must be inside your home folder.

Programs without a hook mechanism can post events directly:

```bash
curl -X POST http://127.0.0.1:47321/event \
  -H 'X-AgentDock-Agent: myagent' -H 'Content-Type: application/json' \
  -d '{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/path/to/project","prompt":"Fix login"}'
```

The event format matches Claude Code hooks (`SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `Notification`, `Stop`, `SessionEnd`).

### 5. Settings

| Section | Options |
|---|---|
| General | Language (System / 中文 / English / 日本語, applies immediately), launch at login, open main window at launch |
| Floating window | Show / hide, show at launch, how an agent's sessions appear on hover (side panel / inline) |
| Alerts & Sounds | Alert style (AgentDock popup / system notifications / don't pop up), alert when an agent finishes, approval wait time (10 / 20 / 30 s), alert sound (crisp / system / off, with preview) |
| Privacy & Data | Clear finished sessions and recent activity, show `~/.agentdock` in Finder |
| About | Version, GitHub, reopen the welcome guide |

### 6. Command line

```bash
APP=build/AgentDock.app/Contents/MacOS/AgentDock
$APP --status                          # install / connection status of each agent
$APP --connect claude                  # connect session status (hooks)
$APP --disconnect claude
$APP --connect-mcp codex               # connect progress reporting (MCP)
$APP --disconnect-mcp codex
$APP --connect-custom "agentdock://connect?name=..."
$APP --disconnect-custom <id>
```

Agent names: `claude` `codex` `gemini` `kimi` `deepseek` `antigravity` `cursor` `copilot` `qwen` `opencode` `workbuddy` `zcode`.

## Uninstall

1. Disconnect every agent on the Connect Agents page (or use `--disconnect` / `--disconnect-mcp`)
2. Quit AgentDock and delete the app
3. Delete `~/.agentdock/` (hook script, MCP launcher, custom agent list)
4. To remove settings too: `defaults delete local.agentdock`

The `.agentdock-backup-*` files created when connecting can be deleted whenever you like.

## FAQ

**I can't see the menu bar icon.** On notched Macs, when the menu bar is crowded, macOS hides some icons behind the notch. Use the floating window instead, or ⌘-drag menu bar icons to rearrange them.

**I connected an agent but no sessions appear.** Only sessions started after connecting show up. Quit the Codex desktop app completely (⌘Q) and reopen it. Gemini CLI disables MCP tools in untrusted folders; that's Gemini's own behavior.

**Does it slow agents down?** The hook script sends requests in the background and waits at most 1 second; if AgentDock isn't running it fails silently right away. Only permission requests wait for AgentDock's answer (at most 30 seconds, then handed back to the terminal).

## How it works

```
agent hooks ─► ~/.agentdock/agentdock-hook.sh <agent> ─► POST 127.0.0.1:47321/event
agent MCP   ─► AgentDock --mcp <agent> (report_progress) ─┘
                                                          ▼
                     AgentDock: session state → menu bar / floating window / popup / main window
```

Source layout, per-agent integration details and lessons learned are in [DEVNOTES.md](DEVNOTES.md) (Chinese).

## Contributing

Found a problem or have an idea? [Open an issue](https://github.com/A1ice17/AgentDock/issues/new/choose) — there are short templates. PRs are welcome too, especially:

- Verifying Cursor, Copilot CLI, Qwen Code, OpenCode, Antigravity, WorkBuddy and ZCode in real sessions
- Supporting more agents
- Improving the English and Japanese translations (`Sources/AgentDock/Translations.swift`; run `python3 scripts/check-translations.py` afterwards)

Please read [DEVNOTES.md](DEVNOTES.md) before making changes. When adding an agent, follow the same rules: back up config files before changing them, and only add or remove entries marked `agentdock`.

## Poster

English A4 poster, front and back, ready for double-sided printing: [PDF](docs/poster/AgentDock-poster-en.pdf) · [Front](docs/poster/AgentDock-poster-en-front.png) · [Back](docs/poster/AgentDock-poster-en-back.png)

## License

[MIT](LICENSE)

Agent icons shown in the UI are read from apps installed on your Mac; the repository doesn't include them. They are trademarks of their respective owners.

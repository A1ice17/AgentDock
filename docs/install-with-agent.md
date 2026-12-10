# Installing AgentDock (instructions for AI agents)

You are an AI coding agent (Claude Code, Codex, Gemini CLI, Cursor, …) and the user asked you to install AgentDock: a local menu bar (macOS) / tray (Windows) app that shows the status of the user's AI coding agents and lets them approve requests from a popup. Follow these steps. Reply to the user in their own language.

## 1. Ask before changing anything

Installing the app itself is safe. **Connecting agents edits their config files** (for example `~/.claude/settings.json`, `~/.codex/hooks.json` and `~/.codex/config.toml`). AgentDock backs each file up first (`*.agentdock-backup-<time>`) and restores it on disconnect, but still ask the user:

1. Which agents to connect: `auto` (every agent installed on this computer) or a list such as `claude,codex`.
2. Whether to also connect the progress tool (`report_progress`, an MCP server), so agents report "step 3 of 7".

If the user already said what they want, don't ask again. If they don't care, use `--connect auto --mcp`.

Agent ids: `claude` `codex` `gemini` `kimi` `deepseek` `antigravity` `cursor` `copilot` `qwen` `opencode` `workbuddy` `zcode`.

## 2. Run the installer

**macOS** (macOS 14+, Apple silicon or Intel):

```bash
curl -fsSL https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.sh | bash -s -- --connect auto --mcp
```

**Windows** (Windows 10 1803+ / 11, x64, PowerShell):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1))) -Connect auto -Mcp
```

Options (macOS / Windows):

| | macOS | Windows |
|---|---|---|
| Agents to connect | `--connect none\|auto\|claude,codex` | `-Connect none\|auto\|claude,codex` |
| Also connect the progress tool | `--mcp` | `-Mcp` |
| Specific version | `--version v0.2.1` | `-Version v0.2.1` |
| Install from a local file | `--from AgentDock-macos-universal.zip` | `-From AgentDock-win-x64-setup.exe` |
| Don't start the app | `--no-open` | `-NoOpen` |

- The script downloads the latest release, installs it (macOS: `/Applications`, or `~/Applications` without write access; Windows: `%LOCALAPPDATA%\Programs\AgentDock`, no admin rights), connects the agents, starts AgentDock, and prints a status table.
- If the download fails because the repository is private, the user needs the GitHub CLI signed in to an account with access (`gh auth login`); the script uses `gh` automatically when it is signed in.
- Run it in the user's own shell (not a sandbox that blocks network access or writes to the home folder). If your sandbox blocks it, show the user the command and ask them to run it.

## 3. Check the result

The script ends with a table like:

```
  claude       installed=true   hooks=true   mcp=true
  codex        installed=true   hooks=true   mcp=true
```

`hooks=true` means session status is connected; `mcp=true` means the progress tool is connected. You can check again at any time:

- macOS: `/Applications/AgentDock.app/Contents/MacOS/AgentDock --status`
- Windows: `& "$env:LOCALAPPDATA\Programs\AgentDock\AgentDock.exe" --status`

If a line printed by `--connect` contains a `note=…`, pass it on to the user (for example, Codex may ask them to trust the hooks with `/hooks`).

## 4. Tell the user what's next

- **Connected agents only start reporting after they restart.** Ask the user to fully quit and reopen them (including you, if you were connected).
- AgentDock lives in the menu bar (macOS) or the system tray (Windows; it may be hidden under "^"). A floating window shows the agents; when one needs approval, a popup appears.
- On Windows, the first launch of an unsigned app can show SmartScreen: "More info → Run anyway".
- On macOS, the install script removes the download quarantine flag, so there is no "unverified developer" prompt. If the user later downloads the zip by hand, macOS 15+ needs System Settings → Privacy & Security → Open Anyway (macOS 14: right-click → Open).

## Uninstall / disconnect

Disconnect before removing the app, so the agents' configs are restored:

```bash
AgentDock --disconnect <agent>        # session status
AgentDock --disconnect-mcp <agent>    # progress tool
```

Then delete `AgentDock.app` (macOS) or use "Uninstall AgentDock" in Windows Settings → Apps.

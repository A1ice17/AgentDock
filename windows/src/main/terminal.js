// 跳回会话所在的终端：按 hook 带来的 TERM_PROGRAM 找到对应进程，把它的窗口提到最前（最小化了就还原）。
const { execFile } = require('child_process')

const MAP = {
  windowsterminal: ['WindowsTerminal'],
  vscode: ['Code', 'Cursor', 'Windsurf', 'Trae', 'Code - Insiders', 'VSCodium'],
  cursor: ['Cursor'],
  wezterm: ['wezterm-gui'],
  alacritty: ['alacritty'],
  mintty: ['mintty'],
  tabby: ['Tabby'],
  hyper: ['Hyper'],
  warpterminal: ['warp'],
  'jetbrains-jediterm': ['idea64', 'pycharm64', 'webstorm64', 'goland64', 'clion64', 'rider64'],
}
const FALLBACK = ['WindowsTerminal', 'pwsh', 'powershell', 'cmd']

function candidates(terminal) {
  const t = String(terminal || '').toLowerCase().replace(/\.exe$/, '')
  if (!t) return FALLBACK
  return MAP[t] || [terminal.replace(/\.exe$/i, ''), ...FALLBACK]
}

function psQuote(s) { return `'${String(s).replace(/'/g, "''")}'` }

function activate(terminal) {
  if (process.platform !== 'win32') return
  const names = candidates(terminal).map(psQuote).join(',')
  const script = `
$ErrorActionPreference = 'SilentlyContinue'
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class ADWin {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int n);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
}
"@
foreach ($n in @(${names})) {
  $p = Get-Process -Name $n | Where-Object { $_.MainWindowHandle -ne 0 } | Sort-Object StartTime -Descending | Select-Object -First 1
  if ($p) {
    if ([ADWin]::IsIconic($p.MainWindowHandle)) { [ADWin]::ShowWindowAsync($p.MainWindowHandle, 9) | Out-Null }
    (New-Object -ComObject WScript.Shell).AppActivate($p.Id) | Out-Null
    [ADWin]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
    break
  }
}`
  execFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-Command', script], { windowsHide: true }, () => {})
}

module.exports = { activate, candidates }

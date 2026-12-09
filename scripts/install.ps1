# AgentDock installer for Windows x64 - run it yourself, or let an AI agent run it for you.
#
#   irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1 | iex
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/A1ice17/AgentDock/main/scripts/install.ps1))) -Connect auto -Mcp
#
# Options:
#   -Connect none|auto|claude,codex,...   which agents to connect (default none: just install, pick them in the welcome guide)
#                                         auto = every agent installed on this PC
#   -Mcp                                  also connect the progress tool (report_progress)
#   -Version <tag>                        install a specific version, e.g. v0.2.0 (default: latest)
#   -From <exe>                           install from a local installer instead of downloading
#   -NoOpen                               don't start AgentDock afterwards
#
# Installs for the current user (%LOCALAPPDATA%\Programs\AgentDock), no admin rights needed.
# Before changing an agent's config, AgentDock backs it up (*.agentdock-backup-<time>) and restores it on disconnect.
#
# Keep this file ASCII-only: `irm | iex` keeps a UTF-8 BOM (which breaks param()), while
# Windows PowerShell 5.1 reads BOM-less files as ANSI. ASCII works in both.
param(
  [string]$Connect = 'none',
  [switch]$Mcp,
  [string]$Version = '',
  [string]$From = '',
  [switch]$NoOpen
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$Repo = 'A1ice17/AgentDock'
$Asset = 'AgentDock-win-x64-setup.exe'
function Say($m) { Write-Host "==> $m" -ForegroundColor Cyan }

if (-not [Environment]::Is64BitOperatingSystem) { throw 'AgentDock needs 64-bit Windows.' }
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { throw 'AgentDock needs Windows 10 1803 or later (built-in curl.exe).' }

$Tmp = Join-Path ([IO.Path]::GetTempPath()) ('agentdock-install-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $Tmp | Out-Null
$Setup = Join-Path $Tmp $Asset
try {
  # 1. Get the installer: local file, then gh (works for private repos), then the public download URL
  $ok = $false
  if ($From) {
    if (-not (Test-Path $From)) { throw "File not found: $From" }
    Copy-Item $From $Setup; $ok = $true
  } else { Say ('Downloading AgentDock ' + $(if ($Version) { $Version } else { '(latest)' })) }
  if (-not $ok -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    gh auth status *> $null
    if ($LASTEXITCODE -eq 0) {
      $ghArgs = @('release', 'download') + $(if ($Version) { @($Version) } else { @() }) + @('--repo', $Repo, '--pattern', $Asset, '--dir', $Tmp)
      gh @ghArgs *> $null
      $ok = ($LASTEXITCODE -eq 0) -and (Test-Path $Setup)
    }
  }
  if (-not $ok) {
    $url = if ($Version) { "https://github.com/$Repo/releases/download/$Version/$Asset" } else { "https://github.com/$Repo/releases/latest/download/$Asset" }
    try { Invoke-WebRequest -Uri $url -OutFile $Setup -UseBasicParsing }
    catch { throw "Download failed: $url`nIf the repository is private, install the GitHub CLI and sign in first (winget install GitHub.cli; gh auth login), then run this again." }
  }

  # 2. Install silently for the current user. A running AgentDock locks its files, so close it first.
  Get-Process AgentDock -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
  Say 'Installing'
  $p = Start-Process -FilePath $Setup -ArgumentList '/S' -PassThru -Wait
  if ($p.ExitCode -ne 0) { throw "Installer exited with code $($p.ExitCode)" }
  $Exe = Join-Path $env:LOCALAPPDATA 'Programs\AgentDock\AgentDock.exe'
  if (-not (Test-Path $Exe)) { throw "Not found after install: $Exe" }
  Say "Installed $Exe ($((Get-Item $Exe).VersionInfo.ProductVersion))"

  # 3. Connect agents
  $status = (& $Exe --status | Out-String) -split "`r?`n" | Where-Object { $_ }
  $list = @(switch ($Connect) {
    { $_ -in @('', 'none') } { }
    'auto' { $status | Where-Object { ($_ -split "`t")[1] -eq 'installed=true' } | ForEach-Object { ($_ -split "`t")[0] } }
    default { $Connect -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } }
  })
  foreach ($a in $list) {
    Say "Connecting $a"
    & $Exe --connect $a | Out-String | Write-Host
    if ($Mcp) { & $Exe --connect-mcp $a | Out-String | Write-Host }
  }
  if ($list.Count -gt 0) {
    # Already set up from the command line: skip the welcome guide
    $prefsDir = Join-Path $env:APPDATA 'AgentDock'
    $prefsFile = Join-Path $prefsDir 'prefs.json'
    New-Item -ItemType Directory -Force -Path $prefsDir | Out-Null
    $prefs = if (Test-Path $prefsFile) { Get-Content $prefsFile -Raw -Encoding UTF8 | ConvertFrom-Json } else { [pscustomobject]@{} }
    $prefs | Add-Member -NotePropertyName onboarded -NotePropertyValue $true -Force
    [IO.File]::WriteAllText($prefsFile, ($prefs | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
  }

  # 4. Start
  if (-not $NoOpen) { Start-Process -FilePath $Exe }

  Write-Host ''
  Say 'Status'
  (& $Exe --status | Out-String) -split "`r?`n" | Where-Object { $_ } | ForEach-Object {
    $c = $_ -split "`t"; Write-Host ('  {0,-12} {1,-16} {2,-12} {3}' -f $c[0], $c[1], $c[2], $c[3])
  }
  Write-Host ''
  if ($list.Count -gt 0) { Write-Host 'Done. Quit and reopen the connected agents so they start reporting to AgentDock.' }
  else { Write-Host 'Done. AgentDock opens with a welcome guide where you can pick the agents to connect.' }
}
finally {
  Remove-Item -Recurse -Force $Tmp -ErrorAction SilentlyContinue
}

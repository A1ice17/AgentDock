// 各家 agent 的 logo：从本机装好的官方程序里取图标（app.getFileIcon），取不到界面上就显示字母方块。
const path = require('path')
const { app } = require('electron')
const { localAppData, home, exists, env } = require('./base')
const C = require('./custom')

function candidates() {
  const la = localAppData()
  const pf = env('ProgramFiles') || 'C:\\Program Files'
  const prog = (...p) => path.join(la, 'Programs', ...p)
  return {
    'Claude Code': [path.join(la, 'AnthropicClaude', 'claude.exe'), path.join(la, 'Programs', 'Claude', 'Claude.exe')],
    Codex: [prog('Codex', 'Codex.exe'), path.join(la, 'Codex', 'Codex.exe')],
    Cursor: [prog('cursor', 'Cursor.exe'), prog('Cursor', 'Cursor.exe')],
    Antigravity: [prog('Antigravity', 'Antigravity.exe')],
    WorkBuddy: [prog('WorkBuddy', 'WorkBuddy.exe'), prog('workbuddy', 'WorkBuddy.exe'), path.join(pf, 'WorkBuddy', 'WorkBuddy.exe')],
    ZCode: [prog('ZCode', 'ZCode.exe'), prog('zcode', 'ZCode.exe')],
    'VS Code': [prog('Microsoft VS Code', 'Code.exe'), path.join(pf, 'Microsoft VS Code', 'Code.exe')],
    DeepSeek: [prog('DeepSeek', 'DeepSeek.exe'), prog('dsh', 'DeepSeek.exe')],
  }
}

let cache = null
async function load(force = false) {
  if (cache && !force) return cache
  const out = {}
  const list = candidates()
  for (const c of C.all()) if (c.app) list[c.name] = [c.app.replace(/^~[\\/]/, home() + path.sep)]
  for (const [name, files] of Object.entries(list)) {
    const file = files.find((f) => /\.exe$/i.test(f) && exists(f))
    if (!file) continue
    try {
      const img = await app.getFileIcon(file, { size: 'large' })
      if (!img.isEmpty()) out[name] = img.toDataURL()
    } catch {}
  }
  cache = out
  return out
}

module.exports = { load }

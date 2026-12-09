// 基础工具：路径、偏好设置、界面文字、配置文件读写（先备份、只动 AgentDock 自己的条目）
const fs = require('fs')
const os = require('os')
const path = require('path')

const PORT = Number(process.env.AGENTDOCK_PORT || 47321)
const MARK = 'agentdock-hook'
const isWin = process.platform === 'win32'

const home = () => os.homedir()
const adDir = () => path.join(home(), '.agentdock')
const env = (k) => (process.env[k] && process.env[k].trim()) || null
const localAppData = () => env('LOCALAPPDATA') || path.join(home(), 'AppData', 'Local')
const appData = () => env('APPDATA') || path.join(home(), 'AppData', 'Roaming')
const exists = (p) => { try { fs.accessSync(p); return true } catch { return false } }
/// 写进配置文件里的路径一律用正斜杠：cmd、Git Bash 都认
const slash = (p) => p.replace(/\\/g, '/')

/// 在 PATH（和 npm 全局目录）里找命令
function which(name) {
  const exts = isWin ? (env('PATHEXT') || '.EXE;.CMD;.BAT').split(';').map((e) => e.toLowerCase()).concat(['']) : ['']
  const dirs = (process.env.PATH || '').split(path.delimiter).concat([
    path.join(appData(), 'npm'), path.join(home(), '.local', 'bin'), path.join(home(), '.npm-global', 'bin'),
    '/opt/homebrew/bin', '/usr/local/bin',
  ])
  for (const d of dirs) for (const e of exts) {
    if (!d) continue
    const p = path.join(d, name + e)
    if (exists(p) && fs.statSync(p).isFile()) return p
  }
  return null
}

// MARK: - 偏好设置（%APPDATA%\AgentDock\prefs.json）

const DEFAULTS = {
  appLanguage: 'system', showFloatingOnLaunch: true, openMainWindowOnLaunch: true,
  alertStyle: 'popup', alertOnDone: true, decisionWait: 30, onboarded: false,
  alertSound: 'crisp', floatingExpandStyle: 'side', floatingStrip: false, launchAtLogin: false,
}
let prefsFile = null
let prefs = { ...DEFAULTS }
function initPrefs(dir) {
  prefsFile = path.join(dir, 'prefs.json')
  try { prefs = { ...DEFAULTS, ...JSON.parse(fs.readFileSync(prefsFile, 'utf8')) } } catch { prefs = { ...DEFAULTS } }
}
const getPref = (k) => prefs[k]
function setPref(k, v) {
  prefs[k] = v
  if (prefsFile) {
    fs.mkdirSync(path.dirname(prefsFile), { recursive: true })
    fs.writeFileSync(prefsFile, JSON.stringify(prefs, null, 2))
  }
}
const allPrefs = () => ({ ...prefs })

// MARK: - 界面文字：源码里写中文原文当 key，{0} {1} 是参数位置；没有翻译就显示中文

const table = require('../i18n.json')
// 启动早期（命令行模式）还拿不到 Electron 的系统语言，先用 Node 的区域设置
let systemLocales = [Intl.DateTimeFormat().resolvedOptions().locale || 'en']
const setSystemLocales = (list) => { systemLocales = list && list.length ? list : ['en'] }
function language() {
  const pick = prefs.appLanguage
  if (pick && pick !== 'system') return pick
  for (const l of systemLocales) {
    if (l.startsWith('zh')) return 'zh'
    if (l.startsWith('ja')) return 'ja'
    if (l.startsWith('en')) return 'en'
  }
  return 'en'
}
function L(key, ...args) {
  let text = key
  const lang = language()
  if (lang === 'en' && table[key]) text = table[key][0]
  if (lang === 'ja' && table[key]) text = table[key][1]
  args.forEach((a, i) => { text = text.split(`{${i}}`).join(String(a)) })
  return text
}

// MARK: - 配置文件

class ADError extends Error {}

function readJSON(file) {
  if (!exists(file)) return {}
  const text = fs.readFileSync(file, 'utf8').replace(/^﻿/, '')
  if (!text.trim()) return {}
  let obj
  try { obj = JSON.parse(text) } catch { obj = null }
  if (!obj || typeof obj !== 'object' || Array.isArray(obj)) throw new ADError(L('{0} 不是有效的 JSON，为安全起见没有修改', path.basename(file)))
  return obj
}

function writeJSON(file, obj) {
  fs.mkdirSync(path.dirname(file), { recursive: true })
  const tmp = file + '.agentdock-tmp'
  fs.writeFileSync(tmp, JSON.stringify(obj, null, 2) + '\n')
  fs.renameSync(tmp, file)
}

function writeText(file, text) {
  fs.mkdirSync(path.dirname(file), { recursive: true })
  const tmp = file + '.agentdock-tmp'
  fs.writeFileSync(tmp, text)
  fs.renameSync(tmp, file)
}

const readText = (file) => { try { return fs.readFileSync(file, 'utf8') } catch { return '' } }

/// 改文件前先备份：<文件>.agentdock-backup-<秒>，同一秒多次加序号
function backup(file) {
  if (!exists(file)) return null
  const base = `${file}.agentdock-backup-${Math.floor(Date.now() / 1000)}`
  let dest = base
  for (let n = 2; exists(dest); n++) dest = `${base}-${n}`
  fs.copyFileSync(file, dest)
  return dest
}

const isOurs = (cmd) => typeof cmd === 'string' && cmd.includes(MARK)

/// Claude Code 格式：{"hooks": {事件: [{matcher?, hooks: [{type, command}]}]}}
const JSONHooks = {
  contains(groups) {
    return Array.isArray(groups) && groups.some((g) => Array.isArray(g && g.hooks) && g.hooks.some((h) => isOurs(h && h.command)))
  },
  stripOurs(hooks) {
    const out = {}
    for (const [event, value] of Object.entries(hooks || {})) {
      if (!Array.isArray(value)) { out[event] = value; continue }
      const kept = value.map((g) => {
        if (!g || !Array.isArray(g.hooks)) return g
        const inner = g.hooks.filter((h) => !isOurs(h && h.command))
        return inner.length ? { ...g, hooks: inner } : null
      }).filter(Boolean)
      if (kept.length) out[event] = kept
    }
    return out
  },
  /// 先去掉我们的旧条目，install 时再按 group(event) 加上；返回备份位置
  update(file, events, install, group) {
    const settings = readJSON(file)
    const hooks = JSONHooks.stripOurs(settings.hooks || {})
    if (install) for (const e of events) hooks[e] = (Array.isArray(hooks[e]) ? hooks[e] : []).concat([group(e)])
    if (Object.keys(hooks).length) settings.hooks = hooks; else delete settings.hooks
    const b = backup(file)
    writeJSON(file, settings)
    return b
  },
  connected(file, events, key = 'hooks') {
    let s
    try { s = readJSON(file) } catch { return false }
    const hooks = key.split('.').reduce((o, k) => (o && o[k]) || null, s)
    return !!hooks && events.every((e) => JSONHooks.contains(hooks[e]))
  },
}

/// 文本文件末尾一段带首尾标记的内容（TOML / YAML / Markdown），方便干净地加上 / 移除
function textBlock(file, marker, block, markdown = false) {
  const [open, close] = markdown ? ['<!-- ', ' -->'] : ['# ', '']
  const begin = `${open}>>> ${marker} (AgentDock 自动添加，断开时会移除)${close}`
  const end = `${open}<<< ${marker}`
  const lines = readText(file).replace(/\r\n/g, '\n').split('\n')
  const out = []
  let skipping = false
  for (const line of lines) {
    if (line.startsWith(`${open}>>> ${marker}`)) { skipping = true; continue }
    if (skipping) { if (line.startsWith(end)) skipping = false; continue }
    if (line.startsWith(end)) {
      // 开头标记丢了的残缺块：连同上方紧挨着的内容一起删掉，免得重复写入（TOML 里会变成重复的键）
      while (out.length && out[out.length - 1].trim()) out.pop()
      continue
    }
    out.push(line)
  }
  let text = out.join('\n')
  while (text.endsWith('\n\n')) text = text.slice(0, -1)
  if (block != null) {
    if (text && !text.endsWith('\n')) text += '\n'
    text += `\n${begin}\n${block}\n${end}${close}\n`
  }
  const b = backup(file)
  if (!text.trim() && block == null) { try { fs.unlinkSync(file) } catch {} ; return b }
  writeText(file, text)
  return b
}

module.exports = {
  PORT, MARK, isWin, home, adDir, env, localAppData, appData, exists, slash, which,
  initPrefs, getPref, setPref, allPrefs, DEFAULTS, setSystemLocales, language, L, table,
  ADError, readJSON, writeJSON, writeText, readText, backup, isOurs, JSONHooks, textBlock,
}

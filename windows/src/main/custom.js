// 自定义 agent：你自己的 agent / harness，用一个 agentdock:// 链接登记进 AgentDock。
//   start "" "agentdock://connect?name=MyAgent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json"
// 参数：name（必填）、id、hooks（Claude Code 格式的 JSON）、mcp（.json / .toml）、rules（.md）、app（logo 用哪个 exe 的图标）
// 登记信息存在 %USERPROFILE%\.agentdock\custom-agents.json。
const fs = require('fs')
const path = require('path')
const { home, adDir, exists, L, ADError, readJSON, writeJSON, readText, JSONHooks, textBlock } = require('./base')
const A = require('./agents')
const M = require('./mcp')

const EVENTS = ['SessionStart', 'UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'Notification', 'Stop', 'SessionEnd']
const RESERVED = new Set([...A.IDS, 'vscode', 'agentdock', 'generic'])
const storePath = () => path.join(adDir(), 'custom-agents.json')

let cache = null
function all() {
  if (cache) return cache
  try { cache = JSON.parse(fs.readFileSync(storePath(), 'utf8')) } catch { cache = [] }
  if (!Array.isArray(cache)) cache = []
  return cache
}
const byId = (id) => all().find((a) => a.id === id) || null
function save(list) { writeJSON(storePath(), list); cache = list }

const slug = (name) => name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '')

function tilde(p) {
  const h = home()
  return p.toLowerCase().startsWith(h.toLowerCase() + path.sep) ? '~/' + p.slice(h.length + 1).replace(/\\/g, '/') : p
}
function oneLiner(a) {
  const q = new URLSearchParams()
  q.set('name', a.name)
  if (a.id !== slug(a.name)) q.set('id', a.id)
  for (const k of ['hooks', 'mcp', 'rules']) if (a[k]) q.set(k, tilde(a[k]))
  if (a.app) q.set('app', a.app)
  return `start "" "agentdock://connect?${q.toString().replace(/\+/g, '%20')}"`
}
function summary(a) {
  const lines = []
  if (a.hooks) lines.push(L('· 先备份 {0}，在里面添加 {1} 个 hook（Claude Code 格式），把会话事件转发给本机的 AgentDock', a.hooks, EVENTS.length))
  if (a.mcp) {
    const how = a.mcp.toLowerCase().endsWith('.toml') ? L('在末尾加一段 [mcp_servers.agentdock]') : L('在 mcpServers 里加入 agentdock')
    lines.push(L('· 先备份 {0}，{1}（进度汇报工具）', a.mcp, how))
  }
  if (a.rules) lines.push(L('· 先备份 {0}，在末尾加一段提醒它汇报进度', a.rules))
  lines.push(L('· 写入转发脚本到 ~/.agentdock/'))
  lines.push(L('只增删 AgentDock 自己的条目，你已有的配置不会改动；可以随时在「接入 Agent」页断开。'))
  return lines.join('\n')
}
const detail = (a) => [a.hooks ? L('会话状态') : null, a.mcp ? L('进度汇报') : null].filter(Boolean).join(' + ')

/// 只允许家目录里、指定扩展名的文件，不允许 ..，也不碰 AgentDock 自己的目录
function checkPath(raw, exts, what) {
  raw = (raw || '').trim()
  if (!raw) return null
  const expanded = /^~[\\/]/.test(raw) ? path.join(home(), raw.slice(2)) : raw
  if (!path.isAbsolute(expanded)) throw new ADError(L('{0} 要写完整路径（/ 或 ~/ 开头）：{1}', what, raw))
  if (expanded.split(/[\\/]/).some((c) => c === '..' || c === '.')) throw new ADError(L('{0} 路径里不能有 .. ：{1}', what, raw))
  const norm = path.resolve(expanded)
  const h = home().toLowerCase() + path.sep
  if (!norm.toLowerCase().startsWith(h)) throw new ADError(L('{0} 只能是你家目录里的文件：{1}', what, raw))
  if (norm.toLowerCase().startsWith(adDir().toLowerCase() + path.sep)) throw new ADError(L('{0} 不能指向 AgentDock 自己的目录', what))
  if (!exts.includes(path.extname(norm).slice(1).toLowerCase())) throw new ADError(L('{0} 必须是 .{1}文件：{2}', what, exts.join(' / .'), raw))
  return norm
}

function make({ name, id, hooks, mcp, rules, app }) {
  name = (name || '').trim()
  if (!name || [...name].length > 40) throw new ADError(L('名字不能为空，最长 40 个字'))
  const sid = slug(id && id.trim() ? id : name)
  if (!sid || sid.length > 32) throw new ADError(L('没法从「{0}」生成英文短名，请加一个 id 参数（英文字母、数字、短横线）', name))
  if (RESERVED.has(sid)) throw new ADError(L('「{0}」是 AgentDock 内置支持的 agent，请直接在「接入 Agent」页接入，或换一个 id', sid))
  const a = { id: sid, name, hooks: checkPath(hooks, ['json'], 'hooks'), mcp: checkPath(mcp, ['json', 'toml'], 'mcp'), rules: checkPath(rules, ['md'], 'rules') }
  if (!a.hooks && !a.mcp) throw new ADError(L('hooks 和 mcp 至少要给一个配置文件路径'))
  if (app && app.trim()) a.app = app.trim()
  for (const k of ['hooks', 'mcp', 'rules']) if (!a[k]) delete a[k]
  return a
}

/// agentdock://connect?...  （命令行传进来的也可能没编码，或者被编码了两次）
function parse(link) {
  let u
  try { u = new URL(String(link).trim()) } catch { throw new ADError(L('链接格式不对')) }
  const host = u.hostname || u.pathname.replace(/^\/+/, '').split('/')[0]
  if (u.protocol !== 'agentdock:' || host !== 'connect') throw new ADError(L('不认识的链接：{0}', link))
  const q = {}
  for (const [k, v] of u.searchParams) if (!(k in q)) q[k] = /%[0-9A-Fa-f]{2}/.test(v) ? safeDecode(v) : v
  return make(q)
}
const safeDecode = (v) => { try { return decodeURIComponent(v) } catch { return v } }

function hooksConnected(a) { return !!a.hooks && JSONHooks.connected(a.hooks, EVENTS) }
function mcpConnected(a) {
  if (!a.mcp) return false
  if (a.mcp.toLowerCase().endsWith('.toml')) return readText(a.mcp).includes(`[mcp_servers.${M.SERVER}]`)
  try { const s = readJSON(a.mcp); return !!(s.mcpServers && s.mcpServers[M.SERVER]) } catch { return false }
}

function removeEntries(a, next) {
  const out = []
  const same = (x, y) => x && y && x.toLowerCase() === y.toLowerCase()
  if (a.hooks && !same(a.hooks, next && next.hooks) && exists(a.hooks)) out.push(JSONHooks.update(a.hooks, EVENTS, false, () => ({})))
  if (a.mcp && !same(a.mcp, next && next.mcp) && exists(a.mcp)) {
    out.push(a.mcp.toLowerCase().endsWith('.toml') ? textBlock(a.mcp, 'agentdock-mcp', null) : M.setJSONServer(a.mcp, null))
  }
  if (a.rules && !same(a.rules, next && next.rules) && exists(a.rules)) out.push(textBlock(a.rules, 'agentdock-mcp', null, true))
  return out.filter(Boolean)
}

function connect(a) {
  const backups = []
  const old = byId(a.id)
  if (old && JSON.stringify(old) !== JSON.stringify(a)) { try { backups.push(...removeEntries(old, a)) } catch {} }
  A.installScript()
  if (a.hooks) {
    backups.push(JSONHooks.update(a.hooks, EVENTS, true, (e) => {
      const g = { hooks: [{ type: 'command', command: A.hookCommand(a.id), timeout: 5 }] }
      if (e === 'PreToolUse' || e === 'PostToolUse') g.matcher = '*'
      return g
    }))
  }
  if (a.mcp) {
    M.installLauncher()
    backups.push(a.mcp.toLowerCase().endsWith('.toml') ? textBlock(a.mcp, 'agentdock-mcp', M.codexBlock(a.id)) : M.setJSONServer(a.mcp, M.entry(a.id)))
  }
  if (a.rules) backups.push(textBlock(a.rules, 'agentdock-mcp', M.RULE, true))
  save(all().filter((x) => x.id !== a.id).concat([a]))
  return backups.filter(Boolean)
}
function disconnect(a) {
  const b = removeEntries(a, null)
  save(all().filter((x) => x.id !== a.id))
  return b
}

module.exports = { EVENTS, all, byId, slug, oneLiner, summary, detail, make, parse, connect, disconnect, hooksConnected, mcpConnected, reset: () => { cache = null } }

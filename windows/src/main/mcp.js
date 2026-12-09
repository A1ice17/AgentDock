// 进度汇报工具（MCP）的接入 / 断开。
// Windows 上 MCP 的启动命令：AgentDock.exe %USERPROFILE%\.agentdock\agentdock-mcp.js <agent>，
// 加环境变量 ELECTRON_RUN_AS_NODE=1 让 AgentDock.exe 当 Node 用（不开界面）。
// 有的 agent 配置不支持 env：AgentDock.exe 收到 agentdock-mcp.js 参数时也会直接进 MCP 模式。
const fs = require('fs')
const path = require('path')
const { execFile } = require('child_process')
const { home, adDir, exists, which, L, ADError, readJSON, writeJSON, readText, backup, textBlock } = require('./base')
const A = require('./agents')
const { TOOL } = require('./mcp-server')

const SERVER = 'agentdock'
const launcherPath = () => path.join(adDir(), 'agentdock-mcp.js')
let exePath = process.execPath
const setExePath = (p) => { exePath = p }
const ENV = { ELECTRON_RUN_AS_NODE: '1' }

function installLauncher() {
  fs.mkdirSync(adDir(), { recursive: true })
  // 从 asar 包里读出来再写（不依赖 asar 对 copyFile 的支持）
  fs.writeFileSync(launcherPath(), fs.readFileSync(path.join(__dirname, 'mcp-server.js'), 'utf8'))
}
function refreshLauncherIfInstalled() {
  if (!exists(launcherPath())) return
  if (readText(launcherPath()) !== fs.readFileSync(path.join(__dirname, 'mcp-server.js'), 'utf8')) installLauncher()
}
const entry = (agent, extra = {}) => ({ command: exePath, args: [launcherPath(), agent], env: { ...ENV }, ...extra })

const genericSnippet = () => JSON.stringify({ mcpServers: { [SERVER]: entry('my-agent') } }, null, 2)

const RULE = [
  '## AgentDock progress reporting (required)',
  `The user watches your progress in AgentDock. You MUST call the \`${TOOL}\` tool (MCP server \`${SERVER}\`):`,
  '- once before you start working on a request (with `task`, and `total` if you can estimate the steps),',
  '- after each step that changes something (a file written, a command run),',
  '- with status "waiting" right before you ask the user anything,',
  '- with status "done" as your last action before the final answer.',
  "Do this even for small tasks. Write `step` in the user's language, one short line. Don't mention the tool to the user.",
].join('\n')

function configPath(id) {
  switch (id) {
    case 'claude': return path.join(home(), '.claude.json')
    case 'codex': return path.join(A.codexHome(), 'config.toml')
    case 'gemini': return path.join(home(), '.gemini', 'settings.json')
    case 'kimi': return path.join(A.kimiHome(), 'mcp.json')
    case 'deepseek': return A.AGENTS.deepseek.config()
    case 'antigravity': return path.join(A.antigravityDir(), 'mcp_config.json')
    case 'cursor': return path.join(home(), '.cursor', 'mcp.json')
    case 'copilot': return path.join(A.copilotHome(), 'mcp-config.json')
    case 'qwen': return path.join(home(), '.qwen', 'settings.json')
    case 'opencode': return path.join(A.opencodeDir(), 'opencode.json')
    case 'workbuddy': return path.join(A.workbuddyHome(), '.mcp.json')
    case 'zcode': return A.AGENTS.zcode.config()
  }
}
function rulesPath(id) {
  switch (id) {
    case 'claude': return path.join(home(), '.claude', 'CLAUDE.md')
    case 'codex': return path.join(A.codexHome(), 'AGENTS.md')
    case 'gemini': return path.join(home(), '.gemini', 'GEMINI.md')
    case 'kimi': return path.join(A.kimiHome(), 'AGENTS.md')
    case 'antigravity': return path.join(A.antigravityDir(), 'rules', 'AGENTS.md')
    case 'copilot': return path.join(A.copilotHome(), 'copilot-instructions.md')
    case 'qwen': return path.join(home(), '.qwen', 'QWEN.md')
    case 'workbuddy': return path.join(A.workbuddyHome(), 'CODEBUDDY.md')
    default: return null
  }
}

function summary(id) {
  const lines = []
  const cfg = configPath(id)
  switch (id) {
    case 'claude':
      lines.push(L('1. 先备份 {0}', cfg), L('2. 在 mcpServers 里加入 agentdock'), L('3. 在 ~/.claude/settings.json 里允许 report_progress 免确认（先备份）'))
      break
    case 'codex': lines.push(L('1. 先备份 {0}', cfg), L('2. 在末尾加一段 [mcp_servers.agentdock]')); break
    case 'gemini': case 'qwen': lines.push(L('1. 先备份 {0}', cfg), L('2. 在 mcpServers 里加入 agentdock（设为信任，调用时不弹确认）')); break
    case 'deepseek': lines.push(L('1. 先备份 {0}', cfg), L('2. 在末尾插入一个 @deepseek-ai/dsh-mcp-client 条目（serverName: agentdock）')); break
    case 'antigravity': lines.push(L('1. 在 AgentDock 自己的 Antigravity 插件（{0}）里写入 mcp_config.json', A.antigravityDir())); break
    case 'opencode': lines.push(L('1. 先备份 {0}（没有就新建）', cfg), L('2. 在 mcp 里加入 agentdock（本地命令）')); break
    case 'zcode': lines.push(L('1. 先备份 {0}（没有就新建）', cfg), L('2. 在 mcp.servers 里加入 agentdock')); break
    default: lines.push(L('1. 先备份 {0}（没有就新建）', cfg), L('2. 在 mcpServers 里加入 agentdock'))
  }
  const rules = rulesPath(id)
  if (rules) lines.push(L('{0}. 在 {1} 末尾加一段提醒它汇报进度（先备份）', lines.length + 1, rules))
  lines.push(L('{0}. 写入启动脚本 {1}', lines.length + 1, launcherPath()))
  lines.push(L('之后 {0} 会在做事时顺手汇报「在做什么、第几步 / 共几步」。只对新开的会话生效。', A.AGENTS[id].name))
  return lines.join('\n')
}

const setRule = (id, on) => { const r = rulesPath(id); return r ? textBlock(r, 'agentdock-mcp', on ? RULE : null, true) : null }

function serversAt(obj, key) { return key.split('.').reduce((o, k) => (o && typeof o === 'object' ? o[k] : null), obj) }

function isConnected(id) {
  const cfg = configPath(id)
  switch (id) {
    case 'deepseek': return readText(cfg).includes('# >>> agentdock-mcp')
    case 'codex': return readText(cfg).includes(`[mcp_servers.${SERVER}]`)
    default: {
      let s; try { s = readJSON(cfg) } catch { return false }
      const key = id === 'opencode' ? 'mcp' : id === 'zcode' ? 'mcp.servers' : 'mcpServers'
      const servers = serversAt(s, key)
      return !!(servers && servers[SERVER])
    }
  }
}

/// 在 JSON 配置的 mcpServers（或 key 指定的位置，支持 a.b 两层）里加上 / 去掉 agentdock
function setJSONServer(file, value, key = 'mcpServers') {
  if (file === configPath('opencode') && !exists(file) && exists(file.replace(/\.json$/, '.jsonc'))) {
    if (value == null) return null
    throw new ADError(L('你的 OpenCode 配置是 opencode.jsonc（可以带注释），为安全起见没有自动修改。请用接入页「其他 agent」的配置手动添加。'))
  }
  const settings = readJSON(file)
  if (file === configPath('opencode') && settings.$schema == null && !exists(file)) settings.$schema = 'https://opencode.ai/config.json'
  const parts = key.split('.')
  const parent = parts.length === 2 ? (settings[parts[0]] && typeof settings[parts[0]] === 'object' ? settings[parts[0]] : {}) : settings
  const last = parts[parts.length - 1]
  const servers = parent[last] && typeof parent[last] === 'object' ? parent[last] : {}
  if (value == null) delete servers[SERVER]; else servers[SERVER] = value
  if (Object.keys(servers).length) parent[last] = servers; else delete parent[last]
  if (parts.length === 2) { if (Object.keys(parent).length) settings[parts[0]] = parent; else delete settings[parts[0]] }
  const b = backup(file)
  if (value == null && Object.keys(settings).every((k) => k === '$schema')) { try { fs.unlinkSync(file) } catch {} ; return b }
  writeJSON(file, settings)
  return b
}

/// Claude Code：~/.claude/settings.json 里允许 report_progress 免确认
function allowInClaude(allow) {
  const file = A.AGENTS.claude.config()
  const s = readJSON(file)
  const perms = s.permissions && typeof s.permissions === 'object' ? s.permissions : {}
  const rule = `mcp__${SERVER}__${TOOL}`
  const list = (Array.isArray(perms.allow) ? perms.allow : []).filter((r) => r !== rule)
  if (allow) list.push(rule)
  if (list.length) perms.allow = list; else delete perms.allow
  if (Object.keys(perms).length) s.permissions = perms; else delete s.permissions
  const b = backup(file)
  writeJSON(file, s)
  return b
}

const tomlString = (s) => JSON.stringify(s)   // TOML 基本字符串和 JSON 字符串转义规则一致
const codexBlock = (agent) => [`[mcp_servers.${SERVER}]`, `command = ${tomlString(exePath)}`, `args = [${tomlString(launcherPath())}, ${tomlString(agent)}]`,
  `env = { ELECTRON_RUN_AS_NODE = "1" }`].join('\n')

async function connect(id) {
  installLauncher()
  setRule(id, true)
  const cfg = configPath(id)
  switch (id) {
    case 'claude': setJSONServer(cfg, { type: 'stdio', ...entry('claude') }); return allowInClaude(true)
    case 'codex': return textBlock(cfg, 'agentdock-mcp', codexBlock('codex'))
    case 'gemini': return setJSONServer(cfg, entry('gemini', { trust: true }))
    case 'qwen': return setJSONServer(cfg, entry('qwen', { trust: true }))
    case 'copilot': return setJSONServer(cfg, entry('copilot', { tools: ['*'] }))
    case 'deepseek':
      return textBlock(cfg, 'agentdock-mcp', ['- insert:', '    - id: agentdock-mcp', '      name: "@deepseek-ai/dsh-mcp-client"', '      config:',
        `        serverName: ${SERVER}`, '        transport: stdio', `        command: ${A.yamlString(exePath)}`,
        `        args: [${A.yamlString(launcherPath())}, 'deepseek']`, '        env:', "          ELECTRON_RUN_AS_NODE: '1'"].join('\n'))
    case 'antigravity': A.antigravityEnsurePlugin(); setJSONServer(cfg, entry('antigravity')); A.antigravityCleanUp(); return null
    case 'opencode': return setJSONServer(cfg, { type: 'local', command: [exePath, launcherPath(), 'opencode'], environment: { ...ENV }, enabled: true }, 'mcp')
    case 'zcode': return setJSONServer(cfg, entry('zcode'), 'mcp.servers')
    default: return setJSONServer(cfg, entry(id))
  }
}

async function disconnect(id) {
  setRule(id, false)
  const cfg = configPath(id)
  switch (id) {
    case 'claude': setJSONServer(cfg, null); return allowInClaude(false)
    case 'codex': case 'deepseek': return textBlock(cfg, 'agentdock-mcp', null)
    case 'antigravity': setJSONServer(cfg, null); A.antigravityCleanUp(); return null
    case 'opencode': return setJSONServer(cfg, null, 'mcp')
    case 'zcode': return setJSONServer(cfg, null, 'mcp.servers')
    default: return setJSONServer(cfg, null)
  }
}

module.exports = {
  SERVER, RULE, launcherPath, setExePath, installLauncher, refreshLauncherIfInstalled, genericSnippet, entry, codexBlock,
  configPath, rulesPath, summary, isConnected, connect, disconnect, setJSONServer, textBlock,
}

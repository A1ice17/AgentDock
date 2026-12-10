// AgentDock 的 MCP 工具 report_progress（stdio）。agent 把它当 MCP server 启动：
//   AgentDock.exe <本文件> <agent>     （环境变量 ELECTRON_RUN_AS_NODE=1，纯 Node 运行，不开界面）
// 收到汇报后 POST 给本机的 AgentDock；AgentDock 没开就什么也不做，不会卡住 agent。
// 这个文件只用 Node 自带模块，会被复制到 %USERPROFILE%\.agentdock\agentdock-mcp.js。
const http = require('http')
const crypto = require('crypto')
const readline = require('readline')

const PORT = Number(process.env.AGENTDOCK_PORT || 47321)
const TOOL = 'report_progress'
const INSTRUCTIONS = 'The user watches your progress in AgentDock, a desktop status widget. You MUST call the report_progress tool: ' +
  'once before you start working on a request (with `task`, and `total` if you can estimate the steps); ' +
  'after each step that changes something (a file written, a command run); ' +
  'with status "waiting" right before you ask the user anything; ' +
  'and with status "done" as your last action before the final answer. ' +
  "Do this even for small tasks. Write `step` in the user's language, one short line. " +
  "It never blocks. Don't mention the tool to the user."

const SCHEMA = {
  name: TOOL,
  description: "Report your current progress to AgentDock, the user's desktop status widget. " +
    'Call it when you start a task, after each meaningful step (a file edited, tests run), ' +
    'when you need the user\'s input (status "waiting"), and when you finish (status "done"). ' +
    "Write `step` in the user's language, under 40 characters. Never blocks; no need to mention it to the user.",
  inputSchema: {
    type: 'object',
    properties: {
      task: { type: 'string', description: 'The overall task, one short line' },
      step: { type: 'string', description: 'What you are doing right now' },
      done: { type: 'integer', description: 'Steps finished so far, if you have a plan' },
      total: { type: 'integer', description: 'Total planned steps, if you have a plan' },
      status: { type: 'string', enum: ['working', 'waiting', 'done'], description: 'working (default), waiting = blocked on the user, done = task finished' },
      message: { type: 'string', description: 'When waiting: what you need from the user' },
    },
    required: ['step'],
  },
  annotations: { readOnlyHint: true, openWorldHint: false },
}

/// MCP 客户端名 → (事件来源, 显示名)
function identify(client) {
  const c = String(client).toLowerCase()
  const known = [
    [['claude'], 'claude', 'Claude Code'], [['codex'], 'codex', 'Codex'], [['antigravity', 'jetski'], 'antigravity', 'Antigravity'],
    [['gemini'], 'gemini', 'Gemini CLI'], [['kimi'], 'kimi', 'Kimi Code'], [['cursor'], 'cursor', 'Cursor'],
    [['deepseek', 'dsh'], 'deepseek', 'DeepSeek'], [['visual studio', 'vscode'], 'vscode', 'VS Code'], [['copilot'], 'copilot', 'Copilot CLI'],
    [['qwen'], 'qwen', 'Qwen Code'], [['opencode'], 'opencode', 'OpenCode'], [['workbuddy', 'codebuddy'], 'workbuddy', 'WorkBuddy'],
    [['zcode'], 'zcode', 'ZCode'],
  ]
  for (const [keys, id, name] of known) if (keys.some((k) => c.includes(k))) return [id, name]
  const pretty = String(client).replace(/-/g, ' ').replace(/\b\w/g, (m) => m.toUpperCase())
  return [c.replace(/ /g, '-'), pretty]
}

function post(event, agent) {
  return new Promise((resolve) => {
    const body = Buffer.from(JSON.stringify(event))
    const term = process.env.TERM_PROGRAM || (process.env.WT_SESSION ? 'WindowsTerminal' : '')
    const req = http.request({
      host: '127.0.0.1', port: PORT, path: '/event', method: 'POST', timeout: 1000,
      headers: { 'Content-Type': 'application/json', 'Content-Length': body.length, 'X-AgentDock-Agent': agent, 'X-AgentDock-Term': term },
    }, (res) => { res.resume(); resolve(res.statusCode < 300) })
    req.on('error', () => resolve(false))
    req.on('timeout', () => { req.destroy(); resolve(false) })
    req.end(body)
  })
}

function run(agentArg) {
  let agentKey = agentArg || null
  let agentName = null
  const sessionID = crypto.randomUUID()
  const cwd = process.cwd()
  const write = (obj) => process.stdout.write(JSON.stringify(obj) + '\n')
  const reply = (id, result) => { if (id != null) write({ jsonrpc: '2.0', id, result }) }
  const fail = (id, code, message) => { if (id != null) write({ jsonrpc: '2.0', id, error: { code, message } }) }

  const rl = readline.createInterface({ input: process.stdin })
  rl.on('line', async (line) => {
    let msg
    try { msg = JSON.parse(line) } catch { return }
    if (!msg || typeof msg.method !== 'string') return
    const { id, method } = msg
    const params = msg.params || {}
    switch (method) {
      case 'initialize': {
        const client = params.clientInfo && params.clientInfo.name
        if (client) {
          const [key, name] = identify(client)
          if (!agentKey) agentKey = key
          agentName = name
        }
        reply(id, {
          protocolVersion: params.protocolVersion || '2025-06-18',
          capabilities: { tools: {} },
          serverInfo: { name: 'agentdock', version: '0.3.0-beta.1' },
          instructions: INSTRUCTIONS,
        })
        break
      }
      case 'ping': reply(id, {}); break
      case 'tools/list': reply(id, { tools: [SCHEMA] }); break
      case 'tools/call': {
        if (params.name !== TOOL) { fail(id, -32602, 'unknown tool'); break }
        const args = params.arguments || {}
        const event = { hook_event_name: 'AgentDockReport', session_id: sessionID, cwd }
        for (const k of ['task', 'step', 'done', 'total', 'status', 'message']) if (args[k] != null) event[k] = args[k]
        if (agentName) event.agent_name = agentName
        const ok = await post(event, agentKey || 'generic')
        reply(id, { content: [{ type: 'text', text: ok ? 'ok' : 'AgentDock is not running; nothing to do.' }] })
        break
      }
      default: if (id != null) fail(id, -32601, 'method not found')
    }
  })
  rl.on('close', () => process.exit(0))
}

module.exports = { run, identify, TOOL }
if (require.main === module) run(process.argv[2] && !process.argv[2].startsWith('-') ? process.argv[2] : null)

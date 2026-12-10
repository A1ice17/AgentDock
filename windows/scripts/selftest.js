// 自检（不开界面）：在临时家目录里接入 / 断开每个 agent，检查用户原有配置原样保留；
// 再模拟一轮会话事件、在 AgentDock 里批准一个权限请求、MCP 汇报进度。
// 用法：node scripts/selftest.js
const fs = require('fs')
const os = require('os')
const path = require('path')
const http = require('http')
const assert = require('assert')
const { spawn } = require('child_process')

const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'agentdock-selftest-'))
process.env.HOME = process.env.USERPROFILE = tmp
process.env.LOCALAPPDATA = path.join(tmp, 'AppData', 'Local')
process.env.APPDATA = path.join(tmp, 'AppData', 'Roaming')
process.env.PATH = ''
for (const k of ['CODEX_HOME', 'CLAUDE_CONFIG_DIR', 'WORKBUDDY_CONFIG_DIR', 'COPILOT_HOME', 'KIMI_CODE_HOME', 'DSH_HOME', 'XDG_CONFIG_HOME']) delete process.env[k]
process.env.AGENTDOCK_PORT = '47398'

const B = require('../src/main/base')
const A = require('../src/main/agents')
const M = require('../src/main/mcp')
const C = require('../src/main/custom')
B.initPrefs(path.join(tmp, 'prefs'))

let failed = 0
const ok = (name) => console.log('  ✓ ' + name)
async function check(name, fn) { try { await fn(); ok(name) } catch (e) { failed++; console.log('  ✗ ' + name + '\n    ' + (e.stack || e).toString().split('\n').slice(0, 3).join('\n    ')) } }
const write = (f, text) => { fs.mkdirSync(path.dirname(f), { recursive: true }); fs.writeFileSync(f, text) }
const read = (f) => (fs.existsSync(f) ? fs.readFileSync(f, 'utf8') : null)
const normJSON = (t) => (t == null ? null : JSON.stringify(JSON.parse(t)))

// 每家先放一份「用户自己的」配置
const userHook = { type: 'command', command: 'echo mine' }
const seeds = {
  claude: [A.AGENTS.claude.config(), JSON.stringify({ model: 'opus', hooks: { Stop: [{ hooks: [userHook] }] } }, null, 2)],
  codex: [A.AGENTS.codex.config(), JSON.stringify({ hooks: { Stop: [{ hooks: [userHook] }] } })],
  gemini: [A.AGENTS.gemini.config(), JSON.stringify({ theme: 'dark' })],
  kimi: [A.AGENTS.kimi.config(), 'model = "k2"\n'],
  deepseek: [A.AGENTS.deepseek.config(), '- insert:\n    - id: mine\n'],
  cursor: [A.AGENTS.cursor.config(), JSON.stringify({ version: 1, hooks: { stop: [{ command: 'echo mine' }] } })],
  qwen: [A.AGENTS.qwen.config(), JSON.stringify({ ui: { theme: 'x' } })],
  workbuddy: [A.AGENTS.workbuddy.config(), JSON.stringify({ env: { A: '1' } })],
  zcode: [A.AGENTS.zcode.config(), JSON.stringify({ hooks: { events: { Stop: [{ hooks: [userHook] }] } }, other: true })],
}
for (const [, [f, t]] of Object.entries(seeds)) write(f, t)
fs.mkdirSync(path.join(tmp, '.gemini', 'config'), { recursive: true })
fs.mkdirSync(path.join(tmp, '.copilot'), { recursive: true })
fs.mkdirSync(path.join(process.env.LOCALAPPDATA, 'Programs', 'cursor'), { recursive: true })
fs.mkdirSync(path.join(tmp, '.config', 'opencode'), { recursive: true })

async function main() {
  console.log('hooks')
  for (const id of A.IDS) {
    if (id === 'codex') continue   // 需要真的 codex 来登记信任，单独测
    await check(`${id}: connect → connected → disconnect → restored`, async () => {
      assert.ok(A.AGENTS[id].installed(), 'installed')
      const before = seeds[id] ? read(seeds[id][0]) : null
      await A.connect(id)
      assert.ok(A.isConnected(id), 'isConnected after connect')
      await A.connect(id)                                   // 再接一次不重复
      assert.ok(A.isConnected(id))
      await A.disconnect(id)
      assert.ok(!A.isConnected(id), 'not connected after disconnect')
      const after = seeds[id] ? read(seeds[id][0]) : null
      if (seeds[id] && seeds[id][1].trim().startsWith('{')) assert.strictEqual(normJSON(after), normJSON(before))
      else if (seeds[id]) assert.strictEqual(after.trim(), before.trim())
    })
  }
  await check('codex: hooks written even without codex binary (trust skipped with note)', async () => {
    const r = await A.connect('codex')
    assert.ok(A.isConnected('codex')); assert.ok(r.note)
    await A.disconnect('codex')
    assert.strictEqual(normJSON(read(seeds.codex[0])), normJSON(seeds.codex[1]))
  })
  await check('hook command uses quoted forward-slash path to .cmd', async () => {
    assert.match(A.hookCommand("claude"), /^"?[^"\\]+agentdock-hook\.cmd"? claude$/)
    assert.ok(A.hookScript().includes('\r\n') && A.hookScript().includes('/hook'))
  })
  await check('duplicate hooks are not added twice', async () => {
    await A.connect('claude'); await A.connect('claude')
    const s = JSON.parse(read(seeds.claude[0]))
    assert.strictEqual(s.hooks.Stop.length, 2)          // 用户的 1 个 + 我们的 1 个
    assert.strictEqual(s.hooks.PermissionRequest[0].hooks[0].timeout, 45)
    await A.disconnect('claude')
  })
  await check('invalid JSON is left alone', async () => {
    write(seeds.gemini[0], '{ not json')
    await assert.rejects(A.connect('gemini'))
    assert.strictEqual(read(seeds.gemini[0]), '{ not json')
    write(seeds.gemini[0], seeds.gemini[1])
  })

  console.log('mcp')
  for (const id of A.IDS) {
    await check(`${id}: mcp connect/disconnect`, async () => {
      const cfg = M.configPath(id)
      const before = read(cfg)
      await M.connect(id)
      assert.ok(M.isConnected(id), 'connected')
      await M.disconnect(id)
      assert.ok(!M.isConnected(id), 'disconnected')
      const after = read(cfg)
      if (before && before.trim().startsWith('{')) assert.strictEqual(normJSON(after), normJSON(before))
      else if (before) assert.strictEqual(after.trim(), before.trim())
      const rules = M.rulesPath(id)
      if (rules && read(rules)) assert.ok(!read(rules).includes('agentdock-mcp'))
    })
  }
  await check('mcp entry runs AgentDock.exe as node with the launcher', async () => {
    const e = M.entry('claude')
    assert.strictEqual(e.env.ELECTRON_RUN_AS_NODE, '1')
    assert.ok(e.args[0].endsWith('agentdock-mcp.js'))
  })

  console.log('custom agents')
  await check('parse + validate links', async () => {
    const a = C.parse('agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.toml')
    assert.strictEqual(a.id, 'my-agent')
    assert.throws(() => C.parse('agentdock://connect?name=x&hooks=~/../etc/passwd.json'))
    assert.throws(() => C.parse('agentdock://connect?name=x&hooks=/etc/x.json'))
    assert.throws(() => C.parse('agentdock://connect?name=claude&hooks=~/a.json'))
    assert.throws(() => C.parse('agentdock://connect?name=x&hooks=~/.agentdock/a.json'))
    assert.throws(() => C.parse('agentdock://connect?name=x'))
    assert.ok(C.oneLiner(a).startsWith('start "" "agentdock://connect?'))
  })
  await check('connect / disconnect custom agent', async () => {
    const a = C.parse('agentdock://connect?name=My%20Agent&hooks=~/.myagent/settings.json&mcp=~/.myagent/mcp.json&rules=~/.myagent/AGENTS.md')
    C.connect(a)
    assert.ok(C.hooksConnected(a) && C.mcpConnected(a))
    C.disconnect(a)
    assert.ok(!C.hooksConnected(a) && !C.mcpConnected(a))
    assert.strictEqual(C.all().length, 0)
  })

  console.log('codex config.toml')
  await check('removing trust tables keeps the MCP block marker that follows them', () => {
    const key = 'C:\\x\\hooks.json:stop:0:0'
    const text = 'model = "x"\n\n[hooks.state."' + A.CodexTrust.escape(key) + '"]\ntrusted_hash = "sha256:1"\n\n# >>> agentdock-mcp (AgentDock 自动添加，断开时会移除)\n[mcp_servers.agentdock]\ncommand = "a"\n# <<< agentdock-mcp\n'
    const r = A.CodexTrust.removeTables(text, [key])
    assert.ok(!r.includes('hooks.state'), r)
    assert.ok(r.includes('# >>> agentdock-mcp'), r)
    assert.ok(r.includes('[mcp_servers.agentdock]'), r)
  })
  await check('a block that lost its start marker is replaced, not duplicated', () => {
    const f = path.join(tmp, 'orphan.toml')
    fs.writeFileSync(f, 'model = "x"\n\n[mcp_servers.agentdock]\ncommand = "old"\n# <<< agentdock-mcp\n\n[other]\na = 1\n')
    B.textBlock(f, 'agentdock-mcp', '[mcp_servers.agentdock]\ncommand = "new"')
    const t = fs.readFileSync(f, 'utf8')
    assert.strictEqual(t.split('[mcp_servers.agentdock]').length - 1, 1, t)
    assert.ok(t.includes('command = "new"') && !t.includes('command = "old"'), t)
    assert.ok(t.includes('[other]\na = 1') && t.includes('model = "x"'), t)
  })

  console.log('antigravity')
  await check('the plugin never hooks PreToolUse (Antigravity treats {} as deny)', () => {
    A.connect('antigravity')
    const spec = JSON.parse(fs.readFileSync(A.AGENTS.antigravity.config(), 'utf8')).agentdock
    assert.ok(!spec.PreToolUse && spec.PostToolUse, JSON.stringify(spec))
  })
  await check('an old plugin with PreToolUse is rewritten on startup', () => {
    const f = A.AGENTS.antigravity.config()
    const old = JSON.parse(fs.readFileSync(f, 'utf8'))
    old.agentdock.PreToolUse = old.agentdock.PostToolUse
    fs.writeFileSync(f, JSON.stringify(old))
    A.antigravityRefreshIfInstalled()
    assert.ok(!JSON.parse(fs.readFileSync(f, 'utf8')).agentdock.PreToolUse)
    A.disconnect('antigravity')
  })

  console.log('sessions')
  const { Store } = require('../src/main/store')
  const store = new Store()
  const H = (agent = 'claude') => ({ 'x-agentdock-agent': agent, 'x-agentdock-term': 'WindowsTerminal' })
  await check('a turn: prompt → tool → edit → stop', async () => {
    store.ingest({ hook_event_name: 'SessionStart', session_id: 's1', cwd: 'C:\\code\\shop' }, H())
    store.ingest({ hook_event_name: 'UserPromptSubmit', session_id: 's1', cwd: 'C:\\code\\shop', prompt: '修复登录\n第二行' }, H())
    store.ingest({ hook_event_name: 'PreToolUse', session_id: 's1', cwd: 'C:\\code\\shop', tool_name: 'Edit', tool_input: { file_path: 'src\\login.ts' } }, H())
    store.ingest({ hook_event_name: 'PostToolUse', session_id: 's1', cwd: 'C:\\code\\shop', tool_name: 'Edit', tool_input: { file_path: 'src\\login.ts' } }, H())
    const s = store.sessions.get('s1')
    assert.strictEqual(s.status, 'working'); assert.strictEqual(s.task, '修复登录'); assert.strictEqual(s.editedFiles.length, 1)
    assert.strictEqual(store.snapshot().sessions[0].project, 'shop')
    store.ingest({ hook_event_name: 'Stop', session_id: 's1', cwd: 'C:\\code\\shop' }, H())
    assert.strictEqual(store.sessions.get('s1').status, 'done')
  })
  await check('gemini / cursor events are normalized', async () => {
    store.ingest({ hook_event_name: 'BeforeAgent', session_id: 'g', cwd: '/x', prompt: 'hi' }, H('gemini'))
    assert.strictEqual(store.sessions.get('gemini:g').status, 'working')
    store.ingest({ hook_event_name: 'beforeSubmitPrompt', conversation_id: 'c', workspace_roots: ['/w'], prompt: 'go' }, H('cursor'))
    store.ingest({ hook_event_name: 'postToolUse', conversation_id: 'c', tool_name: 'Write', tool_input: '{"file_path":"/w/a.js"}' }, H('cursor'))
    assert.strictEqual(store.sessions.get('cursor:c').editedFiles[0], '/w/a.js')
  })

  console.log('server')
  const Server = require('../src/main/server')
  const srv = Server.start(store)
  await new Promise((r) => srv.once('listening', r))
  const post = (p, body, agent = 'claude', extra = {}) => new Promise((resolve, reject) => {
    const data = Buffer.from(JSON.stringify(body))
    const req = http.request({ host: '127.0.0.1', port: 47398, path: p, method: 'POST', headers: { 'Content-Type': 'application/json', 'X-AgentDock-Agent': agent, ...extra } }, (res) => {
      let t = ''; res.on('data', (c) => (t += c)); res.on('end', () => resolve({ status: res.statusCode, body: t }))
    })
    req.on('error', reject); req.end(data)
  })
  await check('permission request waits for a decision and returns allow', async () => {
    await post('/hook', { hook_event_name: 'UserPromptSubmit', session_id: 'p1', cwd: '/r', prompt: 'deploy' })
    const pending = post('/hook', { hook_event_name: 'PermissionRequest', session_id: 'p1', cwd: '/r', tool_name: 'Bash', tool_input: { command: 'npm run deploy' } })
    await new Promise((r) => setTimeout(r, 150))
    const s = store.sessions.get('p1')
    assert.ok(s.canDecide && s.status === 'waiting' && s.waitingCommand === 'npm run deploy')
    store.decide('p1', 'allow')
    const r = await pending
    assert.strictEqual(JSON.parse(r.body).hookSpecificOutput.decision.behavior, 'allow')
    assert.strictEqual(store.sessions.get('p1').status, 'working')
  })
  await check('agents without decisions get an immediate empty reply', async () => {
    const t = Date.now()
    const r = await post('/hook', { hook_event_name: 'PermissionRequest', session_id: 'k', cwd: '/r', tool_name: 'Bash', tool_input: { command: 'ls' } }, 'kimi')
    assert.ok(Date.now() - t < 1000 && r.body === '')
    assert.strictEqual(store.sessions.get('kimi:k').status, 'waiting')
  })
  await check('cursor gets {"continue":true} for beforeSubmitPrompt and {} otherwise', async () => {
    const a = await post('/hook', { hook_event_name: 'beforeSubmitPrompt', conversation_id: 'cc', prompt: 'x' }, 'cursor')
    const b = await post('/hook', { hook_event_name: 'stop', conversation_id: 'cc' }, 'cursor')
    assert.strictEqual(a.body, '{"continue":true}'); assert.strictEqual(b.body, '{}')
  })
  await check('requests from web pages (Origin header) are refused', async () => {
    const r = await post('/hook', { hook_event_name: 'Stop', session_id: 'z' }, 'claude', { Origin: 'https://evil.example' })
    assert.strictEqual(r.status, 403)
  })
  await check('MCP report_progress over stdio reaches AgentDock', async () => {
    const p = spawn(process.execPath, [path.join(__dirname, '../src/main/mcp-server.js'), 'codex'], { env: { ...process.env, AGENTDOCK_PORT: '47398' }, cwd: tmp })
    const lines = []
    p.stdout.on('data', (d) => lines.push(...d.toString().trim().split('\n')))
    const send = (o) => p.stdin.write(JSON.stringify(o) + '\n')
    send({ jsonrpc: '2.0', id: 1, method: 'initialize', params: { clientInfo: { name: 'codex-mcp-client' } } })
    send({ jsonrpc: '2.0', id: 2, method: 'tools/list' })
    send({ jsonrpc: '2.0', id: 3, method: 'tools/call', params: { name: 'report_progress', arguments: { task: '重构', step: '改路由', done: 2, total: 5 } } })
    await new Promise((r) => setTimeout(r, 800))
    p.stdin.end()
    const replies = lines.map((l) => JSON.parse(l))
    assert.strictEqual(replies.find((r) => r.id === 2).result.tools[0].name, 'report_progress')
    assert.strictEqual(replies.find((r) => r.id === 3).result.content[0].text, 'ok')
    const s = [...store.sessions.values()].find((x) => x.agentName === 'Codex')
    assert.ok(s && s.reportedDone === 2 && s.reportedTotal === 5 && s.activity === '改路由')
  })
  srv.close()

  // Windows 上子进程刚退出时目录可能还被占着：等一下再删，删不掉也不算失败
  await new Promise((r) => setTimeout(r, 500))
  try { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }) } catch (e) { console.log('  (temp dir left at ' + tmp + ')') }
  console.log(failed ? `\n${failed} failed` : '\nall passed')
  process.exit(failed ? 1 : 0)
}
main()

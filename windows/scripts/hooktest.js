// 真机检查：hook 转发脚本在 cmd / Git Bash / PowerShell 下都能跑，批准结果能回到 agent。
// 在临时家目录、47396 端口进行，不碰真实配置。用法：node scripts/hooktest.js
const fs = require('fs'), os = require('os'), path = require('path'), assert = require('assert')
const { spawn } = require('child_process')
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'agentdock-hooktest-'))
process.env.HOME = process.env.USERPROFILE = tmp
process.env.AGENTDOCK_PORT = '47396'
const A = require('../src/main/agents')
const { Store } = require('../src/main/store')
const Server = require('../src/main/server')
require('../src/main/base').initPrefs(tmp)

const bash = ['C:\\Program Files\\Git\\bin\\bash.exe', 'C:\\Program Files\\Git\\usr\\bin\\bash.exe'].find((p) => fs.existsSync(p))
const shells = [
  ['cmd', (c) => ['cmd.exe', ['/d', '/s', '/c', c]]],
  ['powershell', (c) => ['powershell.exe', ['-NoProfile', '-Command', c]]],
].concat(bash ? [['git-bash', (c) => [bash, ['-c', c]]]] : [])

function run(shell, cmd, input, env = {}) {
  const [exe, args] = shell(cmd)
  return new Promise((resolve) => {
    const p = spawn(exe, args, { env: { ...process.env, ...env }, windowsVerbatimArguments: exe === 'cmd.exe' })
    let out = ''
    p.stdout.on('data', (d) => (out += d))
    p.on('close', (code) => resolve({ code, out: out.trim() }))
    p.stdin.end(JSON.stringify(input))
  })
}

let failed = 0
async function check(name, fn) { try { await fn(); console.log('  ✓ ' + name) } catch (e) { failed++; console.log('  ✗ ' + name + '\n    ' + e.message) } }

;(async () => {
  A.installScript()
  console.log('hook command:', A.hookCommand('claude'))
  const store = new Store()
  const srv = Server.start(store)
  await new Promise((r) => srv.once('listening', r))
  for (const [name, shell] of shells) {
    await check(`${name}: event reaches AgentDock, terminal detected`, async () => {
      const sid = 'ev-' + name
      const r = await run(shell, A.hookCommand('claude'), { hook_event_name: 'UserPromptSubmit', session_id: sid, cwd: 'C:\\x\\proj', prompt: '你好 hello' }, { WT_SESSION: 'abc', TERM_PROGRAM: '' })
      await new Promise((res) => setTimeout(res, 200))
      const s = store.sessions.get(sid)
      assert.strictEqual(r.code, 0, 'exit ' + r.code)
      assert.ok(s, 'session missing')
      assert.strictEqual(s.task, '你好 hello', 'utf-8 prompt: ' + s.task)
      assert.strictEqual(s.terminal, 'WindowsTerminal', 'terminal: ' + s.terminal)
    })
    await check(`${name}: permission request held, Approve returned on stdout`, async () => {
      const sid = 'perm-' + name
      const pending = run(shell, A.hookCommand('claude'), { hook_event_name: 'PermissionRequest', session_id: sid, cwd: 'C:\\x', tool_name: 'Bash', tool_input: { command: 'npm test' } })
      for (let i = 0; i < 40 && !(store.sessions.get(sid) || {}).canDecide; i++) await new Promise((r) => setTimeout(r, 100))
      assert.ok(store.sessions.get(sid).canDecide, 'not waiting for decision')
      store.decide(sid, 'allow')
      const r = await pending
      assert.strictEqual(JSON.parse(r.out).hookSpecificOutput.decision.behavior, 'allow', 'stdout: ' + r.out)
    })
    await check(`${name}: cursor reply from AgentDock`, async () => {
      const r = await run(shell, A.hookCommand('cursor'), { hook_event_name: 'beforeSubmitPrompt', conversation_id: 'c-' + name, prompt: 'x' })
      assert.strictEqual(r.out, '{"continue":true}', 'stdout: ' + r.out)
    })
  }
  srv.close()
  await new Promise((r) => setTimeout(r, 300))
  for (const [name, shell] of shells) {
    await check(`${name}: AgentDock closed → agent not blocked, cursor fallback`, async () => {
      const t = Date.now()
      const a = await run(shell, A.hookCommand('claude'), { hook_event_name: 'PermissionRequest', session_id: 'z', cwd: 'C:\\x' })
      const c = await run(shell, A.hookCommand('cursor'), { hook_event_name: 'stop', conversation_id: 'z' })
      assert.strictEqual(a.code, 0); assert.strictEqual(a.out, '')
      assert.strictEqual(c.out, '{"continue":true}', 'cursor stdout: ' + c.out)
      assert.ok(Date.now() - t < 8000, 'too slow: ' + (Date.now() - t))
    })
  }
  await new Promise((r) => setTimeout(r, 300))
  try { fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 300 }) } catch {}
  console.log(failed ? `${failed} failed` : 'all passed')
  process.exit(failed ? 1 : 0)
})()

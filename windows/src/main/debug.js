// 调试用（只有设置了环境变量才会启用）：
//   AGENTDOCK_DEMO=1            塞一批演示会话
//   AGENTDOCK_SNAPSHOT_DIR=目录  依次打开各个窗口，把 AgentDock 自己的窗口截图存到目录里，然后退出
const fs = require('fs')
const path = require('path')

function demo(store) {
  const H = (agent, term = 'WindowsTerminal') => ({ 'x-agentdock-agent': agent, 'x-agentdock-term': term })
  const ev = (agent, sid, name, extra = {}) => store.ingest({ hook_event_name: name, session_id: sid, cwd: extra.cwd || 'C:\\code\\shop-web', ...extra }, H(agent))
  ev('claude', 'c1', 'UserPromptSubmit', { prompt: '把结账页改成两步流程', cwd: 'C:\\code\\shop-web' })
  for (let i = 0; i < 9; i++) ev('claude', 'c1', 'PreToolUse', { tool_name: 'Edit', tool_input: { file_path: `src\\checkout\\step${i}.tsx` }, cwd: 'C:\\code\\shop-web' })
  ev('claude', 'c1', 'PostToolUse', { tool_name: 'Edit', tool_input: { file_path: 'src\\checkout\\Step2.tsx' }, cwd: 'C:\\code\\shop-web' })
  ev('codex', 'x1', 'UserPromptSubmit', { prompt: '升级依赖并跑测试', cwd: 'C:\\code\\api-server' })
  ev('codex', 'x1', 'PreToolUse', { tool_name: 'Bash', tool_input: { command: 'npm test' }, cwd: 'C:\\code\\api-server' })
  ev('codex', 'x1', 'PermissionRequest', { tool_name: 'Bash', tool_input: { command: 'npm install --save-dev vitest@3' }, cwd: 'C:\\code\\api-server' })
  const s = store.sessions.get('codex:x1'); if (s) s.canDecide = true
  ev('gemini', 'g1', 'BeforeAgent', { prompt: '写一份 README', cwd: 'C:\\code\\docs' })
  ev('gemini', 'g1', 'BeforeTool', { tool_name: 'write_file', tool_input: { file_path: 'README.md' }, cwd: 'C:\\code\\docs' })
  store.ingest({ hook_event_name: 'AgentDockReport', session_id: 'g1', cwd: 'C:\\code\\docs', task: '写一份 README', step: '写安装说明', done: 3, total: 5 }, H('gemini'))
  ev('qwen', 'q1', 'UserPromptSubmit', { prompt: '整理日志模块', cwd: 'C:\\code\\infra' })
  ev('qwen', 'q1', 'Stop', { cwd: 'C:\\code\\infra' })
  ev('claude', 'c2', 'SessionStart', { cwd: 'C:\\code\\notes' })
  store.connected = ['claude', 'codex', 'gemini', 'qwen', 'workbuddy']
}

async function snapshots(dir, api) {
  fs.mkdirSync(dir, { recursive: true })
  const wait = (ms) => new Promise((r) => setTimeout(r, ms))
  const shot = async (w, name) => {
    if (!w || w.isDestroyed()) return
    const img = await w.webContents.capturePage()
    fs.writeFileSync(path.join(dir, name + '.png'), img.toPNG())
  }
  await wait(2500)
  api.showMain('home'); await wait(2500); await shot(api.win.main, 'main-home')
  for (const p of ['sessions', 'session:codex:x1', 'connect', 'settings']) {
    api.win.main.webContents.send('open-page', p); await wait(1200); await shot(api.win.main, 'main-' + p.replace(/[:]/g, '_'))
  }
  // 侧栏收成胶囊，再展开回来（localStorage 记着状态，截完要还原）
  api.win.main.webContents.send('open-page', 'home'); await wait(800)
  await api.win.main.webContents.executeJavaScript("document.querySelector('.rail-toggle').click()"); await wait(900); await shot(api.win.main, 'main-rail')
  await api.win.main.webContents.executeJavaScript("document.querySelector('.rail .rail-toggle').click()"); await wait(900)
  api.showFloating(); await wait(1500); await shot(api.win.floating, 'floating')
  await shot(api.win.popup, 'popup')
  api.showPanel(); await wait(1500); await shot(api.win.panel, 'panel')
  api.showOnboarding(); await wait(1500); await shot(api.win.onboarding, 'onboarding')
  api.quit()
}

module.exports = { demo, snapshots }

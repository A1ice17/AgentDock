// 会话状态：和 Mac 版 SessionStore 同一套规则。收 hook / MCP 事件，算出每个会话在做什么、要不要你处理。
// 时间一律用毫秒时间戳，界面通过 snapshot() 拿到可以直接序列化的数据。
const { EventEmitter } = require('events')
const path = require('path')
const { L, getPref } = require('./base')
const A = require('./agents')
const C = require('./custom')
const { identify, TOOL } = require('./mcp-server')

const now = () => Date.now()
const startOfDay = (t = now()) => { const d = new Date(t); d.setHours(0, 0, 0, 0); return d.getTime() }
let seq = 0
const uid = () => `${now().toString(36)}-${(seq++).toString(36)}`

function firstLine(text) {
  const line = String(text).split(/\r?\n/).find((l) => l.length) ?? String(text)
  const chars = [...line]
  return chars.length > 80 ? chars.slice(0, 80).join('') + '…' : line
}
const baseName = (p) => String(p).split(/[\\/]/).filter(Boolean).pop() || String(p)
const project = (cwd) => baseName(cwd) || cwd

function normalize(event) {
  return { BeforeAgent: 'UserPromptSubmit', BeforeTool: 'PreToolUse', AfterTool: 'PostToolUse', AfterAgent: 'Stop', StopFailure: 'Stop', PostToolUseFailure: 'PostToolUse' }[event] || event
}
function pathValue(input) {
  for (const k of ['file_path', 'path', 'absolute_path', 'notebook_path', 'filePath', 'target_file']) if (typeof input[k] === 'string' && input[k]) return input[k]
  return null
}
function patchFiles(input) {
  const texts = Object.values(input).filter((v) => typeof v === 'string').concat(Array.isArray(input.command) ? input.command : [])
  const patch = texts.find((t) => t.includes('*** Begin Patch'))
  if (!patch) return []
  const out = []
  for (const line of patch.split(/\r?\n/)) for (const p of ['*** Update File: ', '*** Add File: ']) if (line.startsWith(p)) out.push(line.slice(p.length).trim())
  return out
}
const isAbs = (p) => p.startsWith('/') || /^[A-Za-z]:[\\/]/.test(p) || p.startsWith('\\\\')
function editedPaths(tool, input, cwd) {
  const abs = (p) => (isAbs(p) ? p : path.join(cwd, p))
  const patched = patchFiles(input)
  if (patched.length) return patched.map(abs)
  const t = tool.toLowerCase()
  const isEdit = ['edit', 'write', 'replace', 'patch', 'create'].some((k) => t.includes(k)) && !t.includes('todo')
  const p = pathValue(input)
  return isEdit && p ? [abs(p)] : []
}
function commandText(tool, input) {
  if (typeof input.command === 'string') return input.command
  if (Array.isArray(input.command)) return input.command.join(' ')
  if (typeof input.cmd === 'string') return input.cmd
  return pathValue(input)
}
function describe(tool, input) {
  const file = () => baseName(pathValue(input) || '')
  const clip = (s, n = 48) => { const c = [...firstLine(s)]; return c.length > n ? c.slice(0, n).join('') + '…' : c.join('') }
  const command = typeof input.command === 'string' ? input.command : Array.isArray(input.command) ? input.command.join(' ') : input.cmd
  const t = tool.toLowerCase()
  const patched = patchFiles(input)
  if (patched.length) return L('编辑 ') + patched.map(baseName).join(L('、'))
  if (['bash', 'shell', 'run_shell_command', 'exec_command', 'local_shell', 'exec', 'powershell'].includes(t) && command) return L('运行 ') + clip(command)
  switch (t) {
    case 'edit': case 'multiedit': case 'replace': case 'strreplacefile': case 'str_replace': case 'edit_file': return L('编辑 ') + file()
    case 'write': case 'write_file': case 'writefile': case 'create_file': return L('写入 ') + file()
    case 'notebookedit': return L('编辑 ') + file()
    case 'read': case 'read_file': case 'readfile': case 'read_many_files': return L('读取 ') + file()
    case 'grep': case 'search_file_content': case 'grepfiles': return L('搜索 ') + clip(input.pattern || '', 32)
    case 'glob': case 'list_directory': case 'ls': case 'globfiles': return L('查找文件 ') + clip(input.pattern || input.path || '', 32)
    case 'webfetch': case 'web_fetch': case 'fetchurl': return L('读取网页')
    case 'websearch': case 'web_search': case 'google_web_search': case 'searchweb': return L('搜索网页 ') + clip(input.query || '', 32)
    case 'task': case 'agent': return L('派出子 agent')
    case 'todowrite': case 'write_todos': case 'settodolist': case 'update_plan': return L('更新待办清单')
    default:
      if (tool.startsWith('mcp__')) return L('调用 ') + (tool.split('_').pop() || tool)
      return L('使用 ') + tool
  }
}
function translate(message) {
  const i = message.indexOf('permission to use ')
  if (i >= 0) return L('需要你批准使用 ') + message.slice(i + 'permission to use '.length)
  return message || L('等待你的操作')
}

/// Cursor：只用事后的 postToolUse，一条拆成「在做什么」+「做完了」
function translateCursor(p) {
  const event = p.hook_event_name
  const sid = p.conversation_id || p.session_id
  if (typeof event !== 'string' || typeof sid !== 'string') return []
  const base = { session_id: sid, cwd: p.cwd || (Array.isArray(p.workspace_roots) ? p.workspace_roots[0] : undefined) }
  const w = (name, extra = {}) => ({ ...base, ...extra, hook_event_name: name })
  switch (event) {
    case 'sessionStart': return [w('SessionStart')]
    case 'beforeSubmitPrompt': return [w('UserPromptSubmit', { prompt: p.prompt || '' })]
    case 'postToolUse': case 'postToolUseFailure': {
      let input = p.tool_input && typeof p.tool_input === 'object' ? p.tool_input : {}
      if (typeof p.tool_input === 'string') try { input = JSON.parse(p.tool_input) } catch {}
      const tool = { tool_name: p.tool_name || '', tool_input: input }
      return [w('PreToolUse', tool), w('PostToolUse', tool)]
    }
    case 'stop': return [w('Stop')]
    case 'sessionEnd': return [w('SessionEnd')]
    default: return []
  }
}

const AG_TOOLS = {
  run_command: 'Bash', shell_exec: 'Bash', view_file: 'Read', view_file_outline: 'Read', view_code_item: 'Read', write_to_file: 'Write',
  write_blob: 'Write', file_change: 'Edit', code_action: 'Edit', propose_code: 'Edit', edit_notebook: 'NotebookEdit', grep_search: 'Grep',
  find: 'Glob', list_directory: 'Glob', read_url_content: 'WebFetch', search_web: 'WebSearch', invoke_subagent: 'Task', browser_subagent: 'Task',
}

class Store extends EventEmitter {
  constructor() {
    super()
    this.sessions = new Map()
    this.feed = []
    this.todayCompleted = 0
    this.todayFiles = new Set()
    this.eventTimes = []
    this.today = startOfDay()
    this.receivedAnyEvent = false
    this.decisionReplies = new Map()
    this.antigravityLastInput = new Map()
    this.connected = []
    this._changeTimer = null
    setInterval(() => this.cleanup(), 60000).unref?.()
  }

  // MARK: - 分组
  _sorted(status) { return [...this.sessions.values()].filter((s) => s.status === status).sort((a, b) => a.statusSince - b.statusSince) }
  get waiting() { return this._sorted('waiting') }
  get working() { return this._sorted('working') }
  get finished() { return [...this.sessions.values()].filter((s) => s.status === 'done' || s.status === 'idle').sort((a, b) => b.lastEventAt - a.lastEventAt) }
  get all() { return [...this.waiting, ...this.working, ...this.finished] }

  changed() {
    // 同一时刻的多条事件合并成一次界面刷新
    if (this._changeTimer) return
    this._changeTimer = setTimeout(() => { this._changeTimer = null; this.emit('change') }, 16)
  }

  displayName(agentKey, json) {
    if (A.AGENTS[agentKey]) return A.AGENTS[agentKey].name
    const c = C.byId(agentKey)
    if (c) return c.name
    if (typeof json.agent_name === 'string' && json.agent_name) return json.agent_name
    return identify(agentKey)[1]
  }

  // MARK: - 事件处理
  ingest(raw, headers) {
    const agentKey = String(headers['x-agentdock-agent'] || 'claude').toLowerCase()
    if (agentKey === 'antigravity') { const t = this.translateAntigravity(raw); if (t) this.ingestOne(t, agentKey, headers) }
    else if (agentKey === 'cursor') for (const e of translateCursor(raw)) this.ingestOne(e, agentKey, headers)
    else this.ingestOne(raw, agentKey, headers)
  }

  sidFor(agentKey, rawSid) { return agentKey === 'claude' ? rawSid : `${agentKey}:${rawSid}` }

  ingestOne(json, agentKey, headers) {
    if (!json || typeof json.hook_event_name !== 'string' || typeof json.session_id !== 'string') return
    const name = this.displayName(agentKey, json)
    const event = normalize(json.hook_event_name)
    let sid = this.sidFor(agentKey, json.session_id)
    if (event === 'AgentDockReport' && !this.sessions.has(sid)) {
      const existing = this.mergeTarget(name, json.cwd)
      if (existing) sid = existing
    }
    this.receivedAnyEvent = true
    this.rollDay()
    this.eventTimes.push(now())
    if (this.eventTimes.length > 5000) this.eventTimes.splice(0, this.eventTimes.length - 5000)
    if (process.env.AGENTDOCK_DEBUG) console.log('event', agentKey, json.hook_event_name, '->', event, sid.slice(-8), json.tool_name || '-')
    if (event !== 'PermissionRequest' && this.decisionReplies.has(sid)) this.releaseDecision(sid, null)
    if (event === 'SessionEnd') { this.sessions.delete(sid); this.changed(); return }

    const cwd = typeof json.cwd === 'string' && json.cwd ? json.cwd : '~'
    let s = this.sessions.get(sid)
    if (!s) {
      s = { id: sid, agentName: name, cwd, status: 'idle', task: null, activity: null, waitingMessage: null, waitingCommand: null, canDecide: false,
        reportedDone: null, reportedTotal: null, editedFiles: [], toolCount: 0, turnStartedAt: null, statusSince: now(), lastEventAt: now(),
        terminal: null, history: [], startedAt: now() }
    }
    const previous = s.status
    s.cwd = cwd
    s.lastEventAt = now()
    const term = headers['x-agentdock-term']
    if (term) s.terminal = term
    const tool = typeof json.tool_name === 'string' ? json.tool_name : ''
    const input = json.tool_input && typeof json.tool_input === 'object' ? json.tool_input : {}
    if ((event === 'PreToolUse' || event === 'PostToolUse') && tool.includes(TOOL)) { this.sessions.set(sid, s); return }

    switch (event) {
      case 'AgentDockReport': this.applyReport(json, s); break
      case 'SessionStart': if (s.status !== 'working') this.setStatus(s, 'idle'); break
      case 'UserPromptSubmit':
        s.task = typeof json.prompt === 'string' ? firstLine(json.prompt) : null
        s.turnStartedAt = now(); s.editedFiles = []; s.toolCount = 0; s.reportedDone = null; s.reportedTotal = null
        s.activity = L('思考中'); s.waitingMessage = null
        this.log(s, 'prompt', s.task || L('新任务'))
        this.post(s, 'started', L('开始：') + (s.task || L('新任务')))
        this.setStatus(s, 'working')
        break
      case 'PreToolUse':
        s.activity = describe(tool, input)
        this.log(s, 'tool', s.activity || tool)
        s.toolCount += 1; s.waitingMessage = null
        this.setStatus(s, 'working')
        break
      case 'PostToolUse':
        for (const p of editedPaths(tool, input, cwd)) {
          if (!s.editedFiles.includes(p)) s.editedFiles.push(p)
          this.todayFiles.add(p)
          this.post(s, 'edited', L('改完 ') + baseName(p))
        }
        if (s.status === 'waiting') { s.waitingMessage = null; this.setStatus(s, 'working') }
        break
      case 'PermissionResult':
        if (s.status === 'waiting') { s.waitingMessage = null; this.setStatus(s, 'working') }
        break
      case 'PermissionRequest': {
        const d = describe(tool, input)
        s.waitingMessage = L('想{0}', d)
        s.waitingCommand = commandText(tool, input)
        this.log(s, 'waiting', L('等你批准：') + d)
        this.post(s, 'waiting', L('请求批准：') + d)
        this.setStatus(s, 'waiting')
        break
      }
      case 'Notification': {
        const message = typeof json.message === 'string' ? json.message : ''
        const type = json.notification_type || ''
        if (type === 'idle_prompt' || message.toLowerCase().includes('waiting for your input')) {
          if (s.status === 'working') this.setStatus(s, 'done')
        } else {
          if (!s.waitingMessage) {
            s.waitingMessage = translate(message)
            this.log(s, 'waiting', s.waitingMessage)
            this.post(s, 'waiting', s.waitingMessage)
          }
          this.setStatus(s, 'waiting')
        }
        break
      }
      case 'Stop':
        if (s.status !== 'done') {
          this.log(s, 'done', L('本轮完成'))
          this.todayCompleted += 1
          this.post(s, 'done', L('完成') + (s.editedFiles.length ? L('，改了 {0} 个文件', s.editedFiles.length) : ''))
        }
        s.activity = null; s.waitingMessage = null
        this.setStatus(s, 'done')
        break
    }
    if (s.status !== 'waiting') { s.waitingCommand = null; s.canDecide = false }
    this.sessions.set(sid, s)
    this.alertIfNeeded(previous, s)
    this.changed()
  }

  translateAntigravity(p) {
    const event = p.hookEventName, cid = p.conversationId
    if (typeof event !== 'string' || typeof cid !== 'string') return null
    const out = { session_id: cid, cwd: p.cwd || (Array.isArray(p.workspacePaths) ? p.workspacePaths[0] : undefined) }
    const input = typeof p.lastUserInput === 'string' ? p.lastUserInput : ''
    switch (event) {
      case 'PreInvocation':
        if (!input || this.antigravityLastInput.get(cid) === input) return null
        this.antigravityLastInput.set(cid, input)
        return { ...out, hook_event_name: 'UserPromptSubmit', prompt: input }
      case 'PreToolUse': case 'PostToolUse': {
        const call = p.toolCall || {}
        const name = String(call.name || '').toLowerCase()
        const args = {}
        for (const [k, v] of Object.entries(call.args || {})) {
          if (k === 'CommandLine') args.command = v
          else if (['TargetFile', 'AbsolutePath', 'File', 'FilePath'].includes(k)) args.file_path = v
          else if (k === 'Query' || k === 'SearchQuery') { args.query = v; args.pattern = v }
          else if (k === 'Url' || k === 'URL') args.url = v
          else args[k[0].toLowerCase() + k.slice(1)] = v
        }
        if (event === 'PreToolUse' && (name === 'ask_question' || name === 'notify_user')) {
          return { ...out, hook_event_name: 'Notification', message: Object.values(args).find((v) => typeof v === 'string') || L('等你回复') }
        }
        if (name === 'mcp_tool' && Object.values(args).some((v) => typeof v === 'string' && v.includes(TOOL))) {
          return { ...out, hook_event_name: event, tool_name: 'mcp__agentdock__' + TOOL }
        }
        return { ...out, hook_event_name: event, tool_name: name.startsWith('browser_') ? L('浏览器') : (AG_TOOLS[name] || name), tool_input: args }
      }
      case 'SessionStart': case 'Stop':
        if (event === 'Stop') this.antigravityLastInput.set(cid, input)
        return { ...out, hook_event_name: event }
      default: return null
    }
  }

  mergeTarget(agentName, cwd) {
    if (typeof cwd !== 'string') return null
    const recent = now() - 2 * 3600e3
    const active = (s) => (s.status === 'working' || s.status === 'waiting' ? 0 : 1)
    const list = [...this.sessions.values()].filter((s) => s.agentName === agentName && s.cwd === cwd && s.lastEventAt > recent)
      .sort((a, b) => active(a) - active(b) || b.lastEventAt - a.lastEventAt)
    return list.length ? list[0].id : null
  }

  applyReport(json, s) {
    const step = typeof json.step === 'string' ? firstLine(json.step) : null
    if (typeof json.task === 'string' && json.task) {
      if (s.task !== firstLine(json.task)) { s.task = firstLine(json.task); this.post(s, 'started', L('开始：') + s.task) }
      if (!s.turnStartedAt || s.status === 'done' || s.status === 'idle') s.turnStartedAt = now()
    }
    const num = (v) => (typeof v === 'number' && isFinite(v) ? Math.trunc(v) : null)
    const done = num(json.done), total = num(json.total)
    if (total != null && total > 0) { s.reportedTotal = total; s.reportedDone = Math.min(Math.max(done || 0, 0), total) }
    else if (done != null) s.reportedDone = done
    switch (json.status || 'working') {
      case 'waiting':
        s.waitingMessage = (typeof json.message === 'string' ? firstLine(json.message) : null) || step || L('等你回复')
        this.log(s, 'waiting', s.waitingMessage)
        this.post(s, 'waiting', s.waitingMessage)
        this.setStatus(s, 'waiting')
        break
      case 'done':
        if (s.status !== 'done') {
          this.log(s, 'done', step || L('本轮完成'))
          this.todayCompleted += 1
          this.post(s, 'done', L('完成') + (step ? L('：') + step : ''))
        }
        if (s.reportedTotal != null) s.reportedDone = s.reportedTotal
        s.activity = null; s.waitingMessage = null
        this.setStatus(s, 'done')
        break
      default:
        if (step) { s.activity = step; this.log(s, 'tool', step) }
        if (s.status !== 'waiting' || !s.canDecide) { s.waitingMessage = null; this.setStatus(s, 'working') }
    }
  }

  // MARK: - 在 AgentDock 里批准 / 拒绝
  static decisionWait() { return Math.min(30, Math.max(10, Number(getPref('decisionWait')) || 30)) * 1000 }

  /// 挂起一个权限请求；reply(body|null) 只会被调用一次
  requestDecision(json, headers, reply) {
    const agentKey = String(headers['x-agentdock-agent'] || 'claude').toLowerCase()
    if (typeof json.session_id !== 'string') return reply(null)
    const sid = this.sidFor(agentKey, json.session_id)
    if (this.decisionReplies.has(sid)) this.releaseDecision(sid, null)
    this.ingest(json, headers)
    const s = this.sessions.get(sid)
    if (!s || s.status !== 'waiting') return reply(null)
    const timer = setTimeout(() => this.releaseDecision(sid, null), Store.decisionWait())
    this.decisionReplies.set(sid, { reply, timer })
    s.canDecide = true
    this.changed()
  }

  decide(sid, decision) {
    const s = this.sessions.get(sid)
    if (!s) return
    if (decision === 'allow') {
      this.releaseDecision(sid, Store.decisionBody(true))
      this.log(s, 'tool', L('已在 AgentDock 批准'))
      this.post(s, 'started', L('已批准：') + (s.waitingCommand || s.waitingMessage || ''))
      s.waitingMessage = null; s.waitingCommand = null; s.canDecide = false
      this.setStatus(s, 'working')
    } else if (decision === 'deny') {
      this.releaseDecision(sid, Store.decisionBody(false))
      this.log(s, 'tool', L('已在 AgentDock 拒绝'))
      s.waitingMessage = null; s.waitingCommand = null; s.canDecide = false
      this.setStatus(s, 'working')
    } else {
      this.releaseDecision(sid, null)
      s.canDecide = false
      this.emit('activateTerminal', s)
    }
    this.changed()
  }

  /// hook 在我们回答前断开：用户已经在 agent 里处理了。只认当前挂着的那一个请求（reply 相同），
  /// 免得旧连接断开时把新的请求也收掉
  decisionHandledElsewhere(sid, reply) {
    const d = this.decisionReplies.get(sid)
    if (!d || d.reply !== reply) return
    this.decisionReplies.delete(sid)
    clearTimeout(d.timer)
    const s = this.sessions.get(sid)
    if (!s || s.status !== 'waiting') return
    this.log(s, 'tool', L('已在 {0} 里处理', s.agentName))
    s.waitingMessage = null; s.waitingCommand = null; s.canDecide = false
    this.setStatus(s, 'working')
    this.changed()
  }

  releaseDecision(sid, body) {
    const d = this.decisionReplies.get(sid)
    if (!d) return
    this.decisionReplies.delete(sid)
    clearTimeout(d.timer)
    d.reply(body)
    const s = this.sessions.get(sid)
    if (!body && s && s.canDecide) { s.canDecide = false; this.changed() }
  }

  static decisionBody(allow) {
    const decision = { behavior: allow ? 'allow' : 'deny' }
    if (!allow) decision.message = L('用户在 AgentDock 里拒绝了这个操作。')
    return JSON.stringify({ hookSpecificOutput: { hookEventName: 'PermissionRequest', decision } })
  }

  // MARK: - 其他
  log(s, kind, text) {
    s.history.push({ id: uid(), time: now(), kind, text })
    if (s.history.length > 200) s.history.splice(0, s.history.length - 200)
  }
  post(s, kind, text) {
    this.feed.unshift({ id: uid(), time: now(), agentName: s.agentName, project: project(s.cwd), kind, text })
    if (this.feed.length > 100) this.feed.length = 100
  }
  setStatus(s, status) { if (s.status !== status) { s.status = status; s.statusSince = now() } }
  rollDay() {
    const t = startOfDay()
    if (t === this.today) return
    this.today = t; this.todayCompleted = 0; this.todayFiles = new Set(); this.eventTimes = []
  }
  dismiss(id) { this.releaseDecision(id, null); this.sessions.delete(id); this.changed() }
  cleanup() {
    const cutoff = now() - 3 * 3600e3
    let any = false
    for (const s of [...this.sessions.values()]) if (s.lastEventAt < cutoff) { this.releaseDecision(s.id, null); this.sessions.delete(s.id); any = true }
    if (any) this.changed()
  }
  clearHistory() {
    for (const s of this.finished) this.sessions.delete(s.id)
    this.feed = []; this.eventTimes = []
    this.changed()
  }

  /// 提醒：等你 → 声音 + 弹窗 / 系统通知；完成（这一轮超过 15 秒）→ 同上，可在设置里关掉
  alertIfNeeded(previous, s) {
    const style = getPref('alertStyle') || 'popup'
    if (s.status === 'waiting' && previous !== 'waiting') {
      this.emit('sound', s.waitingCommand != null ? 'approval' : 'waiting')
      if (style !== 'none') this.emit('alert', { kind: 'waiting', id: s.id, style })
    } else if (s.status === 'done' && previous === 'working' && getPref('alertOnDone') && s.turnStartedAt && now() - s.turnStartedAt > 15000) {
      this.emit('sound', 'done')
      if (style !== 'none') this.emit('alert', { kind: 'done', id: s.id, style })
    }
  }

  // MARK: - 托盘里显示的 agent：已接入的 + 有会话的，最多 4 个
  statusOfName(name) {
    const mine = [...this.sessions.values()].filter((s) => s.agentName === name)
    if (mine.some((s) => s.status === 'waiting')) return 'waiting'
    if (mine.some((s) => s.status === 'working')) return 'working'
    return 'idle'
  }
  trayAgents() {
    const list = this.connected.map((id) => A.AGENTS[id].name)
    for (const s of this.sessions.values()) if (Object.values(A.AGENTS).some((a) => a.name === s.agentName) && !list.includes(s.agentName)) list.push(s.agentName)
    if (!list.length) list.push('Claude Code')
    const rank = (st) => (st === 'waiting' ? 0 : st === 'working' ? 1 : 2)
    return list.map((n, i) => ({ n, i, st: this.statusOfName(n) })).sort((a, b) => rank(a.st) - rank(b.st) || a.i - b.i).slice(0, 4).map((x) => ({ name: x.n, status: x.st }))
  }

  snapshot() {
    const ser = (s) => ({ ...s, project: project(s.cwd), editedFiles: [...s.editedFiles] })
    return {
      now: now(),
      sessions: this.all.map(ser),
      feed: this.feed,
      todayCompleted: this.todayCompleted,
      todayFiles: this.todayFiles.size,
      eventTimes: this.eventTimes.slice(-3000),
      receivedAnyEvent: this.receivedAnyEvent,
      connected: this.connected,
    }
  }
}

module.exports = { Store, describe, editedPaths, commandText, translate, translateCursor, normalize, firstLine, project }

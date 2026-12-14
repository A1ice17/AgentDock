// AgentDock for Windows：主进程。托盘图标 + 托盘面板 + 置顶浮窗 + 弹窗 + 主窗口 + 首次引导。
// 和 Mac 版同一套逻辑：只监听 127.0.0.1:47321，会话数据只在内存里，退出即清空。
const path = require('path')
const fs = require('fs')

// MCP 模式：agent 把 AgentDock.exe 当 MCP server 启动（参数里带 agentdock-mcp.js 或 --mcp），不开界面
{
  const argv = process.argv.slice(1)
  const i = argv.findIndex((a) => a === '--mcp' || /agentdock-mcp\.js$/i.test(a))
  if (i >= 0) {
    const next = argv[i + 1]
    require('./mcp-server').run(next && !next.startsWith('-') ? next : null)
    return
  }
}

const { app, BrowserWindow, Tray, Menu, nativeImage, ipcMain, screen, dialog, shell, clipboard, Notification } = require('electron')
const B = require('./base')
const A = require('./agents')
const M = require('./mcp')
const C = require('./custom')
const T = require('./terminal')
const Icons = require('./icons')
const { Store } = require('./store')
const Server = require('./server')
const { L } = B

const RENDERER = path.join(__dirname, '..', 'renderer', 'index.html')
const APP_ICON = path.join(__dirname, '..', 'assets', 'icon.png')
const REPO = 'https://github.com/A1ice17/AgentDock'

app.setAppUserModelId('io.github.a1ice17.agentdock')
// 调试：AGENTDOCK_USER_DATA 指定设置的存放位置（测试时不碰真实设置）
if (process.env.AGENTDOCK_USER_DATA) app.setPath('userData', process.env.AGENTDOCK_USER_DATA)
B.initPrefs(app.getPath('userData'))
M.setExePath(process.execPath)

// MARK: - 命令行（脚本化接入，执行完即退出）

async function runCLI(argv) {
  const at = (flag) => argv.indexOf(flag)
  const out = (s) => process.stdout.write(s + '\n')
  try {
    if (at('--status') >= 0) {
      for (const id of A.IDS) out(`${id}\tinstalled=${A.AGENTS[id].installed()}\thooks=${A.isConnected(id)}\tmcp=${M.isConnected(id)}\t${A.AGENTS[id].config()}`)
      for (const c of C.all()) out(`${c.id}\tcustom=${c.name}\thooks=${C.hooksConnected(c)}\tmcp=${C.mcpConnected(c)}\t${c.hooks || c.mcp || '-'}`)
      return true
    }
    for (const flag of ['--connect', '--disconnect', '--connect-mcp', '--disconnect-mcp']) {
      const i = at(flag)
      if (i < 0) continue
      const id = argv[i + 1]
      if (!A.AGENTS[id]) { out(`error: unknown agent ${id}. One of: ${A.IDS.join(', ')}`); return true }
      if (flag === '--connect') { const r = await A.connect(id); out(`connected ${id}; backup=${r.backup || '-'}${r.note ? '; note=' + r.note : ''}`) }
      if (flag === '--disconnect') out(`disconnected ${id}; backup=${(await A.disconnect(id)) || '-'}`)
      if (flag === '--connect-mcp') out(`--connect-mcp ${id} ok; backup=${(await M.connect(id)) || '-'}`)
      if (flag === '--disconnect-mcp') out(`--disconnect-mcp ${id} ok; backup=${(await M.disconnect(id)) || '-'}`)
      return true
    }
    let i = at('--connect-custom')
    if (i >= 0) { const a = C.parse(argv[i + 1] || ''); out(`connected custom ${a.id} (${a.name}); backups=${JSON.stringify(C.connect(a))}`); return true }
    i = at('--disconnect-custom')
    if (i >= 0) {
      const a = C.byId(argv[i + 1])
      out(a ? `disconnected custom ${a.id}; backups=${JSON.stringify(C.disconnect(a))}` : `error: 没有登记过 ${argv[i + 1]}`)
      return true
    }
  } catch (e) { out('error: ' + e.message); return true }
  return false
}

// MARK: - 状态

const store = new Store()
const win = { panel: null, floating: null, popup: null, main: null, onboarding: null, bg: null }
let tray = null
let icons = {}
let quitting = false
const alerts = []          // 弹窗队列：{kind, id, at}
let doneBanner = null      // {id, until}
let pendingMainPage = null

function refreshConnected() {
  store.connected = A.IDS.filter((id) => { try { return A.isConnected(id) } catch { return false } })
}

function prefsForRenderer() {
  return { ...B.allPrefs(), launchAtLogin: loginEnabled() }
}

function state() {
  return {
    ...store.snapshot(),
    lang: B.language(),
    prefs: prefsForRenderer(),
    icons,
    alerts: alerts.map((a) => a),
    doneBanner,
    agents: A.IDS.map((id) => ({ id, name: A.AGENTS[id].name })),
    customNames: C.all().map((c) => c.name),
    version: app.getVersion(),
    platform: process.platform,
  }
}

function broadcast() {
  const s = state()
  for (const w of Object.values(win)) if (w && !w.isDestroyed()) w.webContents.send('state', s)
  updateTray()
  syncPopupWindow()
}
store.on('change', broadcast)
store.on('sound', (kind) => playSound(kind))
store.on('activateTerminal', (s) => T.activate(s.terminal))
store.on('alert', (a) => {
  if (a.style === 'system') return systemNotify(a)
  if (a.kind === 'waiting') {
    if (!alerts.some((x) => x.id === a.id)) alerts.push({ kind: 'waiting', id: a.id, at: Date.now() })
  } else {
    doneBanner = { id: a.id, until: Date.now() + 4000 }
    setTimeout(() => { if (doneBanner && doneBanner.until <= Date.now()) { doneBanner = null; broadcast() } }, 4100)
  }
  // 面板开着就不另外弹
  if (win.panel && win.panel.isVisible()) alerts.length = 0
})

function systemNotify(a) {
  if (!Notification.isSupported()) return
  const s = store.sessions.get(a.id)
  if (!s) return
  const project = require('./store').project(s.cwd)
  let title, body
  if (a.kind === 'waiting') {
    title = L('{0} 需要你确认', s.agentName)
    body = L('{0}：{1}', project, s.waitingMessage || L('等待你的操作'))
  } else {
    title = L('{0} 完成了', s.agentName)
    body = L('{0}：{1}{2}', project, s.task || L('本轮任务'), s.editedFiles.length ? L(' · 改了 {0} 个文件', s.editedFiles.length) : '')
  }
  const n = new Notification({ title, body, silent: true, icon: APP_ICON })
  n.on('click', () => T.activate(s.terminal))
  n.show()
}

// MARK: - 窗口

function makeWindow(view, opts) {
  const w = new BrowserWindow({
    show: false, backgroundColor: '#00000000', icon: APP_ICON, autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true, spellcheck: false },
    ...opts,
  })
  w.loadFile(RENDERER, { query: { view } })
  w.webContents.on('will-navigate', (e) => e.preventDefault())
  w.webContents.setWindowOpenHandler(({ url }) => { if (/^https:\/\//.test(url)) shell.openExternal(url); return { action: 'deny' } })
  return w
}

function workArea(near) {
  const d = near ? screen.getDisplayNearestPoint(near) : screen.getPrimaryDisplay()
  return { area: d.workArea, bounds: d.bounds }
}
/// 任务栏在哪一边（托盘面板 / 弹窗贴着它）
function taskbarEdge(display) {
  const { area: a, bounds: b } = display
  if (a.y > b.y) return 'top'
  if (a.x > b.x) return 'left'
  if (a.width < b.width && a.x === b.x) return 'right'
  return 'bottom'
}

// 托盘面板（Mac 版菜单栏弹出的那块）
function ensurePanel() {
  if (win.panel && !win.panel.isDestroyed()) return win.panel
  win.panel = makeWindow('panel', {
    width: 428, height: 300, frame: false, transparent: true, resizable: false, skipTaskbar: true, alwaysOnTop: true,
    fullscreenable: false, minimizable: false, maximizable: false, hasShadow: false,
  })
  win.panel.on('blur', () => { if (win.panel && !win.panel.webContents.isDevToolsOpened()) win.panel.hide() })
  return win.panel
}
function positionPanel() {
  const w = win.panel
  const [pw, ph] = w.getSize()
  const tb = tray ? tray.getBounds() : null
  const anchor = tb && tb.width ? { x: tb.x + tb.width / 2, y: tb.y + tb.height / 2 } : screen.getCursorScreenPoint()
  const disp = workArea(anchor)
  const a = disp.area
  const edge = taskbarEdge(disp)
  let x = Math.round(anchor.x - pw / 2), y
  if (edge === 'top') y = a.y + 6
  else if (edge === 'bottom') y = a.y + a.height - ph - 6
  else { y = Math.round(anchor.y - ph / 2); x = edge === 'left' ? a.x + 6 : a.x + a.width - pw - 6 }
  x = Math.min(Math.max(x, a.x + 6), a.x + a.width - pw - 6)
  y = Math.min(Math.max(y, a.y + 6), a.y + a.height - ph - 6)
  w.setPosition(x, y)
}
function showPanel() {
  const w = ensurePanel()
  alerts.length = 0
  syncPopupWindow()
  const go = () => { positionPanel(); w.webContents.send('shown'); w.show(); w.focus() }
  if (w.webContents.isLoading()) w.webContents.once('did-finish-load', () => setTimeout(go, 60)); else go()
}
function togglePanel() {
  if (win.panel && win.panel.isVisible()) win.panel.hide(); else showPanel()
}

// 置顶浮窗：窗口固定大小、透明，没有内容的地方鼠标直接穿透到下面的程序（界面里按鼠标位置切换）。
// 这样竖条 ↔ 列表、侧边弹出、原地展开都能在窗口里做连贯的动画，不用来回改窗口大小。
const FLOAT_W = 548
function floatingBounds() {
  const a = workArea().area
  const height = Math.min(a.height - 24, 860)
  let anchor = B.getPref('floatingAnchor')
  const onScreen = anchor && screen.getAllDisplays().some((d) => {
    const w = d.workArea
    return anchor.right > w.x + 60 && anchor.right <= w.x + w.width + 2 && anchor.top >= w.y - 2 && anchor.top < w.y + w.height - 60
  })
  if (!onScreen) anchor = { right: a.x + a.width - 8, top: a.y + 10 }
  return { x: Math.round(anchor.right - FLOAT_W), y: Math.round(anchor.top), width: FLOAT_W, height }
}
let floatRects = [], floatPoll = null, floatIgnoring = true
function pollFloatingMouse() {
  const w = win.floating
  if (!w || w.isDestroyed() || !w.isVisible()) return
  const c = screen.getCursorScreenPoint(), b = w.getBounds()
  const x = c.x - b.x, y = c.y - b.y
  const inside = !!floatDrag || floatRects.some((r) => x >= r.x - 1 && x <= r.x + r.w + 1 && y >= r.y - 1 && y <= r.y + r.h + 1)
  if (inside !== floatIgnoring) return
  floatIgnoring = !inside
  w.setIgnoreMouseEvents(!inside)
  if (!inside) w.webContents.send('pointer-out')
}
function ensureFloating() {
  if (win.floating && !win.floating.isDestroyed()) return win.floating
  win.floating = makeWindow('floating', {
    ...floatingBounds(), frame: false, transparent: true, resizable: false, skipTaskbar: true, alwaysOnTop: true, fullscreenable: false,
    minimizable: false, maximizable: false, hasShadow: false, focusable: true,
  })
  win.floating.setAlwaysOnTop(true, 'floating')
  // 不用 { forward: true }：在 Windows 上那是一个全系统的鼠标钩子，会拖慢其他窗口的拖动（主窗口闪烁）。
  // 改为每 40ms 看一次鼠标在不在界面报来的卡片区域里。
  win.floating.setIgnoreMouseEvents(true)
  floatIgnoring = true
  clearInterval(floatPoll)
  floatPoll = setInterval(pollFloatingMouse, 40)
  win.floating.on('moved', () => {
    const b = win.floating.getBounds()
    B.setPref('floatingAnchor', { right: b.x + b.width, top: b.y })
  })
  win.floating.on('closed', () => { win.floating = null; clearInterval(floatPoll); floatPoll = null })
  return win.floating
}
function showFloating() {
  const w = ensureFloating()
  if (w.webContents.isLoading()) w.webContents.once('did-finish-load', () => w.showInactive()); else w.showInactive()
}
function toggleFloating() {
  if (win.floating && !win.floating.isDestroyed() && win.floating.isVisible()) win.floating.hide(); else showFloating()
}

// 弹窗：需要你的卡片 + 完成横幅，贴着任务栏一角
function ensurePopup() {
  if (win.popup && !win.popup.isDestroyed()) return win.popup
  win.popup = makeWindow('popup', {
    width: 392, height: 10, frame: false, transparent: true, resizable: false, skipTaskbar: true, alwaysOnTop: true,
    focusable: false, fullscreenable: false, minimizable: false, maximizable: false, hasShadow: false, show: false,
  })
  win.popup.setAlwaysOnTop(true, 'pop-up-menu')
  return win.popup
}
function syncPopupWindow() {
  // 已经处理掉（不再等你）的弹窗撤掉
  for (let i = alerts.length - 1; i >= 0; i--) {
    const s = store.sessions.get(alerts[i].id)
    if (!s || s.status !== 'waiting') alerts.splice(i, 1)
  }
  if (doneBanner && !store.sessions.has(doneBanner.id)) doneBanner = null
  const need = alerts.length > 0 || !!doneBanner
  if (!need) {
    // 等界面里的退场动画放完再藏
    if (win.popup && !win.popup.isDestroyed() && win.popup.isVisible() && !popupHideTimer) {
      popupHideTimer = setTimeout(() => { popupHideTimer = null; if (!alerts.length && !doneBanner && win.popup && !win.popup.isDestroyed()) win.popup.hide() }, 260)
    }
    return
  }
  clearTimeout(popupHideTimer); popupHideTimer = null
  const w = ensurePopup()
  if (!w.isVisible()) {
    const go = () => { placePopup(); w.showInactive() }
    if (w.webContents.isLoading()) w.webContents.once('did-finish-load', go); else go()
  }
}
let popupHeight = 10
let popupHideTimer = null
let floatDrag = null
function placePopup() {
  const w = win.popup
  if (!w || w.isDestroyed()) return
  const disp = workArea()
  const a = disp.area
  const width = 392, height = Math.max(10, Math.min(popupHeight, a.height - 20))
  const top = taskbarEdge(disp) === 'top'
  w.setBounds({ x: a.x + a.width - width - 4, y: top ? a.y + 4 : a.y + a.height - height - 4, width, height })
}

// 主窗口
function showMain(page) {
  if (win.main && !win.main.isDestroyed()) {
    if (page) win.main.webContents.send('open-page', page)
    if (win.main.isMinimized()) win.main.restore()
    win.main.show(); win.main.focus()
    return
  }
  pendingMainPage = page || null
  win.main = makeWindow('main', {
    width: 1180, height: 760, minWidth: 860, minHeight: 560, backgroundColor: '#0d0d0f', title: 'AgentDock',
    titleBarStyle: 'hidden', titleBarOverlay: { color: '#0d0d0f', symbolColor: '#a1a1aa', height: 40 },
  })
  win.main.once('ready-to-show', () => win.main.show())
  win.main.on('closed', () => { win.main = null })
}

// 首次引导
function showOnboarding(onFinish) {
  if (win.onboarding && !win.onboarding.isDestroyed()) { win.onboarding.show(); win.onboarding.focus(); return }
  win.onboarding = makeWindow('onboarding', {
    width: 600, height: 560, resizable: false, maximizable: false, minimizable: false, backgroundColor: '#0d0d0f', title: 'AgentDock',
    titleBarStyle: 'hidden', titleBarOverlay: { color: '#0d0d0f', symbolColor: '#a1a1aa', height: 36 },
  })
  win.onboarding.once('ready-to-show', () => win.onboarding.show())
  win.onboarding.on('closed', () => {
    win.onboarding = null
    B.setPref('onboarded', true)
    if (onFinish) onFinish()
  })
}

// 后台窗口：放提示音、画托盘图标
function ensureBg() {
  if (win.bg && !win.bg.isDestroyed()) return win.bg
  win.bg = makeWindow('bg', { width: 10, height: 10, show: false, skipTaskbar: true, focusable: false })
  win.bg.webContents.setBackgroundThrottling(false)
  return win.bg
}
function playSound(kind, force = false) {
  const style = B.getPref('alertSound')
  if (!force && style === 'off') return
  const w = ensureBg()
  const go = () => w.webContents.send('play', { kind, style: style === 'off' ? 'crisp' : style, force })
  if (w.webContents.isLoading()) w.webContents.once('did-finish-load', go); else go()
}

// MARK: - 托盘

let trayKey = ''
let hopUp = false
let hopTimer = null
function updateTray() {
  if (!tray) return
  const waiting = store.waiting.length
  const working = store.working.length
  if (waiting && !hopTimer) hopTimer = setInterval(() => { hopUp = !hopUp; drawTray() }, 500)
  if (!waiting && hopTimer) { clearInterval(hopTimer); hopTimer = null; hopUp = false }
  const names = store.trayAgents().map((a) => a.name + (a.status === 'waiting' ? ' ⚑' : a.status === 'working' ? ' …' : ''))
  tray.setToolTip(['AgentDock', L('{0} 个会话 · {1} 个工作中', store.sessions.size, working) + (waiting ? L(' · {0} 个需要你', waiting) : ''), names.join(' · ')].join('\n'))
  drawTray()
}
function drawTray() {
  const waiting = store.waiting.length
  const status = waiting ? 'waiting' : store.working.length ? 'working' : 'idle'
  const key = `${status}:${waiting}:${hopUp}`
  if (key === trayKey) return
  trayKey = key
  const w = ensureBg()
  const go = () => w.webContents.send('draw-tray', { status, count: waiting, hopUp })
  if (w.webContents.isLoading()) w.webContents.once('did-finish-load', go); else go()
}
function trayMenu() {
  return Menu.buildFromTemplate([
    { label: L('打开主窗口'), click: () => showMain('home') },
    { label: L('置顶为浮窗'), click: () => toggleFloating() },
    { label: L('接入 Agent…'), click: () => showMain('connect') },
    { label: L('设置…'), click: () => showMain('settings') },
    { type: 'separator' },
    { label: L('退出 AgentDock'), click: () => { quitting = true; app.quit() } },
  ])
}

// MARK: - 开机启动

function loginEnabled() {
  try { return app.getLoginItemSettings().openAtLogin } catch { return false }
}

// MARK: - 接入（带确认框）

async function confirm(parent, message, detail, ok) {
  const r = await dialog.showMessageBox(parent || undefined, { type: 'question', message, detail, buttons: [ok, L('取消')], defaultId: 0, cancelId: 1, noLink: true })
  return r.response === 0
}
async function info(parent, message, detail, type = 'info') {
  await dialog.showMessageBox(parent || undefined, { type, message, detail, buttons: ['OK'], noLink: true })
}
const backupLine = (b) => (b ? L('\n原配置已备份到：{0}', b) : '')

function connectionsChanged() {
  refreshConnected()
  Icons.load(true).then((i) => { icons = i; broadcast() })
  broadcast()
}

function agentRows() {
  return A.IDS.map((id) => {
    let installed = false, connected = false, mcp = false
    try { installed = A.AGENTS[id].installed() } catch {}
    try { connected = A.isConnected(id) } catch {}
    try { mcp = M.isConnected(id) } catch {}
    return { id, name: A.AGENTS[id].name, installed, connected, mcp, events: A.AGENTS[id].events.length, decide: !!A.AGENTS[id].decide }
  })
}

async function handleCustomLink(link) {
  const parent = win.main || null
  let agent
  try { agent = C.parse(link) } catch (e) { return info(parent, L('没法接入'), e.message, 'warning') }
  const existed = !!C.byId(agent.id)
  const ok = await confirm(parent, existed ? L('更新「{0}」的接入？', agent.name) : L('接入「{0}」将会：', agent.name),
    C.summary(agent) + L('\n\n这个请求来自一个 agentdock:// 链接。不是你自己发起的就点取消。'), L('允许并接入'))
  if (!ok) return
  try {
    const backups = C.connect(agent)
    connectionsChanged()
    await info(parent, L('已接入 {0}', agent.name), L('新开的会话会出现在 AgentDock 里。') + (backups.length ? L('\n原配置已备份到：\n') + backups.join('\n') : ''))
  } catch (e) { await info(parent, L('接入失败'), e.message, 'error') }
}

// MARK: - IPC

const sender = (e) => BrowserWindow.fromWebContents(e.sender)
const handlers = {
  getState: () => state(),
  getTable: () => B.table,
  takeMainPage: () => { const p = pendingMainPage; pendingMainPage = null; return p },
  decide: (e, sid, d) => store.decide(sid, d),
  dismiss: (e, sid) => store.dismiss(sid),
  activateTerminal: (e, term) => T.activate(term),
  openMain: (e, page) => { if (win.panel && win.panel.isVisible()) win.panel.hide(); showMain(page || 'home') },
  toggleFloating: () => { if (win.panel && win.panel.isVisible()) win.panel.hide(); toggleFloating() },
  hideFloating: () => { if (win.floating) win.floating.hide() },
  dragFloating: (e, phase) => {
    const w = win.floating
    if (!w || w.isDestroyed()) return
    const c = screen.getCursorScreenPoint()
    if (phase === 'start') { const b = w.getBounds(); floatDrag = { cx: c.x, cy: c.y, right: b.x + b.width, top: b.y }; return }
    if (!floatDrag) return
    // 记右上角：拖动中内容变宽（往左展开）也不会让窗口跳
    if (phase === 'move') w.setPosition(Math.round(floatDrag.right + c.x - floatDrag.cx - w.getSize()[0]), Math.round(floatDrag.top + c.y - floatDrag.cy))
    if (phase === 'end') { const b = w.getBounds(); B.setPref('floatingAnchor', { right: b.x + b.width, top: b.y }); floatDrag = null }
  },
  floatRects: (e, rects) => { if (sender(e) === win.floating && Array.isArray(rects)) floatRects = rects.slice(0, 8).map((r) => ({ x: +r.x || 0, y: +r.y || 0, w: +r.w || 0, h: +r.h || 0 })) },
  showPanel: () => showPanel(),
  showMenu: (e) => trayMenu().popup({ window: sender(e) }),
  showOnboarding: () => showOnboarding(),
  closeSelf: (e) => { const w = sender(e); if (w) w.close() },
  quit: () => { quitting = true; app.quit() },
  setPref: (e, k, v) => {
    if (k === 'launchAtLogin') {
      try { app.setLoginItemSettings({ openAtLogin: !!v, path: process.execPath, args: ['--hidden'] }) } catch (err) { return { error: err.message } }
    } else B.setPref(k, v)
    if (k === 'appLanguage' && tray) tray.setContextMenu(null)
    broadcast()
    return {}
  },
  playSound: (e, kind) => playSound(kind, true),
  beep: () => shell.beep(),
  clearHistory: () => store.clearHistory(),
  dismissAlert: (e, id) => { const i = alerts.findIndex((a) => a.id === id); if (i >= 0) alerts.splice(i, 1); broadcast() },
  dismissAllAlerts: () => { alerts.length = 0; doneBanner = null; broadcast() },
  popupSize: (e, h) => { popupHeight = Math.ceil(h); placePopup() },
  /// 窗口贴着内容改大小；anchor = 'right' 时右边缘不动（浮窗往左展开）
  fitWindow: (e, w, h, anchor) => {
    const bw = sender(e)
    if (!bw) return
    const b = bw.getBounds()
    const width = Math.ceil(w), height = Math.ceil(h)
    if (b.width === width && b.height === height) return
    const x = anchor === 'right' ? b.x + b.width - width : b.x
    bw.setBounds({ x, y: b.y, width, height })
    if (bw === win.panel && bw.isVisible()) positionPanel()
  },
  copy: (e, text) => clipboard.writeText(String(text)),
  openExternal: (e, url) => { if (/^https:\/\//.test(url)) shell.openExternal(url) },
  openFolder: () => { fs.mkdirSync(B.adDir(), { recursive: true }); shell.openPath(B.adDir()) },
  agentRows: () => agentRows(),
  genericSnippet: () => M.genericSnippet(),
  connectAgent: async (e, id) => {
    const parent = sender(e)
    const name = A.AGENTS[id].name
    if (!(await confirm(parent, L('接入 {0} 将会：', name), A.changeSummary(id), L('允许并接入')))) return { cancelled: true }
    try {
      const r = await A.connect(id)
      connectionsChanged()
      return { message: L('已接入 {0}。新开的会话会出现在主页。', name) + backupLine(r.backup) + (r.note ? L('\n注意：{0}', r.note) : '') }
    } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  disconnectAgent: async (e, id) => {
    const name = A.AGENTS[id].name
    if (!(await confirm(sender(e), L('断开 {0}？', name), L('会先备份配置文件，然后只移除 AgentDock 添加的 hook。'), L('断开')))) return { cancelled: true }
    try { const b = await A.disconnect(id); connectionsChanged(); return { message: L('已断开 {0}。', name) + backupLine(b) } } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  connectMCP: async (e, id) => {
    const name = A.AGENTS[id].name
    if (!(await confirm(sender(e), L('给 {0} 安装进度汇报工具：', name), M.summary(id), L('允许并安装')))) return { cancelled: true }
    try { const b = await M.connect(id); connectionsChanged(); return { message: L('已给 {0} 装上进度汇报工具，新开的会话生效。', name) + backupLine(b) } } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  disconnectMCP: async (e, id) => {
    const name = A.AGENTS[id].name
    if (!(await confirm(sender(e), L('移除 {0} 的进度汇报工具？', name), L('会先备份配置文件，然后只移除名为 agentdock 的工具。'), L('移除')))) return { cancelled: true }
    try { const b = await M.disconnect(id); connectionsChanged(); return { message: L('已移除 {0} 的进度汇报工具。', name) + backupLine(b) } } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  customRows: () => C.all().map((c) => ({ ...c, hooksOK: C.hooksConnected(c), mcpOK: C.mcpConnected(c), detail: C.detail(c), oneLiner: C.oneLiner(c) })),
  /// 添加自定义 agent：先校验，返回说明给界面上的确认步骤
  customPreview: (e, fields) => {
    try { const a = C.make(fields); return { agent: a, summary: C.summary(a), oneLiner: C.oneLiner(a) } } catch (err) { return { error: err.message } }
  },
  customConnect: (e, fields) => {
    try {
      const a = C.make(fields)
      const backups = C.connect(a)
      connectionsChanged()
      return { message: L('已接入 {0}。新开的会话会出现在主页。', a.name) + (backups.length ? L('\n原配置已备份到：') + backups.join(L('、')) : '') }
    } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  customDisconnect: async (e, id) => {
    const a = C.byId(id)
    if (!a) return {}
    if (!(await confirm(sender(e), L('断开 {0}？', a.name), L('会先备份配置文件，然后只移除 AgentDock 添加的条目。'), L('断开')))) return { cancelled: true }
    try {
      const backups = C.disconnect(a)
      connectionsChanged()
      return { message: L('已断开 {0}。', a.name) + (backups.length ? L('\n原配置已备份到：') + backups.join(L('、')) : '') }
    } catch (err) { return { error: L('操作失败：{0}', err.message) } }
  },
  /// 首次引导里一次接入多个
  onboardingConnect: async (e, ids, withProgress) => {
    const lines = []
    for (const id of ids) {
      const name = A.AGENTS[id].name
      try {
        const r = await A.connect(id)
        if (withProgress) { try { await M.connect(id) } catch {} }
        lines.push('✓ ' + name + (r.note ? ' — ' + r.note : ''))
      } catch (err) { lines.push('✗ ' + L('{0}：{1}', name, err.message)) }
    }
    connectionsChanged()
    return lines
  },
  trayImage: (e, dataURL1x, dataURL2x) => {
    if (!tray) return
    const img = nativeImage.createEmpty()
    img.addRepresentation({ scaleFactor: 1, dataURL: dataURL1x })
    img.addRepresentation({ scaleFactor: 2, dataURL: dataURL2x })
    tray.setImage(img)
  },
}
for (const [name, fn] of Object.entries(handlers)) ipcMain.handle(name, (e, ...args) => fn(e, ...args))

// MARK: - 启动

async function main() {
  if (await runCLI(process.argv)) { app.exit(0); return }

  if (!app.requestSingleInstanceLock()) { app.exit(0); return }
  app.on('second-instance', (e, argv) => {
    const link = argv.find((a) => a.startsWith('agentdock://'))
    if (link) handleCustomLink(link); else showMain('home')
  })
  // 只在 Windows 上登记 agentdock:// （在 Mac 上开发调试时不要抢走 Mac 版的链接）
  if (process.platform === 'win32') {
    if (app.isPackaged) app.setAsDefaultProtocolClient('agentdock')
    else app.setAsDefaultProtocolClient('agentdock', process.execPath, [path.resolve(process.argv[1] || '.')])
  }

  await app.whenReady()
  B.setSystemLocales(app.getPreferredSystemLanguages())

  A.refreshScriptIfInstalled()
  // 已接入的 agent：权限请求改走带 decide 的新入口（重新接入一次，会先备份配置）
  // 只在 Windows 上：在 Mac 上开发调试时不能把 Mac 版的 hook 改成 Windows 的
  for (const id of process.platform === 'win32' ? A.IDS.filter((x) => A.needsDecideUpgrade(x)) : []) {
    try { await A.connect(id) } catch (e) { console.error('AgentDock: upgrade', id, 'failed', e.message) }
  }
  M.refreshLauncherIfInstalled()
  A.opencodeRefreshIfInstalled()
  A.antigravityRefreshIfInstalled()
  refreshConnected()

  Server.start(store)

  tray = new Tray(nativeImage.createFromPath(APP_ICON).resize({ width: 16, height: 16 }))
  tray.on('click', () => togglePanel())
  tray.on('right-click', () => tray.popUpContextMenu(trayMenu()))
  ensureBg()
  ensurePanel()
  updateTray()

  icons = await Icons.load()
  broadcast()

  if (process.env.AGENTDOCK_DEMO) {
    let D; try { D = require('./debug') } catch { D = null }
    if (D) {
      D.demo(store)
      if (process.env.AGENTDOCK_SNAPSHOT_DIR) {
        D.snapshots(process.env.AGENTDOCK_SNAPSHOT_DIR, { win, showMain, showFloating, showPanel, showOnboarding, quit: () => { quitting = true; app.quit() } })
        return
      }
    }
  }

  const link = process.argv.find((a) => a.startsWith('agentdock://'))
  const hidden = process.argv.includes('--hidden')
  if (!B.getPref('onboarded')) {
    showOnboarding(() => {
      if (B.getPref('showFloatingOnLaunch')) showFloating()
      showMain('home')
    })
  } else {
    if (B.getPref('showFloatingOnLaunch')) showFloating()
    if (B.getPref('openMainWindowOnLaunch') && !hidden) showMain('home')
  }
  if (link) handleCustomLink(link)
}

app.on('window-all-closed', () => {})   // 关掉窗口不退出，继续在托盘运行
app.on('before-quit', () => { quitting = true })
main()

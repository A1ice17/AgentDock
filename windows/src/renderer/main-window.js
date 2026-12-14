// 主窗口：左边侧栏（导航 + 按平台分组的进行中会话 + 已接入的 agent），右边是主页 / 全部会话 / 会话详情 / 接入 Agent / 设置
import {
  html, useState, useEffect, useRef, ad, useAppState, useTick, L, lang, shortAgo, shortDuration, clock, hhmm, stepProgress, progressLabel,
  prioritized, buildGroups, connectedNames, isQuiet, AgentLogo, DockMark, RowFill, Pill, DecisionButtons, CommandBlock, Icon, IconButton, GroupRing,
  Toggle, Segmented, Select, LANGS, langLabel, PlatformRow,
} from './core.js'

const activate = (s) => ad.call('activateTerminal', s.terminal)
const TINTS = {
  'Claude Code': '#d97857', Codex: '#ffffff', 'Gemini CLI': '#8ab5f7', 'Kimi Code': '#5c9eff', DeepSeek: '#4d6bff', Antigravity: '#4285f5',
  Cursor: '#d9d9d9', 'Copilot CLI': '#8c73f2', 'Qwen Code': '#735cf2', OpenCode: '#bfbfbf',
}
const tint = (name) => TINTS[name] || '#74d3ad'

export function MainWindow() {
  const st = useAppState()
  const [page, setPage] = useState('home')
  useEffect(() => {
    ad.call('takeMainPage').then((p) => p && setPage(p))
    return ad.on('open-page', (p) => setPage(p))
  }, [])
  let body
  if (page === 'home') body = html`<${HomePage} st=${st} go=${setPage}/>`
  else if (page === 'sessions') body = html`<${SessionsPage} st=${st} go=${setPage}/>`
  else if (page.startsWith('session:')) body = html`<${SessionDetail} st=${st} id=${page.slice(8)} go=${setPage}/>`
  else if (page === 'connect') body = html`<${ConnectPage} st=${st}/>`
  else body = html`<${SettingsPage} st=${st}/>`
  // 侧栏可以收成左边一条胶囊；记住上次的状态
  const [collapsed, setCollapsed] = useState(() => localStorage.getItem('sidebarCollapsed') === '1')
  const toggle = () => setCollapsed((c) => { localStorage.setItem('sidebarCollapsed', c ? '0' : '1'); return !c })
  return html`<div class=${'main-layout' + (collapsed ? ' rail-on' : '')}>
    <div class="sidebar-shell">
      <${Sidebar} st=${st} page=${page} go=${setPage} onCollapse=${toggle}/>
      <${SidebarRail} st=${st} page=${page} go=${setPage} onExpand=${toggle}/>
    </div>
    <div class="titlebar-drag"></div>
    <div class="content" key=${page}>${body}</div>
  </div>`
}

// MARK: - 侧栏

function Sidebar({ st, page, go, onCollapse }) {
  const now = useTick(1000)
  const [override, setOverride] = useState({})
  const groups = buildGroups(prioritized(st.sessions))
  const nav = (id, icon, title, extra) => html`<button class=${'nav' + (page === id ? ' on' : '')} onClick=${() => go(id)}>
    <${Icon} name=${icon} size=${15}/><span>${title}</span><div class="spacer"></div>${extra || ''}
  </button>`
  return html`<div class="sidebar">
    <div class="brand row"><span class="row gap8 drag" style="flex:1;min-width:0"><${DockMark} width=${34} base="#242424"/><span>AgentDock</span></span>
      <${RailToggle} left=${true} onClick=${onCollapse}/></div>
    ${nav('home', 'home', L('主页'))}
    ${nav('sessions', 'stack', L('全部会话'), st.sessions.length ? html`<span class="badge">${st.sessions.length}</span>` : '')}
    ${nav('connect', 'link', L('接入 Agent'), html`<span class="trail">${st.connected.length} / ${st.agents.length}</span>`)}
    ${nav('settings', 'gear', L('设置'))}
    <div class="row f11 tertiary" style="padding:18px 10px 6px"><span class="semibold" style="letter-spacing:.4px">${L('进行中')}</span><div class="spacer"></div><span>${L('按平台 · 按紧急排序')}</span></div>
    <div class="side-scroll scroll-hidden">
      ${groups.length === 0 ? html`<div class="f12 dim" style="padding:4px 10px">${L('暂无会话')}</div>` : ''}
      ${groups.map((g) => {
        const open = override[g.name] ?? g.rank <= 1
        return html`<div key=${g.name} class="col gap4">
          <${PlatformRow} g=${g} highlighted=${false} open=${open} collapsed="chevronRight" onClick=${() => setOverride({ ...override, [g.name]: !open })}/>
          ${open ? html`<div class="children">${g.sessions.map((s) => html`<${ChildRow} key=${s.id} s=${s} now=${now} sel=${page === 'session:' + s.id} onClick=${() => go('session:' + s.id)}/>`)}</div>` : ''}
        </div>`
      })}
    </div>
    <${ConnectedCard} st=${st} onAdd=${() => go('connect')}/>
  </div>`
}

function RailToggle({ left, onClick }) {
  return html`<button class="rail-toggle nodrag" title=${left ? L('收起侧栏') : L('展开侧栏')} onClick=${onClick}>
    <${Icon} name=${left ? 'chevronLeft' : 'chevronRight'} size=${12} stroke=${2.4}/></button>`
}

/// 收起后的侧栏：一条胶囊，上面是标志和导航图标，下面是各平台的状态环（点一下跳到它的第一个会话）
function SidebarRail({ st, page, go, onExpand }) {
  const groups = buildGroups(prioritized(st.sessions))
  const icon = (id, name, title) => html`<button class=${'rail-icon' + (page === id ? ' on' : '')} title=${title} onClick=${() => go(id)}>
    <${Icon} name=${name} size=${16}/></button>`
  return html`<div class="rail">
    <div class="rail-pill">
      <button class="rail-mark" title=${L('展开侧栏')} onClick=${onExpand}><${DockMark} width=${30} base="#242424"/></button>
      ${icon('home', 'home', L('主页'))}
      ${icon('sessions', 'stack', L('全部会话'))}
      ${icon('connect', 'link', L('接入 Agent'))}
      ${icon('settings', 'gear', L('设置'))}
      <div class="rail-divider"></div>
      <div class="rail-agents scroll-hidden">
        ${groups.map((g) => html`<button key=${g.name} class="rail-agent" title=${g.name}
          onClick=${() => g.sessions[0] && go('session:' + g.sessions[0].id)}>
          <${GroupRing} g=${g}/>${g.waitingCount ? html`<i></i>` : ''}</button>`)}
      </div>
      <${RailToggle} left=${false} onClick=${onExpand}/>
    </div>
  </div>`
}

function ChildRow({ s, now, sel, onClick }) {
  const trailing = s.status === 'waiting' ? html`<span class="tag-wait">${L('等你')}</span>`
    : s.status === 'working' ? html`<span class="f11 mint tabular">${progressLabel(s)}</span>`
    : html`<span class="f11 tertiary">${s.status === 'done' ? L('完成') : L('空闲')}</span>`
  return html`<button class=${`childrow row ${s.status === 'waiting' ? 'waiting' : ''} ${sel ? 'sel' : ''} ${s.status === 'working' ? 'has-fill' : ''}`} onClick=${onClick}>
    ${s.status === 'working' ? html`<${RowFill} fraction=${stepProgress(s)}/>` : ''}
    <span class=${'dot6 ' + s.status}></span>
    <div class="col" style="flex:1;min-width:0;gap:1px">
      <span class="ellipsis semibold" style=${`font-size:11.5px;color:${isQuiet(s) ? 'var(--secondary)' : 'var(--text)'}`}>${s.project}</span>
      ${s.status === 'waiting' ? html`<span class="ellipsis champagne" style="font-size:10.5px">${L('{0} · {1}', s.waitingMessage || L('等你确认'), clock(now - s.statusSince))}</span>` : ''}
    </div>
    ${trailing}
  </button>`
}

function ConnectedCard({ st, onAdd }) {
  const items = st.connected.map((id) => {
    const name = st.agents.find((a) => a.id === id).name
    const mine = st.sessions.filter((s) => s.agentName === name)
    const waiting = mine.filter((s) => s.status === 'waiting').length, working = mine.filter((s) => s.status === 'working').length
    return { id, name, waiting, working, rank: waiting ? 0 : working ? 1 : 2 }
  }).map((x, i) => ({ x, i })).sort((a, b) => a.x.rank - b.x.rank || a.i - b.i).map((v) => v.x)
  const waiting = items.reduce((a, b) => a + b.waiting, 0)
  const working = items.filter((i) => i.working).length
  const n = items.length
  const room = 212 - 20 - 16 - 26 - 62
  const gap = n > 1 ? Math.min(-11, (room - 30 * n) / (n - 1)) : 0
  return html`<div class="connected-card row">
    <div class="row" style=${`gap:0`}>
      ${items.map((it, i) => html`<span key=${it.id} class=${'stackcard' + (it.waiting ? ' hop' : '')} title=${it.name}
          style=${`margin-left:${i ? gap : 0}px;z-index:${n - i};border-color:${it.waiting ? 'var(--champagne)' : it.working ? 'rgba(var(--mint-rgb),.85)' : 'transparent'}`}>
        <${AgentLogo} name=${it.name} size=${26} dimmed=${it.rank === 2}/>
        ${it.waiting ? html`<span class="num">${it.waiting}</span>` : ''}
      </span>`)}
    </div>
    <span class=${'f11 ellipsis ' + (waiting ? 'champagne' : 'tertiary')} style="flex:1">
      ${n === 0 ? L('还没接入 agent') : waiting ? L('{0} 需要你', waiting) : working ? L('{0} 家在工作', working) : ''}
    </span>
    <button class="plus" title=${L('接入更多 agent')} onClick=${onAdd}><${Icon} name="plus" size=${12}/></button>
  </div>`
}

// MARK: - 主页

const LOCALES = { zh: 'zh-CN', en: 'en-US', ja: 'ja-JP' }
function dateLine(t) {
  const d = new Date(t)
  const wd = d.toLocaleDateString(LOCALES[lang()] || 'en-US', { weekday: 'short' })
  return `${wd} ${d.getMonth() + 1}/${d.getDate()} · ${hhmm(t)}`
}

function HomePage({ st, go }) {
  const now = useTick(30000)
  const waiting = st.sessions.filter((s) => s.status === 'waiting')
  const working = st.sessions.filter((s) => s.status === 'working')
  return html`<div class="page">
    <div class="row" style="align-items:baseline">
      <span class="page-title">${L('主页')}</span>
      <span class="f12 dim tabular" style="margin-left:8px">${dateLine(now)}</span>
      <div class="spacer"></div>
      <span class="f12 tertiary tabular">${L('今天完成 ')}<span style="color:var(--text)">${st.todayCompleted}</span>${L(' · 改动 ')}<span style="color:var(--text)">${st.todayFiles}</span>${L(' 个文件')}</span>
    </div>
    <${DeckStage} st=${st} go=${go}/>
    ${waiting.length ? html`<div class="col gap8">
      <div class="h-label">${L('需要你')}</div>
      ${waiting.map((s) => html`<div key=${s.id} class="needs row">
        <${AgentLogo} name=${s.agentName} size=${32}/>
        <div class="col gap4" style="flex:1;min-width:0">
          <span class="f14 semibold ellipsis">${L('{0} {1}', s.project, s.waitingMessage || L('等你确认'))}</span>
          <span class="f11 tertiary">${L('{0} · 已等 {1}', s.agentName, shortDuration(now - s.statusSince))}</span>
        </div>
        <${Pill} onClick=${() => go('session:' + s.id)}>${L('详情')}<//>
        ${s.canDecide ? html`<${DecisionButtons} s=${s}/>` : html`<${Pill} primary onClick=${() => activate(s)}>${L('去终端处理')}<//>`}
      </div>`)}
    </div>` : ''}
    <div class="row gap14" style="align-items:flex-start">
      <div class="col gap8" style="flex:1;min-width:0">
        <div class="h-label">${L('工作中')}</div>
        ${working.length === 0 ? html`<div class="rowbox f12 dim" style="padding:14px 16px">${L('现在没有 agent 在工作')}</div>` : ''}
        ${working.map((s) => html`<button key=${s.id} class="workrow row has-fill" onClick=${() => go('session:' + s.id)}>
          <${RowFill} fraction=${stepProgress(s)}/>
          <${AgentLogo} name=${s.agentName} size=${32}/>
          <div class="col gap4" style="flex:1;min-width:0">
            <span class="ellipsis f14"><span class="semibold">${s.project}</span><span class="tertiary">${L(' · {0}', s.task || L('工作中'))}</span></span>
            <span class="f12 secondary ellipsis">${s.activity || L('思考中')}</span>
          </div>
          <span class="f12 mint tabular">${progressLabel(s)}</span>
        </button>`)}
      </div>
      <div class="col gap8" style="flex:1;min-width:0">
        <div class="h-label">${L('最近动态')}</div>
        <div class="rowbox" style="padding:4px 16px">
          ${st.feed.length === 0 ? html`<div class="f12 dim" style="padding:10px 0">${L('还没有动态')}</div>` : ''}
          ${st.feed.slice(0, 8).map((f) => html`<div key=${f.id} class="feedrow row">
            <span class="f12 dim tabular">${hhmm(f.time)}</span>
            <span class=${'f12 ellipsis ' + (f.kind === 'waiting' ? 'champagne' : '')} style=${f.kind === 'waiting' ? '' : 'color:#c7c7c7'}>${f.project} ${f.text}</span>
          </div>`)}
        </div>
      </div>
    </div>
  </div>`
}

const TAGS = { waiting: ['等你处理', 'var(--champagne)'], working: ['工作中', 'var(--mint)'], done: ['刚完成', 'var(--secondary)'], idle: ['空闲', 'var(--secondary)'] }
function describeDeck(s, now) {
  switch (s.status) {
    case 'waiting': return L('{0}，已等 {1}', s.waitingMessage || L('等你确认'), shortDuration(now - s.statusSince))
    case 'working': return L('{0}\n正在{1}', s.task || L('工作中'), s.activity ? ' ' + s.activity : L('思考'))
    case 'done': return L('{0} 已完成{1}', s.task || L('本轮任务'), s.editedFiles.length ? L('，改了 {0} 个文件', s.editedFiles.length) : '')
    default: return L('会话已打开，还没有任务')
  }
}

function DeckStage({ st, go }) {
  const now = useTick(1000)
  const deck = prioritized(st.sessions).slice(0, 5)
  const [focusId, setFocus] = useState(null)
  const prevWaiting = useRef([])
  const wheel = useRef({ acc: 0, last: 0 })
  let f = deck.findIndex((s) => s.id === focusId)
  if (f < 0) f = 0
  // 新出现的「需要你」自动转到最前
  const waitingIds = st.sessions.filter((s) => s.status === 'waiting').map((s) => s.id)
  useEffect(() => {
    const fresh = waitingIds.find((id) => !prevWaiting.current.includes(id))
    if (fresh) setFocus(fresh)
    prevWaiting.current = waitingIds
  }, [waitingIds.join(',')])
  const step = (dir) => { if (deck.length > 1) setFocus(deck[(f + dir + deck.length) % deck.length].id) }
  const onWheel = (e) => {
    const d = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.shiftKey ? e.deltaY : 0
    if (!d) return
    e.preventDefault()
    const w = wheel.current
    w.acc += d
    if (Math.abs(w.acc) > 40 && Date.now() - w.last > 450) { step(w.acc > 0 ? 1 : -1); w.acc = 0; w.last = Date.now() }
  }
  const front = deck[f]
  const names = connectedNames(st)
  const width = 136 + Math.max(deck.length - 1, 0) * 74
  return html`<div class="stage" onWheel=${onWheel}>
    ${front ? html`<${Watermark} s=${front} key=${front.id}/>` : ''}
    <${ActivityWave} times=${st.eventTimes} now=${now}/>
    ${deck.length === 0 ? html`<div class="col gap6" style="padding:28px;position:relative">
        <div style="font-size:17px" class="semibold">${L('还没有会话')}</div>
        <div class="f12 secondary">${names.length ? L('已接入 {0}。新开一个会话，它会出现在这里。', names.join(L('、'))) : L('还没接入任何 agent。去「接入 Agent」点一下接入。')}</div>
        ${names.length ? '' : html`<div style="padding-top:6px"><${Pill} primary onClick=${() => go('connect')}>${L('去接入')}<//></div>`}
      </div>`
      : html`
        <div class="deck" style=${`width:${width}px`}>
          ${deck.map((s, idx) => {
            const p = (idx - f + deck.length) % deck.length
            return html`<${DeckCard} key=${s.id} s=${s} p=${p} onClick=${() => (p === 0 ? go('session:' + s.id) : setFocus(s.id))}/>`
          })}
        </div>
        <div class="caption" style=${`left:${24 + width + 36}px`}>
          <span class="tag" style=${`color:${TAGS[front.status][1]}`}>${deck.length > 1 ? `${f + 1} / ${deck.length} · ` : ''}${L(TAGS[front.status][0])}</span>
          <span class="title ellipsis">${front.agentName} · ${front.project}</span>
          <span class="desc clamp2">${describeDeck(front, now)}</span>
          <div class="dots">${deck.map((d, i) => html`<span class=${i === f ? 'on' : ''} style=${i === f ? `background:${TAGS[front.status][1]}` : ''} title=${d.project} onClick=${() => setFocus(d.id)}></span>`)}</div>
        </div>`}
  </div>`
}

function DeckCard({ s, p, onClick }) {
  const front = p === 0
  const bg = s.status === 'waiting' ? '#221d15' : s.status === 'working' ? '#17181b' : '#161618'
  const t = `translateX(${p * 74}px) translateY(${front ? -4 : 0}px) perspective(600px) rotateY(${-p * 14}deg) rotate(${p * 2.5}deg) scale(${1 - p * 0.07})`
  const style = `background:${bg};transform:${t};z-index:${10 - p};opacity:${1 - p * 0.14};filter:brightness(${1 - p * 0.07});` +
    `box-shadow:0 ${front ? 11 : 5}px ${front ? 40 : 22}px rgba(0,0,0,${front ? 0.6 : 0.45});transition-delay:${p * 45}ms`
  return html`<div class=${'deckcard ' + s.status} style=${style} onClick=${onClick}>
    ${!isQuiet(s) ? html`<div class="tintglow" style=${`background:${tint(s.agentName)}`}></div>` : ''}
    ${s.status === 'working' ? html`<div class="workingfill"></div>` : ''}
    <div class="sheen"></div>
    <span class=${front && s.status === 'waiting' ? 'hop' : ''} style="position:relative"><${AgentLogo} name=${s.agentName} size=${58} dimmed=${isQuiet(s)}/></span>
    ${s.status === 'waiting' ? html`<span class="wdot"></span>` : ''}
  </div>`
}

function Watermark({ s }) {
  const color = s.status === 'waiting' ? 'var(--champagne-rgb)' : s.status === 'working' ? 'var(--mint-rgb)' : '161,161,170'
  const a = s.status === 'working' ? 0.22 : 0.3
  return html`<div class="watermark">
    <div class="glow" style=${`background:radial-gradient(circle at 50% 50%, rgba(${color},${a}), transparent 52%)`}></div>
    <span class="wm"><${AgentLogo} name=${s.agentName} size=${300}/></span>
  </div>`
}

function ActivityWave({ times, now }) {
  const W = 1000, H = 46, count = 36, span = 12 * 3600e3, start = now - span
  const b = new Array(count).fill(0)
  for (const t of times) if (t >= start) b[Math.min(count - 1, Math.floor(((t - start) / span) * count))] += 1
  const max = Math.max(1, ...b)
  const pts = b.map((v, i) => [(W * i) / (count - 1), H - 4 - ((H - 10) * v) / max])
  let d = `M${pts[0][0]},${pts[0][1]}`
  for (let i = 1; i < pts.length; i++) { const [ax, ay] = pts[i - 1], [bx, by] = pts[i], m = (ax + bx) / 2; d += ` C${m},${ay} ${m},${by} ${bx},${by}` }
  return html`<div class="wave">
    <svg width="100%" height=${H} viewBox=${`0 0 ${W} ${H}`} preserveAspectRatio="none">
      <path d=${`${d} L${W},${H} L0,${H} Z`} fill="rgba(var(--mint-rgb),.07)"/>
      <path d=${d} fill="none" stroke="rgba(var(--mint-rgb),.35)" stroke-width="1.2" vector-effect="non-scaling-stroke"/>
    </svg>
    <span class="lbl">${L('最近 12 小时的活跃度')}</span>
  </div>`
}

// MARK: - 全部会话

function statusText(s) {
  if (s.status === 'waiting') return L('等你确认')
  if (s.status === 'working') return L('工作中')
  if (s.status === 'done') return s.editedFiles.length ? L('本轮完成 · 改了 {0} 个文件', s.editedFiles.length) : L('本轮完成')
  return L('空闲')
}
const PILL = { waiting: '等你确认', working: '工作中', done: '已完成', idle: '空闲' }
const StatusPill = ({ s }) => html`<span class=${'status-pill ' + s.status}>${L(PILL[s.status])}</span>`

function SessionsPage({ st, go }) {
  const now = useTick(1000)
  const waiting = st.sessions.filter((s) => s.status === 'waiting').length, working = st.sessions.filter((s) => s.status === 'working').length
  const claude = st.connected.includes('claude')
  return html`<div class="page" style="gap:14px">
    <div class="col gap4">
      <span class="page-title">${L('全部会话')}</span>
      <span class="f12 secondary">${L('{0} 个会话 · {1} 个工作中 · {2} 个需要你', st.sessions.length, working, waiting)}</span>
    </div>
    ${st.sessions.length === 0 ? html`<div class="rowbox col gap6" style="padding:16px">
      <span class="semibold">${L('还没有会话')}</span>
      <span class="f12 secondary">${claude ? L('已接入 Claude Code。在终端里新开一个 claude 会话，它会出现在这里。') : L('还没接入 Claude Code。去左边的「接入 Agent」点一下接入。')}</span>
    </div>` : ''}
    ${st.sessions.map((s) => html`<button key=${s.id} class=${'overview row' + (s.status === 'working' ? ' has-fill' : '')} onClick=${() => go('session:' + s.id)}>
      ${s.status === 'working' ? html`<${RowFill} fraction=${stepProgress(s)}/>` : ''}
      <${AgentLogo} name=${s.agentName} size=${34} dimmed=${isQuiet(s)}/>
      <div class="col gap4" style="flex:1;min-width:0">
        <div class="row gap8"><span class="semibold">${s.project}</span><span class="f12 secondary">${s.agentName}</span><${StatusPill} s=${s}/></div>
        <span class="f12 secondary ellipsis">${s.status === 'waiting' ? (s.waitingMessage || L('等待你的操作')) : s.status === 'working' ? `${s.task || L('还没有任务')} · ${s.activity || L('工作中')}` : (s.task || statusText(s))}</span>
      </div>
      <span class="f11 tertiary">${shortAgo(s.lastEventAt, now)}</span>
    </button>`)}
  </div>`
}

// MARK: - 会话详情

function SessionDetail({ st, id, go }) {
  const now = useTick(1000)
  const s = st.sessions.find((x) => x.id === id)
  if (!s) return html`<div class="page"><span class="secondary">${L('这个会话已经结束了')}</span><div><${Pill} onClick=${() => go('sessions')}>${L('全部会话')}<//></div></div>`
  return html`<div class="page" style="gap:16px">
    <div class="row gap12">
      <${AgentLogo} name=${s.agentName} size=${44} dimmed=${isQuiet(s)}/>
      <div class="col gap4" style="flex:1;min-width:0">
        <div class="row gap8"><span class="page-title">${s.project}</span><${StatusPill} s=${s}/></div>
        <span class="f12 secondary ellipsis" style="user-select:text">${s.agentName} · ${s.cwd}</span>
      </div>
      <${Pill} onClick=${() => activate(s)}>${L('去终端')}<//>
    </div>
    ${s.status === 'waiting' ? html`<div class="needs col" style="align-items:stretch;gap:10px">
      <span class="semibold champagne">${L('需要你决定')}</span>
      ${s.waitingCommand ? html`<${CommandBlock} text=${s.waitingCommand}/>` : html`<span>${s.waitingMessage || L('等待你的操作')}</span>`}
      <div class="row gap8"><${DecisionButtons} s=${s}/>${s.canDecide ? '' : html`<span class="f12 secondary">${L('请回到终端批准或拒绝。')}</span>`}</div>
    </div>` : ''}
    <div class="row gap10" style="align-items:stretch">
      <div class="statbox"><div class="f11 tertiary">${L('当前任务')}</div><div class="v ellipsis" style="font-size:14px">${s.task || L('还没有任务')}</div></div>
      <div class="statbox" style="flex:.5"><div class="f11 tertiary">${L('改了文件')}</div><div class="v">${L('{0} 个', s.editedFiles.length)}</div></div>
      <div class="statbox" style="flex:.5"><div class="f11 tertiary">${L('调用工具')}</div><div class="v">${L('{0} 次', s.toolCount)}</div></div>
    </div>
    ${s.status === 'working' ? html`<div class="rowbox has-fill row" style="padding:12px 16px;gap:10px">
      <${RowFill} fraction=${stepProgress(s)}/><span class="f12" style="flex:1">${s.activity || L('思考中')}</span><span class="f12 mint tabular">${progressLabel(s)}</span>
    </div>` : ''}
    ${s.editedFiles.length ? html`<div class="col gap8">
      <div class="h-label">${L('本轮改过的文件')}</div>
      <div class="rowbox" style="padding:8px 16px">${s.editedFiles.map((p) => html`<div class="f12 ellipsis" style="padding:5px 0;user-select:text;font-family:var(--mono)">${p}</div>`)}</div>
    </div>` : ''}
    <div class="col gap8">
      <div class="h-label">${L('活动记录')}</div>
      <div class="rowbox" style="padding:4px 16px">
        ${s.history.length === 0 ? html`<div class="f12 dim" style="padding:10px 0">${L('还没有活动')}</div>` : ''}
        ${[...s.history].reverse().slice(0, 80).map((h) => html`<div key=${h.id} class="timeline-item row">
          <span class="f12 dim tabular">${hhmm(h.time)}</span>
          <span class=${'dot6 ' + (h.kind === 'waiting' ? 'waiting' : h.kind === 'tool' ? 'working' : '')}></span>
          <span class=${'f12 ellipsis ' + (h.kind === 'waiting' ? 'champagne' : h.kind === 'prompt' ? 'semibold' : '')}>${h.text}</span>
        </div>`)}
      </div>
    </div>
  </div>`
}

// MARK: - 接入 Agent

function Notice({ msg }) {
  if (!msg) return ''
  return html`<div class=${'notice ' + (msg.error ? 'err' : 'ok')}>${msg.error || msg.message}</div>`
}

function ConnectPage({ st }) {
  const [rows, setRows] = useState(null)
  const [custom, setCustom] = useState([])
  const [msg, setMsg] = useState(null)
  const [busy, setBusy] = useState(null)
  const [copied, setCopied] = useState(null)
  const [adding, setAdding] = useState(false)
  const reload = () => { ad.call('agentRows').then(setRows); ad.call('customRows').then(setCustom) }
  useEffect(reload, [st.connected.join(','), st.customNames.join(',')])
  const run = async (key, call, ...args) => {
    setBusy(key)
    if (key.endsWith(':connect')) setMsg({ message: L('正在接入 {0}…', key.split(':')[0]) })
    const r = await ad.call(call, ...args)
    setBusy(null)
    if (!r.cancelled) setMsg(r)
    reload()
  }
  const copy = async (text, key) => { await ad.call('copy', text); setCopied(key); setTimeout(() => setCopied(null), 1600) }
  if (!rows) return html`<div class="page"></div>`
  return html`<div class="page" style="gap:14px">
    <div class="col gap4">
      <span class="page-title">${L('接入 Agent')}</span>
      <span class="f12 secondary">${L('每个 agent 单独授权，可以随时断开。所有会话数据只在本机处理。')}</span>
    </div>
    <${Notice} msg=${msg}/>
    <div class="rowbox">
      ${rows.map((r) => html`<div key=${r.id} class="agent-row row">
        <${AgentLogo} name=${r.name} size=${30} dimmed=${!r.installed && !r.connected}/>
        <div class="col" style="flex:1;min-width:0;gap:2px">
          <span class="semibold">${r.name}</span>
          <span class=${'f11 ' + (r.connected ? 'mint' : 'secondary')}>${r.connected ? L('已接入 · {0} 个事件', r.events) : r.installed ? L('已检测到，尚未接入') : L('本机没有检测到 {0}', r.name)}</span>
        </div>
        ${busy === r.id + ':connect' ? html`<span class="spinner"></span>` : ''}
        ${r.connected ? html`<${Pill} onClick=${() => run(r.id + ':disconnect', 'disconnectAgent', r.id)}>${L('断开')}<//>`
          : r.installed ? html`<${Pill} primary disabled=${!!busy} onClick=${() => run(r.name + ':connect', 'connectAgent', r.id)}>${L('接入')}<//>`
          : html`<${Pill} disabled>${L('未安装')}<//>`}
      </div>`)}
    </div>

    <div class="col gap4" style="margin-top:10px">
      <span class="h-label">${L('通用接入 · 进度汇报')}</span>
      <span class="f12 secondary">${L('给 agent 装一个 AgentDock 工具，它做事时会顺手汇报「在做什么、第几步 / 共几步」。没有 hook 的 agent 也能用；和上面的 hook 一起用，进度会更准。')}</span>
    </div>
    <div class="rowbox">
      ${rows.map((r) => html`<div key=${r.id} class="agent-row row">
        <${AgentLogo} name=${r.name} size=${24} dimmed=${!r.installed && !r.mcp}/>
        <div class="col" style="flex:1;min-width:0;gap:2px">
          <span class="f12 semibold">${r.name}</span>
          <span class=${'f11 ' + (r.mcp ? 'mint' : 'secondary')}>${r.mcp ? L('已装进度汇报工具') : r.installed ? L('可以装进度汇报工具') : L('本机没有检测到 {0}', r.name)}</span>
        </div>
        ${r.mcp ? html`<${Pill} onClick=${() => run(r.id + ':mcp', 'disconnectMCP', r.id)}>${L('移除')}<//>`
          : html`<${Pill} disabled=${!r.installed || !!busy} onClick=${() => run(r.id + ':mcp', 'connectMCP', r.id)}>${r.installed ? L('安装') : L('未安装')}<//>`}
      </div>`)}
    </div>

    <div class="row gap8" style="margin-top:10px">
      <div class="col gap4" style="flex:1">
        <span class="h-label">${L('其他 agent')}</span>
        <span class="f12 secondary">${L('Cursor、VS Code 等支持 MCP 的 agent：把配置粘贴进它的 MCP 设置')}</span>
      </div>
      <${Pill} onClick=${async () => copy(await ad.call('genericSnippet'), 'generic')}>${copied === 'generic' ? L('已复制') : L('复制配置')}<//>
    </div>

    <div class="row gap8" style="margin-top:10px">
      <div class="col gap4" style="flex:1">
        <span class="h-label">${L('自定义 agent')}</span>
        <span class="f12 secondary">${L('你自己的 agent 或 harness：支持 Claude Code 格式的 hook，或者支持 MCP，就能接进来。也可以用一行命令接入，适合写进它的安装脚本。')}</span>
      </div>
      <${Pill} primary onClick=${() => setAdding(true)}>${L('添加')}<//>
    </div>
    ${custom.length ? html`<div class="rowbox">${custom.map((c) => html`<div key=${c.id} class="agent-row row">
      <${AgentLogo} name=${c.name} size=${28}/>
      <div class="col" style="flex:1;min-width:0;gap:2px">
        <span class="semibold">${c.name}</span>
        <span class=${'f11 ' + ((c.hooks ? c.hooksOK : true) && (c.mcp ? c.mcpOK : true) ? 'mint' : 'champagne')}>
          ${(c.hooks ? c.hooksOK : true) && (c.mcp ? c.mcpOK : true) ? L('已接入 · {0}', c.detail) : L('配置文件里的条目不见了，可以断开后重新添加')}</span>
      </div>
      <${Pill} onClick=${() => { copy(c.oneLiner, c.id); setMsg({ message: L('已复制 {0} 的一行接入命令。', c.name) }) }}>${copied === c.id ? L('已复制') : L('复制命令')}<//>
      <${Pill} onClick=${() => run(c.id + ':custom', 'customDisconnect', c.id)}>${L('断开')}<//>
    </div>`)}</div>` : ''}
    ${adding ? html`<${AddCustomSheet} onClose=${() => setAdding(false)} onDone=${(r) => { setAdding(false); setMsg(r); reload() }}/>` : ''}
  </div>`
}

function AddCustomSheet({ onClose, onDone }) {
  const [f, setF] = useState({ name: '', hooks: '', mcp: '', rules: '' })
  const [preview, setPreview] = useState(null)
  const [err, setErr] = useState(null)
  const field = (k, label, hint) => html`<label class="col gap4">
    <span class="f12 semibold">${label}</span>
    <input class="input" value=${f[k]} placeholder=${hint} onInput=${(e) => { setF({ ...f, [k]: e.target.value }); setPreview(null); setErr(null) }}/>
  </label>`
  const next = async () => {
    const r = await ad.call('customPreview', f)
    if (r.error) setErr(r.error); else setPreview(r)
  }
  const connect = async () => onDone(await ad.call('customConnect', f))
  return html`<div class="sheet-backdrop" onClick=${onClose}>
    <div class="sheet" onClick=${(e) => e.stopPropagation()}>
      <span class="semibold" style="font-size:16px">${preview ? L('接入「{0}」将会：', preview.agent.name) : L('添加自定义 agent')}</span>
      ${preview ? html`
        <div class="notice ok" style="background:rgba(255,255,255,.04);border-color:rgba(255,255,255,.08)">${preview.summary}</div>
        <span class="f12 secondary">${L('同样效果的一行命令：')}</span>
        <div class="code">${preview.oneLiner}</div>
      ` : html`
        ${field('name', L('名字'), L('比如 My Agent'))}
        ${field('hooks', L('hook 配置文件'), L('可选，Claude Code 格式的 JSON，比如 ~/.myagent/settings.json'))}
        ${field('mcp', L('MCP 配置文件'), L('可选，.json（mcpServers）或 .toml，比如 ~/.myagent/mcp.json'))}
        ${field('rules', L('规则文件'), L('可选，Markdown，比如 ~/.myagent/AGENTS.md'))}
        <span class="f11 secondary">${L('hook 和 MCP 至少填一个。文件不存在会新建。')}</span>
        ${err ? html`<div class="notice err">${err}</div>` : ''}
      `}
      <div class="row gap8"><div class="spacer"></div>
        <${Pill} onClick=${onClose}>${L('取消')}<//>
        ${preview ? html`<${Pill} primary onClick=${connect}>${L('允许并接入')}<//>` : html`<${Pill} primary disabled=${!f.name.trim()} onClick=${next}>${L('下一步')}<//>`}
      </div>
    </div>
  </div>`
}

// MARK: - 设置

export const alertDetail = (style) => L({ popup: '从任务栏角落弹出卡片，可以直接批准 / 拒绝', system: '用 Windows 通知；批准要回终端或打开托盘面板', none: '只在托盘图标和浮窗里提示，不弹出任何东西' }[style])
export const ALERT_STYLES = [['popup', 'AgentDock 弹窗'], ['system', '系统通知'], ['none', '不弹出']]
export const SOUNDS = [['crisp', '清脆'], ['system', '系统'], ['off', '关闭']]

function SettingRow({ title, detail, children }) {
  return html`<div class="row gap14"><div class="col" style="flex:1;gap:2px"><span>${title}</span>${detail ? html`<span class="f11 secondary">${detail}</span>` : ''}</div>${children}</div>`
}
function SettingToggle({ title, on, onChange }) {
  return html`<div class="row"><span style="flex:1">${title}</span><${Toggle} on=${on} onChange=${onChange}/></div>`
}

function SettingsPage({ st }) {
  const p = st.prefs
  const set = (k, v) => ad.call('setPref', k, v)
  const [cleared, setCleared] = useState(false)
  const [loginErr, setLoginErr] = useState(null)
  const section = (t) => html`<div class="settings-section">${t}</div>`
  return html`<div class="page" style="gap:8px">
    <div class="col gap4" style="margin-bottom:4px">
      <span class="page-title">${L('设置')}</span>
      <span class="f12 secondary">${L('所有数据只在这台电脑上处理，不联网')}</span>
    </div>
    ${section(L('通用'))}
    <div class="group">
      <${SettingRow} title=${L('语言')} detail=${L('界面文字使用的语言')}>
        <${Select} value=${p.appLanguage} options=${LANGS.map(([v, l]) => [v, langLabel(v, l)])} onChange=${(v) => set('appLanguage', v)}/>
      <//>
      <div class="divider"></div>
      <${SettingToggle} title=${L('开机自动启动')} on=${p.launchAtLogin} onChange=${async (v) => { const r = await set('launchAtLogin', v); setLoginErr(r && r.error ? L('设置失败：{0}', r.error) : null) }}/>
      ${loginErr ? html`<span class="f11 secondary">${loginErr}</span>` : ''}
      <${SettingToggle} title=${L('启动时打开主窗口')} on=${p.openMainWindowOnLaunch} onChange=${(v) => set('openMainWindowOnLaunch', v)}/>
    </div>
    ${section(L('置顶浮窗'))}
    <div class="group">
      <${SettingRow} title=${L('置顶浮窗')} detail=${L('可拖动、始终在最前；也可以在托盘面板里点图钉打开')}>
        <${Pill} onClick=${() => ad.call('toggleFloating')}>${L('显示 / 隐藏')}<//>
      <//>
      <${SettingToggle} title=${L('启动时显示置顶浮窗')} on=${p.showFloatingOnLaunch} onChange=${(v) => set('showFloatingOnLaunch', v)}/>
      <div class="divider"></div>
      <${SettingRow} title=${L('浮窗里查看会话')} detail=${L('鼠标放在 agent 上时，它的会话怎么显示')}>
        <${Segmented} width=${180} value=${p.floatingExpandStyle} options=${[['side', L('侧边弹出')], ['inline', L('原地展开')]]} onChange=${(v) => set('floatingExpandStyle', v)}/>
      <//>
    </div>
    ${section(L('提醒与声音'))}
    <div class="group">
      <${SettingRow} title=${L('提醒方式')} detail=${alertDetail(p.alertStyle)}>
        <${Select} value=${p.alertStyle} options=${ALERT_STYLES.map(([v, l]) => [v, L(l)])} onChange=${(v) => set('alertStyle', v)}/>
      <//>
      ${p.alertStyle === 'system' ? html`<span class="f11 secondary">${L('系统通知要在 Windows 设置 → 系统 → 通知里允许 AgentDock')}</span>` : ''}
      <${SettingToggle} title=${L('agent 完成时也提醒')} on=${p.alertOnDone} onChange=${(v) => set('alertOnDone', v)}/>
      <div class="divider"></div>
      <${SettingRow} title=${L('批准等待时长')} detail=${L('在 AgentDock 里等你批准多久，超时就交回终端，由 agent 在终端里问你')}>
        <${Segmented} width=${180} value=${Number(p.decisionWait)} options=${[10, 20, 30].map((n) => [n, L('{0} 秒', n)])} onChange=${(v) => set('decisionWait', v)}/>
      <//>
      <div class="divider"></div>
      <${SettingRow} title=${L('提示音')} detail=${L('agent 需要你、或者干完活时响一下')}>
        <${Segmented} width=${180} value=${p.alertSound} options=${SOUNDS.map(([v, l]) => [v, L(l)])} onChange=${(v) => set('alertSound', v)}/>
      <//>
      ${p.alertSound !== 'off' ? html`<div class="row gap8"><span class="secondary" style="flex:1">${L('试听')}</span>
        <${Pill} onClick=${() => ad.call('playSound', 'approval')}>${L('请你批准')}<//>
        <${Pill} onClick=${() => ad.call('playSound', 'waiting')}>${L('需要你')}<//>
        <${Pill} onClick=${() => ad.call('playSound', 'done')}>${L('完成')}<//>
      </div>` : ''}
    </div>
    ${section(L('隐私与数据'))}
    <div class="group">
      <span class="f12 secondary">${L('AgentDock 只监听本机 127.0.0.1:47321，会话数据只保存在内存里，退出即清空，不上传到任何地方。')}</span>
      <${SettingRow} title=${L('清空记录')} detail=${L('移除已完成和空闲的会话，以及最近动态')}>
        <${Pill} disabled=${cleared} onClick=${() => { ad.call('clearHistory'); setCleared(true) }}>${cleared ? L('已清空') : L('清空')}<//>
      <//>
      <${SettingRow} title=${L('AgentDock 的文件')} detail=${L('hook 转发脚本、MCP 启动脚本、自定义 agent 登记，都在 ~/.agentdock')}>
        <${Pill} onClick=${() => ad.call('openFolder')}>${L('在资源管理器中显示')}<//>
      <//>
    </div>
    ${section(L('关于'))}
    <div class="group">
      <div class="row gap12">
        <${DockMark} width=${36}/>
        <div class="col" style="flex:1;gap:2px"><span class="semibold f14">AgentDock</span><span class="f11 secondary">${L('版本 {0} · MIT 开源许可', st.version)}</span></div>
        <${Pill} onClick=${() => ad.call('openExternal', 'https://github.com/A1ice17/AgentDock')}>GitHub<//>
        <${Pill} onClick=${() => ad.call('showOnboarding')}>${L('欢迎引导')}<//>
      </div>
    </div>
  </div>`
}

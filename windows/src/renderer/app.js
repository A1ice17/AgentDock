// 入口：按 ?view= 渲染托盘面板 / 浮窗 / 弹窗 / 主窗口 / 引导 / 后台（声音、托盘图标）
import {
  html, render, useState, useEffect, useLayoutEffect, useRef, ad, view, boot, useAppState, useTick, L, shortAgo, stepProgress, progressLabel,
  buildGroups, connectedNames, isQuiet, AgentLogo, DockMark, RowFill, StatusDot, Button, DecisionButtons, CommandBlock, Icon, IconButton, useFitWindow, PlatformRow,
} from './core.js'
import { MainWindow } from './main-window.js'
import { Onboarding } from './onboarding.js'
import { startBackground } from './bg.js'

const activate = (s) => ad.call('activateTerminal', s.terminal)

// MARK: - 托盘面板

function Panel() {
  const st = useAppState()
  const now = useTick(1000)
  const ref = useRef()
  // 每次从托盘打开都重放入场动画
  useEffect(() => ad.on('shown', () => {
    const el = ref.current
    if (!el) return
    const els = [el, ...el.querySelectorAll('.list > *')]
    els.forEach((x) => { x.style.animation = 'none' })
    void el.offsetHeight
    els.forEach((x) => { x.style.animation = '' })
  }), [])
  useFitWindow(ref, null, [])
  const waiting = st.sessions.filter((s) => s.status === 'waiting')
  const working = st.sessions.filter((s) => s.status === 'working')
  const finished = st.sessions.filter(isQuiet)
  const names = connectedNames(st)
  return html`<div class="panel" ref=${ref}>
    <div class="row" style="align-items:flex-start;padding:0 4px">
      <div class="col gap4">
        <div class="row gap8"><${DockMark} width=${26} base="#292929"/><span class="bold" style="font-size:15px">${L('Agent 监控')}</span></div>
        <div class="f12 secondary">${L('{0} 个会话 · {1} 个工作中', st.sessions.length, working.length)}${waiting.length ? html`<span class="champagne">${L(' · {0} 个需要你', waiting.length)}</span>` : ''}</div>
      </div>
      <div class="spacer"></div>
      <${IconButton} name="pin" title=${L('置顶为浮窗')} onClick=${() => ad.call('toggleFloating')}/>
      <${IconButton} name="gear" title=${L('设置')} onClick=${() => ad.call('showMenu')}/>
    </div>
    <div style="height:12px"></div>
    ${st.sessions.length === 0
      ? html`<div class="card col gap6">
          <div class="semibold">${L('还没有会话')}</div>
          <div class="f12 secondary">${names.length ? L('新开一个 {0} 会话，它会出现在这里。', names.join(' / ')) : L('还没接入任何 agent。点下面的「接入更多 Agent」。')}</div>
        </div>`
      : html`<div class="list scroll-hidden">
          ${waiting.map((s) => html`<${WaitingCard} key=${s.id} s=${s} now=${now}/>`)}
          ${working.length ? html`<div class="section-label">${L('工作中')}</div>` : ''}
          ${working.map((s) => html`<${WorkingCard} key=${s.id} s=${s} now=${now}/>`)}
          ${finished.map((s) => html`<${FinishedRow} key=${s.id} s=${s} now=${now}/>`)}
        </div>`}
    <div class="footer row">
      <span class="f11 tertiary">${L('本地运行 · 不联网')}</span>
      <div class="spacer"></div>
      <button class="link" onClick=${() => ad.call('openMain', 'connect')}>${L('+ 接入更多 Agent')}</button>
    </div>
  </div>`
}

function BadgedLogo({ s, hop }) {
  return html`<span class=${'badged' + (hop ? ' hop' : '')}><${AgentLogo} name=${s.agentName} size=${36}/><${StatusDot} status=${s.status}/></span>`
}
function CardHeader({ s, trailing, color = 'secondary' }) {
  return html`<div class="row gap8">
    <span class="semibold" style="flex:none">${s.agentName}</span>
    <span class="f12 secondary ellipsis">${s.project}</span>
    <div class="spacer"></div>
    <span class=${'f11 semibold ' + color} style="flex:none">${trailing}</span>
  </div>`
}
function WaitingCard({ s, now }) {
  return html`<div class="card waiting row gap12" style="align-items:flex-start">
    <${BadgedLogo} s=${s} hop=${true}/>
    <div class="col gap8" style="flex:1;min-width:0">
      <${CardHeader} s=${s} trailing=${L('等待确认 · {0}', shortAgo(s.statusSince, now))} color="champagne"/>
      ${s.waitingCommand
        ? html`<div>${L('需要你批准：')}</div><${CommandBlock} text=${s.waitingCommand}/>`
        : html`<div>${s.waitingMessage || L('等待你的操作')}</div>`}
      <div class="row">
        <${DecisionButtons} s=${s}/>
        <div class="spacer"></div>
        <button class="link" onClick=${() => ad.call('openMain', 'session:' + s.id)}>${L('查看详情 →')}</button>
      </div>
    </div>
  </div>`
}
function WorkingCard({ s, now }) {
  const stats = [' · ' + progressLabel(s)].concat(s.editedFiles.length ? [L('改了 {0} 个文件', s.editedFiles.length)] : []).join(' · ')
  return html`<div class="card clickable has-fill row gap12" style="align-items:flex-start" title=${L('回到 {0} 所在的终端', s.agentName)} onClick=${() => activate(s)}>
    <${RowFill} fraction=${stepProgress(s)}/>
    <${BadgedLogo} s=${s}/>
    <div class="col gap4" style="flex:1;min-width:0">
      <${CardHeader} s=${s} trailing=${shortAgo(s.turnStartedAt || s.statusSince, now)}/>
      ${s.task ? html`<div class="clamp2" style="opacity:.9">${s.task}</div>` : ''}
      <div class="row f11"><span class="ellipsis" style="opacity:.8">${s.activity || L('工作中')}</span><span class="secondary" style="flex:none">${stats}</span></div>
    </div>
  </div>`
}
function FinishedRow({ s, now }) {
  const text = s.status === 'idle' ? L('{0} · 空闲，等你给任务', s.project) : L('已完成 · {0} {1}', s.project, s.task || '')
  return html`<div class="finished-row row gap10" onClick=${() => activate(s)} title=${L('回到 {0} 所在的终端', s.agentName)}>
    <${AgentLogo} name=${s.agentName} size=${22} dimmed=${true}/>
    <span class="f12 secondary ellipsis" style="flex:1">${text}</span>
    <span class="f11 tertiary" style="flex:none">${shortAgo(s.lastEventAt, now)}${L('前')}</span>
    <span class="x"><${IconButton} name="close" size=${22} icon=${10} title=${L('从列表移除')} onClick=${() => ad.call('dismiss', s.id)}/></span>
  </div>`
}

// MARK: - 置顶浮窗

// 浮窗窗口固定大小且透明：把卡片区域报给主进程，鼠标在卡片上才接收点击，其他地方穿透到下面的程序
function useHitRects() {
  useEffect(() => {
    let raf = 0
    const send = () => {
      raf = 0
      const rects = [...document.querySelectorAll('.hit')]
        .filter((el) => !el.classList.contains('flyout') || el.classList.contains('show'))
        .map((el) => { const r = el.getBoundingClientRect(); return { x: r.left, y: r.top, w: r.width, h: r.height } })
      ad.call('floatRects', rects)
    }
    const queue = () => { if (!raf) raf = requestAnimationFrame(send) }
    const ro = new ResizeObserver(queue)
    document.querySelectorAll('.hit').forEach((el) => ro.observe(el))
    const mo = new MutationObserver(queue)
    mo.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ['class', 'style'] })
    document.addEventListener('transitionend', queue, true)
    queue()
    return () => { ro.disconnect(); mo.disconnect(); document.removeEventListener('transitionend', queue, true) }
  }, [])
}

// 拖动浮窗：自己处理指针，不用系统拖动区域（拖动区域在 Windows 上会吞掉悬停事件）
function Grip({ cls = '' }) {
  const drag = useRef(false), raf = useRef(0)
  return html`<div class=${'grip ' + cls} title=${L('拖动')}
    onPointerDown=${(e) => { if (e.button !== 0) return; e.currentTarget.setPointerCapture(e.pointerId); drag.current = true; ad.call('dragFloating', 'start') }}
    onPointerMove=${() => { if (!drag.current || raf.current) return; raf.current = requestAnimationFrame(() => { raf.current = 0; ad.call('dragFloating', 'move') }) }}
    onPointerUp=${() => { if (!drag.current) return; drag.current = false; ad.call('dragFloating', 'end') }}
    onPointerCancel=${() => { drag.current = false; ad.call('dragFloating', 'end') }}><span></span></div>`
}

function Floating() {
  const st = useAppState()
  useTick(1000)
  useHitRects()
  const strip = !!st.prefs.floatingStrip
  const inline = st.prefs.floatingExpandStyle === 'inline'
  const [hovering, setHovering] = useState(false)
  const [hovered, setHovered] = useState(null)
  const [rowTop, setRowTop] = useState(0)
  const [height, setHeight] = useState(null)
  const leaveTimer = useRef(null), inner = useRef(), lastFly = useRef(null)
  const groups = buildGroups(st.sessions, connectedNames(st))
  const expanded = !strip || hovering
  const flyGroup = !inline && expanded && hovered ? groups.find((g) => g.name === hovered && g.sessions.length) : null
  if (flyGroup) lastFly.current = flyGroup.name
  // 退场动画期间继续显示最后那组的内容
  const shownFly = flyGroup || (lastFly.current && groups.find((g) => g.name === lastFly.current && g.sessions.length))

  useLayoutEffect(() => {
    const el = inner.current
    if (!el) return
    const send = () => setHeight(Math.ceil(el.getBoundingClientRect().height))
    const ro = new ResizeObserver(send)
    ro.observe(el); send()
    return () => ro.disconnect()
  }, [expanded])

  const enterGroup = (name, el) => {
    clearTimeout(leaveTimer.current)
    setHovered(name)
    if (el) setRowTop(Math.max(0, el.offsetTop - 6))
  }
  const leave = () => { clearTimeout(leaveTimer.current); leaveTimer.current = setTimeout(() => { setHovered(null); setHovering(false) }, 320) }
  const enter = () => { clearTimeout(leaveTimer.current); setHovering(true) }
  // 鼠标离开卡片后窗口变成穿透，可能收不到 mouseleave，由主进程补发
  const leaveRef = useRef(leave); leaveRef.current = leave
  useEffect(() => ad.on('pointer-out', () => leaveRef.current()), [])

  const list = html`<div class="mini-body" key="list">
    <div class="row gap4" style="padding:2px 4px 3px">
      <div class="spacer row" style="justify-content:center;padding-left:52px"><${Grip}/></div>
      <${IconButton} name=${strip ? 'list' : 'strip'} size=${24} icon=${12} title=${strip ? L('固定成列表') : L('缩成贴边竖条')}
        onClick=${() => { ad.call('setPref', 'floatingStrip', !strip); setHovering(false); setHovered(null) }}/>
      <${IconButton} name="pin" size=${24} icon=${12} title=${L('取消置顶（在菜单栏面板里点图钉可再打开）')} onClick=${() => ad.call('hideFloating')}/>
    </div>
    ${groups.length === 0 ? html`<div class="f12 secondary" style="padding:8px">${L('还没接入任何 agent')}</div>` : ''}
    ${groups.map((g, i) => {
      const open = inline && hovered === g.name && g.sessions.length > 0
      return html`<div key=${g.name} class="col prow-wrap" style=${`--i:${i}`} onMouseEnter=${(e) => enterGroup(g.name, e.currentTarget)}>
        <${PlatformRow} g=${g} highlighted=${hovered === g.name && g.sessions.length > 0} open=${open}
          onClick=${() => { if (g.sessions.length === 1) activate(g.sessions[0]) }}/>
        ${inline && g.sessions.length ? html`<div class=${'inline-wrap' + (open ? ' open' : '')}><div class="inline-children">
          ${g.sessions.map((s) => html`<${MiniRow} key=${s.id} s=${s}/>`)}
        </div></div>` : ''}
      </div>`
    })}
  </div>`
  const stripBody = html`<div class="strip-body" key="strip">
    <${Grip} cls="small"/>
    ${groups.slice(0, 6).map((g, i) => html`<div class="ring-wrap" style=${`--i:${i}`} key=${g.name}><${GroupRing} g=${g}/></div>`)}
  </div>`

  return html`<div class="floating-root">
    <div class="dock" onMouseEnter=${enter} onMouseLeave=${leave}>
      <div class=${'flyout glass hit' + (flyGroup ? ' show' : '')} style=${`top:${rowTop}px`}>
        ${shownFly ? html`
          <div class="row gap6" style="padding:2px 6px 4px">
            <${AgentLogo} name=${shownFly.name} size=${16}/>
            <span class="f12 semibold">${shownFly.name}</span>
            <div class="spacer"></div>
            <span class="f11 secondary">${L('{0} 个会话', shownFly.sessions.length)}</span>
          </div>
          ${shownFly.sessions.map((s) => html`<${MiniRow} key=${s.id} s=${s}/>`)}` : ''}
      </div>
      <div class=${'mini glass hit ' + (expanded ? 'expanded' : 'collapsed')} style=${height ? `height:${height}px` : ''}>
        <div class="mini-inner" ref=${inner}>${expanded ? list : stripBody}</div>
      </div>
    </div>
  </div>`
}

function MiniRow({ s }) {
  let sub
  if (s.status === 'waiting') sub = L('等你确认 ') + (s.waitingCommand || s.waitingMessage || '')
  else if (s.status === 'working') sub = s.activity || s.task || L('工作中')
  else if (s.status === 'done') sub = L('完成 · ') + (s.task || L('本轮任务'))
  else sub = L('空闲')
  return html`<div class=${`minirow row ${s.status} ${isQuiet(s) ? 'quiet' : ''} ${s.status === 'working' ? 'has-fill' : ''}`} onClick=${() => activate(s)} title=${`${s.agentName} · ${s.project}`}>
    ${s.status === 'working' ? html`<${RowFill} fraction=${stepProgress(s)}/>` : ''}
    <span class=${'dot6 ' + s.status} style="margin:0 2px"></span>
    <div class="col" style="flex:1;min-width:0;gap:1px">
      <span class="name ellipsis">${s.project}</span>
      <span class="sub ellipsis">${sub}</span>
    </div>
    ${s.status === 'waiting'
      ? (s.canDecide ? html`<${Button} small onClick=${() => ad.call('decide', s.id, 'allow')}>${L('批准')}<//>` : html`<${Button} small onClick=${() => ad.call('decide', s.id, 'terminal')}>${L('处理')}<//>`)
      : s.status === 'working' ? html`<span class="f11" style="color:#c4c4c4;flex:none">${progressLabel(s)}</span>` : ''}
  </div>`
}

function Ring({ status, progress, children, size = 40 }) {
  const r = size / 2 - 1, c = 2 * Math.PI * r
  return html`<div class="ring" style=${`width:${size}px;height:${size}px`}>
    <svg class="r" width=${size} height=${size} viewBox=${`0 0 ${size} ${size}`}>
      <circle cx=${size / 2} cy=${size / 2} r=${r} fill="none" stroke=${status === 'waiting' ? 'var(--champagne)' : 'rgba(255,255,255,.08)'} stroke-width="2"/>
      ${status === 'working' ? html`<circle cx=${size / 2} cy=${size / 2} r=${r} fill="none" stroke="var(--mint)" stroke-width="2" stroke-linecap="round"
        stroke-dasharray=${`${c * progress} ${c}`} transform=${`rotate(-90 ${size / 2} ${size / 2})`} style="transition:stroke-dasharray .6s ease-out"/>` : ''}
    </svg>
    ${children}
  </div>`
}
function GroupRing({ g }) {
  const status = g.waitingCount ? 'waiting' : g.working.length ? 'working' : 'idle'
  return html`<span class=${g.waitingCount ? 'hop' : ''} title=${g.name}><${Ring} status=${status} progress=${g.progress}><${AgentLogo} name=${g.name} size=${26} dimmed=${g.rank >= 2}/><//></span>`
}

// MARK: - 弹窗（需要你的卡片 + 完成横幅）

function Popup() {
  const st = useAppState()
  const now = useTick(250)
  const ref = useRef()
  useEffect(() => {
    const el = ref.current
    const ro = new ResizeObserver(() => ad.call('popupSize', el.getBoundingClientRect().height))
    ro.observe(el)
    return () => ro.disconnect()
  }, [])
  const byId = new Map(st.sessions.map((s) => [s.id, s]))
  const queue = st.alerts.map((a) => ({ a, s: byId.get(a.id) })).filter((x) => x.s && x.s.status === 'waiting')
  const liveFront = queue[0]
  const liveBanner = st.doneBanner && byId.get(st.doneBanner.id)
  // 消失时先放退场动画：继续显示最后一条 0.24 秒
  const last = useRef({}), [, bump] = useState(0)
  if (liveFront) last.current.front = liveFront
  if (liveBanner) last.current.banner = liveBanner
  const front = liveFront || last.current.front
  const banner = liveBanner || last.current.banner
  const frontLeaving = !liveFront && !!front, bannerLeaving = !liveBanner && !!banner
  useEffect(() => {
    if (!frontLeaving && !bannerLeaving) return
    const t = setTimeout(() => { if (frontLeaving) last.current.front = null; if (bannerLeaving) last.current.banner = null; bump((n) => n + 1) }, 240)
    return () => clearTimeout(t)
  }, [frontLeaving, bannerLeaving])
  const wait = Math.min(30, Math.max(10, Number(st.prefs.decisionWait) || 30)) * 1000
  return html`<div class="popup-root" ref=${ref}>
    ${front ? html`<div class=${'col popup-item' + (frontLeaving ? ' leaving' : '')} style="align-items:center" key=${front.s.id}>
      <div class="popup-card">
        <div class="row gap10">
          <${AgentLogo} name=${front.s.agentName} size=${32}/>
          <div class="col" style="flex:1;min-width:0;gap:1px">
            <span class="semibold ellipsis">${L('{0} 需要你确认', front.s.agentName)}</span>
            <span class="f12 secondary ellipsis">${front.s.project} · ${shortAgo(front.s.statusSince, now)}</span>
          </div>
          <${IconButton} name="close" icon=${10} title=${L('收起（菜单栏图标会继续提醒）')} onClick=${() => ad.call('dismissAlert', front.s.id)}/>
        </div>
        <div style="height:10px"></div>
        ${front.s.waitingCommand ? html`<${CommandBlock} text=${front.s.waitingCommand}/>`
          : front.s.waitingMessage ? html`<div class="f12 clamp3" style="color:#c4c4c4">${front.s.waitingMessage}</div>` : ''}
        <div class="row gap6" style="margin-top:10px">
          <${DecisionButtons} s=${front.s}/>
          <div class="spacer"></div>
          <button class="link" style="color:#d4d4d4" onClick=${() => { ad.call('dismissAlert', front.s.id); ad.call('showPanel') }}>${L('展开面板')}</button>
        </div>
        <div class="countdown"><div style=${`width:${Math.max(0, 1 - (now - front.a.at) / wait) * 100}%`}></div></div>
      </div>
      ${!frontLeaving && queue.length > 1 ? html`<div class="popup-under">${L('还有 {0} 条 · {1} {2}', queue.length - 1, queue[1].s.agentName, L('需要你'))}</div>` : ''}
    </div>` : ''}
    ${banner ? html`<div class=${'done-banner row' + (bannerLeaving ? ' leaving' : '')} onClick=${() => activate(banner)}>
      <${AgentLogo} name=${banner.agentName} size=${28}/>
      <span class="semibold" style="flex:none">${L('{0} 完成了', banner.agentName)}</span>
      <span class="secondary ellipsis">${banner.project} ${banner.task || ''}${banner.editedFiles.length ? L(' · {0} 个文件', banner.editedFiles.length) : ''}</span>
      <span class="mint"><${Icon} name="check" size=${13} stroke=${2.6}/></span>
    </div>` : ''}
  </div>`
}

// MARK: - 启动

const ROOTS = { panel: Panel, floating: Floating, popup: Popup, main: MainWindow, onboarding: Onboarding }

boot().then(() => {
  document.body.classList.add('view-' + view)
  if (view === 'bg') { startBackground(); return }
  const Root = ROOTS[view] || MainWindow
  // 换语言时整个界面重建
  function App() {
    const st = useAppState()
    return html`<${Root} key=${st.lang}/>`
  }
  render(html`<${App}/>`, document.getElementById('root'))
})

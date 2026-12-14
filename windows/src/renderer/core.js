// 界面共用：状态同步、文字翻译、格式化、logo、进度底色等小部件
import { html, render, useState, useEffect, useRef, useMemo, useCallback, useLayoutEffect } from './vendor/preact-htm.js'
export { html, render, useState, useEffect, useRef, useMemo, useCallback, useLayoutEffect }

export const ad = window.ad
export const view = new URLSearchParams(location.search).get('view') || 'main'

// MARK: - 状态（主进程推过来的快照）

let current = null
const listeners = new Set()
let table = null
async function loadTable() {
  if (table) return table
  table = await ad.call('getTable').catch(() => ({}))
  return table
}
export async function boot() {
  await loadTable()
  current = await ad.call('getState')
  ad.on('state', (s) => { current = s; for (const fn of listeners) fn(s) })
  return current
}
export function useAppState() {
  const [s, set] = useState(current)
  useEffect(() => { listeners.add(set); return () => listeners.delete(set) }, [])
  return s
}
/// 每 n 毫秒刷新一次（「刚刚 / 3 分钟」这类相对时间）
export function useTick(ms = 1000) {
  const [t, set] = useState(Date.now())
  useEffect(() => { const i = setInterval(() => set(Date.now()), ms); return () => clearInterval(i) }, [ms])
  return t
}

// MARK: - 文字：源码里写中文原文，按语言取翻译；{0} {1} 是参数

export function L(key, ...args) {
  const lang = current ? current.lang : 'zh'
  let text = key
  if (table && table[key]) { if (lang === 'en') text = table[key][0]; else if (lang === 'ja') text = table[key][1] }
  args.forEach((a, i) => { text = text.split(`{${i}}`).join(String(a)) })
  return text
}
export const lang = () => (current ? current.lang : 'zh')

// MARK: - 格式化

export function shortAgo(t, now = Date.now()) {
  const sec = Math.max(0, Math.floor((now - t) / 1000))
  if (sec < 10) return L('刚刚')
  if (sec < 60) return L('{0} 秒', sec)
  if (sec < 3600) return L('{0} 分钟', Math.floor(sec / 60))
  return L('{0} 小时', Math.floor(sec / 3600))
}
export function shortDuration(ms) {
  const s = Math.max(0, Math.floor(ms / 1000))
  if (s < 60) return L('{0} 秒', s)
  if (s < 3600) return L('{0} 分钟', Math.floor(s / 60))
  return L('{0} 小时 {1} 分', Math.floor(s / 3600), Math.floor((s % 3600) / 60))
}
export const clock = (ms) => { const s = Math.max(0, Math.floor(ms / 1000)); return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}` }
export const hhmm = (t) => { const d = new Date(t); return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}` }

export function stepProgress(s) {
  if (s.reportedTotal > 0) return Math.max(0.04, Math.min(1, (s.reportedDone || 0) / s.reportedTotal))
  if (s.status !== 'working') return s.status === 'done' ? 1 : 0
  return Math.max(0.06, Math.min(0.92, 1 - Math.exp(-s.toolCount / 14)))
}
export function progressLabel(s) {
  return s.reportedTotal > 0 ? `${s.reportedDone || 0} / ${s.reportedTotal}` : L('{0} 步', s.toolCount)
}
const RANK = { waiting: 0, working: 1, done: 2, idle: 3 }
export function prioritized(list) {
  return [...list].sort((a, b) => RANK[a.status] - RANK[b.status] || a.statusSince - b.statusSince)
}
export const isQuiet = (s) => s.status === 'done' || s.status === 'idle'

/// 按平台分组：需要你 → 工作中 → 有会话 → 已接入但没会话
export function buildGroups(sessions, connectedNames = []) {
  const order = [], map = new Map()
  for (const s of sessions) { if (!map.has(s.agentName)) { order.push(s.agentName); map.set(s.agentName, []) } map.get(s.agentName).push(s) }
  const groups = order.map((name) => group(name, map.get(name)))
  for (const name of connectedNames) if (!map.has(name)) groups.push(group(name, []))
  return groups.map((g, i) => ({ g, i })).sort((a, b) => a.g.rank - b.g.rank || a.i - b.i).map((x) => x.g)
}
function group(name, sessions) {
  const waitingCount = sessions.filter((s) => s.status === 'waiting').length
  const working = sessions.filter((s) => s.status === 'working')
  const rank = waitingCount ? 0 : working.length ? 1 : sessions.length ? 2 : 3
  const progress = working.length ? working.map(stepProgress).reduce((a, b) => a + b, 0) / working.length : 0
  return { name, sessions, waitingCount, working, rank, progress }
}
export const connectedNames = (st) => st.connected.map((id) => (st.agents.find((a) => a.id === id) || {}).name).filter(Boolean)

// MARK: - 小部件

export function DockMark({ width = 34, base = '#262626' }) {
  const h = (width * 342) / 592
  return html`<svg class="dockmark" width=${width} height=${h} viewBox="70 186 592 342" aria-hidden="true">
    <rect x="74" y="286" width="583" height="236" rx="67" fill=${base}/>
    ${[[112, '#74d3ad'], [279, '#e3bf7e'], [446, '#74d3ad']].map(([x, c]) => html`<rect x=${x} y="294" width="172" height="180" rx="50" fill=${c} stroke=${base} stroke-width="12"/>`)}
    <rect x="357" y="194" width="32" height="68" rx="16" fill="#e3bf7e"/>
    <rect x="314" y="224" width="30" height="64" rx="15" fill="#e3bf7e" transform="rotate(-45 329 256)"/>
    <rect x="402" y="224" width="30" height="64" rx="15" fill="#e3bf7e" transform="rotate(45 417 256)"/>
  </svg>`
}

/// agent 的 logo：本机装了官方 app 就用它的图标，没有就是字母方块
export function AgentLogo({ name, size = 36, dimmed = false, cls = '' }) {
  const st = current
  const src = st && st.icons && st.icons[name]
  const style = `width:${size}px;height:${size}px;${dimmed ? 'filter:grayscale(1);opacity:.5;' : ''}`
  if (src) return html`<img class=${'logo ' + cls} src=${src} style=${style} draggable="false" alt=""/>`
  return html`<span class=${'logo letter ' + cls} style=${style}><span style=${`font-size:${size * 0.45}px;border-radius:${size * 0.25}px;inset:${size * 0.06}px`}>${[...name][0] || '?'}</span></span>`
}

/// 工作中卡片的底色：随进度从左往右铺满，带一道缓慢掠过的光
export function RowFill({ fraction, tint = 'var(--mint-rgb)' }) {
  return html`<div class="rowfill" style=${`--f:${(fraction * 100).toFixed(1)}%;--t:${tint}`}><div class="fill"></div><div class="shimmer"></div></div>`
}

export function StatusDot({ status }) { return html`<span class=${'sdot ' + status}></span>` }

export function Button({ primary = true, small = false, onClick, children, disabled, title }) {
  return html`<button class=${`solid ${primary ? 'primary' : ''} ${small ? 'small' : ''}`} onClick=${(e) => { e.stopPropagation(); onClick && onClick(e) }} disabled=${disabled} title=${title}>${children}</button>`
}
export function Pill({ primary = false, onClick, children, disabled, title }) {
  return html`<button class=${`pill ${primary ? 'primary' : ''}`} onClick=${(e) => { e.stopPropagation(); onClick && onClick(e) }} disabled=${disabled} title=${title}>${children}</button>`
}

export function DecisionButtons({ s, small = false }) {
  if (s.canDecide) {
    return html`<div class="row gap6">
      <${Button} small=${small} onClick=${() => ad.call('decide', s.id, 'allow')}>${L('批准')}<//>
      <${Button} small=${small} primary=${false} onClick=${() => ad.call('decide', s.id, 'deny')}>${L('拒绝')}<//>
    </div>`
  }
  return html`<${Button} small=${small} onClick=${() => ad.call('decide', s.id, 'terminal')}>${L('去终端处理')}<//>`
}

export function CommandBlock({ text }) {
  const t = /^([A-Za-z]:[\\/]|\/)/.test(text) ? text : '$ ' + text
  return html`<div class="cmd">${t}</div>`
}

/// 简单的线条图标（替代 SF Symbols）
const PATHS = {
  pin: 'M9 3h6l-1 5 3 3v2h-4v6l-1 2-1-2v-6H7v-2l3-3z',
  gear: 'M12 8.5a3.5 3.5 0 1 0 0 7 3.5 3.5 0 0 0 0-7zM19.4 13a7.5 7.5 0 0 0 0-2l2-1.6-2-3.4-2.4 1a7.6 7.6 0 0 0-1.7-1L15 3.5h-4l-.4 2.5a7.6 7.6 0 0 0-1.7 1l-2.4-1-2 3.4 2 1.6a7.5 7.5 0 0 0 0 2l-2 1.6 2 3.4 2.4-1a7.6 7.6 0 0 0 1.7 1l.4 2.5h4l.4-2.5a7.6 7.6 0 0 0 1.7-1l2.4 1 2-3.4z',
  close: 'M6 6l12 12M18 6L6 18',
  check: 'M5 12.5l4.5 4.5L19 7.5',
  chevronLeft: 'M14.5 6l-6 6 6 6', chevronRight: 'M9.5 6l6 6-6 6', chevronDown: 'M6 9.5l6 6 6-6',
  home: 'M4 11l8-7 8 7v9h-5v-6h-6v6H4z',
  stack: 'M4 8h16v11H4zM6.5 5h11M9 2.5h6',
  link: 'M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1',
  strip: 'M4 5h16v14H4zM15 5v14',
  list: 'M4 5h16v14H4zM9 5v14',
  folder: 'M3 6h6l2 2h10v11H3z',
  plus: 'M12 5v14M5 12h14',
  lock: 'M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3',
}
export function Icon({ name, size = 14, stroke = 1.7, fill = false }) {
  return html`<svg class="icon" width=${size} height=${size} viewBox="0 0 24 24" fill=${fill ? 'currentColor' : 'none'} stroke="currentColor" stroke-width=${stroke} stroke-linecap="round" stroke-linejoin="round"><path d=${PATHS[name]}/></svg>`
}
export function IconButton({ name, title, onClick, size = 28, icon = 13, active = false }) {
  return html`<button class=${'iconbtn' + (active ? ' active' : '')} style=${`width:${size}px;height:${size}px`} title=${title} onClick=${(e) => { e.stopPropagation(); onClick(e) }}><${Icon} name=${name} size=${icon}/></button>`
}

export function Toggle({ on, onChange }) {
  return html`<button class=${'toggle' + (on ? ' on' : '')} role="switch" aria-checked=${on} onClick=${() => onChange(!on)}><span></span></button>`
}
export function Segmented({ value, options, onChange, width }) {
  const ref = useRef()
  const [thumb, setThumb] = useState(null)
  useLayoutEffect(() => {
    const el = ref.current && ref.current.querySelector('button.on')
    if (el) setThumb(`left:${el.offsetLeft}px;width:${el.offsetWidth}px`)
  }, [value, options.length])
  return html`<div class="segmented" ref=${ref} style=${width ? `width:${width}px` : ''}>
    ${thumb ? html`<span class="seg-thumb" style=${thumb}></span>` : ''}
    ${options.map(([v, label]) => html`<button class=${v === value ? 'on' : ''} onClick=${() => onChange(v)}>${label}</button>`)}
  </div>`
}
export function Select({ value, options, onChange, width = 190 }) {
  return html`<select class="select" style=${`width:${width}px`} value=${value} onChange=${(e) => onChange(e.target.value)}>
    ${options.map(([v, label]) => html`<option value=${v} selected=${v === value}>${label}</option>`)}
  </select>`
}

/// 让窗口大小贴着内容（托盘面板 / 浮窗）
export function useFitWindow(ref, anchor, deps = []) {
  useLayoutEffect(() => {
    const el = ref.current
    if (!el) return
    const send = () => { const r = el.getBoundingClientRect(); if (r.height > 1) ad.call('fitWindow', r.width, r.height, anchor) }
    const ro = new ResizeObserver(send)
    ro.observe(el)
    send()
    return () => ro.disconnect()
  }, deps)
}

export const LANGS = [['system', '跟随系统'], ['zh', '中文'], ['en', 'English'], ['ja', '日本語']]
export const langLabel = (v, label) => (v === 'system' ? L(label) : label)

/// 按平台的一行（浮窗、主窗口侧栏共用）
export function PlatformRow({ g, highlighted, open, onClick, collapsed = 'chevronLeft' }) {
  const n = g.sessions.length
  let sub
  if (!n) sub = L('空闲')
  else if (g.waitingCount) sub = L('{0} 个需要你', g.waitingCount) + (n - g.waitingCount > 0 ? L(' · 还有 {0} 个', n - g.waitingCount) : '')
  else if (g.working.length) sub = n === 1 ? (g.working[0].activity || g.working[0].task || L('工作中')) : L('{0} 个会话 · {1} 个在工作', n, g.working.length)
  else sub = n === 1 ? L('完成 · ') + (g.sessions[0].task || L('本轮任务')) : L('{0} 个会话 · 都已完成', n)
  const cls = ['prow', 'row', g.waitingCount ? 'waiting' : '', highlighted ? 'hl' : '', g.rank >= 2 ? 'quiet' : '', g.working.length && !g.waitingCount ? 'has-fill' : ''].join(' ')
  return html`<div class=${cls} onClick=${onClick}>
    ${g.working.length && !g.waitingCount ? html`<${RowFill} fraction=${g.progress}/>` : ''}
    <span class=${g.waitingCount ? 'hop' : ''}><${AgentLogo} name=${g.name} size=${22} dimmed=${g.rank >= 2}/></span>
    <div class="col" style="flex:1;min-width:0;gap:1px">
      <span class="name ellipsis">${g.name}</span>
      <span class="sub ellipsis">${sub}</span>
    </div>
    <div class="row" style="gap:3px">${g.sessions.slice(0, 6).map((s) => html`<span class=${'dot6 ' + s.status}></span>`)}</div>
    ${n ? html`<span style=${`color:rgba(255,255,255,${highlighted ? 0.85 : 0.5})`}><${Icon} name=${open ? 'chevronDown' : collapsed} size=${10} stroke=${2.4}/></span>` : ''}
  </div>`
}

// MARK: - 平台状态环（浮窗竖条、主窗口收起的侧栏共用）

export function Ring({ status, progress, children, size = 40 }) {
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
export function GroupRing({ g }) {
  const status = g.waitingCount ? 'waiting' : g.working.length ? 'working' : 'idle'
  return html`<span class=${g.waitingCount ? 'hop' : ''} title=${g.name}><${Ring} status=${status} progress=${g.progress}><${AgentLogo} name=${g.name} size=${26} dimmed=${g.rank >= 2}/><//></span>`
}

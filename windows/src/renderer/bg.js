// 后台窗口：合成提示音（和 Mac 版同一套「玻璃铃」算法），以及画托盘图标
import { ad } from './core.js'

// MARK: - 提示音

const RATE = 44100
function bell(freq, start, gain, decay, buf) {
  const partials = [[1, 1, decay], [2.76, 0.32, decay * 0.45], [5.4, 0.12, decay * 0.22]]
  const s0 = Math.floor(start * RATE), len = Math.floor(decay * 5 * RATE)
  for (let i = 0; i < len && s0 + i < buf.length; i++) {
    const t = i / RATE
    const attack = Math.min(1, t / 0.0025)
    let v = 0
    for (const [r, a, d] of partials) v += a * Math.sin(2 * Math.PI * freq * r * t) * Math.exp(-t / d)
    buf[s0 + i] += gain * attack * v
  }
  // 开头 4 ms 高通噪声「嗒」
  let last = 0, prev = 0, seed = (0x9e3779b9 + Math.floor(freq)) >>> 0
  for (let i = 0; i < Math.floor(0.004 * RATE) && s0 + i < buf.length; i++) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    const noise = (seed >>> 8) / (1 << 24) * 2 - 1
    const hp = noise - prev + 0.92 * last
    prev = noise; last = hp
    buf[s0 + i] += gain * 0.18 * hp * Math.exp(-i / RATE / 0.0012)
  }
}
const RECIPES = {
  approval: (b) => { bell(1975.5, 0, 0.22, 0.05, b); bell(1975.5, 0.085, 0.22, 0.05, b); bell(2637.0, 0.19, 0.30, 0.26, b) },
  waiting: (b) => { bell(1318.5, 0, 0.32, 0.16, b); bell(1975.5, 0.11, 0.30, 0.24, b) },
  done: (b) => { bell(1568.0, 0, 0.24, 0.22, b); bell(2349.3, 0, 0.07, 0.12, b) },
}
const LENGTH = { approval: 1.0, waiting: 0.9, done: 0.9 }
let ctx = null
const cache = {}
function samples(kind) {
  if (cache[kind]) return cache[kind]
  const buf = new Float32Array(Math.floor(LENGTH[kind] * RATE))
  RECIPES[kind](buf)
  let peak = 1e-6
  for (const v of buf) peak = Math.max(peak, Math.abs(v))
  const scale = peak > 0.9 ? 0.9 / peak : 1, fade = Math.floor(0.02 * RATE)
  for (let i = 0; i < buf.length; i++) buf[i] *= scale * (i > buf.length - fade ? (buf.length - i) / fade : 1)
  return (cache[kind] = buf)
}
let lastPlayed = 0
let current = null
function play({ kind, style, force }) {
  if (!force && Date.now() - lastPlayed < 1200) return
  lastPlayed = Date.now()
  if (style === 'system') { ad.call('beep'); return }
  ctx = ctx || new AudioContext({ sampleRate: RATE })
  const data = samples(kind)
  const buffer = ctx.createBuffer(1, data.length, RATE)
  buffer.copyToChannel(data, 0)
  if (current) try { current.stop() } catch {}
  const src = ctx.createBufferSource()
  src.buffer = buffer
  src.connect(ctx.destination)
  src.start()
  current = src
}

// MARK: - 托盘图标：AgentDock 标志的方形变体（中间那格 + 光芒），颜色表示状态；需要你时跳动、带数字

const COLORS = { idle: '#b9b9c0', working: '#f2f2f2', waiting: '#e3bf7e' }
function roundRect(g, x, y, w, h, r) { g.beginPath(); g.roundRect(x, y, w, h, r); g.fill() }
function ray(g, x, y, w, h, angle, cx, cy) {
  g.save()
  if (angle) { g.translate(cx, cy); g.rotate((angle * Math.PI) / 180); g.translate(-cx, -cy) }
  roundRect(g, x, y, w, h, w / 2)
  g.restore()
}
function drawTray(size, { status, count, hopUp }) {
  const c = document.createElement('canvas')
  c.width = c.height = size
  const g = c.getContext('2d')
  const s = size / 300
  g.save()
  g.scale(s, s)
  g.translate(-215, -176 + (hopUp ? -18 : 0))
  g.fillStyle = COLORS[status]
  roundRect(g, 279, 294, 172, 172, 50)
  ray(g, 349, 186, 32, 76, 0)
  ray(g, 300, 214, 30, 70, -45, 315, 249)
  ray(g, 400, 214, 30, 70, 45, 415, 249)
  g.restore()
  if (count > 0) {
    const r = size * 0.27
    const cx = size - r, cy = size - r
    g.fillStyle = '#e3bf7e'
    g.beginPath(); g.arc(cx, cy, r, 0, Math.PI * 2); g.fill()
    g.lineWidth = size / 16; g.strokeStyle = '#1b1b1b'; g.stroke()
    g.fillStyle = '#121212'
    g.font = `700 ${Math.round(r * 1.45)}px "Segoe UI", sans-serif`
    g.textAlign = 'center'; g.textBaseline = 'middle'
    g.fillText(count > 9 ? '9+' : String(count), cx, cy + size * 0.02)
  }
  return c.toDataURL('image/png')
}

export function startBackground() {
  ad.on('play', play)
  ad.on('draw-tray', (opts) => ad.call('trayImage', drawTray(16, opts), drawTray(32, opts)))
}

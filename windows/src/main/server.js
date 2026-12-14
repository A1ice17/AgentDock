// 本机事件接收：只监听 127.0.0.1。
//   POST /hook    hook 转发脚本用：普通事件立刻回空；能在 AgentDock 里批准的权限请求挂着等你点
//   POST /event   OpenCode 插件 / MCP 汇报用：收下即回
//   POST /decide  和 Mac 版脚本兼容：权限请求
//   GET  /health
const http = require('http')
const { PORT } = require('./base')
const { AGENTS } = require('./agents')

const MAX = 1 << 20   // 1 MB

function start(store, onReady) {
  const server = http.createServer((req, res) => {
    if (req.method === 'GET' && req.url === '/health') { res.writeHead(200, { 'Content-Type': 'text/plain' }); return res.end('ok') }
    if (req.method !== 'POST' || !['/hook', '/event', '/decide'].includes(req.url)) { res.writeHead(404); return res.end() }
    // 浏览器页面不能往这里发（防止网页伪造事件）：有 Origin 头的一律拒绝
    if (req.headers.origin) { res.writeHead(403); return res.end() }
    const chunks = []
    let size = 0
    req.on('data', (c) => { size += c.length; if (size > MAX) { req.destroy(); return } chunks.push(c) })
    req.on('end', () => {
      let json
      try { json = JSON.parse(Buffer.concat(chunks).toString('utf8').replace(/^﻿/, '')) } catch { res.writeHead(400); return res.end() }
      if (!json || typeof json !== 'object') { res.writeHead(400); return res.end() }
      const headers = {
        'x-agentdock-agent': String(req.headers['x-agentdock-agent'] || 'claude'),
        'x-agentdock-term': String(req.headers['x-agentdock-term'] || ''),
      }
      const agent = headers['x-agentdock-agent'].toLowerCase()
      const event = json.hook_event_name
      const canHold = (req.url === '/decide' || req.url === '/hook') && event === 'PermissionRequest' && AGENTS[agent] && AGENTS[agent].decide
      if (canHold) {
        let answered = false
        const reply = (body) => {
          if (answered) return
          answered = true
          if (res.writableEnded || res.destroyed) return
          res.writeHead(200, { 'Content-Type': 'application/json' })
          res.end(body || '')
        }
        // hook 被 agent 取消（你在 agent 自己的界面里先批准 / 拒绝了）：收回挂着的请求，并收起「需要你」
        res.on('close', () => { if (!answered) { answered = true; store.decisionHandledElsewhere(store.sidFor(agent, json.session_id), reply) } })
        store.requestDecision(json, headers, reply)
        return
      }
      res.writeHead(200, { 'Content-Type': 'application/json' })
      // Cursor / Antigravity 要在标准输出拿到 JSON：beforeSubmitPrompt 回 {"continue":true}，其余回 {}
      if (req.url === '/hook' && (agent === 'cursor' || agent === 'antigravity')) res.end(event === 'beforeSubmitPrompt' ? '{"continue":true}' : '{}')
      else res.end('')
      try { store.ingest(json, headers) } catch (e) { console.error('ingest failed', e) }
    })
  })
  server.requestTimeout = 60000
  server.headersTimeout = 10000
  server.keepAliveTimeout = 1000
  server.on('error', (e) => console.error('AgentDock: server error', e.message))
  server.listen(PORT, '127.0.0.1', onReady)
  return server
}

module.exports = { start }

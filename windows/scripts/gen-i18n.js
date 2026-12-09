// 从 Mac 版的 Translations.swift 生成 Windows 版用的翻译表（两边共用同一份翻译），
// 再合并 scripts/i18n-extra.tsv（只有 Windows 版才有的文字）。最后列出源码里还没翻译的 key。
// 用法：node scripts/gen-i18n.js
const fs = require('fs')
const path = require('path')
const root = path.join(__dirname, '..')
const swift = fs.readFileSync(path.join(root, '../Sources/AgentDock/Translations.swift'), 'utf8')
const table = {}
const unq = (s) => JSON.parse('"' + s + '"')
for (const m of swift.matchAll(/^\s*"((?:[^"\\]|\\.)*)": \("((?:[^"\\]|\\.)*)", "((?:[^"\\]|\\.)*)"\),$/gm)) {
  table[unq(m[1])] = [unq(m[2]), unq(m[3])]
}
const extra = path.join(__dirname, 'i18n-extra.tsv')
if (fs.existsSync(extra)) {
  for (const line of fs.readFileSync(extra, 'utf8').split('\n')) {
    if (!line.trim() || line.startsWith('#')) continue
    const [k, en, ja] = line.split('\t')
    table[k.replace(/\\n/g, '\n')] = [en.replace(/\\n/g, '\n'), ja.replace(/\\n/g, '\n')]
  }
}
fs.writeFileSync(path.join(root, 'src/i18n.json'), JSON.stringify(table, null, 0))

// 源码里用到的 key
const used = new Set()
const walk = (d) => {
  for (const f of fs.readdirSync(d)) {
    const p = path.join(d, f)
    if (fs.statSync(p).isDirectory()) walk(p)
    else if (/\.(js|mjs)$/.test(f)) {
      const t = fs.readFileSync(p, 'utf8')
      for (const m of t.matchAll(/\bL\(\s*'((?:[^'\\]|\\.)*)'/g)) used.add(m[1].replace(/\\n/g, '\n').replace(/\\'/g, "'"))
      for (const m of t.matchAll(/\bL\(\s*"((?:[^"\\]|\\.)*)"/g)) used.add(m[1].replace(/\\n/g, '\n').replace(/\\"/g, '"'))
    }
  }
}
walk(path.join(root, 'src'))
const missing = [...used].filter((k) => !table[k])
console.log(`translations ${Object.keys(table).length}, used ${used.size}, missing ${missing.length}`)
for (const k of missing) console.log('  missing:', JSON.stringify(k))
process.exitCode = missing.length ? 1 : 0

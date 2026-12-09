// 用 Mac 版的 app 图标生成 Windows 的 build/icon.ico（16–256 多尺寸）
const fs = require('fs')
const path = require('path')
const { execFileSync } = require('child_process')
const pngToIco = require('png-to-ico')
const src = path.join(__dirname, '../../Resources/AppIcon-1024.png')
const tmp = fs.mkdtempSync(path.join(require('os').tmpdir(), 'adicon-'))
const sizes = [16, 24, 32, 48, 64, 128, 256]
const files = sizes.map((s) => {
  const out = path.join(tmp, `${s}.png`)
  if (process.platform === 'darwin') execFileSync('sips', ['-z', String(s), String(s), src, '--out', out], { stdio: 'ignore' })
  else throw new Error('make-icon 只在 macOS 上运行（用 sips 缩放）；build/icon.ico 已经提交在仓库里')
  return out
})
;(pngToIco.default || pngToIco)(files).then((buf) => {
  fs.writeFileSync(path.join(__dirname, '../build/icon.ico'), buf)
  console.log('build/icon.ico', buf.length, 'bytes')
})

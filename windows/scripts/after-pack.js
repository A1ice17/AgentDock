// electron-builder 打包后：给 AgentDock.exe 换上图标和版本信息。
// 用纯 JS 的 resedit 改资源，这样在 macOS / Linux 上交叉编译也不需要 wine。
const fs = require('fs')
const path = require('path')

exports.default = async function afterPack(context) {
  if (context.electronPlatformName !== 'win32') return
  const { load } = require('resedit/cjs')
  const ResEdit = await load()
  const name = context.packager.appInfo.productFilename
  const version = context.packager.appInfo.version
  const exePath = path.join(context.appOutDir, `${name}.exe`)
  const exe = ResEdit.NtExecutable.from(fs.readFileSync(exePath), { ignoreCert: true })
  const res = ResEdit.NtExecutableResource.from(exe)

  const ico = ResEdit.Data.IconFile.from(fs.readFileSync(path.join(__dirname, '../build/icon.ico')))
  const groups = ResEdit.Resource.IconGroupEntry.fromEntries(res.entries)
  const groupId = groups.length ? groups[0].id : 1
  const lang = groups.length ? groups[0].lang : 1033
  ResEdit.Resource.IconGroupEntry.replaceIconsForResource(res.entries, groupId, lang, ico.icons.map((i) => i.data))

  const [vi] = ResEdit.Resource.VersionInfo.fromEntries(res.entries)
  const parts = version.split('.').map((n) => parseInt(n, 10) || 0)
  while (parts.length < 4) parts.push(0)
  vi.setFileVersion(...parts)
  vi.setProductVersion(...parts)
  const strings = {
    ProductName: 'AgentDock', FileDescription: 'AgentDock', CompanyName: 'AgentDock',
    LegalCopyright: 'MIT License', OriginalFilename: `${name}.exe`, InternalName: name,
    FileVersion: version, ProductVersion: version,
  }
  for (const l of vi.getAllLanguagesForStringValues()) vi.setStringValues(l, strings)
  vi.outputToResourceEntries(res.entries)

  res.outputResource(exe)
  fs.writeFileSync(exePath, Buffer.from(exe.generate()))
  console.log(`  • afterPack: icon + version info written to ${name}.exe`)
}

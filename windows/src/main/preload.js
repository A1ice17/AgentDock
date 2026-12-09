// 界面和主进程之间的唯一通道：只暴露这几个方法
const { contextBridge, ipcRenderer } = require('electron')

contextBridge.exposeInMainWorld('ad', {
  call: (name, ...args) => ipcRenderer.invoke(name, ...args),
  on: (channel, fn) => {
    if (!['state', 'open-page', 'play', 'draw-tray', 'shown', 'pointer-out'].includes(channel)) return () => {}
    const h = (e, data) => fn(data)
    ipcRenderer.on(channel, h)
    return () => ipcRenderer.removeListener(channel, h)
  },
})

// 首次使用引导：欢迎（选语言）→ 接入 agent → 提醒方式 → 完成。设置页「关于」里可以重新打开。
// 步骤存在模块变量里：切换语言时界面重建，不会回到第一步。
import { html, useState, useEffect, ad, useAppState, L, AgentLogo, DockMark, Pill, Toggle, Segmented, Icon, LANGS, langLabel } from './core.js'
import { alertDetail, ALERT_STYLES, SOUNDS } from './main-window.js'

const model = { step: 0, selected: null, withProgress: true, results: [] }
const STEPS = 4

export function Onboarding() {
  const st = useAppState()
  const [, force] = useState(0)
  const update = (patch) => { Object.assign(model, patch); force((n) => n + 1) }
  const [rows, setRows] = useState(null)
  const [busy, setBusy] = useState(false)
  useEffect(() => {
    ad.call('agentRows').then((r) => {
      setRows(r)
      if (!model.selected) update({ selected: r.filter((a) => a.installed && !a.connected).map((a) => a.id) })
    })
  }, [st.connected.join(',')])
  const p = st.prefs
  const set = (k, v) => ad.call('setPref', k, v)

  const bullet = (color, text, icon) => html`<div class="row gap10" style="align-items:baseline">
    ${icon ? html`<span class="secondary" style="width:12px"><${Icon} name=${icon} size=${11}/></span>` : html`<span style=${`width:12px;display:flex;justify-content:center`}><span class="dot6" style=${`background:${color};width:8px;height:8px`}></span></span>`}
    <span class="f13" style="color:#d9d9d9">${text}</span>
  </div>`
  const title = (t, d) => html`<div class="col gap6"><span style="font-size:22px" class="bold">${t}</span><span class="f13 secondary">${d}</span></div>`

  let body
  if (model.step === 0) {
    body = html`<div class="col" style="align-items:center;gap:18px">
      <div style="padding-top:18px"><${DockMark} width=${72}/></div>
      <span style="font-size:26px" class="bold">${L('欢迎使用 AgentDock')}</span>
      <span class="f14 secondary" style="text-align:center;max-width:420px">${L('把本机所有 AI 编程 agent 的状态放在托盘里：谁在工作、做到哪了、谁在等你批准。')}</span>
      <div class="col gap10" style="padding-top:6px">
        ${bullet('var(--champagne)', L('需要你时：托盘图标跳动、弹窗、响一声，部分 agent 可以直接批准'))}
        ${bullet('var(--mint)', L('工作中：白色，底部细线随进度前进'))}
        ${bullet(null, L('只在本机运行，不联网、不上传任何数据'), 'lock')}
      </div>
      <div class="row gap10" style="padding-top:14px">
        <span class="f13 secondary">${L('语言')}</span>
        <${Segmented} width=${330} value=${p.appLanguage} options=${LANGS.map(([v, l]) => [v, langLabel(v, l)])} onChange=${(v) => set('appLanguage', v)}/>
      </div>
    </div>`
  } else if (model.step === 1) {
    const installed = (rows || []).filter((r) => r.installed)
    const sel = model.selected || []
    body = html`<div class="col gap14">
      ${title(L('接入你的 agent'), L('勾选要接入的 agent。接入前会备份它们的配置文件，只添加 AgentDock 自己的条目，随时可以在「接入 Agent」页断开。'))}
      ${installed.length === 0
        ? html`<div class="card f13 secondary" style="padding:16px">${L('这台电脑上还没检测到支持的 agent。装好之后可以在「接入 Agent」页接入，也可以接入你自己的 agent。')}</div>`
        : html`<div class="rowbox" style="max-height:250px;overflow-y:auto">
            ${installed.map((a) => {
              const checked = sel.includes(a.id)
              return html`<div key=${a.id} class="agent-row row" style="padding:10px 14px" onClick=${() => { if (!a.connected) update({ selected: checked ? sel.filter((x) => x !== a.id) : sel.concat([a.id]) }) }}>
                <${AgentLogo} name=${a.name} size=${30} dimmed=${!(a.connected || checked)}/>
                <span class="semibold" style="flex:1">${a.name}</span>
                ${a.connected ? html`<span class="f12 mint">${L('已接入')}</span>` : html`<span class=${'checkc' + (checked ? ' on' : '')}>${checked ? html`<${Icon} name="check" size=${11} stroke=${3}/>` : ''}</span>`}
              </div>`
            })}
          </div>
          <div class="row gap12">
            <div class="col" style="flex:1;gap:2px"><span class="f13">${L('同时装进度汇报工具')}</span><span class="f11 secondary">${L('让 agent 主动报告「第几步 / 共几步」，进度更准')}</span></div>
            <${Toggle} on=${model.withProgress} onChange=${(v) => update({ withProgress: v })}/>
          </div>`}
    </div>`
  } else if (model.step === 2) {
    body = html`<div class="col gap14">
      ${title(L('怎么提醒你'), L('agent 需要你批准或干完活时，用哪种方式告诉你。之后可以在设置里改。'))}
      <div class="col gap8">${ALERT_STYLES.map(([v, label]) => html`<button class=${'choice row' + (p.alertStyle === v ? ' on' : '')} onClick=${() => set('alertStyle', v)}>
        <span class=${'radio' + (p.alertStyle === v ? ' on' : '')}></span>
        <div class="col" style="gap:2px"><span class="f13 semibold">${L(label)}</span><span class="f11 secondary">${alertDetail(v)}</span></div>
      </button>`)}</div>
      <div class="row"><span class="f13" style="flex:1">${L('提示音')}</span>
        <${Segmented} width=${200} value=${p.alertSound} options=${SOUNDS.map(([v, l]) => [v, L(l)])} onChange=${(v) => { set('alertSound', v); if (v !== 'off') ad.call('playSound', 'approval') }}/>
      </div>
      <div class="row gap12">
        <div class="col" style="flex:1;gap:2px"><span class="f13">${L('显示置顶浮窗')}</span><span class="f11 secondary">${L('屏幕右上角的小窗口，始终在最前，可拖动、可缩成竖条')}</span></div>
        <${Toggle} on=${p.showFloatingOnLaunch} onChange=${(v) => set('showFloatingOnLaunch', v)}/>
      </div>
    </div>`
  } else {
    body = html`<div class="col gap14">
      ${title(L('准备好了'), L('AgentDock 会一直待在托盘里。几个小提示：'))}
      ${model.results.length ? html`<div class="card col gap6" style="padding:14px">${model.results.map((r) => html`<span class="f12" style="color:#d9d9d9">${r}</span>`)}</div>` : ''}
      <div class="col gap10">
        ${['接入后要新开一个会话，它才会出现在 AgentDock 里', '点任何一张卡片，都会跳回那个会话所在的终端',
          '托盘图标被收进「^」里时，可以在任务栏设置里把它固定出来，或者用置顶浮窗代替', '想接入你自己的 agent，去「接入 Agent → 自定义 agent」']
          .map((t, i) => html`<div class="row gap10" style="align-items:baseline"><span class="f11 secondary" style="width:12px">${i + 1}</span><span class="f13" style="color:#d9d9d9">${L(t)}</span></div>`)}
      </div>
    </div>`
  }

  const sel = model.selected || []
  const connectSelected = async () => {
    setBusy(true)
    const results = await ad.call('onboardingConnect', sel, model.withProgress)
    setBusy(false)
    update({ results, selected: [], step: 2 })
  }
  let buttons
  if (model.step === 0) buttons = html`<${Pill} primary onClick=${() => update({ step: 1 })}>${L('开始')}<//>`
  else if (model.step === 1) {
    buttons = busy ? html`<span class="spinner" style="margin:0 8px"></span>`
      : sel.length === 0 ? html`<${Pill} primary onClick=${() => update({ step: 2 })}>${L('下一步')}<//>`
      : html`<${Pill} onClick=${() => update({ step: 2 })}>${L('跳过')}<//><${Pill} primary onClick=${connectSelected}>${L('接入所选（{0}）', sel.length)}<//>`
  } else if (model.step === 2) buttons = html`<${Pill} primary onClick=${() => update({ step: 3 })}>${L('下一步')}<//>`
  else buttons = html`<${Pill} primary onClick=${() => ad.call('closeSelf')}>${L('开始使用')}<//>`

  return html`<div class="ob">
    <div class="drag" style="position:fixed;top:0;left:0;right:140px;height:36px"></div>
    <div class="ob-body" key=${model.step}>${body}</div>
    <div class="ob-footer row gap8">
      <div class="ob-dots">${Array.from({ length: STEPS }, (_, i) => html`<span class=${i === model.step ? 'on' : ''}></span>`)}</div>
      <div class="spacer"></div>
      ${model.step > 0 && model.step < STEPS - 1 ? html`<${Pill} onClick=${() => update({ step: model.step - 1 })}>${L('上一步')}<//>` : ''}
      ${buttons}
    </div>
  </div>`
}

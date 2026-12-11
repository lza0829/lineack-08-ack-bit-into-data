import { useCallback, useEffect, useMemo, useState } from 'react'

/** 侧栏导航：避开片从/环队/弦笼/稳网/栈码已用名 */
const NAV = [
  '双线总览',
  '事务时间轴',
  '认答与拉钟',
  '寄存器映像',
  '仿真对拍',
  '综合净表',
  '用例台',
  '运行摘要',
]

async function api(path, opts) {
  const res = await fetch(path, {
    headers: { 'Content-Type': 'application/json' },
    ...opts,
  })
  if (!res.ok) {
    const t = await res.text()
    throw new Error(t || res.statusText)
  }
  return res.json()
}

function Badge({ ok, text }) {
  return <span className={`badge ${ok ? 'ok' : 'bad'}`}>{text}</span>
}

function WaveStrip({ rows, field, title }) {
  const cells = (rows || []).slice(-64)
  return (
    <div className="wave-strip">
      <div className="label">{title}</div>
      <div className="cells" aria-label={title}>
        {cells.length === 0 && <span className="muted">暂无节拍</span>}
        {cells.map((r, i) => {
          const v = String(r[field] ?? '')
          const hi = v === '1'
          return <span key={i} className={`cell ${hi ? 'hi' : 'lo'}`} title={`${title}=${v}`} />
        })}
      </div>
    </div>
  )
}

export default function App() {
  const [page, setPage] = useState('双线总览')
  const [busy, setBusy] = useState(false)
  const [flash, setFlash] = useState('')
  const [status, setStatus] = useState(null)
  const [catalog, setCatalog] = useState(null)
  const [bus, setBus] = useState(null)
  const [regs, setRegs] = useState(null)
  const [wave, setWave] = useState(null)
  const [limits, setLimits] = useState(null)
  const [cases, setCases] = useState([])
  const [caseRows, setCaseRows] = useState([])
  const [exportText, setExportText] = useState('')

  const refreshStatus = useCallback(async () => {
    setStatus(await api('/api/status'))
  }, [])

  const loadPage = useCallback(
    async (name) => {
      setBusy(true)
      setFlash('')
      try {
        if (name === '双线总览' || name === '运行摘要') await refreshStatus()
        if (name === '双线总览') {
          setCatalog(await api('/api/catalog'))
          setBus(await api('/api/bus'))
        }
        if (name === '事务时间轴' || name === '仿真对拍' || name === '认答与拉钟') {
          setWave(await api('/api/wave'))
          setBus(await api('/api/bus'))
        }
        if (name === '寄存器映像') {
          setRegs(await api('/api/regs'))
          setCatalog(await api('/api/catalog'))
        }
        if (name === '综合净表') {
          const r = await api('/api/limits')
          setLimits(r.门槛)
        }
        if (name === '用例台') {
          const d = await api('/api/cases')
          setCases(d.用例 || [])
        }
        if (name === '运行摘要' && !exportText) {
          /* 等用户点导出 */
        }
      } catch (e) {
        setFlash(String(e.message || e))
      } finally {
        setBusy(false)
      }
    },
    [refreshStatus, exportText],
  )

  useEffect(() => {
    loadPage(page)
  }, [page, loadPage])

  useEffect(() => {
    refreshStatus().catch(() => {})
  }, [refreshStatus])

  const rows = useMemo(() => wave?.节拍 || [], [wave])

  async function runSim() {
    setBusy(true)
    setFlash('')
    try {
      const r = await api('/api/sim/run', { method: 'POST' })
      setWave({ 节拍: r.仿真?.节拍 || [], 摘要: r.仿真?.日志摘要, 通过: r.仿真?.通过 })
      setLimits(r.门槛)
      setFlash(r.仿真?.日志摘要 || '仿真完成')
      await refreshStatus()
      setBus(await api('/api/bus'))
      setRegs(await api('/api/regs'))
    } catch (e) {
      setFlash(String(e.message || e))
    } finally {
      setBusy(false)
    }
  }

  async function runSynth() {
    setBusy(true)
    setFlash('')
    try {
      const r = await api('/api/synth/run', { method: 'POST' })
      setLimits(r.门槛)
      setFlash(r.综合?.说明 || '综合完成')
      await refreshStatus()
    } catch (e) {
      setFlash(String(e.message || e))
    } finally {
      setBusy(false)
    }
  }

  async function runCase(code) {
    setBusy(true)
    setFlash('')
    try {
      const r = await api('/api/case/run', {
        method: 'POST',
        body: JSON.stringify({ 编号: code }),
      })
      const row = r.结果
      setCaseRows((prev) => {
        const rest = prev.filter((x) => x.编号 !== row.编号)
        return [...rest, row]
      })
      setLimits(r.门槛)
      setFlash(`${row.标题}：${row.核对通过 ? '通过' : '未过'}`)
      await refreshStatus()
    } catch (e) {
      setFlash(String(e.message || e))
    } finally {
      setBusy(false)
    }
  }

  async function runAllCases() {
    setBusy(true)
    setFlash('')
    try {
      const r = await api('/api/case/run-all', { method: 'POST' })
      setCaseRows(r.结果列表 || [])
      setLimits(r.门槛)
      setFlash(r.整批通过 ? '用例台整批通过' : `用例台未过 ${r.未过条数} 条`)
      await refreshStatus()
    } catch (e) {
      setFlash(String(e.message || e))
    } finally {
      setBusy(false)
    }
  }

  async function doExport() {
    setBusy(true)
    setFlash('')
    try {
      const r = await api('/api/export/summary')
      setExportText(r.正文 || '')
      setFlash(r.整包通过 ? '摘要已生成：整包通过' : '摘要已生成：整包未过')
      setPage('运行摘要')
      await refreshStatus()
    } catch (e) {
      setFlash(String(e.message || e))
    } finally {
      setBusy(false)
    }
  }

  return (
    <div className="app">
      <aside className="side">
        <div className="brand">
          <h1>线答</h1>
          <p>双线起停 · 七址认答 · 拉钟字节窗观测台</p>
        </div>
        <nav className="nav">
          {NAV.map((name) => (
            <button
              key={name}
              type="button"
              className={page === name ? 'active' : ''}
              onClick={() => setPage(name)}
            >
              {name}
            </button>
          ))}
        </nav>
      </aside>

      <div className="main">
        <div className="toolbar">
          <button type="button" disabled={busy} onClick={runSim}>
            执行仿真对拍
          </button>
          <button type="button" className="secondary" disabled={busy} onClick={runSynth}>
            运行综合净检
          </button>
          <button type="button" className="secondary" disabled={busy} onClick={doExport}>
            导出运行摘要
          </button>
          <div className="chips">
            <span className="chip">
              仿真 <strong>{status?.仿真次数 ?? '—'}</strong>
            </span>
            <span className="chip">
              综合 <strong>{status?.综合次数 ?? '—'}</strong>
            </span>
            <span className="chip">
              用例 <strong>{status?.用例次数 ?? '—'}</strong>
            </span>
            <span className="chip">
              异常 <strong>{status?.进程异常 ?? '—'}</strong>
            </span>
            <span className="chip">
              工具{' '}
              <strong>
                {status?.仿真器就绪 ? '仿真就绪' : '仿真缺失'}
                {' · '}
                {status?.综合器就绪 ? '综合就绪' : '综合缺失'}
              </strong>
            </span>
          </div>
        </div>
        <div className="flash">{flash || (busy ? '处理中…' : ' ')}</div>

        <div className="content">
          {page === '双线总览' && (
            <div className="grid-2">
              <section className="panel">
                <h2>双线总览</h2>
                <p className="muted">{status?.说明 || catalog?.说明 || '加载中…'}</p>
                <h3>应答节点</h3>
                <div className="card-list">
                  {(catalog?.节点 || []).map((n) => (
                    <div className="card" key={n.编号}>
                      <strong>
                        {n.节点名}（{n.编号}）
                      </strong>
                      <div>七位地址：{n.七位地址}</div>
                      <div>拉钟周期：{n.拉钟周期}</div>
                      <div className="muted">{n.说明}</div>
                    </div>
                  ))}
                </div>
              </section>
              <section className="panel">
                <h2>最近总线快照</h2>
                {bus?.最近节拍 ? (
                  <table>
                    <tbody>
                      <tr>
                        <th>时钟线</th>
                        <td>{bus.最近节拍.时钟线}</td>
                      </tr>
                      <tr>
                        <th>数据线</th>
                        <td>{bus.最近节拍.数据线}</td>
                      </tr>
                      <tr>
                        <th>忙</th>
                        <td>{bus.最近节拍.忙}</td>
                      </tr>
                      <tr>
                        <th>拉钟中</th>
                        <td>{bus.最近节拍.拉钟中}</td>
                      </tr>
                    </tbody>
                  </table>
                ) : (
                  <p className="muted">尚未仿真，点上方「执行仿真对拍」。</p>
                )}
                <p className="muted">{bus?.说明}</p>
                <Badge ok={!!bus?.仿真通过} text={bus?.仿真通过 ? '最近仿真通过' : '最近仿真未过或未跑'} />
              </section>
            </div>
          )}

          {page === '事务时间轴' && (
            <section className="panel">
              <h2>事务时间轴</h2>
              <p className="muted">{wave?.摘要 || '展示仿真导出的双线节拍，不显示原始报文堆栈。'}</p>
              <WaveStrip rows={rows} field="时钟线" title="时钟线" />
              <WaveStrip rows={rows} field="数据线" title="数据线" />
              <div className="timeline">
                {rows.length === 0 && <div className="muted">暂无节拍行</div>}
                {rows.map((r) => (
                  <div className="row" key={r.序号}>
                    <span>#{r.序号}</span>
                    <span>
                      时钟 {r.时钟线} · 数据 {r.数据线} · 忙 {r.忙} · 拉钟 {r.拉钟中} · 身份{' '}
                      {r.身份字} · 数据字 {r.数据字} · 标志 {r.事件标志}
                    </span>
                  </div>
                ))}
              </div>
            </section>
          )}

          {page === '认答与拉钟' && (
            <section className="panel">
              <h2>认答与拉钟</h2>
              <p className="muted">
                观察命中后的认答拉低、拒答释放，以及拉钟期间时钟线是否被从机压低。页面只呈现可读状态，不堆原始结构数据。
              </p>
              <table>
                <thead>
                  <tr>
                    <th>序号</th>
                    <th>忙</th>
                    <th>拉钟中</th>
                    <th>事件标志</th>
                    <th>状态字</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.slice(-24).map((r) => (
                    <tr key={r.序号}>
                      <td>{r.序号}</td>
                      <td>{r.忙}</td>
                      <td>{r.拉钟中}</td>
                      <td>{r.事件标志}</td>
                      <td>{r.状态字}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {rows.length === 0 && <p className="muted">请先执行仿真对拍。</p>}
            </section>
          )}

          {page === '寄存器映像' && (
            <section className="panel">
              <h2>寄存器映像</h2>
              <p className="muted">{regs?.说明}</p>
              <table>
                <thead>
                  <tr>
                    <th>名称</th>
                    <th>值</th>
                  </tr>
                </thead>
                <tbody>
                  {(regs?.映像 || []).map((x) => (
                    <tr key={x.名称}>
                      <td>{x.名称}</td>
                      <td>{x.值}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              <p>
                忙：{regs?.忙 ?? '—'} · 拉钟中：{regs?.拉钟中 ?? '—'}
              </p>
              <h3>格位说明</h3>
              <table>
                <thead>
                  <tr>
                    <th>格号</th>
                    <th>名称</th>
                    <th>可写</th>
                    <th>说明</th>
                  </tr>
                </thead>
                <tbody>
                  {(catalog?.寄存器 || []).map((r) => (
                    <tr key={r.格号}>
                      <td>{r.格号}</td>
                      <td>{r.名称}</td>
                      <td>{r.可写}</td>
                      <td>{r.说明}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </section>
          )}

          {page === '仿真对拍' && (
            <section className="panel">
              <h2>仿真对拍</h2>
              <p className="muted">以测试台断言与节拍末态为准。摘要如下，完整节拍见「事务时间轴」。</p>
              <p>
                <Badge ok={!!wave?.通过} text={wave?.通过 ? '仿真通过' : '仿真未过或未跑'} />
              </p>
              <p>{wave?.摘要 || '—'}</p>
              <button type="button" disabled={busy} onClick={runSim}>
                重新执行仿真对拍
              </button>
            </section>
          )}

          {page === '综合净表' && (
            <section className="panel">
              <h2>综合净表</h2>
              <p className="muted">综合后检查是否推断锁存，并核对耗时门槛。</p>
              <table>
                <thead>
                  <tr>
                    <th>门槛</th>
                    <th>结果</th>
                    <th>说明</th>
                  </tr>
                </thead>
                <tbody>
                  {Object.entries(limits || {}).map(([name, g]) => (
                    <tr key={name}>
                      <td>{name}</td>
                      <td>
                        <Badge ok={!!g.通过} text={g.通过 ? '过' : '未过'} />
                      </td>
                      <td>{g.说明}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {(!limits || Object.keys(limits).length === 0) && (
                <p className="muted">尚未取得门槛，请先仿真或综合。</p>
              )}
              <button type="button" disabled={busy} onClick={runSynth}>
                运行综合净检
              </button>
            </section>
          )}

          {page === '用例台' && (
            <section className="panel">
              <h2>用例台</h2>
              <p className="muted">逐条或整批核对；结果以表格列出，不展示原始结构数据。</p>
              <div style={{ marginBottom: '0.75rem' }}>
                <button type="button" disabled={busy} onClick={runAllCases}>
                  整批跑用例
                </button>
              </div>
              <table>
                <thead>
                  <tr>
                    <th>编号</th>
                    <th>标题</th>
                    <th>期望</th>
                    <th>操作</th>
                    <th>最近结果</th>
                  </tr>
                </thead>
                <tbody>
                  {cases.map((c) => {
                    const hit = caseRows.find((x) => x.编号 === c.编号)
                    return (
                      <tr key={c.编号}>
                        <td>{c.编号}</td>
                        <td>
                          {c.标题}
                          <div className="muted">{c.说明}</div>
                        </td>
                        <td>{c.期望}</td>
                        <td>
                          <button type="button" className="secondary" disabled={busy} onClick={() => runCase(c.编号)}>
                            跑本条
                          </button>
                        </td>
                        <td>
                          {hit ? (
                            <Badge ok={!!hit.核对通过} text={hit.核对通过 ? '通过' : '未过'} />
                          ) : (
                            '—'
                          )}
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </section>
          )}

          {page === '运行摘要' && (
            <section className="panel">
              <h2>运行摘要</h2>
              <p className="muted">纯文本摘要，便于核对与录屏；不含原始结构数据堆砌。</p>
              <button type="button" disabled={busy} onClick={doExport}>
                重新导出
              </button>
              <div className="export-box" style={{ marginTop: '0.75rem' }}>
                {exportText || '尚未导出。点击「导出运行摘要」。'}
              </div>
            </section>
          )}
        </div>
      </div>
    </div>
  )
}

import { useState } from 'react';
import { BarChart, Bar, XAxis, YAxis, Tooltip, ResponsiveContainer, CartesianGrid } from 'recharts';
import { api } from '../api';
import { AI_FEATURES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon, Kpi, ChartTip, axisTick, shortTick } from '../components/ui';
import { toman, num, fa, ago, parseMoney, jdate } from '../lib/format';

export default function Ai() {
  const { data, error } = useQuery(() => api.ai(), []);
  const [addP, setAddP] = useState(false);
  const [model, setModel] = useState<any>(null);
  const [test, setTest] = useState(false);
  const [cap, setCap] = useState<{ monthlyCap: string; alertAt: string } | null>(null);
  const act = useAction();
  if (error) return <div className="card bad">{error}</div>;
  if (!data) return <Skel h={400} />;
  const enabledProv = new Set(data.providers.filter((p) => p.enabled).map((p) => p.id));
  const usable = data.models.filter((m) => enabledProv.has(m.provider));
  const days = Object.entries(data.days).sort().map(([d, v]) => ({ d: jdate(new Date(d + 'T12:00:00').getTime()).slice(5), v: Math.round(v) }));
  const capPct = data.settings.monthlyCap ? (data.spent / data.settings.monthlyCap) * 100 : 0;
  return (
    <>
      <div className="top">
        <div><h1>هوش مصنوعی</h1><div className="sub small">سرویس‌دهنده‌ها، مدل‌ها و هزینه‌ی این ماه</div></div>
        <button className="btn" disabled={!usable.length} onClick={() => setTest(true)}>آزمایش مدل</button>
      </div>
      <div className="grid kpis">
        <Kpi label="هزینه‌ی این ماه" value={Math.round(data.spent)} hero />
        <Kpi label="پیش‌بینی تا آخر ماه" value={Math.round(data.forecast)} hint={data.settings.monthlyCap ? `سقف: ${toman(data.settings.monthlyCap)}` : undefined} />
        <Kpi label="پیام‌های این ماه" value={num(data.msgs)} unit="پیام" />
        <Kpi label="میانگین هزینه هر پیام" value={data.msgs ? Math.round(data.spent / data.msgs) : 0} />
      </div>
      {data.settings.monthlyCap > 0 && capPct >= data.settings.alertAt && <div className="card bad row"><Icon.alert /> {fa(Math.round(capPct))}٪ سقف ماهانه مصرف شده</div>}

      <div className="g2">
        <div className="card">
          <div className="cardhead"><h2>سرویس‌دهنده‌ها</h2><button className="btn sm pri" onClick={() => setAddP(true)}><Icon.plus /> افزودن کلید</button></div>
          {data.providers.map((p) => (
            <div key={p.id} className="list-item">
              <button className={'switch' + (p.enabled ? ' on' : '')} aria-label={p.name} onClick={() => act(() => api.toggleProvider(p.id))} />
              <div className="sp" style={{ minWidth: 0 }}><div className="b">{p.name}</div><div className="tiny sub mono ltr" style={{ textAlign: 'right' }}>{p.keyMasked}</div>{p.note && <div className="tiny sub">{p.note}</div>}</div>
              <span className="tiny sub">{ago(p.addedAt)}</span>
              <button className="btn sm" onClick={() => confirm(`کلید ${p.name} حذف بشه؟`) && act(() => api.removeProvider(p.id), 'حذف شد')}>حذف</button>
            </div>
          ))}
          {!data.providers.length && <div className="empty">هنوز کلیدی اضافه نشده. کلیدها رمزنگاری‌شده روی سرور ذخیره می‌شن و دیگه کامل نمایش داده نمی‌شن.</div>}
        </div>
        <div className="card">
          <div className="cardhead"><h2>هزینه‌ی روزانه</h2></div>
          {days.length ? <ResponsiveContainer width="100%" height={220}><BarChart data={days}><CartesianGrid vertical={false} stroke="var(--line)" /><XAxis dataKey="d" tick={axisTick} /><YAxis tick={axisTick} tickFormatter={shortTick} width={44} orientation="right" /><Tooltip content={<ChartTip />} cursor={{ fill: "var(--hover)" }} /><Bar dataKey="v" fill="var(--brand)" radius={[4, 4, 0, 0]} /></BarChart></ResponsiveContainer> : <div className="empty">هنوز مصرفی ثبت نشده</div>}
        </div>
      </div>

      <div className="card flush">
        <div className="cardhead" style={{ padding: '14px 16px 0' }}><h2>کدوم قابلیت با کدوم مدل</h2></div>
        <div className="tw">
          <table className="t" style={{ minWidth: 640 }}>
            <thead><tr><th>قابلیت</th><th>مدل اصلی</th><th>مدل پشتیبان</th><th className="n">پیام</th><th className="n">هزینه</th></tr></thead>
            <tbody>{data.routes.map((r) => (
              <tr key={r.id}>
                <td className="b">{AI_FEATURES[r.id] ?? r.id}</td>
                {(['main', 'backup'] as const).map((f) => (
                  <td key={f}><select className="inp" style={{ minWidth: 150 }} value={r[f]} onChange={(e) => act(() => api.setRoute(r.id, f, e.target.value), 'ذخیره شد')}><option value="">{f === 'main' ? '— انتخاب —' : 'ندارد'}</option>{data.models.map((m) => <option key={m.id} value={m.id} disabled={!enabledProv.has(m.provider)}>{m.label}{enabledProv.has(m.provider) ? '' : ' (بدون کلید)'}</option>)}</select></td>
                ))}
                <td className="n">{num(data.byFeature[r.id]?.messages ?? 0)}</td>
                <td className="n">{toman(Math.round(data.byFeature[r.id]?.cost ?? 0))}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
        <div className="tiny sub" style={{ padding: '0 16px 12px' }}>اگه مدل اصلی خطا بده، برنامه خودکار سراغ پشتیبان می‌ره.</div>
      </div>

      <div className="g2">
        <div className="card">
          <div className="cardhead"><h2>مدل‌ها و قیمت</h2><button className="btn sm" onClick={() => setModel({ id: '', provider: data.providers[0]?.id ?? 'openai', label: '', inPrice: 0, outPrice: 0, isNew: true })}><Icon.plus /> مدل</button></div>
          <div className="tw"><table className="t">
            <thead><tr><th>مدل</th><th className="n">ورودی</th><th className="n">خروجی</th><th /></tr></thead>
            <tbody>{data.models.map((m) => (
              <tr key={m.id}><td><div className="b">{m.label}</div><div className="tiny sub ltr" style={{ textAlign: 'right' }}>{data.known[m.provider] ?? m.provider} · {m.id}</div></td><td className="n small">{toman(m.inPrice)}</td><td className="n small">{toman(m.outPrice)}</td><td><button className="btn sm" onClick={() => setModel(m)}>ویرایش</button></td></tr>
            ))}</tbody>
          </table></div>
          <div className="tiny sub">قیمت‌ها به تومان برای هر یک میلیون توکن؛ با تغییر دلار به‌روزشون کن.</div>
        </div>
        <div className="card col" style={{ gap: 10 }}>
          <h2>سقف هزینه</h2>
          {cap ? (
            <>
              <label className="field">سقف ماهانه (تومان، ۰ = بدون سقف)<input className="inp num" value={toman(parseMoney(cap.monthlyCap))} onChange={(e) => setCap({ ...cap, monthlyCap: e.target.value })} /></label>
              <label className="field">هشدار در چند درصد<input className="inp num" value={fa(cap.alertAt)} onChange={(e) => setCap({ ...cap, alertAt: String(parseMoney(e.target.value)) })} /></label>
              <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.saveAiSettings({ monthlyCap: parseMoney(cap.monthlyCap), alertAt: Math.min(100, +cap.alertAt || 80) }), 'ذخیره شد')) setCap(null); }}>ذخیره</button><button className="btn" onClick={() => setCap(null)}>انصراف</button></div>
            </>
          ) : (
            <>
              <div className="small">{data.settings.monthlyCap ? <>سقف: <b>{toman(data.settings.monthlyCap)}</b> تومان · هشدار در {fa(data.settings.alertAt)}٪</> : 'سقفی تعیین نشده'}</div>
              {data.settings.monthlyCap > 0 && <div className="bar"><i style={{ width: Math.min(100, capPct) + '%', background: capPct >= data.settings.alertAt ? 'var(--coral)' : 'var(--brand)' }} /></div>}
              <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setCap({ monthlyCap: String(data.settings.monthlyCap), alertAt: String(data.settings.alertAt) })}>تغییر</button>
              <div className="tiny sub">هشدار رسیدن به سقف توی گزارش روزانه‌ی ربات هم میاد.</div>
            </>
          )}
          <h2 style={{ marginTop: 8 }}>پرمصرف‌ترین کاربرها</h2>
          {data.top.length ? data.top.map((u) => <div key={u.userId} className="row small"><span className="sp ltr" style={{ textAlign: 'right' }}>{fa(u.phone)}</span><b>{num(u.n)}</b> پیام</div>) : <div className="tiny sub">هنوز مصرفی نیست</div>}
        </div>
      </div>
      {addP && <AddProvider known={data.known} onClose={() => setAddP(false)} />}
      {model && <EditModel m={model} known={data.known} onClose={() => setModel(null)} />}
      {test && <TestModel models={usable} onClose={() => setTest(false)} />}
    </>
  );
}

function AddProvider({ known, onClose }: { known: Record<string, string>; onClose: () => void }) {
  const [id, setId] = useState(Object.keys(known)[0]);
  const [key, setKey] = useState('');
  const [note, setNote] = useState('');
  const act = useAction();
  return (
    <Modal title="افزودن کلید API" onClose={onClose}>
      <label className="field">سرویس‌دهنده<select className="inp" value={id} onChange={(e) => setId(e.target.value)}>{Object.entries(known).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></label>
      <label className="field">کلید<input className="inp ltr mono" type="password" autoComplete="off" value={key} onChange={(e) => setKey(e.target.value)} placeholder="sk-…" /></label>
      <label className="field">یادداشت (اختیاری)<input className="inp" value={note} onChange={(e) => setNote(e.target.value)} placeholder="مثلاً اکانت اصلی" /></label>
      <div className="tiny sub">کلید رمزنگاری‌شده ذخیره می‌شه. اگه برای این سرویس قبلاً کلید داشتی، جایگزین می‌شه.</div>
      <div className="row"><button className="btn pri" disabled={key.trim().length < 10} onClick={async () => { if (await act(() => api.saveProvider({ id, key: key.trim(), note }), 'ذخیره شد')) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function EditModel({ m, known, onClose }: { m: any; known: Record<string, string>; onClose: () => void }) {
  const [v, setV] = useState({ ...m, inPrice: String(m.inPrice), outPrice: String(m.outPrice) });
  const act = useAction();
  return (
    <Modal title={m.isNew ? 'مدل جدید' : m.label} onClose={onClose}>
      <label className="field">سرویس‌دهنده<select className="inp" value={v.provider} onChange={(e) => setV({ ...v, provider: e.target.value })}>{Object.entries(known).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
      <label className="field">شناسه‌ی مدل (همونی که سرویس‌دهنده می‌گه)<input className="inp ltr mono" disabled={!m.isNew} value={v.id} onChange={(e) => setV({ ...v, id: e.target.value.trim() })} placeholder="gpt-4o-mini" /></label>
      <label className="field">نام نمایشی<input className="inp" value={v.label} onChange={(e) => setV({ ...v, label: e.target.value })} /></label>
      <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <label className="field">قیمت ورودی (تومان / ۱M توکن)<input className="inp num" value={toman(parseMoney(v.inPrice))} onChange={(e) => setV({ ...v, inPrice: e.target.value })} /></label>
        <label className="field">قیمت خروجی (تومان / ۱M توکن)<input className="inp num" value={toman(parseMoney(v.outPrice))} onChange={(e) => setV({ ...v, outPrice: e.target.value })} /></label>
      </div>
      <div className="row">
        <button className="btn pri" disabled={!v.id} onClick={async () => { if (await act(() => api.saveModel({ id: v.id, provider: v.provider, label: v.label || v.id, inPrice: parseMoney(v.inPrice), outPrice: parseMoney(v.outPrice) }), 'ذخیره شد')) onClose(); }}>ذخیره</button>
        {!m.isNew && <button className="btn" onClick={async () => { if (confirm('این مدل حذف بشه؟') && (await act(() => api.removeModel(m.id), 'حذف شد'))) onClose(); }}>حذف</button>}
        <button className="btn" onClick={onClose}>انصراف</button>
      </div>
    </Modal>
  );
}

function TestModel({ models, onClose }: { models: { id: string; label: string }[]; onClose: () => void }) {
  const [mid, setMid] = useState(models[0]?.id ?? '');
  const [prompt, setPrompt] = useState('سلام، قیمت این مانتو چنده؟');
  const [res, setRes] = useState<any>(null);
  const [busy, setBusy] = useState(false);
  return (
    <Modal title="آزمایش مدل" onClose={onClose}>
      <label className="field">مدل<select className="inp" value={mid} onChange={(e) => setMid(e.target.value)}>{models.map((m) => <option key={m.id} value={m.id}>{m.label}</option>)}</select></label>
      <label className="field">پیام<textarea className="inp" rows={3} value={prompt} onChange={(e) => setPrompt(e.target.value)} /></label>
      <button className="btn pri" disabled={busy || !prompt.trim()} onClick={async () => { setBusy(true); setRes(null); try { setRes(await api.testModel(mid, prompt)); } catch (e: any) { setRes({ err: e.message }); } setBusy(false); }}>{busy ? 'در حال ارسال…' : 'ارسال'}</button>
      {res && (res.err ? <div className="bad small">{res.err}</div> : <div className="card" style={{ background: 'var(--soft)' }}><div style={{ whiteSpace: 'pre-wrap' }}>{res.text}</div><div className="tiny sub" style={{ marginTop: 6 }}>{fa((res.ms / 1000).toFixed(1))} ثانیه · {num(res.in)} + {num(res.out)} توکن · حدود {toman(Math.round(res.cost))} تومان</div></div>)}
    </Modal>
  );
}

import { useState } from 'react';
import { BarChart, Bar, XAxis, YAxis, Tooltip, ResponsiveContainer, CartesianGrid } from 'recharts';
import { api } from '../api';
import { AI_FEATURES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { Modal, Skel, Icon, Kpi, ChartTip, axisTick, shortTick } from '../components/ui';
import { toman, num, fa, ago, parseMoney, jdate } from '../lib/format';

/** Voice → text routes take transcription models, «speak» takes voice models, the rest take chat models. */
const isStt = (id: string) => /transcri|whisper|stt/i.test(id);
const isTts = (id: string) => !isStt(id) && /eleven|tts|audio|speech|voice/i.test(id);
const fits = (route: string, id: string) => (route === 'voice' ? isStt(id) : route === 'speak' ? isTts(id) : !isStt(id) && !isTts(id));

const ms = (v: number) => (v ? fa((v / 1000).toFixed(1)) : '—');
const HEAR: Record<string, string> = { device: 'گوشی', server: 'سرور', typed: 'تایپ' };
const ANSWER: Record<string, string> = { local: 'خود برنامه', smart: 'هوش مصنوعی', action: 'انجام کار' };

/** The assistant's last answers: how long hearing, thinking and speaking took (seconds). */
function Turns({ turns }: { turns: NonNullable<import('../api/types').AiData['turns']> }) {
  const avg = (k: 'hearMs' | 'thinkMs' | 'voiceMs' | 'totalMs') => {
    const v = turns.map((t) => t[k]).filter((x) => x > 0);
    return v.length ? v.reduce((a, b) => a + b, 0) / v.length : 0;
  };
  return (
    <div className="card flush">
      <div className="cardhead" style={{ padding: '14px 16px 0' }}><h2>سرعت دستیار (۲۰ جواب آخر)</h2></div>
      {turns.length ? (
        <div className="tw">
          <table className="t" style={{ minWidth: 640 }}>
            <thead><tr><th>کی</th><th>شنیدن با</th><th>جواب از</th><th className="n">شنیدن</th><th className="n">فکر کردن</th><th className="n">ساخت صدا</th><th className="n">کل</th></tr></thead>
            <tbody>
              <tr className="b"><td>میانگین</td><td /><td /><td className="n">{ms(avg('hearMs'))}</td><td className="n">{ms(avg('thinkMs'))}</td><td className="n">{ms(avg('voiceMs'))}</td><td className="n">{ms(avg('totalMs'))}</td></tr>
              {turns.map((t, i) => (
                <tr key={i}><td className="tiny sub">{ago(t.at)}</td><td>{HEAR[t.hear] ?? t.hear}</td><td>{ANSWER[t.answer] ?? t.answer}</td><td className="n">{ms(t.hearMs)}</td><td className="n">{ms(t.thinkMs)}</td><td className="n">{ms(t.voiceMs)}</td><td className="n">{ms(t.totalMs)}</td></tr>
              ))}
            </tbody>
          </table>
        </div>
      ) : <div className="empty">هنوز جوابی ثبت نشده — از نسخه‌ی جدید برنامه پر می‌شه.</div>}
      <div className="tiny sub" style={{ padding: '0 16px 12px' }}>ثانیه. «شنیدن» از وقتی حرفت تموم شد تا وقتی متنش آماده شد؛ «فکر کردن» تا وقتی جواب آماده شد؛ «ساخت صدا» تا وقتی صدا شروع شد.</div>
    </div>
  );
}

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
                  <td key={f}><select className="inp" style={{ minWidth: 150 }} value={r[f]} onChange={(e) => act(() => api.setRoute(r.id, f, e.target.value), 'ذخیره شد')}><option value="">{f === 'main' ? '— انتخاب —' : 'ندارد'}</option>{data.models.filter((m) => fits(r.id, m.id) || m.id === r[f]).map((m) => <option key={m.id} value={m.id} disabled={!enabledProv.has(m.provider)}>{m.label}{enabledProv.has(m.provider) ? '' : ' (بدون کلید)'}{fits(r.id, m.id) ? '' : ' (مناسب این قابلیت نیست)'}</option>)}</select></td>
                ))}
                <td className="n">{num(data.byFeature[r.id]?.messages ?? 0)}</td>
                <td className="n">{toman(Math.round(data.byFeature[r.id]?.cost ?? 0))}</td>
              </tr>
            ))}</tbody>
          </table>
        </div>
        <div className="tiny sub" style={{ padding: '0 16px 12px' }}>اگه مدل اصلی خطا بده، برنامه خودکار سراغ پشتیبان می‌ره. هر قابلیت فقط مدل‌های مناسب خودش رو نشون می‌ده (ویس به متن: مدل‌های transcribe/whisper؛ صدا: مدل‌های صدا).</div>
      </div>

      <Turns turns={data.turns ?? []} />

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
          <PlanCaps caps={data.settings.planCaps ?? {}} monthlyCap={data.settings.monthlyCap} alertAt={data.settings.alertAt} />
          <h2 style={{ marginTop: 8 }}>پرهزینه‌ترین حساب‌ها (این ماه)</h2>
          {data.top.length ? data.top.map((u) => (
            <div key={u.userId} className="row small">
              <span className="sp ltr" style={{ textAlign: 'right' }}>{fa(u.phone)}</span>
              <span className="tiny sub">{num(u.n)} پیام</span>
              <b className="num">{toman(u.cost ?? 0)} ت</b>
              {(u.cap ?? 0) > 0 && <span className={'tiny ' + ((u.cost ?? 0) >= (u.cap ?? 0) ? 'bad' : 'sub')}>از {toman(u.cap ?? 0)}</span>}
            </div>
          )) : <div className="tiny sub">هنوز مصرفی نیست</div>}
        </div>
      </div>
      {addP && <AddProvider known={data.known} onClose={() => setAddP(false)} />}
      {model && <EditModel m={model} known={data.known} onClose={() => setModel(null)} />}
      {test && <TestModel models={usable} onClose={() => setTest(false)} />}
      <VoiceTest models={data.models} />
      <NestTools />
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

type NestTool = { id: string; name: string; enabled: boolean; daily: number; week: number; ok: number; ms: number };


/** Hear the assistant's voice with any model and voice name, then keep the one you like. */
function VoiceTest({ models }: { models: any[] }) {
  const act = useAction();
  const [model, setModel] = useState('');
  const [voice, setVoice] = useState('');
  const [text, setText] = useState('سلام! سه نفر منتظر جوابتن؛ سارا از همه بیشتر منتظر مونده. بگم براشون چی بنویسم؟');
  const [src, setSrc] = useState('');
  return (
    <div className="card">
      <div className="cardhead"><h2>تست صدای دستیار</h2></div>
      <div className="tiny sub" style={{ marginBottom: 10 }}>یه مدل صدا (مثلاً eleven_v4_turbo یا gpt-audio-1.5) رو انتخاب کن، اسم صدا رو اگه می‌دونی بنویس (خالی = پیش‌فرض)، گوش کن؛ اگه پسندیدی «همین باشه» رو بزن. بدون انتخاب، صدای قبلی (Nest) می‌مونه.</div>
      <div className="g2">
        <label className="field">مدل<select className="inp" value={model} onChange={(e) => setModel(e.target.value)}><option value="">صدای فعلی (Nest)</option>{models.filter((m) => /eleven|tts|audio|speech|voice/i.test(m.id) && !/transcri|whisper/i.test(m.id)).map((m) => <option key={m.id} value={m.id}>{m.label} · {m.id}</option>)}</select></label>
        <label className="field">اسم صدا (اختیاری)<input className="inp ltr" value={voice} onChange={(e) => setVoice(e.target.value)} placeholder="coral · Kore · …" /></label>
      </div>
      <label className="field">متن<textarea className="inp" rows={2} value={text} onChange={(e) => setText(e.target.value)} /></label>
      <div className="row" style={{ gap: 8, marginTop: 8 }}>
        <button className="btn" disabled={!text.trim()} onClick={() => setSrc(api.speakUrl(text, /[A-Za-z]/.test(text) && !/[\u0600-\u06FF]/.test(text) ? 'en' : 'fa', model, voice))}>پخش</button>
        <button className="btn pri" disabled={!model} onClick={() => act(() => api.voiceSave(model, voice), 'صدای دستیار ذخیره شد')}>همین باشه</button>
      </div>
      {src && <audio key={src} src={src} controls autoPlay style={{ width: '100%', marginTop: 10 }} />}
    </div>
  );
}

/** Free tools through Nest API: switch each on only after a good test here. */
function NestTools() {
  const { data, error } = useQuery(() => api.tools(), []) as any;
  const [tool, setTool] = useState('voice_text');
  const [file, setFile] = useState<File | null>(null);
  const [text, setText] = useState('');
  const [to, setTo] = useState('en');
  const [scale, setScale] = useState('2');
  const [busy, setBusy] = useState(false);
  const [res, setRes] = useState<{ ok: boolean; result: string; ms: number; code: string; raw?: string; preview?: string | null } | null>(null);
  const [before, setBefore] = useState('');
  const act = useAction();
  const [audio, setAudio] = useState('');
  if (error) return <div className="card bad">{error}</div>;
  if (!data) return <Skel h={200} />;
  const needsFile = tool !== 'translate' && tool !== 'speak';
  const accept = tool === 'voice_text' ? 'audio/*,.ogg,.oga,.opus,.m4a,.mp3,.wav' : 'image/*';
  const run = async () => {
    if (tool === 'speak') {
      setRes(null);
      setAudio(api.speakUrl(text, to === 'en' ? 'en' : 'fa'));
      return;
    }
    setAudio('');
    setBusy(true);
    setRes(null);
    try {
      let b64 = '';
      if (needsFile && file) {
        b64 = await new Promise<string>((ok, bad) => { const r = new FileReader(); r.onload = () => ok(String(r.result)); r.onerror = bad; r.readAsDataURL(file); });
      }
      setBefore(b64);
      setRes(await api.toolTest({ tool, data: b64, mime: file?.type ?? '', text, to, scale, language: tool === 'voice_text' ? 'fa' : '' }));
    } catch (e: any) {
      setRes({ ok: false, result: e.message, ms: 0, code: 'ERROR' });
    }
    setBusy(false);
  };
  return (
    <div className="card" style={{ marginTop: 16 }}>
      <div className="cardhead">
        <h2>ابزارهای رایگان (Nest API)</h2>
        <span className="tiny sub">اول اینجا امتحان کن؛ هر کدوم رو فقط وقتی نتیجه‌ش خوب بود روشن کن</span>
      </div>
      <table className="tbl">
        <thead><tr><th>ابزار</th><th>۷ روز اخیر</th><th>موفق</th><th>میانگین زمان</th><th>سقف روزانه‌ی هر کاربر</th><th>در برنامه</th></tr></thead>
        <tbody>
          {(data.tools as NestTool[]).map((t) => (
            <tr key={t.id}>
              <td>{t.name}</td>
              <td>{num(t.week)}</td>
              <td>{t.week ? fa(Math.round((t.ok / t.week) * 100)) + '٪' : '—'}</td>
              <td>{t.ms ? fa((t.ms / 1000).toFixed(1)) + ' ثانیه' : '—'}</td>
              <td>{num(t.daily)}</td>
              <td><button className={'switch' + (t.enabled ? ' on' : '')} aria-label={t.name} onClick={() => act(() => api.toolToggle(t.id), t.enabled ? 'خاموش شد' : 'روشن شد')} /></td>
            </tr>
          ))}
        </tbody>
      </table>
      <h3 style={{ margin: '18px 0 8px' }}>آزمایش</h3>
      <div className="row" style={{ flexWrap: 'wrap', gap: 8 }}>
        <select className="inp" value={tool} onChange={(e) => { setTool(e.target.value); setFile(null); setRes(null); setAudio(''); }}>
          {(data.tools as NestTool[]).map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
        </select>
        {needsFile ? (
          <input className="inp" type="file" accept={accept} onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
        ) : (
          <>
            <input className="inp" style={{ minWidth: 260 }} placeholder={tool === 'speak' ? 'متنی که دستیار بخونه' : 'متن برای ترجمه'} value={text} onChange={(e) => setText(e.target.value)} />
            {tool === 'speak' ? (
              <select className="inp" value={to === 'en' ? 'en' : 'fa'} onChange={(e) => setTo(e.target.value)}><option value="fa">صدای فارسی</option><option value="en">صدای انگلیسی</option></select>
            ) : (
              <select className="inp" value={to} onChange={(e) => setTo(e.target.value)}>
                <option value="en">به انگلیسی</option><option value="fa">به فارسی</option><option value="ar">به عربی</option><option value="tr">به ترکی</option>
              </select>
            )}
          </>
        )}
        {tool === 'upscale' && (
          <select className="inp" value={scale} onChange={(e) => setScale(e.target.value)}><option value="2">۲ برابر</option><option value="3">۳ برابر</option><option value="4">۴ برابر</option></select>
        )}
        <button className="btn pri" disabled={busy || (needsFile ? !file : !text.trim())} onClick={run}>{busy ? 'در حال انجام…' : 'امتحان کن'}</button>
      </div>
      {tool === 'speak' && audio && <audio controls autoPlay src={audio} style={{ marginTop: 12, width: '100%' }} />}
      {tool === 'voice_text' && <div className="tiny sub" style={{ marginTop: 6 }}>یه ویس فارسی (ogg، m4a، mp3 یا wav) بده تا دقت تشخیص فارسیش معلوم بشه.</div>}
      {res && (
        <div className={'card ' + (res.ok ? '' : 'bad')} style={{ marginTop: 12 }}>
          <div className="tiny sub">{res.ok ? 'موفق' : 'ناموفق'}{res.ms ? ' · ' + fa((res.ms / 1000).toFixed(1)) + ' ثانیه' : ''}{res.code ? ' · ' + res.code : ''}</div>
          {res.ok && /^https?:\/\//.test(res.result) ? (
            <div className="row" style={{ gap: 12, marginTop: 8, alignItems: 'flex-start' }}>
              {before && <img src={before} alt="قبل" style={{ maxWidth: 220, maxHeight: 220, borderRadius: 12, background: '#eee' }} />}
              {res.preview ? <img src={res.preview} alt="بعد" style={{ maxWidth: 220, maxHeight: 220, borderRadius: 12, background: 'repeating-conic-gradient(#ddd 0 25%, #fff 0 50%) 50% / 16px 16px' }} /> : <span className="tiny sub">پیش‌نمایش نیومد</span>}
              <a className="btn sm" href={res.result} target="_blank" rel="noreferrer">باز کردن نتیجه</a>
            </div>
          ) : (
            <div style={{ marginTop: 8, whiteSpace: 'pre-wrap', lineHeight: 1.8 }}>{res.result}</div>
          )}
          {res.raw && <details style={{ marginTop: 8 }}><summary className="tiny sub">جواب خام سرویس</summary><pre className="tiny" dir="ltr" style={{ whiteSpace: 'pre-wrap', wordBreak: 'break-all' }}>{res.raw}</pre></details>}
        </div>
      )}
    </div>
  );
}

const CAP_PLANS: [string, string][] = [['default', 'پیش‌فرض همه'], ['trial', 'دوره‌ی رایگان'], ['m3', 'پکیج ۳ ماهه'], ['m6', 'پکیج ۶ ماهه'], ['m12', 'پکیج ۱۲ ماهه']];

/** Monthly AI spend cap per package (Tomans per account); a single account can get its own from its page. */
function PlanCaps({ caps, monthlyCap, alertAt }: { caps: Record<string, number>; monthlyCap: number; alertAt: number }) {
  const [edit, setEdit] = useState<Record<string, string> | null>(null);
  const act = useAction();
  return (
    <div className="col" style={{ gap: 6, marginTop: 8 }}>
      <h2>سقف هر حساب در ماه</h2>
      {edit ? (
        <>
          {CAP_PLANS.map(([k, l]) => (
            <label key={k} className="field">{l} (تومان، خالی = بدون سقف)<input className="inp num" value={edit[k] ? toman(parseMoney(edit[k])) : ''} onChange={(e) => setEdit({ ...edit, [k]: e.target.value })} /></label>
          ))}
          <div className="row">
            <button className="btn pri" onClick={async () => {
              const planCaps: Record<string, number> = {};
              for (const [k] of CAP_PLANS) if (parseMoney(edit[k] ?? '') > 0) planCaps[k] = parseMoney(edit[k]);
              if (await act(() => api.saveAiSettings({ monthlyCap, alertAt, planCaps }), 'ذخیره شد')) setEdit(null);
            }}>ذخیره</button>
            <button className="btn" onClick={() => setEdit(null)}>انصراف</button>
          </div>
        </>
      ) : (
        <>
          {CAP_PLANS.map(([k, l]) => <div key={k} className="row small"><span className="sp">{l}</span><b className="num">{caps[k] ? toman(caps[k]) + ' ت' : '—'}</b></div>)}
          <button className="btn sm" style={{ alignSelf: 'flex-start' }} onClick={() => setEdit(Object.fromEntries(CAP_PLANS.map(([k]) => [k, caps[k] ? String(caps[k]) : ''])))}>تغییر</button>
          <div className="tiny sub">وقتی هزینه‌ی هوش مصنوعیِ یه حساب توی این ماه به سقفش برسه، دستیار و «/ai» براش تا ماه بعد متوقف می‌شه. برای یه حساب خاص، از صفحه‌ی همون کاربر سقف جدا بذار.</div>
        </>
      )}
    </div>
  );
}

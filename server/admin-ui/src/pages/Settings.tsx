import { useEffect, useState } from 'react';
import { api } from '../api';
import type { Settings as S } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Skel, Modal } from '../components/ui';
import type { ZernioLog } from '../api/types';
import { fa, ago, pct, en, jdate, jtime, num, parseMoney } from '../lib/format';

const pctIn = (v: number) => fa(String(Math.round(v * 1000) / 10));
const pctOut = (s: string) => (Number(en(s).replace(/[^\d.]/g, '')) || 0) / 100;

export default function Settings() {
  const { data } = useQuery(() => api.settings(), []);
  const [v, setV] = useState<S | null>(null);
  const [rates, setRates] = useState({ vat: '', gateway: '', bale: '', card: '' });
  const act = useAction();
  useEffect(() => {
    if (!data?.settings) return;
    setV(data.settings);
    setRates({ vat: pctIn(data.settings.vat_rate), gateway: pctIn(data.settings.fee_gateway), bale: pctIn(data.settings.fee_bale), card: pctIn(data.settings.fee_card) });
  }, [data]);
  if (!data || !v) return <><h1>تنظیمات</h1><Skel h={300} /></>;
  const s = data.settings;

  return (
    <>
      <div className="top"><div><h1>تنظیمات</h1><div className="sub small">هر تغییری این‌جا فوراً روی برنامه و صفحه‌ی پرداخت اعمال می‌شه و در گزارش تغییرات ثبت می‌شه</div></div></div>

      <div className="split">
        <div className="col">
          <div className="card">
            <h2 style={{ marginBottom: 10 }}>برنامه</h2>
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.signups_open ? ' on' : '')} onClick={() => { const n = !v.signups_open; setV({ ...v, signups_open: n }); act(() => api.saveSettings({ signups_open: n }), n ? 'روشن شد' : 'خاموش شد'); }} aria-label="ثبت‌نام" /> ثبت‌نام کاربر جدید باز باشه</label>
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.web_sales ? ' on' : '')} onClick={() => { const n = !v.web_sales; setV({ ...v, web_sales: n }); act(() => api.saveSettings({ web_sales: n }), n ? 'روشن شد' : 'خاموش شد'); }} aria-label="فروش از سایت" /> فروش از سایت inzo.chat <span className="tiny sub">(خاموش = دکمه‌های قیمت سایت «خبرم کن» می‌مونن)</span></label>
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.review_demo ? ' on' : '')} onClick={() => { const n = !v.review_demo; setV({ ...v, review_demo: n }); act(() => api.saveSettings({ review_demo: n }), n ? 'روشن شد' : 'خاموش شد'); }} aria-label="حساب بازبین" /> فروشگاه نمونه برای حساب بازبین اپل/گوگل (<span className="ltr num">{fa(s.review_phone)}</span>)</label>
            <label className="field">هر شماره حداکثر روی چند دستگاه وارد بشه<input className="inp num" type="number" min={1} max={20} style={{ maxWidth: 100 }} value={v.max_devices ?? 3} onChange={(e) => setV({ ...v, max_devices: Math.max(1, Math.min(20, Number(e.target.value) || 1)) })} /><span className="tiny sub">برای هر کاربر جدا هم از صفحه‌ی خودش قابل تغییره</span></label>
            <label className="field">کمترین نسخه‌ی مجاز برنامه<input className="inp ltr" style={{ maxWidth: 160 }} value={v.min_version} onChange={(e) => setV({ ...v, min_version: e.target.value })} /></label>
            <label className="field">پیام اطلاع‌رسانی داخل برنامه (خالی = بدون پیام)<textarea className="inp" rows={3} value={v.notice} onChange={(e) => setV({ ...v, notice: e.target.value })} /></label>
            <div className="row" style={{ marginTop: 8 }}><button className="btn pri" onClick={() => act(() => api.saveSettings({ signups_open: v.signups_open, review_demo: v.review_demo, web_sales: v.web_sales, min_version: v.min_version, notice: v.notice, max_devices: v.max_devices ?? 3 }), 'ذخیره شد')}>ذخیره</button></div>
          </div>

          <div className="card">
            <h2 style={{ marginBottom: 4 }}>نرخ‌های حسابداری</h2>
            <div className="small sub" style={{ marginBottom: 8 }}>درصد. مالیات داخل قیمت حساب می‌شه. با قرارداد واقعی‌ات چک کن.</div>
            <div className="grid" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
              <label className="field">مالیات بر ارزش افزوده ٪<input className="inp num" value={rates.vat} onChange={(e) => setRates({ ...rates, vat: e.target.value })} /></label>
              <label className="field">کارمزد درگاه بانکی ٪<input className="inp num" value={rates.gateway} onChange={(e) => setRates({ ...rates, gateway: e.target.value })} /></label>
              <label className="field">کارمزد بله‌پی ٪<input className="inp num" value={rates.bale} onChange={(e) => setRates({ ...rates, bale: e.target.value })} /></label>
              <label className="field">کارمزد کارت‌به‌کارت / دستی ٪<input className="inp num" value={rates.card} onChange={(e) => setRates({ ...rates, card: e.target.value })} /></label>
            </div>
            <div className="row" style={{ marginTop: 8 }}><button className="btn pri" onClick={() => act(() => api.saveSettings({ vat_rate: pctOut(rates.vat), fee_gateway: pctOut(rates.gateway), fee_bale: pctOut(rates.bale), fee_card: pctOut(rates.card) }), 'نرخ‌ها ذخیره شد')}>ذخیره‌ی نرخ‌ها</button></div>
          </div>
        </div>

        <div className="col">
          <div className="card">
            <h2 style={{ marginBottom: 8 }}>وضعیت سرور</h2>
            {[
              ['پیامک ورود', s.sms === 'log' ? <span className="pill p-warn">حالت تست — پیامک نمی‌ره</span> : <span className="pill p-good">{s.sms}</span>],
              [s.gateway === 'zibal' ? 'زیبال' : 'زرین‌پال', s.zarinpal === 'live' ? <span className="pill p-good">واقعی</span> : s.zarinpal === 'sandbox' ? <span className="pill p-warn">آزمایشی (sandbox)</span> : <span className="pill p-bad">مرچنت‌کد وارد نشده</span>],
              ['بله‌پی (کیف پول بله)', s.bale === 'live' ? <span className="pill p-good">واقعی</span> : s.bale === 'test' ? <span className="pill p-warn">آزمایشی — پولی جابه‌جا نمی‌شه</span> : <span className="pill p-bad">ربات بله وارد نشده</span>],
              ...(s.bale && s.bale !== 'missing' ? [['ربات پرداخت بله', <span className="row" style={{ gap: 6 }}>
                <span className="ltr small">@{s.bale_bot}</span>
                {s.bale_hook ? <span className="pill p-good">وصل</span> : <span className="pill p-warn">وب‌هوک ثبت نشده</span>}
                <button className="btn sm pri" onClick={() => act(async () => { const r = await api.baleWebhook(); if (!r.ok) throw new Error(r.error || 'ثبت نشد'); if (r.note) window.alert('وب‌هوک بله ثبت شد\n\n' + r.note.split(' — ').join('\n')); }, 'ثبت شد')}>{s.bale_hook ? 'ثبت دوباره' : 'ثبت وب‌هوک'}</button>
              </span>] as const] : []),
              ['نسخه‌ی PHP', <span className="ltr">{s.php}</span>],
              ['مالیات فعلی', pct(s.vat_rate * 100)],
            ].map(([k, val], i) => <div key={i} className="row small" style={{ padding: '7px 0', borderBottom: '1px solid var(--line)' }}><span className="sp sub">{k}</span>{val}</div>)}
            <div className="tiny sub" style={{ marginTop: 8 }}>پیامک و درگاه از فایل config.php روی هاست تنظیم می‌شن (رمزها فقط اون‌جان).</div>
          </div>

          <Alerts />
          <Social />
          <Backups />

          <div className="card">
            <h2 style={{ marginBottom: 4 }}>کدهای ورود اخیر</h2>
            <div className="small sub" style={{ marginBottom: 8 }}>{data.smsLog ? 'تا وقتی پیامک وصل نیست، کد هر شماره این‌جا دیده می‌شه.' : 'کدها با پیامک می‌رن و این‌جا نشون داده نمی‌شن.'}</div>
            {data.codes.length === 0 && <div className="small mute">هنوز درخواستی نیست.</div>}
            {data.codes.slice(0, 15).map((c, i) => (
              <div key={i} className="row small" style={{ padding: '6px 0', borderBottom: '1px solid var(--line)' }}>
                <span className="ltr num sp" style={{ textAlign: 'right' }}>{fa(c.phone)}</span>
                <b className="ltr num" style={{ letterSpacing: 2 }}>{c.code ? fa(c.code) : '•••••'}</b>
                <span className={'pill ' + (c.used ? 'p-good' : c.expired ? 'p-mute' : 'p-warn')}>{c.used ? 'استفاده شد' : c.expired ? 'منقضی' : 'معتبر'}</span>
                <span className="tiny sub" style={{ width: 80 }}>{ago(c.at)}</span>
              </div>
            ))}
          </div>
        </div>
      </div>
    </>
  );
}

function Backups() {
  const { data } = useQuery(() => api.backups(), []);
  const act = useAction();
  if (!data) return <Skel h={200} />;
  const cronOk = !!data.cron && Date.now() - data.cron < 3 * 3600e3;
  return (
    <>
      <div className="card">
        <h2 style={{ marginBottom: 6 }}>کارهای خودکار</h2>
        <div className="row small" style={{ padding: '6px 0' }}><span className="dot" style={{ background: cronOk ? 'var(--good)' : 'var(--bad)' }} /><span className="sp">کرون‌جاب (هر ساعت)</span><span className="sub">{data.cron ? ago(data.cron) : 'هنوز اجرا نشده'}</span></div>
        {!cronOk && <div className="tiny bad" style={{ marginBottom: 6 }}>یادآورهای پیامکی، گزارش روزانه و پشتیبان‌گیری خودکار به کرون‌جاب وابسته‌ان. توی cPanel › Cron Jobs اضافه‌اش کن.</div>}
        <div className="row small" style={{ padding: '6px 0', borderTop: '1px solid var(--line)' }}>
          <button className={'switch' + (data.report.on ? ' on' : '')} aria-label="گزارش روزانه" disabled={!data.report.configured} onClick={() => act(() => api.reportFlag(!data.report.on))} />
          <span className="sp">گزارش روزانه ساعت ۲۲ به {data.report.bot === 'bale' ? 'بله' : 'تلگرام'}</span>
          <button className="btn sm" disabled={!data.report.configured} onClick={() => act(() => api.reportTest(), 'گزارش فرستاده شد')}>ارسال آزمایشی</button>
        </div>
        {!data.report.configured && <div className="tiny sub">برای فعال شدن، توکن ربات و chat id رو در config.php وارد کن.</div>}
      </div>
      <div className="card">
        <div className="cardhead"><h2>پشتیبان دیتابیس</h2><button className="btn sm pri" onClick={() => act(() => api.backupNow(), 'پشتیبان گرفته شد')}>الان بگیر</button></div>
        <div className="small sub" style={{ marginBottom: 6 }}>هر هفته خودکار؛ ۸ نسخه‌ی آخر نگه داشته می‌شه. هر چند وقت یک‌بار یه نسخه رو دانلود کن و جای دیگه هم نگه دار.</div>
        {!data.list.length && <div className="small mute">هنوز پشتیبانی گرفته نشده.</div>}
        {data.list.map((b) => (
          <div key={b.name} className="row small" style={{ padding: '6px 0', borderBottom: '1px solid var(--line)' }}>
            <span className="sp num">{jdate(b.at)} · {jtime(b.at)}</span>
            <span className="tiny sub num">{fa((b.size / 1024).toFixed(0))} KB</span>
            <a className="btn sm" href={api.backupUrl(b.name)} download>دانلود</a>
          </div>
        ))}
      </div>
    </>
  );
}

/** Telegram alert per sale, and SMS credit with a low-credit warning. */
function Alerts() {
  const { data } = useQuery(() => api.settings(), []);
  const { data: credit } = useQuery(() => api.raw().then((d) => d.smsCredit ?? null), []);
  const [low, setLow] = useState<string | null>(null);
  const act = useAction();
  if (!data) return <Skel h={160} />;
  const s = data.settings;
  return (
    <div className="card">
      <h2 style={{ marginBottom: 6 }}>هشدارها</h2>
      <div className="row small" style={{ padding: '6px 0' }}>
        <button className={'switch' + (s.sale_alert ? ' on' : '')} aria-label="خبر هر فروش" disabled={!s.report} onClick={() => act(() => api.saveSettings({ sale_alert: !s.sale_alert }), s.sale_alert ? 'خاموش شد' : 'روشن شد')} />
        <span className="sp">خبر فوری هر فروش توی ربات گزارش</span>
      </div>
      {!s.report && <div className="tiny sub">اول ربات گزارش رو در config.php وصل کن.</div>}
      <div style={{ borderTop: '1px solid var(--line)', marginTop: 6, paddingTop: 10 }}>
        <div className="row small">
          <span className="sp">اعتبار پیامک</span>
          {s.sms === 'log' ? <span className="mute">پیامک هنوز وصل نیست</span> : credit ? <b className="num">{num(credit.value)} <span className="sub">{credit.unit}</span></b> : <span className="mute">نامشخص</span>}
          {s.sms !== 'log' && <button className="btn sm ghost" onClick={() => act(() => api.smsCredit(), 'به‌روز شد')}>تازه کن</button>}
        </div>
        <label className="row small" style={{ marginTop: 8 }}>
          <span className="sp">هشدار وقتی کمتر از</span>
          <input className="inp num" style={{ width: 110, height: 34, textAlign: 'center' }} value={low ?? (s.sms_low ? num(s.sms_low) : '')} placeholder="خاموش" onChange={(e) => setLow(e.target.value)} />
          {low !== null && <button className="btn sm pri" onClick={async () => { if (await act(() => api.saveSettings({ sms_low: parseMoney(low) }), 'ذخیره شد')) setLow(null); }}>ذخیره</button>}
        </label>
        <div className="tiny sub" style={{ marginTop: 6 }}>روزی یک بار، وقتی اعتبار کمتر از این عدد بشه، ربات گزارش خبرت می‌کنه و داشبورد هم قرمز می‌شه. خالی یا صفر = خاموش.</div>
      </div>
    </div>
  );
}

/** Instagram & WhatsApp (Zernio): status, webhook, WhatsApp free-reply cap, what Zernio answered. */
function Social() {
  const [tick, setTick] = useState(0);
  const reload = () => setTick((t) => t + 1);
  const { data: z } = useQuery(() => api.zernio(), [tick]);
  const [cap, setCap] = useState<string | null>(null);
  const [log, setLog] = useState<ZernioLog[] | null>(null);
  const [open, setOpen] = useState<number | null>(null);
  const act = useAction();
  if (!z) return <Skel h={180} />;
  const row = (k: string, v: React.ReactNode) => <div className="row small" style={{ padding: '7px 0', borderBottom: '1px solid var(--line)' }}><span className="sp sub">{k}</span>{v}</div>;
  return (
    <div className="card">
      <h2 style={{ marginBottom: 6 }}>اینستاگرام و واتس‌اپ</h2>
      {row('کلید Zernio', z.ready ? <span className="pill p-good">وارد شده</span> : <span className="pill p-bad">در config.php خالیه</span>)}
      {row('وب‌هوک (پیام‌های تازه)', z.webhook ? <span className="pill p-good">ثبت شده</span> : <span className="pill p-warn">ثبت نشده</span>)}
      {row('پیج‌های اینستاگرام وصل', <b className="num">{num(z.instagram)}</b>)}
      {row('شماره‌های واتس‌اپ وصل', <b className="num">{num(z.whatsapp)}</b>)}
      {row('سرویس اتصال اینستاگرام', (
        <span className="row" style={{ gap: 6 }}>
          <span className="pill p-good">Zernio (فعال)</span>
          <span className="pill" title="به‌زودی">BoxAPI · به‌زودی</span>
          <span className="pill" title="بعد از تأیید متا">اپ اختصاصی Inzo · به‌زودی</span>
        </span>
      ))}
      {row('هزینه‌ی تقریبی Zernio در ماه', (() => {
        // 1–2 accounts free; then every account at its tier's price (3–10: $6 · 11–100: $3 · 101+: $1)
        const n = (z.instagram || 0) + (z.whatsapp || 0);
        const each = n <= 2 ? 0 : n <= 10 ? 6 : n <= 100 ? 3 : 1;
        return <span className="num">{each === 0 ? 'رایگان (تا ۲ اتصال)' : `${num(n)} اتصال × ${num(each)} دلار = ${num(n * each)} دلار`}</span>;
      })())}
      {row('رویدادهای ۲۴ ساعت اخیر', <span className="num">{num(z.events24h)}{z.lastEvent ? <span className="sub"> · آخری {ago(z.lastEvent)}</span> : null}</span>)}
      {row('خطاهای Zernio در ۲۴ ساعت', z.errors24h ? <span className="pill p-bad num">{num(z.errors24h)}</span> : <span className="pill p-good">بدون خطا</span>)}
      <div className="row" style={{ gap: 8, marginTop: 10, flexWrap: 'wrap' }}>
        <button className="btn sm pri" disabled={!z.ready} onClick={async () => {
          const ok = await act(async () => { const r = await api.zernioWebhook(); if (!r.ok) throw new Error(r.error || 'ثبت نشد'); }, 'ثبت شد');
          if (ok) reload();
        }}>{z.webhook ? 'به‌روزرسانی وب‌هوک' : 'ثبت وب‌هوک'}</button>
        <button className="btn sm ghost" onClick={async () => setLog(await api.zernioLog())}>پاسخ‌های اخیر Zernio</button>
      </div>
      <div style={{ borderTop: '1px solid var(--line)', marginTop: 12, paddingTop: 10 }}>
        <label className="row small">
          <span className="sp">سقف جواب رایگان واتس‌اپ (هر فروشگاه، در ماه)</span>
          <input className="inp num" style={{ width: 110, height: 34, textAlign: 'center' }} value={cap ?? num(z.waCap)} onChange={(e) => setCap(e.target.value)} />
          {cap !== null && <button className="btn sm pri" onClick={async () => { if (await act(() => api.zernioCap(parseMoney(cap)), 'ذخیره شد')) { setCap(null); reload(); } }}>ذخیره</button>}
        </label>
        <div className="tiny sub" style={{ marginTop: 6 }}>متا ماهی ۱٬۰۰۰ جواب برای هر شماره رایگان می‌ده؛ بعدش پولیه، پس اپ روی این عدد قفل می‌شه. این ماه کل: <span className="num">{num(z.waUsed)}</span></div>
        <div className="tiny sub" style={{ marginTop: 4 }}>روشن/خاموش کردن اینستاگرام و واتس‌اپ برای همه: صفحه‌ی «قابلیت‌ها».</div>
      </div>
      {log && (
        <Modal title="پاسخ‌های اخیر Zernio" onClose={() => { setLog(null); setOpen(null); }}>
          <div className="tiny sub" style={{ marginBottom: 8 }}>برای پیدا کردن مشکل‌ها؛ کلید API این‌جا نیست.</div>
          {log.length === 0 && <div className="mute small">هنوز چیزی نیست.</div>}
          {log.map((l) => (
            <div key={l.id} style={{ borderBottom: '1px solid var(--line)', padding: '6px 0' }}>
              <div className="row small" style={{ cursor: 'pointer' }} onClick={() => setOpen(open === l.id ? null : l.id)}>
                <span className={'pill ' + (l.status >= 400 || l.status === 0 ? 'p-bad' : 'p-good')}><span className="num">{l.status || '—'}</span></span>
                <span className="ltr mono sp" style={{ textAlign: 'left' }}>{l.method} {l.path}</span>
                <span className="tiny sub">{ago(l.at)}</span>
              </div>
              {open === l.id && <pre className="ltr mono tiny" style={{ whiteSpace: 'pre-wrap', wordBreak: 'break-all', background: 'var(--soft)', padding: 8, borderRadius: 10, marginTop: 6, maxHeight: 260, overflow: 'auto' }}>{l.body}</pre>}
            </div>
          ))}
        </Modal>
      )}
    </div>
  );
}

import { useEffect, useState } from 'react';
import { api } from '../api';
import type { Settings as S } from '../api/types';
import { useQuery, useAction } from '../lib/hooks';
import { Skel } from '../components/ui';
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
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.signups_open ? ' on' : '')} onClick={() => setV({ ...v, signups_open: !v.signups_open })} aria-label="ثبت‌نام" /> ثبت‌نام کاربر جدید باز باشه</label>
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.web_sales ? ' on' : '')} onClick={() => setV({ ...v, web_sales: !v.web_sales })} aria-label="فروش از سایت" /> فروش از سایت inzo.chat <span className="tiny sub">(خاموش = دکمه‌های قیمت سایت «خبرم کن» می‌مونن)</span></label>
            <label className="row small" style={{ padding: '6px 0' }}><button className={'switch' + (v.review_demo ? ' on' : '')} onClick={() => setV({ ...v, review_demo: !v.review_demo })} aria-label="حساب بازبین" /> فروشگاه نمونه برای حساب بازبین اپل/گوگل (<span className="ltr num">{fa(s.review_phone)}</span>)</label>
            <label className="field">کمترین نسخه‌ی مجاز برنامه<input className="inp ltr" style={{ maxWidth: 160 }} value={v.min_version} onChange={(e) => setV({ ...v, min_version: e.target.value })} /></label>
            <label className="field">پیام اطلاع‌رسانی داخل برنامه (خالی = بدون پیام)<textarea className="inp" rows={3} value={v.notice} onChange={(e) => setV({ ...v, notice: e.target.value })} /></label>
            <div className="row" style={{ marginTop: 8 }}><button className="btn pri" onClick={() => act(() => api.saveSettings({ signups_open: v.signups_open, review_demo: v.review_demo, web_sales: v.web_sales, min_version: v.min_version, notice: v.notice }), 'ذخیره شد')}>ذخیره</button></div>
          </div>

          <div className="card">
            <h2 style={{ marginBottom: 4 }}>نرخ‌های حسابداری</h2>
            <div className="small sub" style={{ marginBottom: 8 }}>درصد. مالیات داخل قیمت حساب می‌شه. با قرارداد واقعی‌ات چک کن.</div>
            <div className="grid" style={{ gridTemplateColumns: 'repeat(2, 1fr)' }}>
              <label className="field">مالیات بر ارزش افزوده ٪<input className="inp num" value={rates.vat} onChange={(e) => setRates({ ...rates, vat: e.target.value })} /></label>
              <label className="field">کارمزد زرین‌پال ٪<input className="inp num" value={rates.gateway} onChange={(e) => setRates({ ...rates, gateway: e.target.value })} /></label>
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
              ['زرین‌پال', s.zarinpal === 'live' ? <span className="pill p-good">واقعی</span> : s.zarinpal === 'sandbox' ? <span className="pill p-warn">آزمایشی (sandbox)</span> : <span className="pill p-bad">مرچنت‌کد وارد نشده</span>],
              ['نسخه‌ی PHP', <span className="ltr">{s.php}</span>],
              ['مالیات فعلی', pct(s.vat_rate * 100)],
            ].map(([k, val], i) => <div key={i} className="row small" style={{ padding: '7px 0', borderBottom: '1px solid var(--line)' }}><span className="sp sub">{k}</span>{val}</div>)}
            <div className="tiny sub" style={{ marginTop: 8 }}>پیامک و درگاه از فایل config.php روی هاست تنظیم می‌شن (رمزها فقط اون‌جان).</div>
          </div>

          <Alerts />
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

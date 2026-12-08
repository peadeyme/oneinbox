// Inzo's Telegram bot for users (0.51): connection, the latest APK, reminders, and broadcasts by device/version.
import { useEffect, useState } from 'react';
import { call } from '../api';
import type { Admin } from '../api/types';
import { useQuery, useAction, bump } from '../lib/hooks';
import { Kpi, Skel } from '../components/ui';
import { ago, fa, jdate, pct } from '../lib/format';

type Filters = { platform: '' | 'android' | 'ios' | 'windows'; below: string; sub: '' | 'active' | 'inactive'; mode: '' | 'business' | 'personal' };
const PLAT: Record<string, string> = { '': 'همه‌ی دستگاه‌ها', android: 'اندروید', ios: 'آیفون', windows: 'ویندوز' };
const SUB: Record<string, string> = { '': 'همه', active: 'با اشتراک فعال', inactive: 'بی‌اشتراک' };
const MODE: Record<string, string> = { '': 'همه', business: 'کسب‌وکار', personal: 'شخصی' };

export default function Bot({ me }: { me: Admin }) {
  const { data: d, error } = useQuery(() => call<any>('bot'), []);
  const act = useAction();
  const [apk, setApk] = useState<{ url: string; version: string; remind: boolean } | null>(null);
  const [f, setF] = useState<Filters>({ platform: 'android', below: '', sub: '', mode: '' });
  const [text, setText] = useState('');
  const [button, setButton] = useState('');
  const [url, setUrl] = useState('');
  const [count, setCount] = useState<number | null>(null);
  const [sending, setSending] = useState<{ id: number; total: number; sent: number; failed: number } | null>(null);
  useEffect(() => { if (d && !apk) setApk({ url: d.apk.url, version: d.apk.version, remind: d.remind }); }, [d]);
  useEffect(() => {
    let alive = true;
    const t = setTimeout(async () => { try { const r = await call<{ count: number }>('botPreview', { filters: f }); if (alive) setCount(r.count); } catch { if (alive) setCount(null); } }, 300);
    return () => { alive = false; clearTimeout(t); };
  }, [f.platform, f.below, f.sub, f.mode]);
  // a broadcast going out: keep sending batches while this page is open (the hourly cron finishes the rest)
  useEffect(() => {
    if (!sending) return;
    let stop = false;
    (async () => {
      while (!stop) {
        try {
          const r = await call<any>('botTick', { id: sending.id });
          setSending((s) => (s ? { ...s, sent: r.sent, failed: r.failed } : s));
          if (r.status !== 'sending') { bump(); setSending(null); break; }
        } catch { break; }
        await new Promise((ok) => setTimeout(ok, 1200));
      }
    })();
    return () => { stop = true; };
  }, [sending?.id]);
  if (error) return <div className="card bad">{error}</div>;
  if (!d) return <Skel h={300} />;
  const canSend = me.role === 'owner' || me.role === 'marketing';
  const useApk = () => { setButton('دانلود اینزو'); setUrl(d.apk.url); if (!text) setText(`📲 نسخه‌ی جدید اینزو${d.apk.version ? ' (' + d.apk.version + ')' : ''} اومد!\n\n• …\n• …\n\nبرای نصب، دکمه‌ی زیر رو بزن.`); };
  return (
    <>
      <div className="top"><div><h1>ربات تلگرام و آپدیت</h1><div className="sub small ltr" style={{ textAlign: 'right' }}>@{d.username}</div></div></div>
      {!d.ready && <div className="card small" style={{ borderColor: 'var(--warn, #b26b00)' }}>ربات هنوز تنظیم نشده. توکن @{d.username} رو در <span className="ltr">config.php</span> بذار: <span className="ltr mono">'user_bot_token' =&gt; '…'</span> — بعد اینجا «اتصال ربات» رو بزن.</div>}
      {d.ready && (!d.hook || !d.hook.set) && <div className="card small row" style={{ borderColor: 'var(--warn, #b26b00)', gap: 10 }}>
        <span className="sp">ربات هنوز به سرور وصل نیست{d.hook?.url ? ` (الان: ${d.hook.url})` : ''}.</span>
        {me.role === 'owner' && <button className="btn sm pri" onClick={() => act(() => call('botWebhook'), 'ربات وصل شد')}>اتصال ربات</button>}
      </div>}
      {d.hook?.lastError && <div className="card small bad">آخرین خطای تلگرام: <span className="ltr">{d.hook.lastError}</span> {d.hook.lastErrorAt && `(${ago(d.hook.lastErrorAt)})`}</div>}
      <div className="grid kpis">
        <Kpi label="وصل به ربات" value={fa(d.linked)} unit={`از ${fa(d.users)} کاربر · ${d.users ? pct((100 * d.linked) / d.users, 0) : '٪۰'}`} money={false} />
        <Kpi label="اندروید" value={fa(d.byPlatform.android)} unit="نفر در ربات" money={false} />
        <Kpi label="آیفون / ویندوز" value={`${fa(d.byPlatform.ios)} / ${fa(d.byPlatform.windows)}`} unit="نفر در ربات" money={false} />
        <Kpi label="ربات رو بستن" value={fa(d.blocked)} unit="نفر" money={false} />
      </div>

      {apk && <div className="card">
        <div className="cardhead"><h2>آخرین نسخه‌ی اندروید (APK)</h2></div>
        <div className="small sub" style={{ marginBottom: 8 }}>همین لینک توی ربات («دانلود اپ»)، صفحه‌ی دانلود سایت و پیام‌های آپدیت استفاده می‌شه. فایل APK رو روی هاست بذار (مثلاً <span className="ltr">inzochat.ir/dl/</span>) و لینکش رو اینجا بنویس.</div>
        <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
          <input className="inp ltr" style={{ flex: 3, minWidth: 260 }} placeholder="https://inzochat.ir/dl/inzo-0.51.apk" value={apk.url} disabled={me.role !== 'owner'} onChange={(e) => setApk({ ...apk, url: e.target.value })} />
          <input className="inp ltr" style={{ flex: 1, minWidth: 90 }} placeholder="0.51" value={apk.version} disabled={me.role !== 'owner'} onChange={(e) => setApk({ ...apk, version: e.target.value })} />
        </div>
        <label className="row small" style={{ gap: 8, margin: '10px 0' }}><input type="checkbox" checked={apk.remind} disabled={me.role !== 'owner'} onChange={(e) => setApk({ ...apk, remind: e.target.checked })} /> یادآوری خودکار تمدید اشتراک و سایت در ربات (۷، ۳ و ۱ روز قبل، بدون لینک خرید)</label>
        {me.role === 'owner' && <button className="btn pri" onClick={() => act(() => call('botSettings', { apkUrl: apk.url.trim(), apkVersion: apk.version.trim(), remind: apk.remind }), 'ذخیره شد')}>ذخیره</button>}
      </div>}

      {canSend && <div className="card">
        <div className="cardhead"><h2>ارسال پیام در ربات</h2></div>
        <div className="row" style={{ gap: 8, flexWrap: 'wrap', marginBottom: 10 }}>
          <select className="inp" value={f.platform} onChange={(e) => setF({ ...f, platform: e.target.value as Filters['platform'] })}>{Object.entries(PLAT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
          <input className="inp ltr" style={{ width: 150 }} placeholder="نسخه پایین‌تر از…" value={f.below} onChange={(e) => setF({ ...f, below: e.target.value.trim() })} />
          <select className="inp" value={f.sub} onChange={(e) => setF({ ...f, sub: e.target.value as Filters['sub'] })}>{Object.entries(SUB).map(([k, v]) => <option key={k} value={k}>اشتراک: {v}</option>)}</select>
          <select className="inp" value={f.mode} onChange={(e) => setF({ ...f, mode: e.target.value as Filters['mode'] })}>{Object.entries(MODE).map(([k, v]) => <option key={k} value={k}>حالت: {v}</option>)}</select>
          <span className="pill p-brand">{count === null ? '…' : `${fa(count)} نفر دریافت می‌کنن`}</span>
        </div>
        <div className="tiny sub" style={{ marginBottom: 8 }}>دستگاه و نسخه از آخرین ورودهای هر حساب به اپ تشخیص داده می‌شه. فقط کسایی که ربات رو استارت کردن پیام می‌گیرن.</div>
        <textarea className="inp" rows={6} maxLength={3500} value={text} onChange={(e) => setText(e.target.value)} placeholder="متن پیام" style={{ width: '100%' }} />
        <div className="row" style={{ gap: 8, flexWrap: 'wrap', margin: '8px 0' }}>
          <input className="inp" style={{ width: 170 }} placeholder="متن دکمه (اختیاری)" maxLength={40} value={button} onChange={(e) => setButton(e.target.value)} />
          <input className="inp ltr" style={{ flex: 1, minWidth: 240 }} placeholder="https://…" value={url} onChange={(e) => setUrl(e.target.value)} />
          {d.apk.url && <button className="btn sm" onClick={useApk}>پیام آپدیت با لینک APK</button>}
        </div>
        <div className="tiny sub" style={{ marginBottom: 10 }}>⚠️ لینک خرید یا پرداخت توی ربات نذار (قانون تلگرام: فروش داخل ربات فقط با Stars). اسم سایت رو بنویس، بدون لینک پرداخت.</div>
        {sending ? <div className="row small" style={{ gap: 10 }}><b>در حال ارسال…</b> {fa(sending.sent)} از {fa(sending.total)}{sending.failed > 0 && <span className="bad">({fa(sending.failed)} نرسید)</span>}
          <button className="btn sm" onClick={() => act(() => call('botStop', { id: sending.id }), 'متوقف شد').then(() => setSending(null))}>توقف</button></div>
          : <button className="btn pri" disabled={!d.ready || !text.trim() || !count} onClick={async () => {
            if (!confirm(`این پیام برای ${fa(count ?? 0)} نفر فرستاده بشه؟`)) return;
            try { const r = await call<any>('botSend', { text, button, url, filters: f }); setSending({ id: r.id, total: r.total, sent: 0, failed: 0 }); setText(''); }
            catch (e: any) { alert(e?.message ?? 'خطا'); }
          }}>ارسال</button>}
      </div>}

      <div className="card flush">
        <div className="cardhead" style={{ padding: '14px 16px 0' }}><h2>پیام‌های فرستاده‌شده</h2></div>
        {d.broadcasts.length === 0 ? <div className="empty small sub" style={{ padding: 16 }}>هنوز پیامی فرستاده نشده.</div> : (
          <div className="tw"><table className="t">
            <thead><tr><th>کی</th><th>متن</th><th>به</th><th>رسید</th><th>وضعیت</th></tr></thead>
            <tbody>{d.broadcasts.map((b: any) => (
              <tr key={b.id}>
                <td className="tiny">{jdate(b.at)}<div className="sub">{b.by}</div></td>
                <td className="small" style={{ maxWidth: 360, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{b.text}</td>
                <td className="tiny">{PLAT[b.filters?.platform ?? '']}{b.filters?.below ? ` · زیر ${b.filters.below}` : ''}{b.filters?.sub ? ` · ${SUB[b.filters.sub]}` : ''}{b.filters?.mode ? ` · ${MODE[b.filters.mode]}` : ''}</td>
                <td className="num small">{fa(b.sent)} / {fa(b.total)}{b.failed > 0 && <span className="bad"> ({fa(b.failed)}✕)</span>}</td>
                <td><span className={'pill ' + (b.status === 'done' ? 'p-good' : b.status === 'sending' ? 'p-warn' : 'p-mute')}>{b.status === 'done' ? 'تموم شد' : b.status === 'sending' ? 'در حال ارسال' : 'متوقف شد'}</span></td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
      </div>
    </>
  );
}

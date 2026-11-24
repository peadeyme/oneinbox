import { ResponsiveContainer, ComposedChart, Bar, Line, XAxis, YAxis, CartesianGrid, Tooltip } from 'recharts';
import { api } from '../api';
import type { Admin } from '../api/types';
import { useQuery } from '../lib/hooks';
import { Kpi, Delta, Skel, ChartTip, axisTick, shortTick, Icon } from '../components/ui';
import { toman, pct, num, fa, toJ, jdateLong, ago } from '../lib/format';
import { PLATFORMS, CHANNEL_NAMES } from '../api/config';

export default function Dashboard({ me, go }: { me: Admin; go: (p: any) => void }) {
  const { data: d, error } = useQuery(() => api.dashboard(), []);
  const { data: coh } = useQuery(() => api.cohorts(), []);
  if (error) return <><h1>داشبورد</h1><div className="card bad">{error}</div></>;
  if (!d) return <><h1>داشبورد</h1><div className="grid kpis">{Array.from({ length: 8 }, (_, i) => <Skel key={i} h={96} />)}</div><Skel h={320} /></>;

  const chart = d.rev.map((r) => { const j = toJ(r.day); return { label: `${fa(j.jd)}/${fa(j.jm)}`, gross: r.gross, signups: r.signups }; });
  const s = d.settings;
  const attention = [
    d.expiring && { t: `${num(d.expiring)} اشتراک در ۷ روز آینده تموم می‌شه`, sub: 'کاربران › تمدید نزدیک', go: 'users', tone: 'warn' },
    d.suspended && { t: `${num(d.suspended)} حساب معلقه`, sub: 'کاربران › معلق', go: 'users', tone: 'bad' },
    d.smsLog && { t: 'پیامک ورود هنوز وصل نشده', sub: 'کد ورود کاربرها فعلاً فقط در تنظیمات دیده می‌شه', go: me.pages.includes('settings') ? 'settings' : 'dashboard', tone: 'warn' },
    s && s.zarinpal !== 'live' && { t: s.zarinpal === 'missing' ? 'مرچنت‌کد زرین‌پال وارد نشده' : 'پرداخت در حالت آزمایشیه', sub: 'تو فایل config.php روی هاست', go: 'settings', tone: 'warn' },
    d.openTickets && { t: `${num(d.openTickets)} تیکت پشتیبانی بازه`, sub: 'پشتیبانی', go: 'support', tone: 'warn' },
    d.newCrashes && { t: `${num(d.newCrashes)} خطای جدید در برنامه`, sub: 'خطاهای برنامه — ۷ روز اخیر', go: 'crashes', tone: 'bad' },
    d.followupsTodo && { t: `${num(d.followupsTodo)} خرید ناتمام منتظر تماس`, sub: 'پیگیری خرید ناتمام', go: 'followups', tone: 'warn' },
    d.sharedDevices && { t: `${num(d.sharedDevices)} دستگاه با چند حساب رایگان`, sub: 'احتمال سوءاستفاده از دوره‌ی رایگان', go: 'users', tone: 'warn' },
    me.pages.includes('settings') && d.health && (!d.health.cron || Date.now() - d.health.cron > 3 * 3600e3) && { t: 'کرون‌جاب اجرا نمی‌شه', sub: 'یادآورها، گزارش روزانه و پشتیبان‌گیری کار نمی‌کنن', go: 'settings', tone: 'bad' },
    !me.twofa && { t: 'ورود دومرحله‌ای‌ات خاموشه', sub: 'روی اسمت پایین منو بزن', go: 'dashboard', tone: 'bad' },
  ].filter(Boolean) as { t: string; sub: string; go: string; tone: string }[];

  return (
    <>
      <div className="top"><div><h1>داشبورد</h1><div className="sub small">{jdateLong(Date.now())} · ۳۰ روز اخیر در مقایسه با ۳۰ روز قبلش</div></div></div>

      <div className="grid kpis">
        {d.money && <Kpi hero label="درآمد ماهانه‌ی تکرارشونده (MRR)" value={d.mrr} delta={<>سالانه: {toman(d.arr)}</>} hint="ارزش ماهانه‌ی پکیج‌های فعال، بدون مالیات" />}
        {d.money && <Kpi label="فروش ناخالص ۳۰ روز" value={d.m30.gross} delta={<Delta cur={d.m30.gross} prev={d.p30.gross} />} />}
        {d.money && <Kpi label="سود ۳۰ روز" value={d.m30.profit} delta={<Delta cur={d.m30.profit} prev={d.p30.profit} />} />}
        <Kpi label="اشتراک پولی فعال" value={num(d.active)} unit="کاربر" money={false} delta={<span className="sub">کل ثبت‌نام: {num(d.total)}</span>} />
        <Kpi label="در دوره‌ی رایگان" value={num(d.trial)} unit="کاربر" money={false} delta={<span className="sub">ثبت‌نام امروز: {num(d.signupsToday)}</span>} />
        <Kpi label="فعال در ۲۴ ساعت" value={num(d.active24)} unit="کاربر" money={false} delta={<span className="sub">حالت شخصی: {num(d.personal)}</span>} />
        {d.money && <Kpi label="خرید بعد از دوره‌ی رایگان" value={pct(d.conv * 100)} unit="" money={false} delta={<span className="sub">{num(d.funnel.paid)} از {num(d.funnel.signups)} نفر</span>} />}
        {d.money && <Kpi label="ریزش ماهانه" value={pct(d.churn * 100)} unit="" money={false} delta={<span className="sub">تمدید نکردن در ۳۰ روز اخیر</span>} />}
      </div>

      <div className="split">
        <div className="card">
          <div className="cardhead"><h2>{d.money ? 'فروش و ثبت‌نام روزانه' : 'ثبت‌نام روزانه'}</h2><div className="legend">{d.money && <span><i className="dot" style={{ background: 'var(--brand)' }} />فروش (تومان)</span>}<span><i className="dot" style={{ background: 'var(--coral)' }} />ثبت‌نام</span></div></div>
          <div style={{ height: 300 }}>
            <ResponsiveContainer>
              <ComposedChart data={chart} margin={{ top: 6, right: 0, left: 0, bottom: 0 }}>
                <CartesianGrid vertical={false} stroke="var(--line)" />
                <XAxis dataKey="label" tick={axisTick} tickLine={false} axisLine={false} interval={4} reversed />
                {d.money && <YAxis yAxisId="m" tick={axisTick} tickFormatter={shortTick} tickLine={false} axisLine={false} orientation="right" width={62} />}
                <YAxis yAxisId="c" tick={axisTick} tickLine={false} axisLine={false} orientation="left" width={30} tickFormatter={(v) => fa(v)} allowDecimals={false} />
                <Tooltip content={<ChartTip fmt={(v: number) => (v > 1000 ? toman(v) : num(v))} />} cursor={{ fill: 'var(--hover)' }} />
                {d.money && <Bar yAxisId="m" dataKey="gross" name="فروش" fill="var(--brand)" radius={[5, 5, 0, 0]} maxBarSize={18} />}
                <Line yAxisId="c" dataKey="signups" name="ثبت‌نام" stroke="var(--coral)" strokeWidth={2.2} dot={false} />
              </ComposedChart>
            </ResponsiveContainer>
          </div>
        </div>

        <div className="col">
          <div className="card">
            <div className="cardhead"><h2>نیاز به رسیدگی</h2></div>
            {attention.length === 0 && <div className="sub small">همه‌چیز مرتبه.</div>}
            {attention.map((a, i) => (
              <button key={i} className="list-item" style={{ width: '100%', background: 'none', border: 0, borderBottom: '1px solid var(--line)', cursor: 'pointer', textAlign: 'right', color: 'var(--ink)' }} onClick={() => go(a.go)}>
                <span className={a.tone} style={{ display: 'flex' }}><Icon.alert /></span>
                <span className="sp"><span className="b" style={{ display: 'block' }}>{a.t}</span><span className="small sub">{a.sub}</span></span>
                <span className="mute">‹</span>
              </button>
            ))}
          </div>
          <div className="card">
            <div className="cardhead"><h2>وضعیت</h2></div>
            {[
              ['سرور اصلی (API)', 'وصل', true],
              ['پیامک ورود', d.smsLog ? 'حالت تست' : 'فعال', !d.smsLog],
              ...(s ? [['درگاه زرین‌پال', s.zarinpal === 'live' ? 'واقعی' : s.zarinpal === 'sandbox' ? 'آزمایشی' : 'وصل نشده', s.zarinpal === 'live'] as const] : []),
              ...(d.health ? [['کرون‌جاب', d.health.cron ? ago(d.health.cron) : 'اجرا نشده', !!d.health.cron && Date.now() - d.health.cron < 3 * 3600e3] as const, ['آخرین پشتیبان', d.health.backup ? ago(d.health.backup) : 'هنوز نه', !!d.health.backup && Date.now() - d.health.backup < 8 * 86400e3] as const] : []),
              ['منقضی‌شده‌ها', `${num(d.expired)} کاربر`, true],
            ].map(([k, v, ok]) => (
              <div key={String(k)} className="row small" style={{ padding: '7px 0' }}><span className="dot" style={{ background: ok ? 'var(--good)' : 'var(--warn)' }} /><span className="sp">{k}</span><span className="sub">{v}</span></div>
            ))}
          </div>
        </div>
      </div>

      {(Object.keys(d.platforms).length > 0 || Object.keys(d.channels).length > 0) && (
        <div className="g2 grid">
          <Dist title="کاربران به تفکیک سیستم‌عامل" data={d.platforms} names={PLATFORMS} />
          <Dist title="پیام‌رسان‌های وصل‌شده" data={d.channels} names={CHANNEL_NAMES} />
        </div>
      )}

      {d.money && (
        <div className="card">
          <div className="cardhead">
            <div><h2>ماندگاری مشتری‌ها</h2><div className="small sub">از کسایی که در هر ماه ثبت‌نام کردن، چند درصد بعد از ۱، ۲، ۳… ماه هنوز پکیج پولی دارن</div></div>
          </div>
          {!coh ? <Skel h={200} /> : !coh.length ? <div className="empty">هنوز داده‌ای نیست.</div> : (
            <div className="tw">
              <table className="t heat" style={{ minWidth: 760, borderCollapse: 'separate', borderSpacing: 3 }}>
                <thead><tr><th>ماه ثبت‌نام</th><th>ثبت‌نام</th><th>خرید کردن</th>{Array.from({ length: 8 }, (_, i) => <th key={i} style={{ textAlign: 'center' }}>ماه {fa(i + 1)}</th>)}</tr></thead>
                <tbody>
                  {coh.map((r) => (
                    <tr key={r.label}>
                      <td style={{ textAlign: 'right' }} className="b">{r.label}</td>
                      <td className="num">{num(r.size)}</td>
                      <td className="num">{pct(r.paid * 100, 0)}</td>
                      {r.cells.map((c, i) => <td key={i} className="num" style={{ background: c == null ? 'transparent' : `color-mix(in srgb, var(--brand) ${Math.min(100, Math.round(8 + c * 230))}%, var(--card))`, color: c != null && c > 0.25 ? '#fff' : 'var(--ink)' }}>{c == null ? '' : pct(c * 100, 0)}</td>)}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </>
  );
}

function Dist({ title, data, names }: { title: string; data: Record<string, number>; names: Record<string, string> }) {
  const rows = Object.entries(data).sort((a, b) => b[1] - a[1]);
  const max = Math.max(1, ...rows.map((r) => r[1]));
  return (
    <div className="card">
      <div className="cardhead"><h2>{title}</h2></div>
      {!rows.length ? <div className="small sub">از نسخه‌ی بعدی برنامه پر می‌شه</div> : rows.map(([k, v]) => (
        <div key={k} style={{ padding: '6px 0' }}>
          <div className="row small"><span className="sp">{names[k] ?? k}</span><b className="num">{num(v)}</b></div>
          <div className="bar" style={{ marginTop: 4 }}><i style={{ width: (v / max) * 100 + '%' }} /></div>
        </div>
      ))}
    </div>
  );
}

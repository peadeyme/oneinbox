// Panel 0.5: growth & satisfaction · release · voice & AI cost · advanced money · connections & sites · stability
import { useMemo, useState, type ReactNode } from 'react';
import { readTable } from '../lib/export';
import { api, call } from '../api';
import type { Admin } from '../api/types';
import { PLATFORMS } from '../api/config';
import { useQuery, useAction, toast } from '../lib/hooks';
import { Kpi, Modal, Skel } from '../components/ui';
import { openUser } from '../lib/bus';
import { ago, fa, jdate, num, pct, toman, parseMoney, toJ, fromJ, MONTHS } from '../lib/format';
import { exportXlsx } from '../lib/export';

const post = (r: string, b: unknown = {}) => call(r, b);
const get = <T,>(r: string) => call<T>(r);

function Head({ title, sub, right }: { title: string; sub: string; right?: ReactNode }) {
  return <div className="top"><div><h1>{title}</h1><div className="sub small">{sub}</div></div>{right}</div>;
}
function Card({ title, right, children, flush }: { title: string; right?: ReactNode; children: ReactNode; flush?: boolean }) {
  return <div className={'card' + (flush ? ' flush' : '')}><div className="cardhead" style={flush ? { padding: '14px 16px 0' } : undefined}><h2>{title}</h2>{right}</div>{children}</div>;
}
function Bar({ value, max, color = 'var(--brand)' }: { value: number; max: number; color?: string }) {
  const w = max > 0 ? Math.max(2, Math.round((100 * value) / max)) : 0;
  return <div style={{ background: 'var(--line)', borderRadius: 6, height: 8, flex: 1 }}><div style={{ width: w + '%', background: color, height: 8, borderRadius: 6 }} /></div>;
}
function Seg<T extends string | number>({ value, onChange, items }: { value: T; onChange: (v: T) => void; items: [T, string][] }) {
  return <div className="seg">{items.map(([v, l]) => <button key={String(v)} className={value === v ? 'on' : ''} onClick={() => onChange(v)}>{l}</button>)}</div>;
}
const Err = ({ e }: { e?: string | null }) => (e ? <div className="card bad">{e}</div> : null);
const Empty = ({ text }: { text: string }) => <div className="empty small sub" style={{ padding: 16 }}>{text}</div>;

// ════════════════════════════ رشد و رضایت ════════════════════════════

const SETUP_STEPS: [string, string][] = [
  ['mode', 'حالت حساب (شخصی/کسب‌وکار)'], ['ig', 'وصل کردن اینستاگرام'], ['chats', 'تلگرام، واتس‌اپ، بله…'], ['shop', 'اطلاعات فروشگاه'],
  ['products', 'محصولات و موجودی'], ['facts', 'ارسال و آشنا کردن دستیار'], ['ready', 'همه‌ی مراحل تموم شد'],
];
const FEATURE_NAMES: Record<string, string> = {
  voice_typing: 'تایپ صوتی', invoice: 'فاکتور', radar: 'رادار فروش', assistant: 'دستیار', site: 'سایت‌ساز', enhance: 'بهترش کن', reports: 'گزارش‌ها',
  stock: 'انبار', templates: 'پاسخ آماده', campaign: 'پیام گروهی', waitlist: 'لیست انتظار', studio: 'استودیو', receipt: 'تشخیص رسید', handoff: 'سپردن به همکار',
};

export function Growth({ me }: { me: Admin }) {
  const [days, setDays] = useState(30);
  const [tab, setTab] = useState<'overview' | 'health' | 'segment' | 'reviews'>('overview');
  return (
    <>
      <Head title="رشد و رضایت" sub="راه‌اندازی، استفاده از قابلیت‌ها، کسایی که دارن می‌رن، نظرسنجی، پیام به یه گروه و نظرهای فروشگاه‌ها"
        right={<Seg value={tab} onChange={setTab} items={[['overview', 'نمای کلی'], ['health', 'سلامت مشتری'], ['segment', 'گروه‌ها و پیام'], ['reviews', 'نظرهای فروشگاه‌ها']]} />} />
      {tab === 'overview' && <GrowthOverview days={days} setDays={setDays} me={me} />}
      {tab === 'health' && <Health />}
      {tab === 'segment' && <Segments />}
      {tab === 'reviews' && <Reviews />}
    </>
  );
}

function GrowthOverview({ days, setDays, me }: { days: number; setDays: (n: number) => void; me: Admin }) {
  const { data: d, error } = useQuery(() => get<any>(`growth&days=${days}`), [days]);
  const act = useAction();
  const [every, setEvery] = useState<string>('');
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={400} />;
  const maxStep = Math.max(1, d.newUsers);
  const maxF = Math.max(1, ...d.features.map((f: any) => f.users));
  return (
    <>
      <div className="row"><Seg value={days} onChange={setDays} items={[[7, '۷ روز'], [30, '۳۰ روز'], [90, '۹۰ روز']]} /></div>
      <div className="grid kpis">
        <Kpi label="ثبت‌نام در این بازه" value={num(d.newUsers)} unit="" money={false} />
        <Kpi label="امتیاز رضایت (NPS)" value={d.nps.score === null ? '—' : fa(d.nps.score)} unit="" money={false} hint="از −۱۰۰ تا +۱۰۰؛ بالای ۳۰ خوبه" />
        <Kpi label="حالت شخصی" value={num(d.personal.personal)} unit="نفر" money={false} />
        <Kpi label="ارتقا از شخصی به کسب‌وکار" value={num(d.personal.upgraded)} unit="نفر" money={false} />
      </div>
      <Card title="قیف راه‌اندازی (۷ مرحله)" right={<span className="tiny sub">از {fa(d.newUsers)} ثبت‌نام این بازه</span>}>
        {SETUP_STEPS.map(([k, l], i) => {
          const n = d.steps[k] ?? 0;
          const prev = i === 0 ? d.newUsers : d.steps[SETUP_STEPS[i - 1][0]] ?? 0;
          const drop = prev > 0 ? Math.round((100 * (prev - n)) / prev) : 0;
          return (
            <div key={k} className="row small" style={{ padding: '6px 0' }}>
              <span style={{ width: 190 }}>{fa(i + 1)}. {l}</span><Bar value={n} max={maxStep} />
              <span className="num" style={{ width: 70, textAlign: 'left' }}>{num(n)}</span>
              <span className={'pill ' + (drop >= 40 ? 'p-bad' : drop >= 20 ? 'p-warn' : 'p-mute')} style={{ width: 90 }}>{i ? `ریزش ${pct(drop, 0)}` : '—'}</span>
            </div>
          );
        })}
        <div className="tiny sub">مرحله‌ای که بیشترین ریزش رو داره، جاییه که کاربرها رها می‌کنن. این آمار از نسخه‌ی ۰٫۴۷ به بعد جمع می‌شه.</div>
      </Card>
      <div className="split">
        <Card title="قابلیت‌ها واقعاً چقدر استفاده می‌شن">
          {d.features.length === 0 ? <Empty text="هنوز آماری نیومده." /> : d.features.map((f: any) => (
            <div key={f.key} className="row small" style={{ padding: '5px 0' }}>
              <span style={{ width: 130 }}>{FEATURE_NAMES[f.key] ?? f.key}</span><Bar value={f.users} max={maxF} color="var(--coral)" />
              <span className="num" style={{ width: 60, textAlign: 'left' }}>{num(f.users)} نفر</span><span className="tiny sub" style={{ width: 70 }}>{num(f.uses)} بار</span>
            </div>
          ))}
        </Card>
        <Card title="حالت شخصی">
          <div className="small">شخصی: <b>{num(d.personal.personal)}</b> · کسب‌وکار: <b>{num(d.personal.business)}</b></div>
          <div className="small" style={{ marginTop: 6 }}>مصرف سهم رایگان این ماه (همه‌ی شخصی‌ها):</div>
          <div className="small sub">هوش مصنوعی: {num(d.personal.aiUsed)} پیام (هر نفر {fa(d.personal.freeAi)}) · پاسخ آماده: {num(d.personal.replyUsed)} (هر نفر {fa(d.personal.freeReply)})</div>
        </Card>
      </div>
      <Card title="نظرسنجی رضایت (NPS)" right={me.role === 'owner' || me.role === 'marketing' ? (
        <div className="row small">هر <input className="inp num" style={{ width: 70 }} placeholder={fa(d.nps.every)} value={every} onChange={(e) => setEvery(e.target.value)} /> روز یک بار (۰ = خاموش)
          <button className="btn sm" onClick={() => act(() => post('npsSettings', { every: parseMoney(every) }), 'ذخیره شد')}>ذخیره</button></div>) : undefined}>
        <div className="small">{fa(d.nps.answers)} جواب · {fa(d.nps.promoters)} طرفدار (۹–۱۰) · {fa(d.nps.detractors)} ناراضی (۰–۶) · {fa(d.nps.skipped)} بار رد شد</div>
        <div className="col" style={{ marginTop: 8 }}>
          {d.nps.comments.length === 0 ? <Empty text="هنوز نظری نوشته نشده." /> : d.nps.comments.map((c: any, i: number) => (
            <div key={i} className="list-item small" style={{ cursor: 'pointer' }} onClick={() => openUser(c.userId)}>
              <span className={'pill ' + (c.score >= 9 ? 'p-good' : c.score <= 6 ? 'p-bad' : 'p-warn')}>{fa(c.score)}</span><span className="sp">{c.comment}</span><span className="tiny sub">{ago(c.at)}</span>
            </div>
          ))}
        </div>
      </Card>
    </>
  );
}

function Health() {
  const { data, error } = useQuery(() => get<any>('health'), []);
  const [f, setF] = useState<'risk' | 'watch' | 'all'>('risk');
  if (error) return <Err e={error} />;
  if (!data) return <Skel h={400} />;
  const rows = data.list.filter((x: any) => f === 'all' || (f === 'risk' ? x.score < 30 : x.score >= 30 && x.score < 60));
  return (
    <>
      <div className="grid kpis">
        <Kpi label="در خطر رفتن" value={num(data.buckets.risk)} unit="نفر" money={false} />
        <Kpi label="زیر نظر" value={num(data.buckets.watch)} unit="نفر" money={false} />
        <Kpi label="سالم" value={num(data.buckets.good)} unit="نفر" money={false} />
      </div>
      <Card flush title="امتیاز سلامت (۰ تا ۱۰۰)" right={<Seg value={f} onChange={setF} items={[['risk', 'در خطر'], ['watch', 'زیر نظر'], ['all', 'همه']]} />}>
        <div className="small sub" style={{ padding: '0 16px' }}>آخرین فعالیت (۴۰) + استفاده‌ی ۱۴ روز اخیر (۴۰) + فاصله تا پایان اشتراک (۲۰)</div>
        <div className="tw"><table className="t"><thead><tr><th>کاربر</th><th>پکیج</th><th className="n">امتیاز</th><th className="n">آخرین فعالیت</th><th className="n">استفاده</th><th className="n">روز مونده</th></tr></thead>
          <tbody>{rows.slice(0, 200).map((x: any) => (
            <tr key={x.id} style={{ cursor: 'pointer' }} onClick={() => openUser(x.id)}>
              <td className="ltr">{fa(x.phone)}</td><td>{x.plan}{x.mode === 'personal' ? ' (شخصی)' : ''}</td>
              <td className="n"><span className={'pill ' + (x.score < 30 ? 'p-bad' : x.score < 60 ? 'p-warn' : 'p-good')}>{fa(x.score)}</span></td>
              <td className="n">{x.seenDays >= 99 ? '—' : `${fa(x.seenDays)} روز پیش`}</td><td className="n">{num(x.use14)}</td><td className="n">{fa(x.daysLeft)}</td>
            </tr>))}</tbody></table></div>
      </Card>
    </>
  );
}

type SegmentT = { status: string; platform: string; mode: string; instagram: boolean; idleDays: string; endsInDays: string; tag: string };
function Segments() {
  const [s, setS] = useState<SegmentT>({ status: 'all', platform: '', mode: '', instagram: false, idleDays: '', endsInDays: '', tag: '' });
  const [prev, setPrev] = useState<{ count: number; sample: { id: string; phone: string }[] } | null>(null);
  const [m, setM] = useState({ title: '', body: '', link: '', days: '14' });
  const act = useAction();
  const seg = { ...s, idleDays: parseMoney(s.idleDays), endsInDays: parseMoney(s.endsInDays) };
  const set = (k: keyof SegmentT, v: any) => { setS({ ...s, [k]: v }); setPrev(null); };
  return (
    <div className="split">
      <Card title="ساختن گروه">
        <label className="field">وضعیت اشتراک<select className="inp" value={s.status} onChange={(e) => set('status', e.target.value)}>
          <option value="all">همه</option><option value="paid">پولی فعال</option><option value="trial">دوره‌ی رایگان</option><option value="expired">تموم‌شده</option></select></label>
        <label className="field">پلتفرم<select className="inp" value={s.platform} onChange={(e) => set('platform', e.target.value)}><option value="">همه</option>{Object.entries(PLATFORMS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
        <label className="field">حالت<select className="inp" value={s.mode} onChange={(e) => set('mode', e.target.value)}><option value="">همه</option><option value="business">کسب‌وکار</option><option value="personal">شخصی</option></select></label>
        <label className="row small"><input type="checkbox" checked={s.instagram} onChange={(e) => set('instagram', e.target.checked)} /> فقط کسایی که اینستاگرام وصل کردن</label>
        <label className="field">حداقل چند روزه سر نزدن (خالی = مهم نیست)<input className="inp num" value={s.idleDays} onChange={(e) => set('idleDays', e.target.value)} placeholder="۷" /></label>
        <label className="field">اشتراکشون تا چند روز دیگه تموم می‌شه<input className="inp num" value={s.endsInDays} onChange={(e) => set('endsInDays', e.target.value)} /></label>
        <label className="field">برچسب<input className="inp" value={s.tag} onChange={(e) => set('tag', e.target.value)} /></label>
        <button className="btn" onClick={async () => { try { setPrev(await post('segmentPreview', { segment: seg }) as any); } catch (e: any) { toast(e.message, true); } }}>چند نفرن؟</button>
        {prev && <div className="small" style={{ marginTop: 8 }}><b>{num(prev.count)}</b> نفر — {prev.sample.map((x) => fa(x.phone)).join('، ')}{prev.count > prev.sample.length ? '، …' : ''}</div>}
      </Card>
      <Card title="پیام داخل برنامه به همین گروه">
        <label className="field">عنوان<input className="inp" value={m.title} onChange={(e) => setM({ ...m, title: e.target.value })} /></label>
        <label className="field">متن<textarea className="inp" rows={5} value={m.body} onChange={(e) => setM({ ...m, body: e.target.value })} /></label>
        <label className="field">لینک (اختیاری)<input className="inp ltr" value={m.link} onChange={(e) => setM({ ...m, link: e.target.value })} placeholder="https://" /></label>
        <label className="field">تا چند روز نشون داده بشه<input className="inp num" value={m.days} onChange={(e) => setM({ ...m, days: e.target.value })} /></label>
        <button className="btn pri" disabled={!prev || prev.count === 0} onClick={() => {
          if (!confirm(`پیام برای ${fa(prev!.count)} نفر فرستاده بشه؟`)) return;
          act(() => post('segmentSend', { segment: seg, ...m, days: parseMoney(m.days) }), 'فرستاده شد');
        }}>بفرست</button>
        <div className="tiny sub">اول «چند نفرن؟» رو بزن. پیام فقط داخل برنامه دیده می‌شه (پیامک یا تبلیغ نیست).</div>
      </Card>
    </div>
  );
}

const STORES: Record<string, string> = { bazaar: 'کافه‌بازار', myket: 'مایکت', play: 'گوگل‌پلی', appstore: 'اپ‌استور' };
function Reviews() {
  const { data, error } = useQuery(() => get<any>('reviews'), []);
  const [edit, setEdit] = useState<any | null>(null);
  const [store, setStore] = useState<string>('all');
  const act = useAction();
  const list = (data?.list ?? []).filter((x: any) => store === 'all' || x.store === store);
  return (
    <>
      <div className="row"><Seg value={store} onChange={setStore} items={[['all', 'همه'], ...Object.entries(STORES)] as any} /><span className="sp" /><button className="btn pri" onClick={() => setEdit({ store: 'bazaar', body: '', author: '', rating: 5, reply: '' })}>+ نظر جدید</button></div>
      <div className="card small sub">فروشگاه‌ها برای خوندن خودکار نظرها کلید دسترسی جدا می‌خوان؛ فعلاً نظرها رو اینجا وارد یا کپی کن، جواب رو بنویس و بعد توی همون فروشگاه بذار. «جواب‌نداده»ها بالای لیست‌ان.</div>
      <Err e={error} />
      <div className="card flush">
        {!data ? <Skel h={200} /> : list.length === 0 ? <Empty text="نظری ثبت نشده." /> : [...list].sort((a: any, b: any) => Number(!!a.reply) - Number(!!b.reply)).map((x: any) => (
          <div key={x.id} className="list-item" style={{ padding: '12px 16px', alignItems: 'flex-start', cursor: 'pointer' }} onClick={() => setEdit(x)}>
            <span className="pill p-brand">{STORES[x.store]}</span>
            <div className="sp"><div className="small"><b>{x.author || 'بی‌نام'}</b> {x.rating ? '★'.repeat(x.rating) : ''} <span className="tiny sub">{jdate(x.at)}</span></div>
              <div className="small">{x.body}</div>{x.reply ? <div className="small sub">↩ {x.reply}</div> : <span className="pill p-warn">جواب نداده</span>}</div>
          </div>
        ))}
      </div>
      {edit && (
        <Modal title={edit.id ? 'نظر' : 'نظر جدید'} onClose={() => setEdit(null)}>
          <label className="field">فروشگاه<select className="inp" value={edit.store} onChange={(e) => setEdit({ ...edit, store: e.target.value })}>{Object.entries(STORES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label className="field">نویسنده<input className="inp" value={edit.author} onChange={(e) => setEdit({ ...edit, author: e.target.value })} /></label>
          <label className="field">امتیاز<select className="inp" value={edit.rating ?? ''} onChange={(e) => setEdit({ ...edit, rating: e.target.value ? +e.target.value : null })}><option value="">—</option>{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{'★'.repeat(n)}</option>)}</select></label>
          <label className="field">متن نظر<textarea className="inp" rows={4} value={edit.body} onChange={(e) => setEdit({ ...edit, body: e.target.value })} /></label>
          <label className="field">جواب ما<textarea className="inp" rows={3} value={edit.reply ?? ''} onChange={(e) => setEdit({ ...edit, reply: e.target.value })} /></label>
          <div className="row">
            <button className="btn pri" onClick={async () => { if (await act(() => post('reviewSave', edit), 'ذخیره شد')) setEdit(null); }}>ذخیره</button>
            {edit.id && <button className="btn" onClick={async () => { if (confirm('حذف بشه؟') && await act(() => post('reviewDel', { id: edit.id }), 'حذف شد')) setEdit(null); }}>حذف</button>}
          </div>
        </Modal>
      )}
    </>
  );
}

// ════════════════════════════ انتشار و نسخه‌ها ════════════════════════════

export function Release() {
  const { data: d, error } = useQuery(() => get<any>('release'), []);
  const act = useAction();
  const [min, setMin] = useState<any>(null);
  const [notice, setNotice] = useState<{ text: string; level: string } | null>(null);
  const [wn, setWn] = useState<any | null>(null);
  const [help, setHelp] = useState<any | null>(null);
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={400} />;
  const m = min ?? d.min;
  const nt = notice ?? { text: d.notice, level: d.noticeLevel };
  const byVer = d.versions.reduce((a: Record<string, number>, v: any) => ({ ...a, [`${v.platform}|${v.version}`]: v.users }), {});
  return (
    <>
      <Head title="انتشار و نسخه‌ها" sub="کمترین نسخه برای هر پلتفرم، انتشار تدریجی قابلیت‌ها، «چه خبر» بعد از آپدیت، راهنما و پیام اضطراری" />
      <Card title="پیام اضطراری بالای برنامه">
        <textarea className="inp" rows={2} value={nt.text} onChange={(e) => setNotice({ ...nt, text: e.target.value })} placeholder="مثلاً: سرور تا ساعت ۱۵ در حال به‌روزرسانیه" />
        <div className="row" style={{ marginTop: 8 }}>
          <Seg value={nt.level} onChange={(v) => setNotice({ ...nt, level: v })} items={[['info', 'اطلاع'], ['warn', 'هشدار'], ['down', 'قطعی']]} />
          <button className="btn pri" onClick={() => act(() => post('releaseSave', { notice: nt.text, noticeLevel: nt.level }), nt.text ? 'پیام گذاشته شد' : 'پیام برداشته شد')}>ذخیره</button>
          {nt.text && <button className="btn" onClick={() => { setNotice({ text: '', level: 'info' }); act(() => post('releaseSave', { notice: '', noticeLevel: 'info' }), 'پیام برداشته شد'); }}>بردار</button>}
        </div>
        <div className="tiny sub">با باز شدن دوباره‌ی برنامه (یا هر چند دقیقه) دیده می‌شه.</div>
      </Card>
      <Card title="کمترین نسخه‌ی مجاز">
        <div className="grid" style={{ gridTemplateColumns: 'repeat(auto-fit, minmax(170px, 1fr))' }}>
          {(['all', 'ios', 'android', 'windows'] as const).map((k) => (
            <label key={k} className="field">{k === 'all' ? 'همه' : PLATFORMS[k]}<input className="inp ltr" value={m[k]} onChange={(e) => setMin({ ...m, [k]: e.target.value })} placeholder={k === 'all' ? '0.20' : 'مثل همه'} /></label>
          ))}
        </div>
        <button className="btn pri" onClick={() => act(() => post('releaseSave', { min: m }), 'ذخیره شد')}>ذخیره</button>
        <div className="tiny sub">نسخه‌های قدیمی‌تر از این، صفحه‌ی «لطفاً آپدیت کن» می‌بینن. برای هر پلتفرم عدد بیشتر (از کلی یا خودش) حساب می‌شه.</div>
        <div className="chips" style={{ marginTop: 8 }}>{Object.entries(byVer).sort().reverse().slice(0, 18).map(([k, n]) => { const [p, v] = k.split('|'); return <span key={k} className="pill p-mute">{PLATFORMS[p] ?? p} <span className="ltr">{v}</span>: {fa(n as number)} نفر</span>; })}</div>
      </Card>
      <Card title="انتشار تدریجی قابلیت‌ها" flush>
        <div className="tiny sub" style={{ padding: '0 16px' }}>درصد دستگاه‌هایی که قابلیت براشون روشنه (هر دستگاه همیشه توی همون گروه می‌مونه). روشن/خاموش کلی و پلتفرم‌ها در «قابلیت‌های برنامه».</div>
        {d.features.map((f: any) => <PercentRow key={f.key} f={f} />)}
      </Card>
      <Card title="«چه خبر» بعد از آپدیت" right={<button className="btn sm pri" onClick={() => setWn({ version: '', title: '', body: '', platforms: ['ios', 'android', 'windows'], active: true })}>+ جدید</button>} flush>
        {d.whatsnew.length === 0 ? <Empty text="هنوز چیزی ننوشتی. بعد از آپدیت، برنامه تغییرهای نسخه‌های جدیدتر از قبلی رو یه بار نشون می‌ده." /> : d.whatsnew.map((w: any) => (
          <div key={w.id} className="list-item" style={{ padding: '10px 16px', cursor: 'pointer', opacity: w.active ? 1 : 0.5 }} onClick={() => setWn(w)}>
            <span className="pill p-brand ltr">{w.version}</span><div className="sp"><b className="small">{w.title}</b><div className="tiny sub">{w.body.slice(0, 120)}</div></div>
          </div>
        ))}
      </Card>
      <Card title="راهنما و سؤال‌های رایج (صفحه‌ی پشتیبانی برنامه)" right={<button className="btn sm pri" onClick={() => setHelp({ q: '', a: '', sort: 0, active: true })}>+ سؤال</button>} flush>
        {d.help.length === 0 ? <Empty text="خالیه؛ برنامه متن‌های پیش‌فرض خودش رو نشون می‌ده." /> : d.help.map((h: any) => (
          <div key={h.id} className="list-item" style={{ padding: '10px 16px', cursor: 'pointer', opacity: h.active ? 1 : 0.5 }} onClick={() => setHelp(h)}>
            <span className="tiny sub">{fa(h.sort)}</span><div className="sp"><b className="small">{h.q}</b><div className="tiny sub">{h.a.slice(0, 140)}</div></div>
          </div>
        ))}
      </Card>
      {wn && (
        <Modal title="چه خبر" onClose={() => setWn(null)}>
          <label className="field">نسخه<input className="inp ltr" value={wn.version} onChange={(e) => setWn({ ...wn, version: e.target.value })} placeholder="0.47.0" /></label>
          <label className="field">عنوان<input className="inp" value={wn.title} onChange={(e) => setWn({ ...wn, title: e.target.value })} /></label>
          <label className="field">متن (هر خط یه مورد)<textarea className="inp" rows={7} value={wn.body} onChange={(e) => setWn({ ...wn, body: e.target.value })} /></label>
          <div className="chips">{(['ios', 'android', 'windows'] as const).map((p) => <button key={p} className={'chip' + (wn.platforms.includes(p) ? ' on' : '')} onClick={() => setWn({ ...wn, platforms: wn.platforms.includes(p) ? wn.platforms.filter((x: string) => x !== p) : [...wn.platforms, p] })}>{PLATFORMS[p]}</button>)}</div>
          {wn.id && <label className="row small"><input type="checkbox" checked={wn.active} onChange={(e) => setWn({ ...wn, active: e.target.checked })} /> نمایش داده بشه</label>}
          <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => post('whatsnewSave', wn), 'ذخیره شد')) setWn(null); }}>ذخیره</button>
            {wn.id && <button className="btn" onClick={async () => { if (confirm('حذف بشه؟') && await act(() => post('whatsnewDel', { id: wn.id }), 'حذف شد')) setWn(null); }}>حذف</button>}</div>
        </Modal>
      )}
      {help && (
        <Modal title="سؤال رایج" onClose={() => setHelp(null)}>
          <label className="field">سؤال<input className="inp" value={help.q} onChange={(e) => setHelp({ ...help, q: e.target.value })} /></label>
          <label className="field">جواب<textarea className="inp" rows={6} value={help.a} onChange={(e) => setHelp({ ...help, a: e.target.value })} /></label>
          <label className="field">ترتیب<input className="inp num" value={help.sort} onChange={(e) => setHelp({ ...help, sort: parseMoney(e.target.value) })} /></label>
          {help.id && <label className="row small"><input type="checkbox" checked={help.active} onChange={(e) => setHelp({ ...help, active: e.target.checked })} /> نمایش داده بشه</label>}
          <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => post('helpSave', help), 'ذخیره شد')) setHelp(null); }}>ذخیره</button>
            {help.id && <button className="btn" onClick={async () => { if (confirm('حذف بشه؟') && await act(() => post('helpDel', { id: help.id }), 'حذف شد')) setHelp(null); }}>حذف</button>}</div>
        </Modal>
      )}
    </>
  );
}
function PercentRow({ f }: { f: any }) {
  const [p, setP] = useState<number>(f.percent);
  const act = useAction();
  return (
    <div className="list-item small" style={{ padding: '10px 16px' }}>
      <span className={'pill ' + (f.enabled ? 'p-good' : 'p-mute')}>{f.enabled ? 'روشن' : 'خاموش'}</span>
      <span style={{ width: 180 }}>{f.name}</span>
      <input type="range" min={0} max={100} step={5} value={p} onChange={(e) => setP(+e.target.value)} style={{ flex: 1 }} />
      <span className="num" style={{ width: 50 }}>{pct(p, 0)}</span>
      <button className="btn sm" disabled={p === f.percent} onClick={() => act(() => post('featurePercent', { key: f.key, percent: p }), 'ذخیره شد')}>ذخیره</button>
    </div>
  );
}

// ════════════════════════════ صدا و هزینه‌ی هوش مصنوعی ════════════════════════════

const ENGINE: Record<string, string> = { shenava: 'روی گوشی (شنوا)', phone: 'تشخیص خود گوشی', server: 'سرور', none: 'هیچ‌کدوم' };
const WHY: Record<string, string> = { mic: 'میکروفون آزاد نبود', model: 'مدل بارگذاری نشد', 'no-model': 'مدل دانلود نشده', downloading: 'در حال دانلود مدل', en: 'زبان انگلیسی' };
const AI_FEATURE: Record<string, string> = { assistant: 'دستیار', enhance: 'بهترش کن', chat: 'هوش مصنوعی داخل چت', voice: 'تبدیل صدا روی سرور', speak: 'صدای دستیار', suggest: 'پیشنهاد جواب', reply: 'پاسخ خودکار' };

export function VoiceAi() {
  const { data: d, error } = useQuery(() => get<any>('voiceAi&days=30'), []);
  const act = useAction();
  const [caps, setCaps] = useState<Record<string, string> | null>(null);
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={400} />;
  const all = Object.values(d.engines as Record<string, number>).reduce((a, b) => a + b, 0);
  const c = caps ?? Object.fromEntries(Object.keys({ ...AI_FEATURE, ...d.cost }).map((k) => [k, d.caps[k] ? String(d.caps[k]) : '']));
  const thisTotal = Object.values(d.cost as Record<string, any>).reduce((a, x) => a + (x.this?.cost ?? 0), 0);
  return (
    <>
      <Head title="صدا و هزینه‌ی هوش مصنوعی" sub="تایپ صوتی روی گوشی یا سرور، دانلود مدل، سرعت هر گوشی، نسخه‌ی مدل، هزینه و سقف هر قابلیت (۳۰ روز اخیر)" />
      <div className="grid kpis">
        <Kpi label="تایپ صوتی روی گوشی" value={all ? pct((100 * (d.engines.shenava ?? 0)) / all, 0) : '—'} unit="" money={false} hint="از همه‌ی دفعه‌های تایپ صوتی" />
        <Kpi label="دفعه‌های تایپ صوتی" value={num(all)} unit="" money={false} />
        <Kpi label="هزینه‌ی هوش مصنوعی این ماه" value={thisTotal} />
        <Kpi label="نسخه‌ی مدل صدا" value={fa(d.model.version)} unit="" money={false} hint={d.model.onServer ? `${fa(d.model.mb)} مگ روی سرور` : 'فایل مدل روی سرور نیست'} />
      </div>
      <div className="split">
        <Card title="تایپ صوتی با کدوم موتور">
          {all === 0 ? <Empty text="از نسخه‌ی ۰٫۴۷ جمع می‌شه." /> : Object.entries(d.engines).map(([k, n]: any) => (
            <div key={k} className="row small" style={{ padding: '5px 0' }}><span style={{ width: 140 }}>{ENGINE[k] ?? k}</span><Bar value={n} max={all} color={k === 'shenava' ? '#16A34A' : '#F59E0B'} /><span className="num" style={{ width: 120, textAlign: 'left' }}>{num(n)} بار · {num(d.engineUsers[k] ?? 0)} نفر</span></div>
          ))}
          <div className="small b" style={{ marginTop: 10 }}>دلیل رفتن سراغ سرور</div>
          {Object.keys(d.why).length === 0 ? <div className="tiny sub">موردی نبود.</div> : Object.entries(d.why).map(([k, n]: any) => <div key={k} className="row small"><span className="sp">{WHY[k] ?? k}</span><span className="num">{num(n)}</span></div>)}
        </Card>
        <Card title="دانلود مدل صدا">
          {d.downloads.length === 0 ? <Empty text="هنوز آماری نیومده." /> : d.downloads.map((x: any) => (
            <div key={x.state} className="row small"><span className="sp">{({ start: 'شروع کردن', done: 'کامل شد', fail: 'نصفه موند / خطا', removed: 'پاک کردن' } as any)[x.state] ?? x.state}</span><span className="num">{num(x.users)} نفر</span>{x.state === 'done' && <span className="tiny sub">≈ {num(x.mb)} مگ</span>}</div>
          ))}
          <div className="small b" style={{ marginTop: 12 }}>نسخه‌ی جدید مدل</div>
          <div className="tiny sub">فایل‌های جدید رو از cPanel توی پوشه‌ی api/stt بذار (همون اسم‌ها)، بعد این دکمه: همه‌ی گوشی‌ها با وای‌فای دوباره می‌گیرنش، بدون نسخه‌ی جدید برنامه. {d.model.at ? `فایل فعلی: ${jdate(d.model.at)}` : ''}</div>
          <button className="btn" disabled={!d.model.onServer} onClick={() => { if (confirm('همه‌ی گوشی‌ها مدل رو دوباره دانلود کنن؟')) act(() => post('sttPublish'), 'منتشر شد'); }}>انتشار نسخه‌ی {fa(d.model.version + 1)}</button>
          <div className="small b" style={{ marginTop: 14 }}>مدل کوچیک (TinyASR، ۴۰ مگ)</div>
          {!d.tiny ? <div className="tiny sub">هنوز روی سرور نیست: tiny-fa.tzf و tiny-vad.onnx رو توی api/stt بذار؛ گوشی‌ها از نسخه‌ی ۰٫۸۹ خودشون می‌گیرنش.</div> : (<>
            <div className="tiny sub">{d.tiny.on ? 'روشنه: گوشی‌های نسخه‌ی ۰٫۸۹ به بعد با این می‌نویسن.' : 'خاموشه: همه با شنوا می‌نویسن.'} اگه مشکلی دیدی خاموشش کن؛ گوشی‌ها با باز شدن بعدی برنامه برمی‌گردن به شنوا.</div>
            <div className="row" style={{ gap: 6, marginTop: 6 }}>
              <button className={'btn ' + (d.tiny.on ? '' : 'pri')} onClick={() => act(() => post('tinyAsr', { on: !d.tiny.on }), d.tiny.on ? 'خاموش شد' : 'روشن شد')}>{d.tiny.on ? 'خاموش کن (برگشت به شنوا)' : 'روشن کن'}</button>
              <button className="btn" onClick={() => { if (confirm('همه‌ی گوشی‌ها مدل کوچیک رو دوباره دانلود کنن؟')) act(() => post('tinyAsr', { publish: true }), 'منتشر شد'); }}>انتشار نسخه‌ی {fa(d.tiny.v + 1)}</button>
            </div>
          </>)}
        </Card>
      </div>
      <Card title="سرعت خوندن صدا روی هر مدل گوشی" flush>
        {d.speed.length === 0 ? <Empty text="هنوز آماری نیومده." /> : (
          <div className="tw"><table className="t"><thead><tr><th>گوشی</th><th>پلتفرم</th><th className="n">بار</th><th className="n">زمان خوندن</th><th className="n">برای چند ثانیه صدا</th><th>وضعیت</th></tr></thead>
            <tbody>{d.speed.map((x: any) => { const ratio = x.audioMs ? x.ms / x.audioMs : 0; return (
              <tr key={x.model + x.platform}><td>{x.name}</td><td>{PLATFORMS[x.platform] ?? x.platform}</td><td className="n">{num(x.n)}</td><td className="n">{num(x.ms)} ms</td><td className="n">{fa((x.audioMs / 1000).toFixed(1))} ث</td>
                <td><span className={'pill ' + (ratio > 0.5 ? 'p-bad' : ratio > 0.25 ? 'p-warn' : 'p-good')}>{ratio > 0.5 ? 'کند / داغ‌کننده' : ratio > 0.25 ? 'متوسط' : 'سریع'}</span></td></tr>); })}</tbody></table></div>
        )}
      </Card>
      <Card title="هزینه و سقف روزانه‌ی هر قابلیت" flush>
        <div className="tw"><table className="t"><thead><tr><th>قابلیت</th><th className="n">این ماه</th><th className="n">ماه قبل</th><th className="n">دفعه‌ها</th><th className="n">کاربر</th><th className="n">سقف روزانه‌ی هر نفر</th></tr></thead>
          <tbody>{Object.keys(c).map((k) => { const x = d.cost[k] ?? {}; return (
            <tr key={k}><td>{AI_FEATURE[k] ?? k}</td><td className="n">{toman(x.this?.cost ?? 0)}</td><td className="n">{toman(x.last?.cost ?? 0)}</td><td className="n">{num(x.this?.n ?? 0)}</td><td className="n">{num(x.this?.users ?? 0)}</td>
              <td className="n"><input className="inp num" style={{ width: 90 }} placeholder="بی‌سقف" value={c[k]} onChange={(e) => setCaps({ ...c, [k]: e.target.value })} /></td></tr>); })}</tbody></table></div>
        <div className="row" style={{ padding: 12 }}><button className="btn pri" onClick={() => act(() => post('aiCaps', { caps: Object.fromEntries(Object.entries(c).map(([k, v]) => [k, parseMoney(v)])) }), 'سقف‌ها ذخیره شد')}>ذخیره‌ی سقف‌ها</button><span className="tiny sub">خالی = بی‌سقف (سقف کلی دستیار در صفحه‌ی هوش مصنوعی هم هست).</span></div>
      </Card>
      <Card title="دستیار چی رو نفهمید" flush right={<span className="tiny sub">فقط از گوشی‌هایی که «کمک به بهتر شدن دستیار» رو روشن کردن · بدون صدا و چت</span>}>
        {(d.misses ?? []).length === 0 ? <Empty text="هنوز چیزی نیومده (از نسخه‌ی ۰٫۶۵)." /> : (
          <div className="tw"><table className="t"><thead><tr><th>شنید</th><th>درستش</th><th>نوع</th><th className="n">بار</th><th className="n">نفر</th><th>دکمه‌های صفحه</th><th></th></tr></thead>
            <tbody>{d.misses.map((x: any, i: number) => (
              <tr key={i}><td>{x.heard}</td><td>{x.fixed ?? '—'}</td>
                <td><span className={'pill ' + (x.kind === 'unsure' ? 'p-warn' : x.kind === 'name' ? 'p-brand' : 'p-mute')}>{({ unsure: 'نفهمید', fix: 'اشتباه شنید', name: 'چت اشتباه', undo: 'برگردوند' } as any)[x.kind] ?? x.kind}</span></td>
                <td className="n">{num(x.n)}</td><td className="n">{num(x.users)}</td>
                <td className="tiny sub">{(x.labels ?? []).slice(0, 6).join('، ')}</td>
                <td style={{ whiteSpace: 'nowrap' }}>{x.fixed && x.kind === 'fix' && <button className="btn sm" style={{ marginInlineEnd: 4 }} onClick={() => act(() => post('sttFix', { heard: x.heard, fixed: x.fixed }), 'از الان همه‌ی گوشی‌ها درستش می‌کنن')}>اصلاح برای همه</button>}
                  <button className="btn sm" onClick={() => act(() => post('asstMissDone', { heard: x.heard, fixed: x.fixed ?? '' }), 'از لیست برداشته شد')}>انجام شد</button></td></tr>
            ))}</tbody></table></div>
        )}
      </Card>
      <SttFixes fixes={d.fixes ?? []} />
      <VoiceFixes voice={d.voice ?? { version: 0, missing: [], fixes: [] }} />
      <AsstStats misses={d.misses ?? []} />
      <SellerSpeed s={d.seller ?? { rows: [], avg: [] }} />
      <Card title="مصرف غیرعادی امروز (۲۰ بار به بالا)" flush>
        {d.heavy.length === 0 ? <Empty text="مورد غیرعادی‌ای نیست." /> : d.heavy.map((x: any, i: number) => (
          <div key={i} className="list-item small" style={{ padding: '8px 16px', cursor: 'pointer' }} onClick={() => openUser(x.userId)}>
            <span className="ltr">{fa(x.phone)}</span><span className="sp">{AI_FEATURE[x.feature] ?? x.feature}</span><span className={'pill ' + (x.cap && x.n >= x.cap ? 'p-bad' : 'p-warn')}>{num(x.n)} بار{x.cap ? ` / ${fa(x.cap)}` : ''}</span>
          </div>
        ))}
      </Card>
    </>
  );
}

/** X6: words Shenava keeps getting wrong → every phone fixes them right away (until the next model learns them). */
function SttFixes({ fixes }: { fixes: { h: string; f: string }[] }) {
  const act = useAction();
  const [h, setH] = useState('');
  const [f, setF] = useState('');
  return (
    <Card title={`اصلاح فوری کلمه‌ها · ${fa(fixes.length)}`} right={<span className="tiny sub">گوشی‌ها با باز شدن بعدی اینزو می‌گیرن · تا مدل بعدی یادش بگیره</span>}>
      <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
        <input className="inp" placeholder="چی می‌شنوه (اشتباه)" value={h} onChange={(e) => setH(e.target.value)} />
        <input className="inp" placeholder="درستش" value={f} onChange={(e) => setF(e.target.value)} />
        <button className="btn pri" onClick={() => act(() => post('sttFix', { heard: h, fixed: f }).then((r) => { setH(''); setF(''); return r; }), 'اضافه شد')}>اضافه کن</button>
      </div>
      {fixes.slice().reverse().map((x) => (
        <div key={x.h} className="list-item small"><span>{x.h}</span><span className="sub">←</span><span className="sp"><b>{x.f}</b></span>
          <button className="btn sm" onClick={() => act(() => post('sttFix', { heard: x.h, remove: true }), 'برداشته شد')}>حذف</button></div>
      ))}
    </Card>
  );
}

/** v74: the assistant's own voice: are its files here, and words it reads wrong. */
function VoiceFixes({ voice }: { voice: { version: number; missing: string[]; fixes: { h: string; f: string }[] } }) {
  const act = useAction();
  const [w, setW] = useState('');
  const [s, setS] = useState('');
  return (
    <Card title={`صدای دستیار · تلفظ کلمه‌ها · ${fa(voice.fixes.length)}`} right={<span className={'pill ' + (voice.missing.length ? 'p-warn' : 'p-good')}>{voice.missing.length ? 'فایل‌هاش روی سرور نیست' : `نسخه‌ی ${fa(voice.version)} روی سرور`}</span>}>
      {voice.missing.length > 0 && <div className="tiny sub" style={{ marginBottom: 10 }}>این فایل‌ها رو کنار فایل‌های شنوا توی api/stt بذار: <span className="ltr">{voice.missing.join(', ')}</span>. تا اون موقع دستیار صدا رو از سرور می‌گیره.</div>}
      <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
        <input className="inp" placeholder="کلمه (همون‌طور که نوشته می‌شه)" value={w} onChange={(e) => setW(e.target.value)} />
        <input className="inp" placeholder="چطور خونده بشه (مثلاً: اِینزو)" value={s} onChange={(e) => setS(e.target.value)} />
        <button className="btn pri" onClick={() => act(() => post('voiceFix', { word: w, said: s }).then((r) => { setW(''); setS(''); return r; }), 'اضافه شد')}>اضافه کن</button>
        {voice.missing.length === 0 && <button className="btn" onClick={() => { if (confirm('همه‌ی گوشی‌ها فایل‌های صدا رو دوباره دانلود کنن؟')) act(() => post('voicePublish'), 'منتشر شد'); }}>انتشار نسخه‌ی {fa(voice.version + 1)}</button>}
      </div>
      <div className="tiny sub" style={{ margin: '8px 0' }}>می‌تونی زیر و زبر هم بذاری (کِ، کَ، کُ). گوشی‌ها با باز شدن بعدی اینزو می‌گیرن.</div>
      {voice.fixes.slice().reverse().map((x) => (
        <div key={x.h} className="list-item small"><span>{x.h}</span><span className="sub">←</span><span className="sp"><b>{x.f}</b></span>
          <button className="btn sm" onClick={() => act(() => post('voiceFix', { word: x.h, remove: true }), 'برداشته شد')}>حذف</button></div>
      ))}
    </Card>
  );
}

/** C43: how long the smart seller took, step by step, and why it stayed out. */
function SellerSpeed({ s }: { s: { rows: any[]; avg: any[] } }) {
  const sec = (ms: number) => fa((ms / 1000).toFixed(1));
  const src: Record<string, string> = { server: 'سرور', phone: 'گوشی' };
  return (
    <Card title="سرعت فروشنده‌ی هوشمند" flush right={<span className="tiny sub">به ثانیه · از رسیدن پیام مشتری تا فرستادن جواب</span>}>
      {s.rows.length === 0 ? <Empty text="هنوز جوابی ثبت نشده (از نسخه‌ی ۰٫۸۱ و سرور v68)." /> : (
        <>
          <div className="row" style={{ gap: 8, flexWrap: 'wrap', padding: 12 }}>
            {s.avg.map((a) => <span key={a.src} className="pill p-mute">{src[a.src] ?? a.src}: میانگین {sec(a.total)} · هوش مصنوعی {sec(a.ai)} · کندترین {sec(a.max)} · {fa(a.n)} جواب</span>)}
          </div>
          <div className="tw"><table className="t"><thead><tr><th>فروشگاه</th><th>از کجا</th><th className="n">انتظار</th><th className="n">هوش مصنوعی</th><th className="n">کل</th><th>نتیجه</th></tr></thead>
            <tbody>{s.rows.map((x, i) => (
              <tr key={i}><td className="ltr">{fa(x.phone)}</td><td>{src[x.src] ?? x.src}</td><td className="n">{sec(x.wait)}</td><td className="n">{sec(x.ai)}</td><td className="n">{sec(x.total)}</td>
                <td><span className={'pill ' + (x.sent ? 'p-good' : 'p-mute')}>{x.sent ? 'جواب داد' : 'جواب نداد'}</span> <span className="tiny sub ltr">{x.why}</span></td></tr>))}</tbody></table></div>
        </>
      )}
    </Card>
  );
}

/** W12: how the assistant is doing, from the misses phones sent (opt-in). */
function AsstStats({ misses }: { misses: any[] }) {
  const by: Record<string, number> = {};
  for (const m of misses) by[m.kind] = (by[m.kind] ?? 0) + (m.n ?? 1);
  const total = Object.values(by).reduce((a, b) => a + b, 0);
  if (!total) return null;
  const names: Record<string, string> = { unsure: 'نفهمید', fix: 'اشتباه شنید', name: 'چت اشتباه', undo: 'برگردوند' };
  return (
    <Card title="خلاصه‌ی اشتباه‌های دستیار (۳۰ روز)">
      <div className="row" style={{ gap: 8, flexWrap: 'wrap' }}>
        {Object.entries(by).sort((a, b) => b[1] - a[1]).map(([k, n]) => (
          <span key={k} className="pill p-mute">{names[k] ?? k}: {fa(n)} ({fa(Math.round((n * 100) / total))}٪)</span>
        ))}
      </div>
      <div className="tiny sub" style={{ marginTop: 8 }}>پرتکرارترین‌ها: {misses.slice(0, 5).map((m) => m.heard).join('، ')}</div>
    </Card>
  );
}

// ════════════════════════════ مالی پیشرفته ════════════════════════════

export function Money2({ me }: { me: Admin }) {
  const [tab, setTab] = useState<'costs' | 'profit' | 'shares' | 'zarinpal' | 'tax' | 'export'>('costs');
  return (
    <>
      <Head title="مالی پیشرفته" sub="هزینه‌های تکرارشونده، سود هر مشتری، سهم شرکا، تطبیق زرین‌پال، صورت‌حساب مؤدیان و خروجی حسابدار"
        right={<Seg value={tab} onChange={setTab} items={[['costs', 'هزینه‌های ثابت'], ['profit', 'سود هر مشتری'], ['shares', 'سهم شرکا'], ['zarinpal', 'تطبیق زرین‌پال'], ['tax', 'مؤدیان'], ['export', 'خروجی حسابدار']]} />} />
      {tab === 'costs' && <Recurring me={me} />}
      {tab === 'profit' && <Profit />}
      {tab === 'shares' && <Shares me={me} />}
      {tab === 'zarinpal' && <Reconcile />}
      {tab === 'tax' && <Tax />}
      {tab === 'export' && <QuarterExport />}
    </>
  );
}

function Recurring({ me }: { me: Admin }) {
  const { data: d, error } = useQuery(() => get<any>('money2'), []);
  const act = useAction();
  const [edit, setEdit] = useState<any | null>(null);
  const [rates, setRates] = useState<Record<string, string> | null>(null);
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={300} />;
  const r = rates ?? { USD: d.rates.USD ? String(d.rates.USD) : '', EUR: d.rates.EUR ? String(d.rates.EUR) : '' };
  const monthly = d.recurring.filter((x: any) => x.active).reduce((a: number, x: any) => a + (x.every === 'year' ? x.toman / 12 : x.toman), 0);
  const presets = [
    ['سرور و هاست', 'زیرساخت', 'IRT', 'month'], ['هوش مصنوعی (AvalAI / GapGPT)', 'هوش مصنوعی', 'IRT', 'month'], ['پیامک', 'پیامک', 'IRT', 'month'], ['Zernio', 'اینستاگرام', 'USD', 'month'],
    ['حساب اپل', 'فروشگاه‌ها', 'EUR', 'year'], ['دامنه‌ها', 'زیرساخت', 'IRT', 'year'],
  ];
  return (
    <>
      <div className="grid kpis"><Kpi label="هزینه‌ی ثابت ماهانه (تخمینی)" value={Math.round(monthly)} /><Kpi label="تعداد" value={num(d.recurring.length)} unit="" money={false} /></div>
      <Card title="نرخ ارز (تومان)" right={<span className="tiny sub">{d.ratesAt ? `آخرین به‌روزرسانی ${ago(d.ratesAt)}` : 'هنوز وارد نشده'}</span>}>
        <div className="row">
          <label className="field">دلار<input className="inp num" value={r.USD} onChange={(e) => setRates({ ...r, USD: e.target.value })} /></label>
          <label className="field">یورو<input className="inp num" value={r.EUR} onChange={(e) => setRates({ ...r, EUR: e.target.value })} /></label>
          <button className="btn pri" disabled={me.role !== 'owner' && me.role !== 'finance'} onClick={() => act(() => post('moneySettings', { rates: { USD: parseMoney(r.USD), EUR: parseMoney(r.EUR) } }), 'نرخ‌ها ذخیره شد')}>ذخیره</button>
        </div>
        <div className="tiny sub">هزینه‌های دلاری/یورویی با همین نرخ، روز سررسید به تومان ثبت می‌شن. تا نرخ وارد نشه، ثبت نمی‌شن.</div>
      </Card>
      <Card title="هزینه‌های تکرارشونده" flush right={<button className="btn sm pri" onClick={() => setEdit({ title: '', category: '', amount: '', currency: 'IRT', every: 'month', next: new Date().toISOString().slice(0, 10), active: true })}>+ جدید</button>}>
        {d.recurring.length === 0 && <div style={{ padding: 16 }}><div className="small sub">چند تا پیشنهاد برای شروع:</div><div className="chips">{presets.map(([t, c, cur, e]) => <button key={t} className="chip" onClick={() => setEdit({ title: t, category: c, amount: '', currency: cur, every: e, next: new Date().toISOString().slice(0, 10), active: true })}>{t}</button>)}</div></div>}
        <div className="tw"><table className="t"><thead><tr><th>عنوان</th><th>دسته</th><th className="n">مبلغ</th><th>هر</th><th className="n">به تومان</th><th>سررسید بعدی</th><th /></tr></thead>
          <tbody>{d.recurring.map((x: any) => (
            <tr key={x.id} style={{ opacity: x.active ? 1 : 0.5, cursor: 'pointer' }} onClick={() => setEdit({ ...x, amount: String(x.amount) })}>
              <td>{x.title}</td><td>{x.category}</td><td className="n">{x.currency === 'IRT' ? toman(x.amount) : `${fa(x.amount)} ${x.currency}`}</td><td>{x.every === 'year' ? 'سال' : 'ماه'}</td>
              <td className="n">{x.toman ? toman(x.toman) : <span className="pill p-warn">نرخ نداره</span>}</td><td>{jdate(new Date(x.next).getTime())}</td><td />
            </tr>))}</tbody></table></div>
      </Card>
      {edit && (
        <Modal title={edit.id ? 'هزینه' : 'هزینه‌ی جدید'} onClose={() => setEdit(null)}>
          <label className="field">عنوان<input className="inp" value={edit.title} onChange={(e) => setEdit({ ...edit, title: e.target.value })} /></label>
          <label className="field">دسته<input className="inp" value={edit.category} onChange={(e) => setEdit({ ...edit, category: e.target.value })} /></label>
          <div className="row"><label className="field">مبلغ<input className="inp num" value={edit.amount} onChange={(e) => setEdit({ ...edit, amount: e.target.value })} /></label>
            <label className="field">واحد<select className="inp" value={edit.currency} onChange={(e) => setEdit({ ...edit, currency: e.target.value })}><option value="IRT">تومان</option><option value="USD">دلار</option><option value="EUR">یورو</option></select></label>
            <label className="field">هر<select className="inp" value={edit.every} onChange={(e) => setEdit({ ...edit, every: e.target.value })}><option value="month">ماه</option><option value="year">سال</option></select></label></div>
          <label className="field">سررسید بعدی (میلادی)<input className="inp ltr" type="date" value={edit.next} onChange={(e) => setEdit({ ...edit, next: e.target.value })} /></label>
          {edit.id && <label className="row small"><input type="checkbox" checked={edit.active} onChange={(e) => setEdit({ ...edit, active: e.target.checked })} /> فعال</label>}
          <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => post('recurringSave', { ...edit, amount: parseFloat(String(edit.amount).replace(/[^\d.]/g, '')) || parseMoney(edit.amount) }), 'ذخیره شد')) setEdit(null); }}>ذخیره</button>
            {edit.id && <button className="btn" onClick={async () => { if (confirm('حذف بشه؟') && await act(() => post('recurringDel', { id: edit.id }), 'حذف شد')) setEdit(null); }}>حذف</button>}</div>
        </Modal>
      )}
    </>
  );
}

function Profit() {
  const [days, setDays] = useState(90);
  const { data: d, error } = useQuery(() => get<any>(`customerProfit&from=${Date.now() - days * 86400000}&to=${Date.now()}`), [days]);
  if (error) return <Err e={error} />;
  return (
    <>
      <div className="row"><Seg value={days} onChange={setDays} items={[[30, '۳۰ روز'], [90, '۹۰ روز'], [365, 'یک سال']]} />{d && !d.smsPrice && <span className="pill p-warn">قیمت هر پیامک وارد نشده (تب «سهم شرکا»)</span>}</div>
      {!d ? <Skel h={300} /> : (
        <>
          <Card title="هر پکیج" flush>
            <div className="tw"><table className="t"><thead><tr><th>پکیج</th><th className="n">کاربر</th><th className="n">درآمد خالص</th><th className="n">هزینه (هوش مصنوعی + پیامک)</th><th className="n">سود</th></tr></thead>
              <tbody>{d.plans.map((p: any) => <tr key={p.plan}><td>{p.plan || '—'}</td><td className="n">{num(p.users)}</td><td className="n">{toman(p.revenue)}</td><td className="n">{toman(p.cost)}</td><td className="n"><span className={'pill ' + (p.net < 0 ? 'p-bad' : 'p-good')}>{toman(p.net)}</span></td></tr>)}</tbody></table></div>
          </Card>
          <Card title="هر مشتری (ضررده‌ها بالا)" flush right={<button className="btn sm" onClick={() => exportXlsx('سود-هر-مشتری', [{ name: 'سود', rows: d.list.map((x: any) => ({ شماره: x.phone, پکیج: x.plan, پرداخت: x.revenue, برگشتی: x.refunds, 'هوش مصنوعی': x.ai, پیامک: x.sms, سود: x.net })) }])}>اکسل</button>}>
            <div className="tw"><table className="t"><thead><tr><th>کاربر</th><th>پکیج</th><th className="n">پرداخت</th><th className="n">هوش مصنوعی</th><th className="n">پیامک</th><th className="n">سود</th></tr></thead>
              <tbody>{d.list.slice(0, 300).map((x: any) => (
                <tr key={x.id} style={{ cursor: 'pointer' }} onClick={() => openUser(x.id)}><td className="ltr">{fa(x.phone)}</td><td>{x.plan}</td><td className="n">{toman(x.revenue - x.refunds)}</td><td className="n">{toman(x.ai)}</td><td className="n">{toman(x.sms)}</td>
                  <td className="n"><span className={'pill ' + (x.net < 0 ? 'p-bad' : 'p-good')}>{toman(x.net)}</span></td></tr>))}</tbody></table></div>
          </Card>
        </>
      )}
    </>
  );
}

function Shares({ me }: { me: Admin }) {
  const j = toJ(Date.now());
  const [ym, setYm] = useState<[number, number]>([j.jy, j.jm]);
  // the server counts Gregorian months: the Persian month's first day decides which one
  const g = new Date(fromJ(ym[0], ym[1], 15));
  const month = `${g.getFullYear()}-${String(g.getMonth() + 1).padStart(2, '0')}`;
  const { data: d, error } = useQuery(() => get<any>(`shares&month=${month}`), [month]);
  const { data: s } = useQuery(() => get<any>('money2'), []);
  const [parts, setParts] = useState<{ name: string; percent: string }[] | null>(null);
  const [sms, setSms] = useState<string | null>(null);
  const act = useAction();
  const p = parts ?? (s?.shares ?? []).map((x: any) => ({ name: x.name, percent: String(x.percent) }));
  const can = me.role === 'owner' || me.role === 'finance';
  return (
    <>
      <div className="row"><button className="btn sm" onClick={() => setYm(ym[1] === 1 ? [ym[0] - 1, 12] : [ym[0], ym[1] - 1])}>‹ قبلی</button><b>{MONTHS[ym[1] - 1]} {fa(ym[0])}</b><button className="btn sm" onClick={() => setYm(ym[1] === 12 ? [ym[0] + 1, 1] : [ym[0], ym[1] + 1])}>بعدی ›</button><span className="tiny sub">(ماه میلادی {fa(month)})</span></div>
      <Err e={error} />
      {d && (
        <div className="grid kpis">
          <Kpi label="فروش" value={d.revenue} /><Kpi label="برگشتی + کارمزد + مالیات" value={d.refunds + d.fees + d.vat} /><Kpi label="هزینه‌ها" value={d.expenses} /><Kpi label="سود قابل تقسیم" value={d.profit} hero />
        </div>
      )}
      {d && <Card title="سهم هر شریک" flush right={<button className="btn sm" onClick={() => exportXlsx(`سهم-شرکا-${month}`, [{ name: 'سهم', rows: d.parts.map((x: any) => ({ شریک: x.name, درصد: x.percent, مبلغ: x.amount })) }])}>اکسل</button>}>
        {d.parts.length === 0 ? <Empty text="هنوز شریکی تعریف نشده." /> : d.parts.map((x: any) => <div key={x.name} className="list-item small" style={{ padding: '10px 16px' }}><span className="sp">{x.name}</span><span>{pct(x.percent, 2)}</span><b className="num">{toman(x.amount)}</b></div>)}
      </Card>}
      <Card title="تعریف شرکا">
        {p.map((x: { name: string; percent: string }, i: number) => (
          <div key={i} className="row"><input className="inp" placeholder="اسم (مثلاً اسپانسر)" value={x.name} onChange={(e) => setParts(p.map((y: any, k: number) => (k === i ? { ...y, name: e.target.value } : y)))} />
            <input className="inp num" style={{ width: 90 }} placeholder="درصد" value={x.percent} onChange={(e) => setParts(p.map((y: any, k: number) => (k === i ? { ...y, percent: e.target.value } : y)))} />
            <button className="btn sm" onClick={() => setParts(p.filter((_: any, k: number) => k !== i))}>×</button></div>
        ))}
        <div className="row"><button className="btn sm" onClick={() => setParts([...p, { name: '', percent: '' }])}>+ شریک</button>
          <button className="btn pri" disabled={!can} onClick={() => act(() => post('moneySettings', { shares: p.map((x: any) => ({ name: x.name, percent: parseFloat(x.percent.replace(/[^\d.]/g, '')) || 0 })) }), 'ذخیره شد')}>ذخیره</button></div>
        <div className="tiny sub">سود = فروش − برگشتی − کارمزد درگاه − مالیات بر ارزش افزوده − هزینه‌های ثبت‌شده‌ی همون ماه.</div>
        <div className="row" style={{ marginTop: 10 }}>قیمت هر پیامک (تومان، برای «سود هر مشتری»)<input className="inp num" style={{ width: 100 }} value={sms ?? String(s?.smsPrice ?? '')} onChange={(e) => setSms(e.target.value)} />
          <button className="btn sm" disabled={!can} onClick={() => act(() => post('moneySettings', { smsPrice: parseMoney(sms ?? '0') }), 'ذخیره شد')}>ذخیره</button></div>
      </Card>
    </>
  );
}

function Reconcile() {
  const [rows, setRows] = useState<any[][] | null>(null);
  const [refCol, setRefCol] = useState(-1);
  const [amtCol, setAmtCol] = useState(-1);
  const [unit, setUnit] = useState<'rial' | 'toman'>('rial');
  const [days, setDays] = useState(31);
  const [res, setRes] = useState<any | null>(null);
  const read = async (f: File) => {
    let data: any[][];
    try { data = await readTable(f); } catch { return toast('این فایل خونده نشد؛ با فرمت xlsx یا CSV بگیرش', true); }
    setRows(data.filter((r) => r.some((c) => String(c ?? '').trim() !== '')));
    const head = (data[0] ?? []).map((x) => String(x ?? ''));
    setRefCol(head.findIndex((h) => /ref|مرجع|پیگیری/i.test(h)));
    setAmtCol(head.findIndex((h) => /amount|مبلغ/i.test(h)));
    setRes(null);
  };
  const run = async () => {
    if (!rows || refCol < 0 || amtCol < 0) return toast('ستون شماره‌ی مرجع و مبلغ رو انتخاب کن', true);
    try {
      setRes(await post('reconcile', { rows: rows.slice(1).map((r) => ({ ref: String(r[refCol] ?? ''), amount: parseMoney(String(r[amtCol] ?? '')) })), unit, from: Date.now() - days * 86400000, to: Date.now() }));
    } catch (e: any) { toast(e.message, true); }
  };
  const head = rows?.[0] ?? [];
  return (
    <>
      <Card title="فایل تسویه‌ی زرین‌پال">
        <div className="small sub">از پنل زرین‌پال گزارش تراکنش‌ها یا تسویه رو با فرمت Excel یا CSV بگیر و اینجا بذار. فایل فقط توی همین مرورگر خونده می‌شه؛ فقط شماره‌ی مرجع و مبلغ به سرور می‌ره.</div>
        <input type="file" accept=".xlsx,.csv" onChange={(e) => e.target.files?.[0] && read(e.target.files[0])} />
        {rows && (
          <>
            <div className="row" style={{ marginTop: 10 }}>
              <label className="field">ستون شماره‌ی مرجع<select className="inp" value={refCol} onChange={(e) => setRefCol(+e.target.value)}><option value={-1}>—</option>{head.map((h, i) => <option key={i} value={i}>{String(h)}</option>)}</select></label>
              <label className="field">ستون مبلغ<select className="inp" value={amtCol} onChange={(e) => setAmtCol(+e.target.value)}><option value={-1}>—</option>{head.map((h, i) => <option key={i} value={i}>{String(h)}</option>)}</select></label>
              <label className="field">واحد مبلغ در فایل<select className="inp" value={unit} onChange={(e) => setUnit(e.target.value as any)}><option value="rial">ریال</option><option value="toman">تومان</option></select></label>
              <label className="field">مقایسه با پرداخت‌های چند روز اخیر<input className="inp num" value={days} onChange={(e) => setDays(parseMoney(e.target.value) || 31)} /></label>
            </div>
            <div className="tiny sub">{fa(rows.length - 1)} ردیف خونده شد.</div>
            <button className="btn pri" onClick={run}>مقایسه کن</button>
          </>
        )}
      </Card>
      {res && (
        <>
          <div className="grid kpis"><Kpi label="جور بود" value={num(res.matched)} unit="" money={false} /><Kpi label="مبلغ متفاوت" value={num(res.wrongAmount.length)} unit="" money={false} /><Kpi label="پیش ما هست، توی فایل نیست" value={num(res.missingInFile.length)} unit="" money={false} /><Kpi label="توی فایل هست، پیش ما نیست" value={num(res.onlyInFile.length)} unit="" money={false} /></div>
          {res.wrongAmount.length > 0 && <Card title="مبلغ متفاوت" flush>{res.wrongAmount.map((x: any) => <div key={x.ref} className="list-item small" style={{ padding: '8px 16px' }}><span className="ltr">{fa(x.ref)}</span><span className="sp">ما: {toman(x.ours)} · فایل: {toman(x.file)}</span></div>)}</Card>}
          {res.missingInFile.length > 0 && <Card title="پرداخت ثبت‌شده که توی فایل تسویه نیست" flush>{res.missingInFile.map((x: any, i: number) => <div key={i} className="list-item small" style={{ padding: '8px 16px', cursor: 'pointer' }} onClick={() => openUser(x.userId)}><span className="ltr">{fa(x.ref ?? '—')}</span><span className="sp">{toman(x.amount)}</span><span className="tiny sub">{jdate(x.at)}</span></div>)}</Card>}
          {res.onlyInFile.length > 0 && <Card title="توی فایل هست ولی پرداختی براش ثبت نشده" flush>{res.onlyInFile.slice(0, 100).map((x: any) => <div key={x.ref} className="list-item small" style={{ padding: '8px 16px' }}><span className="ltr">{fa(x.ref)}</span><span className="sp">{toman(x.amount)}</span></div>)}</Card>}
        </>
      )}
    </>
  );
}

const TAX_ST: Record<string, [string, string]> = { ready: ['آماده‌ی ارسال', 'p-warn'], sent: ['فرستاده شد', 'p-brand'], accepted: ['تأیید شد', 'p-good'], rejected: ['رد شد', 'p-bad'], skip: ['لازم نیست', 'p-mute'] };
function Tax() {
  const { data: d, error } = useQuery(() => get<any>('taxInvoices'), []);
  const [pick, setPick] = useState<Set<string>>(new Set());
  const [f, setF] = useState<string>('ready');
  const act = useAction();
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={300} />;
  const list = d.list.filter((x: any) => f === 'all' || x.status === f);
  const exp = () => exportXlsx('صورت‌حساب-مؤدیان', [{ name: 'صورت‌حساب‌ها', rows: list.map((x: any, i: number) => ({
    ردیف: i + 1, 'تاریخ صدور': jdate(x.at), 'شماره‌ی منحصربه‌فرد': x.id, 'شرح کالا/خدمت': `اشتراک نرم‌افزار اینزو — ${x.item}`, 'نوع خریدار': x.buyerCode ? 'حقوقی/حقیقی دارای شناسه' : 'مصرف‌کننده‌ی نهایی',
    'شناسه‌ی خریدار': x.buyerCode ?? '', 'نام خریدار': x.buyerName ?? '', 'موبایل خریدار': x.phone, 'مبلغ قبل از مالیات': x.amount - x.vat, 'مالیات بر ارزش افزوده': x.vat, 'مبلغ کل': x.amount, 'شماره‌ی پیگیری پرداخت': x.ref ?? '',
  })) }]);
  return (
    <>
      <div className="card small">
        <b>سامانه‌ی مؤدیان:</b> هر خرید پرداخت‌شده یه ردیف صورت‌حساب می‌گیره با مالیات بر ارزش افزوده‌ی جدا. فعلاً ارسال از طریق «بارگذاری گروهی» توی کارپوشه‌ی سامانه انجام می‌شه: فایل اکسل رو بگیر، با الگوی سامانه تطبیق بده و بارگذاری کن، بعد اینجا «فرستاده شد» بزن و شماره‌ی مالیاتی رو وارد کن.
        ارسال مستقیم با API سامانه نیاز به «شناسه‌ی یکتای حافظه‌ی مالیاتی» و کلید خصوصی داره؛ قبلش با حسابدار هماهنگ کن. {d.seller.memory ? '' : '(هنوز شناسه‌ی حافظه در config ثبت نشده)'}
      </div>
      <div className="row"><Seg value={f} onChange={setF} items={[['ready', 'آماده'], ['sent', 'فرستاده'], ['accepted', 'تأییدشده'], ['rejected', 'ردشده'], ['all', 'همه']]} /><span className="sp" />
        <button className="btn" onClick={exp}>اکسل برای بارگذاری</button>
        <button className="btn" disabled={!pick.size} onClick={() => { const t = prompt('شماره‌ی مالیاتی (اختیاری):') ?? ''; act(() => post('taxMark', { ids: [...pick], status: 'sent', taxId: t }), 'علامت خورد').then(() => setPick(new Set())); }}>فرستاده شد</button>
        <button className="btn" disabled={!pick.size} onClick={() => act(() => post('taxMark', { ids: [...pick], status: 'accepted' }), 'علامت خورد').then(() => setPick(new Set()))}>تأیید شد</button>
        <button className="btn" disabled={!pick.size} onClick={() => act(() => post('taxMark', { ids: [...pick], status: 'skip' }), 'علامت خورد').then(() => setPick(new Set()))}>لازم نیست</button>
      </div>
      <div className="card flush"><div className="tw"><table className="t"><thead><tr><th className="ck"><input type="checkbox" checked={list.length > 0 && list.every((x: any) => pick.has(x.id))} onChange={(e) => setPick(e.target.checked ? new Set(list.map((x: any) => x.id)) : new Set())} /></th><th>تاریخ</th><th>خریدار</th><th>پکیج</th><th className="n">مبلغ</th><th className="n">مالیات</th><th>وضعیت</th><th>شماره‌ی مالیاتی</th></tr></thead>
        <tbody>{list.slice(0, 500).map((x: any) => (
          <tr key={x.id}><td className="ck"><input type="checkbox" checked={pick.has(x.id)} onChange={() => { const n = new Set(pick); n.has(x.id) ? n.delete(x.id) : n.add(x.id); setPick(n); }} /></td>
            <td>{jdate(x.at)}</td><td className="ltr">{fa(x.phone ?? '')}</td><td>{x.item}</td><td className="n">{toman(x.amount)}</td><td className="n">{toman(x.vat)}</td>
            <td><span className={'pill ' + TAX_ST[x.status][1]}>{TAX_ST[x.status][0]}</span></td><td className="ltr tiny">{x.taxId ?? ''}</td></tr>))}</tbody></table></div></div>
    </>
  );
}

function QuarterExport() {
  const j = toJ(Date.now());
  const [y, setY] = useState(j.jy);
  const [q, setQ] = useState(Math.floor((j.jm - 1) / 3) + 1);
  const [busy, setBusy] = useState(false);
  const from = fromJ(y, (q - 1) * 3 + 1, 1);
  const to = q === 4 ? fromJ(y + 1, 1, 1) : fromJ(y, q * 3 + 1, 1);
  const go = async () => {
    setBusy(true);
    try {
      const d: any = await api.raw();
      const tx = d.txs.filter((t: any) => t.at >= from && t.at < to);
      const sales = tx.filter((t: any) => t.kind !== 'expense' && t.kind !== 'refund');
      const refunds = tx.filter((t: any) => t.kind === 'refund');
      const exp = tx.filter((t: any) => t.kind === 'expense');
      const sum = (l: any[], k: string) => l.reduce((a, t) => a + (t[k] ?? 0), 0);
      const byCat: Record<string, number> = {};
      exp.forEach((t: any) => (byCat[t.category ?? '—'] = (byCat[t.category ?? '—'] ?? 0) + t.amount));
      exportXlsx(`گزارش-فصل-${q}-${y}`, [
        { name: 'خلاصه', rows: [
          { مورد: 'فروش', مبلغ: sum(sales, 'amount') }, { مورد: 'برگشتی', مبلغ: sum(refunds, 'amount') }, { مورد: 'مالیات بر ارزش افزوده‌ی فروش', مبلغ: sum(sales, 'vat') - sum(refunds, 'vat') },
          { مورد: 'کارمزد درگاه', مبلغ: sum(sales, 'fee') + sum(refunds, 'fee') }, { مورد: 'هزینه‌ها', مبلغ: sum(exp, 'amount') },
          { مورد: 'سود قبل از مالیات بر درآمد', مبلغ: sum(sales, 'amount') - sum(refunds, 'amount') - (sum(sales, 'vat') - sum(refunds, 'vat')) - sum(sales, 'fee') - sum(refunds, 'fee') - sum(exp, 'amount') },
        ] },
        { name: 'فروش', rows: sales.map((t: any) => ({ تاریخ: jdate(t.at), مبلغ: t.amount, 'مالیات': t.vat, کارمزد: t.fee, روش: t.method ?? '', پکیج: t.plan ?? '', 'شماره‌ی پیگیری': t.ref ?? '', 'کد تخفیف': t.coupon ?? '' })) },
        { name: 'برگشتی', rows: refunds.length ? refunds.map((t: any) => ({ تاریخ: jdate(t.at), مبلغ: t.amount, توضیح: t.note ?? '' })) : [{ تاریخ: '', مبلغ: 0, توضیح: '' }] },
        { name: 'هزینه‌ها', rows: exp.length ? exp.map((t: any) => ({ تاریخ: jdate(t.at), دسته: t.category ?? '', مبلغ: t.amount, توضیح: t.note ?? '', مرجع: t.ref ?? '' })) : [{ تاریخ: '', دسته: '', مبلغ: 0, توضیح: '', مرجع: '' }] },
        { name: 'هزینه بر اساس دسته', rows: Object.entries(byCat).map(([k, v]) => ({ دسته: k, مبلغ: v })).concat(Object.keys(byCat).length ? [] : [{ دسته: '', مبلغ: 0 }]) },
      ]);
      toast('فایل ساخته شد');
    } catch (e: any) { toast(e.message, true); } finally { setBusy(false); }
  };
  return (
    <Card title="گزارش فصلی برای حسابدار">
      <div className="row"><label className="field">سال<input className="inp num" style={{ width: 90 }} value={y} onChange={(e) => setY(parseMoney(e.target.value) || j.jy)} /></label>
        <Seg value={q} onChange={setQ} items={[[1, 'بهار'], [2, 'تابستان'], [3, 'پاییز'], [4, 'زمستان']]} /></div>
      <div className="small sub">از {jdate(from)} تا {jdate(to - 1)} — فروش، برگشتی، مالیات بر ارزش افزوده، کارمزد و هزینه‌ها در یه فایل اکسل با چند برگه.</div>
      <button className="btn pri" disabled={busy} onClick={go}>{busy ? 'در حال ساخت…' : 'دانلود اکسل'}</button>
    </Card>
  );
}

// ════════════════════════════ اتصال‌ها و سایت‌ها ════════════════════════════

export function Connections() {
  const [tab, setTab] = useState<'meta' | 'sites'>('meta');
  return (
    <>
      <Head title="اتصال‌ها و سایت‌ها" sub="اینستاگرام و واتس‌اپ هر فروشگاه (متای خودمون یا Zernio) و سایت‌های فروشگاه‌ها"
        right={<Seg value={tab} onChange={setTab} items={[['meta', 'اینستاگرام و واتس‌اپ'], ['sites', 'سایت‌های فروشگاه‌ها']]} />} />
      {tab === 'meta' ? <MetaConns /> : <Sites />}
    </>
  );
}

function MetaConns() {
  const { data: d, error } = useQuery(() => get<any>('connections'), []);
  const [pick, setPick] = useState<Set<string>>(new Set());
  const [f, setF] = useState<'all' | 'zernio' | 'meta' | 'problem'>('all');
  const act = useAction();
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={300} />;
  const list = d.list.filter((x: any) => f === 'all' || (f === 'problem' ? x.status !== 'active' || !x.tokenOk || x.error : x.provider === f));
  const z = d.list.filter((x: any) => x.provider === 'zernio').length;
  return (
    <>
      <div className="grid kpis"><Kpi label="از Zernio" value={num(z)} unit="حساب" money={false} /><Kpi label="از متای خودمون" value={num(d.list.length - z)} unit="حساب" money={false} />
        <Kpi label="اتصال جدیدها از" value={d.provider === 'meta' ? 'متای خودمون' : 'Zernio'} unit="" money={false} hint={d.metaReady ? 'App Secret متا تنظیم شده' : 'App Secret متا هنوز در config نیست'} /></div>
      <div className="row"><Seg value={f} onChange={setF} items={[['all', 'همه'], ['zernio', 'Zernio'], ['meta', 'متا'], ['problem', 'مشکل‌دار']]} /><span className="sp" />
        <button className="btn" disabled={!pick.size} onClick={() => { if (confirm(`از ${fa(pick.size)} فروشگاه خواسته بشه دوباره وصل کنن؟`)) act(() => post('reconnectAsk', { ids: [...pick] }), 'پیام اتصال دوباره فرستاده شد').then(() => setPick(new Set())); }}>درخواست اتصال دوباره</button></div>
      {!d.metaReady && <div className="card small sub">برای جابه‌جایی از Zernio به متای خودمون: اول App Secret رو در config.php بذار و ig_provider رو 'meta' کن؛ بعد برای حساب‌های Zernio «درخواست اتصال دوباره» بفرست. با اتصال دوباره، حساب روی متای خودمون وصل می‌شه.</div>}
      <div className="card flush"><div className="tw"><table className="t"><thead><tr><th className="ck"><input type="checkbox" checked={list.length > 0 && list.every((x: any) => pick.has(x.id))} onChange={(e) => setPick(e.target.checked ? new Set(list.map((x: any) => x.id)) : new Set())} /></th><th>فروشگاه</th><th>حساب</th><th>از</th><th>وضعیت</th><th>آخرین خطا</th><th>وصل شده</th></tr></thead>
        <tbody>{list.map((x: any) => (
          <tr key={x.id}><td className="ck"><input type="checkbox" checked={pick.has(x.id)} onChange={() => { const n = new Set(pick); n.has(x.id) ? n.delete(x.id) : n.add(x.id); setPick(n); }} /></td>
            <td className="ltr" style={{ cursor: 'pointer' }} onClick={() => openUser(x.userId)}>{fa(x.phone ?? '')}</td><td className="ltr">{x.platform === 'whatsapp' ? 'WA ' : 'IG '}{x.username ? '@' + x.username : ''}</td>
            <td><span className={'pill ' + (x.provider === 'meta' ? 'p-good' : 'p-brand')}>{x.provider === 'meta' ? 'متا' : 'Zernio'}</span></td>
            <td><span className={'pill ' + (x.status === 'active' && x.tokenOk ? 'p-good' : 'p-bad')}>{x.status === 'active' ? (x.tokenOk ? 'فعال' : 'توکن نداره') : x.status}</span>{x.askedAt && <div className="tiny sub">درخواست {ago(x.askedAt)}</div>}</td>
            <td className="tiny">{x.error ? <>{x.error}<div className="sub">{ago(x.errorAt)}</div></> : '—'}</td><td className="tiny">{jdate(x.connectedAt)}</td></tr>))}</tbody></table></div></div>
    </>
  );
}

const REPORT_KIND: Record<string, string> = { scam: 'کلاهبرداری', banned: 'کالای ممنوع', fake: 'جعل نام/نشان', other: 'دیگه' };

function SiteReports() {
  const { data: d } = useQuery(() => get<any>('siteReports'), []);
  const act = useAction();
  const open = (d?.list ?? []).filter((x: any) => !x.done);
  if (!open.length) return null;
  return (
    <Card title={`گزارش‌های تخلف · ${fa(open.length)}`}>
      <div className="tiny sub">از دکمه‌ی «گزارش تخلف» پایین سایت فروشگاه‌ها. بررسی کن؛ اگه درست بود، سایت رو از جدول پایین «پایین بیار».</div>
      {open.map((x: any) => <div key={x.id} className="list-item small">
        <span className="pill p-bad">{REPORT_KIND[x.kind] ?? x.kind}</span>
        <span className="sp">{x.url ? <a href={x.url} target="_blank" rel="noreferrer" className="ltr">{x.sub}</a> : '—'}{x.text && <div className="tiny">{x.text}</div>}{x.contact && <div className="tiny sub">تماس: {x.contact}</div>}<div className="tiny sub">{ago(x.at)}</div></span>
        <button className="btn sm" onClick={() => act(() => post('siteReportDone', { id: x.id }), 'بررسی شد')}>بررسی شد</button></div>)}
    </Card>
  );
}

const DAY_MS = 86400000;
const daysLeft = (t: number) => Math.max(0, Math.ceil((t - Date.now()) / DAY_MS));
/** What a website is now: a week or less to the end is «رو به پایان», free or paid. */
const siteKind = (x: any): 'active' | 'trial' | 'soon' | 'closed' => (x.plan === 'closed' || x.plan === 'none' ? 'closed' : x.until && daysLeft(x.until) <= 7 ? 'soon' : x.plan);
const SITE_KIND: Record<string, [string, string]> = { active: ['فعال', 'p-good'], trial: ['رایگان', 'p-mute'], soon: ['رو به پایان', 'p-warn'], closed: ['بسته', 'p-bad'] };

function SiteTime({ x }: { x: any }) {
  const k = siteKind(x);
  return (
    <>
      <span className={'pill ' + SITE_KIND[k][1]}>{SITE_KIND[k][0]}{k === 'soon' && x.plan === 'trial' ? ' · رایگان' : ''}</span>
      {x.until && <div className="tiny sub">{k === 'closed' ? `تموم شد ${jdate(x.until)}` : `${fa(daysLeft(x.until))} روز · تا ${jdate(x.until)}`}</div>}
      {k === 'closed' && x.erase && <div className="tiny" style={{ color: 'var(--bad)' }}>{fa(daysLeft(x.erase))} روز تا پاک شدن</div>}
    </>
  );
}

/** Days of the website given or taken back, always with a reason (it's kept in the log). */
function SiteDays({ x, onClose }: { x: any; onClose: () => void }) {
  const [n, setN] = useState('7');
  const [take, setTake] = useState(false);
  const [why, setWhy] = useState('');
  const act = useAction();
  const v = parseMoney(n);
  const from = Math.max(Date.now(), x.until ?? 0);
  const to = take ? Math.max(Date.now(), from - v * DAY_MS) : from + v * DAY_MS;
  return (
    <Modal title={`زمان سایت · ${x.name || fa(x.phone ?? '')}`} onClose={onClose}>
      <Seg value={take ? 'take' : 'give'} onChange={(k) => setTake(k === 'take')} items={[['give', 'اضافه کردن'], ['take', 'کم کردن']]} />
      <label className="field">چند روز<input className="inp num" value={fa(n)} onChange={(e) => setN(String(parseMoney(e.target.value)))} /></label>
      <label className="field">دلیل (توی لاگ می‌مونه)<input className="inp" value={why} onChange={(e) => setWhy(e.target.value)} placeholder={take ? 'مثلاً اشتباهی اضافه شده بود' : 'مثلاً جبران قطعی'} /></label>
      <div className="small sub">الان: {x.until ? jdate(x.until) : 'بدون زمان'} ← بعدش: <b>{jdate(to)}</b>{take ? '' : ' · به فروشنده توی اینزو خبر داده می‌شه.'}{take && x.plan === 'trial' ? ' · روزهای دوره‌ی رایگان با این کم نمی‌شه.' : ''}</div>
      <div className="row"><button className={'btn ' + (take ? '' : 'pri')} disabled={v < 1 || v > 365 || !why.trim()} onClick={async () => { if (await act(() => post('siteDays', { userId: x.userId, days: take ? -v : v, reason: why.trim() }), 'ذخیره شد')) onClose(); }}>{take ? 'کم کن' : 'اضافه کن'}</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function SiteHistory({ x, onClose }: { x: any; onClose: () => void }) {
  const { data: d, error } = useQuery(() => get<any>(`siteHistory&userId=${x.userId}`), [x.userId]);
  return (
    <Modal title={`خریدهای سایت · ${x.name || fa(x.phone ?? '')}`} onClose={onClose}>
      <Err e={error} />
      {!d ? !error && <Skel h={120} /> : d.list.length === 0 ? <Empty text="هنوز برای سایت چیزی نخریده." /> : d.list.map((h: any, i: number) => (
        <div key={i} className="list-item small">
          <span className={'pill ' + (h.kind === 'buy' ? 'p-good' : h.kind === 'refund' ? 'p-bad' : 'p-mute')}>{h.kind === 'buy' ? 'خرید' : h.kind === 'refund' ? 'برگشت خورد' : h.days > 0 ? 'هدیه' : 'کم شد'}</span>
          <span className="sp"><b>{h.kind === 'days' ? `${fa(Math.abs(h.days))} روز` : h.title}</b>
            <div className="tiny sub">{h.kind === 'days' ? `${h.title} · ${h.by}` : <>{toman(h.amount)} تومان{h.site !== h.amount && ` (سهم سایت ${toman(h.site)})`}{h.ref && ` · پیگیری ${fa(h.ref)}`}</>}</div></span>
          <span className="tiny sub">{jdate(h.at)}</span>
        </div>
      ))}
    </Modal>
  );
}

function Sites() {
  const { data: d, error } = useQuery(() => get<any>('sites'), []);
  const [f, setF] = useState<'all' | 'active' | 'trial' | 'soon' | 'closed' | 'domain' | 'down'>('all');
  const [days, setDays] = useState<any>(null);
  const [hist, setHist] = useState<any>(null);
  const act = useAction();
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={300} />;
  const queue = d.list.filter((x: any) => x.domain && !x.domainAdded);
  const kind = (x: any) => siteKind(x);
  const count = (k: string) => d.list.filter((x: any) => kind(x) === k).length;
  const list = d.list.filter((x: any) => f === 'all' || (f === 'domain' ? x.domain : f === 'down' ? x.takenDown : kind(x) === f))
    .sort((a: any, b: any) => (f === 'soon' ? a.until - b.until : f === 'closed' ? (a.erase ?? 9e15) - (b.erase ?? 9e15) : 0));
  return (
    <>
      <div className="grid kpis"><Kpi label="سایت منتشرشده" value={num(d.list.filter((x: any) => x.published && !x.takenDown).length)} unit="" money={false} />
        <Kpi label="سفارش از سایت‌ها" value={num(d.list.reduce((a: number, x: any) => a + x.orders, 0))} unit="" money={false} /><Kpi label="دامنه‌ی منتظر cPanel" value={num(queue.length)} unit="" money={false} />
        <Kpi label="رو به پایان (۷ روز)" value={num(count('soon'))} unit="" money={false} />
        <Kpi label="درآمد سایت‌ساز" value={d.income} hint="سهم سایت از «اشتراک + سایت» هم حساب شده؛ بازپرداخت‌ها کم شده" /><Kpi label="۳۰ روز اخیر سایت‌ساز" value={d.income30} /></div>
      {queue.length > 0 && <Card title="صف دامنه‌های اختصاصی">
        <div className="tiny sub">هر کدوم: cPanel › Domains › اضافه کردن با ریشه‌ی inzo/shop، بعد AutoSSL؛ بعد اینجا «اضافه شد».</div>
        {queue.map((x: any) => <div key={x.userId} className="list-item small"><span className="ltr b">{x.domain}</span><span className="sp tiny sub">{x.name} · {fa(x.phone ?? '')}</span><button className="btn sm" onClick={() => act(() => post('domainAdded', { userId: x.userId, added: true }), 'علامت خورد')}>اضافه شد</button></div>)}
      </Card>}
      <SiteReports />
      <div className="row"><Seg value={f} onChange={setF} items={[['all', 'همه'], ['active', `فعال ${fa(count('active'))}`], ['trial', `رایگان ${fa(count('trial'))}`], ['soon', `رو به پایان ${fa(count('soon'))}`], ['closed', `بسته ${fa(count('closed'))}`], ['domain', 'با دامنه‌ی اختصاصی'], ['down', 'پایین‌آورده‌شده']]} /></div>
      <div className="card flush"><div className="tw"><table className="t"><thead><tr><th>سایت</th><th>فروشگاه</th><th className="n">محصول</th><th className="n">سفارش</th><th>آخرین سفارش</th><th>زمان سایت</th><th className="n">پرداختی</th><th>وضعیت</th><th /></tr></thead>
        <tbody>{list.map((x: any) => (
          <tr key={x.userId}><td>{x.built ? <a href={x.url} target="_blank" rel="noreferrer" className="ltr">{x.sub}.{d.host}</a> : <span className="sub">هنوز نساخته</span>}{x.domain && <div className="tiny sub ltr">{x.domain}{x.domainAdded ? ' ✓' : ''}</div>}</td>
            <td style={{ cursor: 'pointer' }} onClick={() => openUser(x.userId)}>{x.name || '—'}<div className="tiny sub ltr">{fa(x.phone ?? '')}</div></td><td className="n">{num(x.products)}</td><td className="n">{num(x.orders)}</td><td className="tiny">{x.lastOrder ? ago(x.lastOrder) : '—'}</td>
            <td><SiteTime x={x} /></td><td className="n">{x.paid > 0 ? toman(x.paid) : '—'}{x.buys > 0 && <div className="tiny sub">{fa(x.buys)} خرید</div>}</td>
            <td>{x.reports > 0 && <span className="pill p-warn" style={{ marginInlineEnd: 4 }}>{fa(x.reports)} گزارش</span>}{x.takenDown ? <span className="pill p-bad" title={x.reason}>پایین آورده شد</span> : !x.built ? <span className="pill p-mute">—</span> : x.published ? (x.plan === 'closed' ? <span className="pill p-mute">موقتاً بسته</span> : <span className="pill p-good">منتشر</span>) : <span className="pill p-mute">پیش‌نویس</span>}</td>
            <td><div className="row" style={{ gap: 6, flexWrap: 'nowrap' }}><button className="btn sm" onClick={() => setDays(x)}>روز</button><button className="btn sm" onClick={() => setHist(x)}>خریدها</button>{!x.built ? null : x.takenDown
              ? <button className="btn sm" onClick={() => act(() => post('siteTakedown', { userId: x.userId, down: false }), 'برگشت')}>برگردون</button>
              : <button className="btn sm" onClick={() => { const r = prompt('دلیل (به فروشنده نشون داده می‌شه):'); if (r) act(() => post('siteTakedown', { userId: x.userId, down: true, reason: r }), 'سایت پایین آورده شد'); }}>پایین بیار</button>}</div></td></tr>))}</tbody></table></div>{list.length === 0 && <Empty text="هیچ سایتی این‌جا نیست." />}</div>
      {days && <SiteDays x={days} onClose={() => setDays(null)} />}
      {hist && <SiteHistory x={hist} onClose={() => setHist(null)} />}
    </>
  );
}

// ════════════════════════════ پایداری و امنیت ════════════════════════════

export function Stability({ me }: { me: Admin }) {
  const { data: d, error } = useQuery(() => get<any>('stability'), []);
  const act = useAction();
  const [urls, setUrls] = useState<string | null>(null);
  const [ip, setIp] = useState<{ mode: string; list: string } | null>(null);
  const [keys, setKeys] = useState<{ key: string; syncMaster: string } | null>(null);
  const keyLog = useMemo(() => d?.sync.log ?? [], [d]);
  if (error) return <Err e={error} />;
  if (!d) return <Skel h={400} />;
  const ipv = ip ?? { mode: d.ip.mode, list: d.ip.list.join('\n') };
  const sw = (on: boolean, label: string, f: () => void) => <button className={'switch' + (on ? ' on' : '')} aria-label={label} onClick={f} />;
  return (
    <>
      <Head title="پایداری و امنیت" sub="پشتیبان بیرون از هاست، در دسترس بودن، آدرس‌های مجاز پنل، کلیدهای همگام‌سازی، خطاها بر اساس نسخه و گوشی، گزارش شبانه" />
      <Card title="در دسترس بودن" right={<div className="row small">{sw(d.uptimeOn, 'بررسی خودکار', () => act(() => post('stabilitySave', { uptimeOn: !d.uptimeOn }), 'ذخیره شد'))} بررسی خودکار<button className="btn sm" onClick={() => act(() => post('uptimeNow'), 'بررسی شد')}>الان بررسی کن</button></div>} flush>
        {d.uptime.map((u: any) => (
          <div key={u.name} className="list-item small" style={{ padding: '10px 16px' }}>
            <span className={'pill ' + (u.ok === null ? 'p-mute' : u.ok ? 'p-good' : 'p-bad')}>{u.ok === null ? '—' : u.ok ? 'سالم' : 'قطع'}</span>
            <div className="sp"><b>{u.name}</b> <span className="tiny sub ltr">{u.url}</span>{u.note && <div className="tiny" style={{ color: 'var(--bad)' }}>{u.note}</div>}</div>
            <span className="tiny sub">۲۴ ساعت: {u.day === null ? '—' : pct(u.day)} · هفته: {u.week === null ? '—' : pct(u.week)} · {u.avgMs ? `${fa(u.avgMs)}ms` : ''}</span>
          </div>
        ))}
        <div style={{ padding: 12 }}>
          <label className="field">آدرس‌های دیگه برای بررسی (هر خط یکی، با https)<textarea className="inp ltr" rows={3} value={urls ?? d.uptimeUrls.join('\n')} onChange={(e) => setUrls(e.target.value)} placeholder="https://inzo.chat" /></label>
          <button className="btn sm" onClick={() => act(() => post('stabilitySave', { uptimeUrls: (urls ?? '').split('\n') }), 'ذخیره شد')}>ذخیره</button>
          <div className="tiny sub">با هر اجرای cron بررسی می‌شه (اگه cron ساعتی باشه، ساعتی). دو بار پشت‌سرهم قطع = پیام به ربات گزارش، و یه پیام وقتی برگشت. برای وقتی که کل هاست خاموشه، یه مانیتور بیرونی (مثل UptimeRobot) هم کنارش بذار.</div>
        </div>
      </Card>
      <div className="split">
        <Card title="پشتیبان بیرون از هاست" right={sw(d.backup.offsiteOn, 'پشتیبان بیرون از هاست', () => act(() => post('stabilitySave', { offsiteOn: !d.backup.offsiteOn }), 'ذخیره شد'))}>
          <div className="small">هر شب (بعد از ساعت ۳) پشتیبان کامل دیتابیس قفل می‌شه (AES-256) و به چت ربات گزارش ({d.backup.bot === 'bale' ? 'بله' : d.backup.bot ? 'تلگرام' : 'تنظیم نشده'}) فرستاده می‌شه.</div>
          <div className="small sub">آخرین پشتیبان روی هاست: {d.backup.last ? ago(d.backup.last) : '—'}</div>
          {d.backup.offsite && <div className="small">آخرین ارسال: <span className={'pill ' + (d.backup.offsite.ok ? 'p-good' : 'p-bad')}>{d.backup.offsite.ok ? 'رسید' : 'نرسید'}</span> {d.backup.offsite.at ? ago(new Date(d.backup.offsite.at.replace(' ', 'T')).getTime()) : ''} · {fa(d.backup.offsite.mb ?? 0)} مگ {d.backup.offsite.why && <span className="tiny sub ltr">{d.backup.offsite.why}</span>}</div>}
          {!d.backup.botReady && <div className="pill p-warn">ربات گزارش در config.php تنظیم نشده</div>}
          <div className="row" style={{ marginTop: 8 }}><button className="btn" onClick={() => act(() => post('offsiteNow'), 'فرستاده شد')}>الان بفرست</button>
            <button className="btn" onClick={async () => { const code = prompt('کد ورود دومرحله‌ای:'); if (!code) return; try { setKeys(await post('backupKey', { code }) as any); } catch (e: any) { toast(e.message, true); } }}>نمایش کلیدها</button></div>
          {keys && <div className="card small" style={{ marginTop: 8 }}><b>این دو کلید رو بیرون از این سرور (جای امن) نگه دار:</b>
            <div className="tiny">کلید باز کردن پشتیبان:</div><div className="mono ltr tiny" style={{ wordBreak: 'break-all' }}>{keys.key}</div>
            <div className="tiny">کلید اصلی همگام‌سازی (sync_master_key):</div><div className="mono ltr tiny" style={{ wordBreak: 'break-all' }}>{keys.syncMaster}</div>
            <div className="tiny sub">بدون این‌ها، پشتیبانِ دیتابیس روی سرور جدید اطلاعات همگام‌سازی کاربرها رو باز نمی‌کنه.</div></div>}
        </Card>
        <Card title="آدرس‌های مجاز ورود به پنل">
          <Seg value={ipv.mode} onChange={(v) => setIp({ ...ipv, mode: v })} items={[['off', 'آزاد'], ['alert', 'آزاد + خبر برای آدرس جدید'], ['list', 'فقط آدرس‌های لیست']]} />
          {ipv.mode === 'list' && <label className="field" style={{ marginTop: 8 }}>هر خط یه آدرس (آخرش * یعنی هر آدرسی که با این شروع بشه)<textarea className="inp ltr" rows={4} value={ipv.list} onChange={(e) => setIp({ ...ipv, list: e.target.value })} /></label>}
          <div className="tiny sub">آدرس الان تو: <span className="ltr">{d.ip.mine}</span> — اگه «فقط لیست» رو بزنی، خودش به لیست اضافه می‌شه.</div>
          <button className="btn pri" disabled={me.role !== 'owner'} onClick={() => act(() => post('stabilitySave', { ipMode: ipv.mode, ipList: ipv.list.split('\n') }), 'ذخیره شد')}>ذخیره</button>
          <div className="small" style={{ marginTop: 12 }}>گزارش شبانه در ربات {sw(d.report.on, 'گزارش شبانه', () => act(() => post('stabilitySave', { reportOn: !d.report.on }), 'ذخیره شد'))}{!d.report.ready && <span className="pill p-warn">ربات تنظیم نشده</span>}</div>
          <div className="tiny sub">کاربر جدید، فروش، خطاها، هزینه‌ی هوش مصنوعی و تایپ صوتی — هر شب بعد از ساعت ۲۲.</div>
        </Card>
      </div>
      <Card title="همگام‌سازی و کلیدها">
        <div className="small">روش: <b>{d.sync.e2e ? 'سرتاسری (کلید فقط روی گوشی‌ها)' : 'پشتیبان امن روی سرور'}</b> · کلید اصلی در: <b>{d.sync.master === 'config' ? 'config.php' : 'فایل storage/keys'}</b> · {fa(d.sync.kept)} از {fa(d.sync.accounts)} حساب کلیدشون روی سرور نگه داشته شده</div>
        {d.sync.master !== 'config' && <div className="tiny sub">بهتره کلید اصلی رو (از «نمایش کلیدها») به‌صورت sync_master_key در config.php بذاری و یه نسخه هم بیرون از سرور نگه داری.</div>}
        <div className="small b" style={{ marginTop: 10 }}>هر بار که کلید یه حساب به دستگاهی داده شد</div>
        {keyLog.length === 0 ? <Empty text="هنوز موردی نیست." /> : keyLog.map((k: any, i: number) => (
          <div key={i} className="list-item small" style={{ cursor: 'pointer' }} onClick={() => openUser(k.userId)}>
            <span className={'pill ' + (k.what === 'kept' ? 'p-mute' : 'p-brand')}>{k.what === 'kept' ? 'نگه داشته شد' : 'داده شد'}</span><span className="ltr">{fa(k.phone ?? '')}</span>
            <span className="sp">{k.device ?? ''}{k.member ? ' (همکار)' : ''}</span><span className="tiny sub ltr">{k.ip}</span><span className="tiny sub">{ago(k.at)}</span>
          </div>
        ))}
      </Card>
      <div className="split">
        <Card title="خطاها بر اساس نسخه (۳۰ روز)">
          {d.errors.byVersion.length === 0 ? <Empty text="خطای حل‌نشده‌ای نیست." /> : d.errors.byVersion.map((x: any) => <div key={x.version} className="row small"><span className="ltr" style={{ width: 70 }}>{x.version}</span><Bar value={x.count} max={d.errors.byVersion[0].count} color="var(--bad)" /><span className="num" style={{ width: 120, textAlign: 'left' }}>{num(x.count)} بار · {num(x.users)} کاربر</span></div>)}
        </Card>
        <Card title="خطاها بر اساس گوشی (۳۰ روز)">
          {d.errors.byModel.length === 0 ? <Empty text="خطای حل‌نشده‌ای نیست." /> : d.errors.byModel.map((x: any) => <div key={x.model} className="row small"><span style={{ width: 150 }}>{x.model}</span><Bar value={x.count} max={d.errors.byModel[0].count} color="var(--bad)" /><span className="num" style={{ width: 60, textAlign: 'left' }}>{num(x.count)}</span></div>)}
        </Card>
      </div>
    </>
  );
}

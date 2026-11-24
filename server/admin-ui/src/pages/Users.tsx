import { useState } from 'react';
import { api, type UserFilter } from '../api';
import type { Admin, PlanId, PayMethod } from '../api/types';
import { PLANS, METHODS, TX_KINDS, planOf, PLATFORMS, CHANNEL_NAMES } from '../api/config';
import { useQuery, useAction } from '../lib/hooks';
import { exportXlsx } from '../lib/export';
import { StatusPill, STATUS, Drawer, Modal, Skel, Icon } from '../components/ui';
import { toman, num, jdate, fa, ago, parseMoney, DAY } from '../lib/format';

const phone = (p: string) => fa(p.length === 11 ? `${p.slice(0, 4)} ${p.slice(4, 7)} ${p.slice(7)}` : p);

export default function Users({ me }: { me: Admin }) {
  const [f, setF] = useState<UserFilter>({ status: 'all', plan: 'all', mode: 'all', sort: 'new', page: 0, q: '' });
  const [sel, setSel] = useState<string | null>(null);
  const { data, error } = useQuery(() => api.users(f), [JSON.stringify(f)]);
  const set = (p: Partial<UserFilter>) => setF({ ...f, page: 0, ...p });
  const c = data?.counts;

  return (
    <>
      <div className="top">
        <div><h1>کاربران و اشتراک‌ها</h1><div className="sub small">روی هر ردیف بزن تا پرونده‌ی کامل اون کاربر باز بشه</div></div>
        <div className="row">
          <div className="row" style={{ position: 'relative' }}>
            <input className="inp" style={{ width: 280, paddingRight: 36 }} placeholder="شماره موبایل یا یادداشت…" value={f.q} onChange={(e) => set({ q: e.target.value })} aria-label="جستجو" />
            <span className="mute" style={{ position: 'absolute', right: 10, top: 10, display: 'flex' }}><Icon.search /></span>
          </div>
          <button className="btn" disabled={!data} onClick={() => data && exportXlsx('Inzo-Users', [{ name: 'کاربران', rows: data.all.map((r) => ({ موبایل: r.phone, پکیج: planOf(r.plan).name, وضعیت: STATUS[r.status][0], حالت: r.mode === 'personal' ? 'شخصی' : 'کسب‌وکار', 'تاریخ ثبت‌نام': jdate(r.createdAt), 'پایان اشتراک': jdate(r.subEnd), ...(data.money ? { 'کل پرداخت': r.paid } : {}), 'هوش مصنوعی این ماه': r.aiUsed, 'آخرین فعالیت': r.lastSeen ? jdate(r.lastSeen) : '', دستگاه: r.platform ? PLATFORMS[r.platform] ?? r.platform : '', نسخه: r.appVersion ?? '', مدل: r.model ?? '', همکار: r.partner ?? '', 'دستگاه مشترک': r.sharedDevice || '', یادداشت: r.note ?? '' })) }])}><Icon.down /> اکسل</button>
        </div>
      </div>

      {error && <div className="card bad">{error}</div>}

      <div className="chips">
        {([['all', 'همه'], ['active', 'اشتراک فعال'], ['expiring', 'تمدید نزدیک'], ['trial', 'دوره‌ی رایگان'], ['expired', 'منقضی'], ['suspended', 'معلق']] as const).map(([k, l]) => (
          <button key={k} className={'chip' + (f.status === k ? ' on' : '')} onClick={() => set({ status: k })}>{l} {c && <span className="n">{num(c[k])}</span>}</button>
        ))}
        {c && c.shared > 0 && <button className={'chip' + (f.shared ? ' on' : '')} onClick={() => set({ shared: !f.shared })}>⚠ دستگاه مشترک <span className="n">{num(c.shared)}</span></button>}
      </div>

      <div className="card flush">
        <div className="row" style={{ padding: '12px 16px' }}>
          <select className="inp" value={f.plan} onChange={(e) => set({ plan: e.target.value as any })} aria-label="پکیج"><option value="all">همه‌ی پکیج‌ها</option>{PLANS.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}</select>
          <select className="inp" value={f.mode} onChange={(e) => set({ mode: e.target.value as any })} aria-label="حالت"><option value="all">شخصی و کسب‌وکار</option><option value="business">کسب‌وکار</option><option value="personal">شخصی</option></select>
          <select className="inp" value={f.platform ?? 'all'} onChange={(e) => set({ platform: e.target.value })} aria-label="سیستم‌عامل"><option value="all">همه‌ی دستگاه‌ها</option>{Object.entries(PLATFORMS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}<option value="none">نامشخص</option></select>
          <select className="inp" value={f.sort} onChange={(e) => set({ sort: e.target.value as any })} aria-label="مرتب‌سازی"><option value="new">جدیدترین</option><option value="seen">آخرین فعالیت</option><option value="end">نزدیک‌ترین پایان اشتراک</option>{data?.money && <option value="paid">بیشترین پرداخت</option>}</select>
          <span className="sp" />
          {data && <span className="small sub">{num(data.total)} کاربر</span>}
        </div>
        <div className="tw">
          <table className="t" style={{ minWidth: 860 }}>
            <thead><tr><th>کاربر</th><th>پکیج</th><th>وضعیت</th><th>پایان اشتراک</th><th className="n">هوش مصنوعی</th>{data?.money && <th className="n">کل پرداخت</th>}<th>آخرین فعالیت</th><th>ثبت‌نام</th></tr></thead>
            <tbody>
              {!data && !error && <tr><td colSpan={8}><Skel h={300} /></td></tr>}
              {data?.rows.map((r) => {
                const left = Math.ceil((r.subEnd - Date.now()) / DAY);
                return (
                  <tr key={r.id} className={'click' + (sel === r.id ? ' sel' : '')} onClick={() => setSel(r.id)}>
                    <td><div className="b ltr num" style={{ textAlign: 'right' }}>{phone(r.phone)}</div><div className="tiny sub">{r.mode === 'personal' ? 'شخصی' : 'کسب‌وکار'}{r.platform ? ` · ${PLATFORMS[r.platform] ?? r.platform}` : ''}{r.appVersion ? ` ${fa(r.appVersion)}` : ''}{r.sharedDevice > 0 && <span className="warn b" title="این دستگاه با حساب‌های دیگه هم وارد شده"> · ⚠ دستگاه مشترک</span>}{r.note ? ` · ${r.note.slice(0, 30)}` : ''}</div></td>
                    <td className="small">{planOf(r.plan).name}</td>
                    <td><StatusPill s={r.status} /></td>
                    <td className="num small">{jdate(r.subEnd)}<div className={'tiny ' + (left < 0 ? 'mute' : left <= 7 ? 'warn' : 'sub')}>{left < 0 ? `${fa(-left)} روز گذشته` : `${fa(left)} روز مونده`}</div></td>
                    <td className="n small"><span className={r.aiUsed >= r.aiQuota ? 'warn b' : ''}>{num(r.aiUsed)}</span><span className="mute"> / {num(r.aiQuota)}</span>{r.aiExtra > 0 && <div className="tiny sub">+{num(r.aiExtra)} بسته</div>}</td>
                    {data.money && <td className="n b">{r.paid ? toman(r.paid) : <span className="mute">—</span>}</td>}
                    <td className="small sub">{r.lastSeen ? ago(r.lastSeen) : '—'}</td>
                    <td className="small sub">{ago(r.createdAt)}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {data && !data.rows.length && <div className="empty">{data.counts.all ? 'چیزی پیدا نشد.' : 'هنوز کسی ثبت‌نام نکرده.'}</div>}
        </div>
        {data && data.pages > 1 && (
          <div className="row" style={{ padding: 12, justifyContent: 'center' }}>
            <button className="btn sm" disabled={!f.page} onClick={() => setF({ ...f, page: (f.page ?? 0) - 1 })}>قبلی</button>
            <span className="small sub">صفحه‌ی {fa((f.page ?? 0) + 1)} از {fa(data.pages)}</span>
            <button className="btn sm" disabled={(f.page ?? 0) >= data.pages - 1} onClick={() => setF({ ...f, page: (f.page ?? 0) + 1 })}>بعدی</button>
          </div>
        )}
      </div>
      {sel && <UserDrawer id={sel} me={me} onClose={() => setSel(null)} />}
    </>
  );
}

function UserDrawer({ id, me, onClose }: { id: string; me: Admin; onClose: () => void }) {
  const { data } = useQuery(() => api.user(id), [id]);
  const [modal, setModal] = useState<'extend' | 'gift' | 'suspend' | 'ai' | null>(null);
  const [note, setNote] = useState<string | null>(null);
  const act = useAction();
  const canMoney = me.role === 'owner' || me.role === 'finance';
  const canManage = me.role !== 'marketing';
  if (!data) return <Drawer onClose={onClose}><Skel h={500} /></Drawer>;
  const s = data.user;
  const q = s.aiQuota || 1;
  return (
    <Drawer onClose={onClose}>
      <div className="row"><button className="btn ghost sm" onClick={onClose} aria-label="بستن"><Icon.x /></button><span className="sp" /><StatusPill s={s.status} /></div>
      <div className="card">
        <div className="row" style={{ gap: 12 }}>
          <div className="avatar" style={{ width: 52, height: 52, fontSize: 20 }}>{fa(s.phone.slice(-2))}</div>
          <div className="sp"><div className="xb ltr num" style={{ fontSize: 18, textAlign: 'right' }}>{phone(s.phone)}</div><div className="small sub">{s.mode === 'personal' ? 'حالت شخصی' : 'حالت کسب‌وکار'} · {fa(s.devices)} دستگاه وارد شده</div></div>
        </div>
        {s.sharedDevice > 0 && <div className="small warn" style={{ marginTop: 8 }}>⚠ این دستگاه با {fa(s.sharedDevice)} حساب دیگه هم وارد شده — ممکنه برای دوره‌ی رایگان چند حساب ساخته باشه.</div>}
        {s.suspended && <div className="small bad" style={{ marginTop: 8 }}>دلیل تعلیق: {s.suspendReason}</div>}
        <div className="grid" style={{ gridTemplateColumns: '1fr 1fr', marginTop: 12, gap: 8 }}>
          <div className="stat"><div className="k">پکیج</div><div className="v">{planOf(s.plan).name}</div></div>
          <div className="stat"><div className="k">پایان اشتراک</div><div className="v num">{jdate(s.subEnd)}</div></div>
          {data.money && <div className="stat"><div className="k">کل پرداخت</div><div className="v num">{toman(s.paid)} ت</div></div>}
          <div className="stat"><div className="k">عضو از</div><div className="v num">{jdate(s.createdAt)}</div></div>
          <div className="stat"><div className="k">آخرین فعالیت</div><div className="v small">{s.lastSeen ? ago(s.lastSeen) : '—'}</div></div>
          <div className="stat" style={{ gridColumn: 'span 2' }}><div className="row k"><span className="sp">هوش مصنوعی این ماه</span><span className="num">{num(s.aiUsed)} از {num(s.aiQuota)}{s.aiExtra > 0 && ` · +${num(s.aiExtra)} بسته`}</span></div><div className="bar" style={{ marginTop: 6 }}><i style={{ width: `${Math.min(100, (s.aiUsed / q) * 100)}%`, background: s.aiUsed >= q ? 'var(--warn)' : 'var(--brand)' }} /></div></div>
        </div>
        {canManage && (
          <div className="row" style={{ marginTop: 12 }}>
            {canMoney && <button className="btn pri" onClick={() => setModal('extend')}>تمدید / ثبت پرداخت</button>}
            <button className="btn" onClick={() => setModal('gift')}>هدیه‌ی روز</button>
            <button className="btn" onClick={() => setModal('ai')}>پیام هوش مصنوعی</button>
            {s.suspended ? <button className="btn" onClick={() => act(() => api.unsuspend(id), 'تعلیق برداشته شد')}>رفع تعلیق</button> : <button className="btn danger" onClick={() => setModal('suspend')}>تعلیق</button>}
            {(me.role === 'owner' || me.role === 'support') && s.devices > 0 && <button className="btn ghost" onClick={() => confirm('از همه‌ی دستگاه‌ها خارج بشه؟') && act(() => api.signOutUser(id), 'خارج شد')}>خروج از دستگاه‌ها</button>}
          </div>
        )}
      </div>

      <div className="card">
        <h3 style={{ marginBottom: 8 }}>دستگاه و استفاده</h3>
        <div className="grid" style={{ gridTemplateColumns: '1fr 1fr', gap: 8 }}>
          <div className="stat"><div className="k">دستگاه</div><div className="v small">{s.platform ? PLATFORMS[s.platform] ?? s.platform : '—'}{s.model && <div className="tiny sub ltr" style={{ textAlign: 'right' }}>{s.model}</div>}</div></div>
          <div className="stat"><div className="k">نسخه‌ی برنامه</div><div className="v small ltr" style={{ textAlign: 'right' }}>{s.appVersion ? fa(s.appVersion) : '—'}</div></div>
          {s.partner && <div className="stat" style={{ gridColumn: 'span 2' }}><div className="k">از طرف همکار</div><div className="v small mono">{s.partner}</div></div>}
        </div>
        {s.usage ? (
          <>
            {s.usage.channels.length > 0 && <div className="chips" style={{ marginTop: 10 }}>{s.usage.channels.map((c) => <span key={c} className="pill p-brand">{CHANNEL_NAMES[c] ?? c}</span>)}</div>}
            <div className="grid" style={{ gridTemplateColumns: 'repeat(3, 1fr)', gap: 8, marginTop: 10 }}>
              {([['گفتگو', s.usage.chats], ['پیام دریافتی', s.usage.msgs_in], ['پیام ارسالی', s.usage.msgs_out], ['پاسخ خودکار', s.usage.auto_replies], ['پاسخ هوش مصنوعی', s.usage.ai_replies], ['سفارش', s.usage.orders]] as const).map(([k, v]) => <div key={k} className="stat"><div className="k">{k}</div><div className="v num">{num(v)}</div></div>)}
            </div>
            <div className="tiny sub" style={{ marginTop: 6 }}>آمار آخرین روز فعالیت</div>
          </>
        ) : <div className="tiny sub" style={{ marginTop: 8 }}>آمار استفاده از نسخه‌ی بعدی برنامه ثبت می‌شه.</div>}
      </div>

      <div className="card">
        <div className="cardhead"><h3>یادداشت داخلی</h3>{note === null && canManage && <button className="btn sm ghost" onClick={() => setNote(s.note ?? '')}>ویرایش</button>}</div>
        {note === null ? <div className="small">{s.note || <span className="mute">یادداشتی نیست.</span>}</div> : (
          <div className="col"><textarea className="inp" value={note} onChange={(e) => setNote(e.target.value)} /><div className="row"><button className="btn sm pri" onClick={async () => { await act(() => api.setNote(id, note), 'ذخیره شد'); setNote(null); }}>ذخیره</button><button className="btn sm" onClick={() => setNote(null)}>انصراف</button></div></div>
        )}
      </div>

      {data.money && (
        <div className="card">
          <h3 style={{ marginBottom: 6 }}>پرداخت‌ها</h3>
          {data.txs.length === 0 && <div className="small mute">هنوز پرداختی نداشته.</div>}
          {data.txs.map((t) => (
            <div key={t.id} className="list-item small">
              <span className={'pill ' + (t.kind === 'refund' ? 'p-warn' : 'p-good')}>{TX_KINDS[t.kind]}</span>
              <span className="sp">{planOf(t.plan!).name} · {t.method && METHODS[t.method]?.name}{t.coupon && <span className="pill p-brand" style={{ marginInlineStart: 6 }}>{t.coupon}</span>}<div className="tiny sub num">{jdate(t.at)}{t.ref && ` · ${fa(t.ref)}`}{t.by && ` · ${t.by}`}</div></span>
              <span className={'b num ' + (t.kind === 'refund' ? 'bad' : '')}>{t.kind === 'refund' ? '−' : ''}{toman(t.amount)}</span>
            </div>
          ))}
        </div>
      )}

      {data.log.length > 0 && (
        <div className="card">
          <h3 style={{ marginBottom: 6 }}>سابقه‌ی تغییرات</h3>
          {data.log.map((l) => <div key={l.id} className="small" style={{ padding: '5px 0' }}><b>{l.by}</b> — {l.action}{l.detail && <span className="sub"> ({fa(l.detail)})</span>} <span className="mute tiny">{ago(l.at)}</span></div>)}
        </div>
      )}

      {modal === 'extend' && <ExtendModal id={id} cur={s.plan} onClose={() => setModal(null)} />}
      {modal === 'gift' && <GiftModal id={id} onClose={() => setModal(null)} />}
      {modal === 'ai' && <AiModal id={id} onClose={() => setModal(null)} />}
      {modal === 'suspend' && <SuspendModal id={id} onClose={() => setModal(null)} />}
    </Drawer>
  );
}

function ExtendModal({ id, cur, onClose }: { id: string; cur: PlanId; onClose: () => void }) {
  const paidPlans = PLANS.filter((p) => p.months);
  const [plan, setPlan] = useState<PlanId>((paidPlans.find((p) => p.id === cur)?.id ?? 'm3') as PlanId);
  const [method, setMethod] = useState<PayMethod>('card');
  const [paid, setPaid] = useState(true);
  const [amount, setAmount] = useState(String(planOf(plan).price));
  const [ref, setRef] = useState('');
  const act = useAction();
  return (
    <Modal title="تمدید دستی" onClose={onClose}>
      <div className="small sub">برای وقتی که مشتری کارت‌به‌کارت کرده یا پرداخت خودکار مشکل داشته. پکیج بعد از پکیج فعلی شروع می‌شه.</div>
      <div className="seg">{paidPlans.map((p) => <button key={p.id} className={plan === p.id ? 'on' : ''} onClick={() => { setPlan(p.id as PlanId); setAmount(String(p.price)); }}>{p.name}</button>)}</div>
      <label className="row small"><input type="checkbox" checked={paid} onChange={(e) => setPaid(e.target.checked)} /> پرداخت انجام شده و باید در حسابداری ثبت بشه</label>
      {paid && (
        <>
          <div className="grid" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <label className="field">مبلغ (تومان)<input className="inp num" value={toman(parseMoney(amount))} onChange={(e) => setAmount(e.target.value)} /></label>
            <label className="field">روش<select className="inp" value={method} onChange={(e) => setMethod(e.target.value as PayMethod)}>{Object.entries(METHODS).map(([k, m]) => <option key={k} value={k}>{m.name}</option>)}</select></label>
          </div>
          <label className="field">شماره‌ی پیگیری / رسید<input className="inp ltr" value={ref} onChange={(e) => setRef(e.target.value)} /></label>
        </>
      )}
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.extend(id, plan, method, paid ? parseMoney(amount) : 0, ref), 'تمدید شد')) onClose(); }}>تمدید</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function GiftModal({ id, onClose }: { id: string; onClose: () => void }) {
  const [days, setDays] = useState(7);
  const [reason, setReason] = useState('');
  const act = useAction();
  return (
    <Modal title="هدیه‌ی روز رایگان" onClose={onClose}>
      <div className="chips">{[3, 7, 15, 30].map((d) => <button key={d} className={'chip' + (days === d ? ' on' : '')} onClick={() => setDays(d)}>{fa(d)} روز</button>)}</div>
      <label className="field">دلیل (در گزارش تغییرات ثبت می‌شه)<input className="inp" value={reason} onChange={(e) => setReason(e.target.value)} placeholder="مثلاً: جبران قطعی سرور" /></label>
      <div className="row"><button className="btn pri" disabled={!reason.trim()} onClick={async () => { if (await act(() => api.gift(id, days, reason.trim()), `${fa(days)} روز اضافه شد`)) onClose(); }}>اضافه کن</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function AiModal({ id, onClose }: { id: string; onClose: () => void }) {
  const [n, setN] = useState(100);
  const [minus, setMinus] = useState(false);
  const act = useAction();
  return (
    <Modal title="پیام هوش مصنوعی" onClose={onClose}>
      <div className="small sub">به بسته‌ی اضافه‌ی این کاربر اضافه (یا ازش کم) می‌شه و تا پایان اشتراکش معتبره.</div>
      <div className="chips">{[50, 100, 500, 1500].map((d) => <button key={d} className={'chip' + (n === d ? ' on' : '')} onClick={() => setN(d)}>{num(d)}</button>)}</div>
      <label className="row small"><input type="checkbox" checked={minus} onChange={(e) => setMinus(e.target.checked)} /> کم کن (به‌جای اضافه)</label>
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.aiGift(id, minus ? -n : n), 'ثبت شد')) onClose(); }}>{minus ? 'کم کن' : 'اضافه کن'}</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function SuspendModal({ id, onClose }: { id: string; onClose: () => void }) {
  const [reason, setReason] = useState('');
  const act = useAction();
  return (
    <Modal title="تعلیق حساب" onClose={onClose}>
      <div className="small sub">از همه‌ی دستگاه‌ها خارج می‌شه و تا وقتی معلقه نمی‌تونه وارد بشه. اشتراکش حذف نمی‌شه.</div>
      <label className="field">دلیل<input className="inp" value={reason} onChange={(e) => setReason(e.target.value)} /></label>
      <div className="row"><button className="btn danger" disabled={!reason.trim()} onClick={async () => { if (await act(() => api.suspend(id, reason.trim()), 'معلق شد')) onClose(); }}>تعلیق</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

import { useEffect, useMemo, useState } from 'react';
import { api, type UserFilter, type UserRow } from '../api';
import type { Admin, PlanId, PayMethod, GiftAudience, TimelineEvent } from '../api/types';
import { PLANS, METHODS, TX_KINDS, planOf, PLATFORMS, CHANNEL_NAMES } from '../api/config';
import { useQuery, useAction, toast } from '../lib/hooks';
import { exportXlsx } from '../lib/export';
import { openUser, copy } from '../lib/bus';
import { ctx, MoreButton, type MenuItem } from '../components/menu';
import { StatusPill, STATUS, Drawer, Modal, Skel, Icon } from '../components/ui';
import { toman, num, jdate, jtime, fa, ago, parseMoney, DAY } from '../lib/format';

const phone = (p: string) => fa(p.length === 11 ? `${p.slice(0, 4)} ${p.slice(4, 7)} ${p.slice(7)}` : p);
const SUGGESTED_TAGS = ['VIP', 'همکار', 'پرمشکل', 'تست', 'عمده‌فروش'];
const deviceLabel = (u: { platform?: string | null; modelName?: string | null }) => u.modelName || (u.platform ? PLATFORMS[u.platform] ?? u.platform : '');

type Modals = { kind: 'extend' | 'gift' | 'suspend' | 'ai' | 'message' | 'tags'; id: string } | null;

/** The right-click menu for one user (rows, the drawer, search results). */
export function userMenu(u: UserRow | (import('../api/types').User & { status?: string }), me: Admin, open: (m: Modals) => void, act: ReturnType<typeof useAction>): MenuItem[] {
  const canMoney = me.role === 'owner' || me.role === 'finance';
  const canManage = me.role !== 'marketing';
  return [
    { header: fa(u.phone) },
    { label: 'باز کردن پرونده', icon: <Icon.store />, onClick: () => openUser(u.id) },
    { label: 'کپی شماره', icon: <Icon.copy />, onClick: async () => { await copy(u.phone); toast('کپی شد'); } },
    { label: 'تماس', icon: <Icon.phone />, onClick: () => { location.href = 'tel:' + u.phone; } },
    '-',
    ...(canMoney ? [{ label: 'تمدید / ثبت پرداخت', icon: <Icon.wallet />, onClick: () => open({ kind: 'extend', id: u.id }) }] : []),
    ...(canManage ? [
      { label: 'هدیه‌ی روز رایگان', icon: <Icon.gift />, onClick: () => open({ kind: 'gift', id: u.id }) },
      { label: 'هدیه‌ی پیام هوش مصنوعی', icon: <Icon.ai />, onClick: () => open({ kind: 'ai', id: u.id }) },
    ] : []),
    ...(me.pages.includes('messages') ? [{ label: 'فرستادن پیام داخل برنامه', icon: <Icon.bell />, onClick: () => open({ kind: 'message', id: u.id }) }] : []),
    { label: 'برچسب‌ها', icon: <Icon.tag />, onClick: () => open({ kind: 'tags', id: u.id }) },
    ...(canManage ? [
      '-' as const,
      ...(me.role === 'owner' || me.role === 'support' ? [{ label: 'خروج از همه‌ی دستگاه‌ها', icon: <Icon.out />, onClick: () => confirm('از همه‌ی دستگاه‌هاش خارج بشه؟') && act(() => api.signOutUser(u.id), 'خارج شد') }] : []),
      u.suspended
        ? { label: 'رفع تعلیق', icon: <Icon.lock />, onClick: () => act(() => api.unsuspend(u.id), 'تعلیق برداشته شد') }
        : { label: 'تعلیق حساب', icon: <Icon.lock />, danger: true, onClick: () => open({ kind: 'suspend', id: u.id }) },
    ] : []),
  ];
}

export function UserModals({ m, onClose }: { m: Modals; onClose: () => void }) {
  const { data } = useQuery(() => (m ? api.user(m.id) : Promise.resolve(null)), [m?.id]);
  if (!m) return null;
  if (m.kind === 'extend') return data ? <ExtendModal id={m.id} cur={data.user.plan} onClose={onClose} /> : null;
  if (m.kind === 'gift') return <GiftModal id={m.id} onClose={onClose} />;
  if (m.kind === 'ai') return <AiModal id={m.id} onClose={onClose} />;
  if (m.kind === 'suspend') return <SuspendModal id={m.id} onClose={onClose} />;
  if (m.kind === 'message') return <MessageModal ids={[m.id]} onClose={onClose} />;
  if (m.kind === 'tags') return data ? <TagsModal id={m.id} tags={data.user.tags ?? []} onClose={onClose} /> : null;
  return null;
}

export default function Users({ me }: { me: Admin }) {
  const [f, setF] = useState<UserFilter>({ status: 'all', plan: 'all', mode: 'all', sort: 'new', page: 0, q: '' });
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [modal, setModal] = useState<Modals>(null);
  const [bulk, setBulk] = useState<'gift' | 'ai' | 'message' | 'tag' | 'giftAll' | null>(null);
  const { data, error } = useQuery(() => api.users(f), [JSON.stringify(f)]);
  const act = useAction();
  const set = (p: Partial<UserFilter>) => { setF({ ...f, page: 0, ...p }); };
  const c = data?.counts;
  const canManage = me.role !== 'marketing';
  const rows = data?.rows ?? [];
  const allOnPage = rows.length > 0 && rows.every((r) => picked.has(r.id));
  const toggle = (id: string) => setPicked((p) => { const n = new Set(p); n.has(id) ? n.delete(id) : n.add(id); return n; });
  const pickedRows = useMemo(() => (data?.all ?? []).filter((r) => picked.has(r.id)), [data, picked]);
  const xlsx = (list: UserRow[]) => exportXlsx('Inzo-Users', [{ name: 'کاربران', rows: list.map((r) => ({ موبایل: r.phone, پکیج: planOf(r.plan).name, وضعیت: STATUS[r.status][0], حالت: r.mode === 'personal' ? 'شخصی' : 'کسب‌وکار', 'تاریخ ثبت‌نام': jdate(r.createdAt), 'پایان اشتراک': jdate(r.subEnd), ...(data?.money ? { 'کل پرداخت': r.paid } : {}), 'هوش مصنوعی این ماه': r.aiUsed, 'آخرین فعالیت': r.lastSeen ? jdate(r.lastSeen) : '', دستگاه: r.platform ? PLATFORMS[r.platform] ?? r.platform : '', مدل: r.modelName ?? r.model ?? '', نسخه: r.appVersion ?? '', برچسب: (r.tags ?? []).join('، '), همکار: r.partner ?? '', 'دستگاه مشترک': r.sharedDevice || '', یادداشت: r.note ?? '' })) }]);

  return (
    <>
      <div className="top">
        <div><h1>کاربران و اشتراک‌ها</h1><div className="sub small">روی هر ردیف بزن تا پرونده باز بشه · کلیک راست (روی گوشی: نگه داشتن) برای همه‌ی کارها</div></div>
        <div className="row">
          <div className="row" style={{ position: 'relative' }}>
            <input className="inp" style={{ width: 260, paddingRight: 36 }} placeholder="شماره، یادداشت یا برچسب…" value={f.q} onChange={(e) => set({ q: e.target.value })} aria-label="جستجو" />
            <span className="mute" style={{ position: 'absolute', right: 10, top: 10, display: 'flex' }}><Icon.search /></span>
          </div>
          {canManage && <button className="btn" onClick={() => setBulk('giftAll')}><Icon.gift /> هدیه‌ی گروهی</button>}
          <button className="btn" disabled={!data} onClick={() => data && xlsx(data.all)}><Icon.down /> اکسل</button>
        </div>
      </div>

      {error && <div className="card bad">{error}</div>}

      <div className="chips">
        {([['all', 'همه'], ['active', 'اشتراک فعال'], ['expiring', 'تمدید نزدیک'], ['trial', 'دوره‌ی رایگان'], ['expired', 'منقضی'], ['suspended', 'معلق']] as const).map(([k, l]) => (
          <button key={k} className={'chip' + (f.status === k ? ' on' : '')} onClick={() => set({ status: k })}>{l} {c && <span className="n">{num(c[k])}</span>}</button>
        ))}
        {c && c.shared > 0 && <button className={'chip' + (f.shared ? ' on' : '')} onClick={() => set({ shared: !f.shared })}>⚠ دستگاه مشترک <span className="n">{num(c.shared)}</span></button>}
        {data && Object.entries(data.tags).sort((a, b) => b[1] - a[1]).map(([t, n]) => (
          <button key={t} className={'chip tagchip' + (f.tag === t ? ' on' : '')} onClick={() => set({ tag: f.tag === t ? undefined : t })}># {t} <span className="n">{num(n)}</span></button>
        ))}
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
          <table className="t users" style={{ minWidth: 900 }}>
            <thead><tr>
              <th className="ck"><input type="checkbox" aria-label="انتخاب همه‌ی این صفحه" checked={allOnPage} onChange={() => setPicked((p) => { const n = new Set(p); rows.forEach((r) => (allOnPage ? n.delete(r.id) : n.add(r.id))); return n; })} /></th>
              <th>کاربر</th><th>پکیج</th><th>وضعیت</th><th>پایان اشتراک</th><th className="n">هوش مصنوعی</th>{data?.money && <th className="n">کل پرداخت</th>}<th>آخرین فعالیت</th><th>ثبت‌نام</th><th />
            </tr></thead>
            <tbody>
              {!data && !error && <tr><td colSpan={10}><Skel h={300} /></td></tr>}
              {rows.map((r) => {
                const left = Math.ceil((r.subEnd - Date.now()) / DAY);
                const items = () => userMenu(r, me, setModal, act);
                return (
                  <tr key={r.id} className={'click' + (picked.has(r.id) ? ' sel' : '')} onClick={() => openUser(r.id)} {...ctx(items)}>
                    <td className="ck" onClick={(e) => e.stopPropagation()}><input type="checkbox" aria-label="انتخاب" checked={picked.has(r.id)} onChange={() => toggle(r.id)} /></td>
                    <td>
                      <div className="b ltr num" style={{ textAlign: 'right' }}>{phone(r.phone)}</div>
                      <div className="tiny sub">{r.mode === 'personal' ? 'شخصی' : 'کسب‌وکار'}{deviceLabel(r) ? ` · ${deviceLabel(r)}` : ''}{r.appVersion ? ` · ${fa(r.appVersion)}` : ''}{r.sharedDevice > 0 && <span className="warn b" title="این دستگاه با حساب‌های دیگه هم وارد شده"> · ⚠ دستگاه مشترک</span>}{r.note ? ` · ${r.note.slice(0, 30)}` : ''}</div>
                      {(r.tags ?? []).length > 0 && <div className="tagrow">{r.tags.map((t) => <span key={t} className="utag">{t}</span>)}</div>}
                    </td>
                    <td className="small">{planOf(r.plan).name}</td>
                    <td><StatusPill s={r.status} /></td>
                    <td className="num small">{jdate(r.subEnd)}<div className={'tiny ' + (left < 0 ? 'mute' : left <= 7 ? 'warn' : 'sub')}>{left < 0 ? `${fa(-left)} روز گذشته` : `${fa(left)} روز مونده`}</div></td>
                    <td className="n small"><span className={r.aiUsed >= r.aiQuota ? 'warn b' : ''}>{num(r.aiUsed)}</span><span className="mute"> / {num(r.aiQuota)}</span>{r.aiExtra > 0 && <div className="tiny sub">+{num(r.aiExtra)} بسته</div>}</td>
                    {data!.money && <td className="n b">{r.paid ? toman(r.paid) : <span className="mute">—</span>}</td>}
                    <td className="small sub">{r.lastSeen ? ago(r.lastSeen) : '—'}</td>
                    <td className="small sub">{ago(r.createdAt)}</td>
                    <td onClick={(e) => e.stopPropagation()}><MoreButton items={items} /></td>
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

      {picked.size > 0 && (
        <div className="bulkbar" role="toolbar" aria-label="کار گروهی">
          <b>{fa(picked.size)} نفر انتخاب شده</b>
          {data && data.total > picked.size && <button className="linkish" onClick={() => setPicked(new Set(data.all.map((r) => r.id)))}>انتخاب همه‌ی {fa(data.total)} نفر</button>}
          <span className="sp" />
          {canManage && <button className="btn sm" onClick={() => setBulk('gift')}><Icon.gift /> هدیه‌ی روز</button>}
          {canManage && <button className="btn sm" onClick={() => setBulk('ai')}><Icon.ai /> پیام هوش مصنوعی</button>}
          {me.pages.includes('messages') && <button className="btn sm" onClick={() => setBulk('message')}><Icon.bell /> پیام داخل برنامه</button>}
          <button className="btn sm" onClick={() => setBulk('tag')}><Icon.tag /> برچسب</button>
          <button className="btn sm" onClick={() => xlsx(pickedRows)}><Icon.down /> اکسل</button>
          <button className="btn ghost sm" onClick={() => setPicked(new Set())} aria-label="لغو انتخاب"><Icon.x /></button>
        </div>
      )}

      <UserModals m={modal} onClose={() => setModal(null)} />
      {bulk === 'giftAll' && <BulkGiftModal onClose={() => setBulk(null)} />}
      {bulk === 'gift' && <BulkGiftModal ids={[...picked]} onClose={() => setBulk(null)} />}
      {bulk === 'ai' && <BulkAiModal ids={[...picked]} onClose={() => setBulk(null)} />}
      {bulk === 'message' && <MessageModal ids={[...picked]} onClose={() => setBulk(null)} />}
      {bulk === 'tag' && <BulkTagModal ids={[...picked]} onClose={() => setBulk(null)} />}
    </>
  );
}

const APPS: [string, string][] = [['tg', 'تلگرام'], ['ig', 'اینستاگرام'], ['wa', 'واتس‌اپ'], ['bl', 'بله'], ['rb', 'روبیکا'], ['et', 'ایتا']];

/** Which apps this account may connect (turning one off hides its connect button in the app). */
function AppsAccess({ id, off }: { id: string; off: string[] }) {
  const [cur, setCur] = useState<string[]>(off);
  const act = useAction();
  const toggle = async (k: string) => {
    const before = cur;
    const next = cur.includes(k) ? cur.filter((x) => x !== k) : [...cur, k];
    setCur(next);
    const ok = await act(() => api.setAppsOff(id, next), next.includes(k) ? 'بسته شد' : 'باز شد');
    if (!ok) setCur(before);
  };
  return (
    <div className="card">
      <div className="cardhead"><h3>دسترسی به برنامه‌ها</h3><span className="tiny sub">خاموش = دکمه‌ی اتصالش تو برنامه‌ی این کاربر نیست</span></div>
      <div className="grid" style={{ gridTemplateColumns: 'repeat(3, 1fr)', gap: 8 }}>
        {APPS.map(([k, name]) => {
          const on = !cur.includes(k);
          return (
            <button key={k} className={'btn sm' + (on ? '' : ' danger')} onClick={() => toggle(k)} aria-pressed={on}>
              {on ? '✓ ' : '✕ '}{name}
            </button>
          );
        })}
      </div>
    </div>
  );
}

const ROLE_FA: Record<string, string> = { admin: 'مدیر', operator: 'اپراتور', accountant: 'حسابدار', stock: 'انباردار' };

function TeamCard({ id, canManage }: { id: string; canManage: boolean }) {
  const [d, setD] = useState<Awaited<ReturnType<typeof api.shopTeam>> | null>(null);
  const act = useAction();
  const load = () => api.shopTeam(id).then(setD).catch(() => setD({ list: [], max: 0 }));
  useEffect(() => { load(); }, [id]);
  return (
    <div className="card">
      <div className="cardhead"><h3>تیم فروشگاه</h3>{d && <span className="tiny sub">{fa(d.list.length)} از {fa(d.max)} نفر</span>}</div>
      {!d ? <div className="tiny sub">…</div> : d.list.length === 0 ? <div className="tiny sub">عضوی نداره</div> : d.list.map((m) => (
        <div key={m.id} className="row small" style={{ justifyContent: 'space-between', padding: '6px 0', borderTop: '1px solid var(--line, #eee)' }}>
          <span><b>{m.name}</b> <span className="tiny sub">· {ROLE_FA[m.role] ?? m.role} · <span className="ltr num">{m.phone ? phone(m.phone) : ''}</span> · {m.status === 'invited' ? 'دعوت‌شده' : `${fa(m.devices)} از ${fa(m.maxDevices)} دستگاه`}{m.lastSeenMs ? ' · ' + ago(m.lastSeenMs) : ''}</span></span>
          {canManage && <button className="btn sm" onClick={async () => { if (confirm(`«${m.name}» از تیم این فروشگاه حذف بشه؟`) && await act(() => api.teamRevoke(id, m.id), 'حذف شد')) load(); }}>حذف از تیم</button>}
        </div>
      ))}
    </div>
  );
}

function LegalHold({ id, on }: { id: string; on: boolean }) {
  const act = useAction();
  const flip = () => {
    if (!confirm(on ? 'حفظ قضایی این حساب برداشته بشه؟ بعدش اطلاعات طبق زمان‌بندی عادی پاک می‌شن.' : 'همه‌ی اطلاعات این حساب (نسخه‌ی رمزشده، سوابق ورود و تغییرات، سوابق تیم) فراتر از زمان عادی نگه داشته بشه؟ فقط با دستور قضایی.')) return;
    act(() => api.setLegalHold(id, !on), on ? 'برداشته شد' : 'فعال شد');
  };
  return (
    <div className="card">
      <div className="cardhead"><h3>حفظ داده برای دستور قضایی</h3><span className={'pill ' + (on ? 'p-warn' : 'p-mute')}>{on ? 'فعال' : 'خاموش'}</span></div>
      <div className="tiny sub">در حالت عادی: حذف‌ها ۱۵ روز، سوابق تغییر و ورود و تیم ۶ ماه، شماره‌ی حساب حذف‌شده ۶ ماه. محتوا رمزشده‌ست و Inzo نمی‌تونه بازش کنه.</div>
      <div className="row" style={{ marginTop: 8 }}><button className={'btn sm' + (on ? '' : ' pri')} onClick={flip}>{on ? 'برداشتن حفظ قضایی' : 'فعال کردن'}</button></div>
    </div>
  );
}

function AiCostCap({ id, cost, cap, own }: { id: string; cost: number; cap: number; own: number | null }) {
  const [v, setV] = useState<string>(own === null ? '' : String(own));
  const act = useAction();
  const save = (c: number | null) => act(() => api.setAiCap(id, c), 'ذخیره شد');
  return (
    <div className="card">
      <div className="cardhead"><h3>هزینه‌ی هوش مصنوعی این ماه</h3><span className="num b">{toman(cost)} ت{cap > 0 ? ` از ${toman(cap)}` : ''}</span></div>
      {cap > 0 && <div className="bar"><i style={{ width: Math.min(100, (cost / cap) * 100) + '%', background: cost >= cap ? 'var(--coral)' : 'var(--brand)' }} /></div>}
      <div className="row" style={{ marginTop: 8 }}>
        <input className="inp num" style={{ maxWidth: 180 }} placeholder="طبق پکیج" value={v ? toman(parseMoney(v)) : ''} onChange={(e) => setV(e.target.value)} />
        <button className="btn sm pri" onClick={() => save(v.trim() === '' ? null : parseMoney(v))}>ذخیره</button>
        <button className="btn sm" onClick={() => { setV(''); save(null); }}>طبق پکیج</button>
        <button className="btn sm" onClick={() => { setV('0'); save(0); }}>بدون سقف</button>
      </div>
      <div className="tiny sub" style={{ marginTop: 6 }}>{own === null ? 'الان سقف پکیجش اعمال می‌شه (از صفحه‌ی هوش مصنوعی).' : own === 0 ? 'برای این حساب سقفی نیست.' : 'سقف مخصوص همین حساب.'}</div>
    </div>
  );
}

function DeviceLimit({ id, cur, signedIn, def }: { id: string; cur: number | null; signedIn: number; def: number }) {
  const [v, setV] = useState<number>(cur ?? 0);
  const act = useAction();
  const [list, setList] = useState<Awaited<ReturnType<typeof api.devices>>['list'] | null>(null);
  const load = () => api.devices(id).then((r) => setList(r.list)).catch(() => setList([]));
  const drop = async (sid: string, name: string) => {
    if (!confirm(`«${name}» از این حساب خارج بشه؟ (بدون انتظار ۱۴ روزه)`)) return;
    if (await act(() => api.dropDevice(id, sid), 'خارج شد')) load();
  };
  const save = async (n: number) => {
    const before = v;
    setV(n);
    const ok = await act(() => api.setMaxDevices(id, n), 'ذخیره شد');
    if (!ok) setV(before);
  };
  return (
    <div className="card">
      <div className="cardhead"><h3>تعداد دستگاه</h3><span className="tiny sub">الان روی {fa(signedIn)} دستگاه وارد شده</span></div>
      <div className="chips">
        <button className={'btn sm' + (v === 0 ? ' pri' : '')} onClick={() => save(0)} aria-pressed={v === 0}>پیش‌فرض ({fa(def)})</button>
        {[1, 2, 3, 4, 5, 6, 8, 10].map((n) => <button key={n} className={'btn sm' + (v === n ? ' pri' : '')} onClick={() => save(n)} aria-pressed={v === n}>{fa(n)}</button>)}
      </div>
      <div className="tiny sub" style={{ marginTop: 6 }}>اگه دستگاه‌ها پر باشن، ورود دستگاه جدید بسته‌ست تا از یکی از دستگاه‌های قبلی خارج بشه. دستگاه جدید تا ۱۴ روز نمی‌تونه دستگاه‌های قدیمی‌تر رو خارج کنه؛ پشتیبانی از همین‌جا هر وقت بخواد می‌تونه.</div>
      <div style={{ marginTop: 10 }}>
        {list === null ? <button className="btn sm" onClick={load}>نمایش دستگاه‌ها</button> : list.length === 0 ? <div className="tiny sub">دستگاهی وارد نیست</div> : list.map((d) => (
          <div key={d.id} className="row small" style={{ justifyContent: 'space-between', padding: '6px 0', borderTop: '1px solid var(--line, #eee)' }}>
            <span><b>{d.name}</b> <span className="tiny sub">· ورود {jdate(d.since)} · آخرین استفاده {ago(d.lastSeen)}{d.version ? ' · نسخه‌ی ' + fa(d.version) : ''}</span></span>
            <button className="btn sm" onClick={() => drop(d.id, d.name)}>خروج</button>
          </div>
        ))}
      </div>
    </div>
  );
}

const TL_ICON: Record<TimelineEvent['kind'], string> = { signup: '✦', login: '📱', paid: '💳', checkout: '🛒', refund: '↩', ticket: '💬', seen: '👁', sms: '✉', team: '⚙' };

export function UserDrawer({ id, me, onClose }: { id: string; me: Admin; onClose: () => void }) {
  const { data } = useQuery(() => api.user(id), [id]);
  const { data: tl } = useQuery(() => api.timeline(id), [id]);
  const [modal, setModal] = useState<Modals>(null);
  const [note, setNote] = useState<string | null>(null);
  const [allTl, setAllTl] = useState(false);
  const act = useAction();
  const canMoney = me.role === 'owner' || me.role === 'finance';
  const canManage = me.role !== 'marketing';
  if (!data) return <Drawer onClose={onClose}><Skel h={500} /></Drawer>;
  const s = data.user;
  const q = s.aiQuota || 1;
  const items = () => userMenu(s as any, me, setModal, act);
  return (
    <Drawer onClose={onClose}>
      <div className="row"><button className="btn ghost sm" onClick={onClose} aria-label="بستن"><Icon.x /></button><span className="sp" /><StatusPill s={s.status} /><MoreButton items={items} /></div>
      <div className="card" {...ctx(items)}>
        <div className="row" style={{ gap: 12 }}>
          <div className="avatar" style={{ width: 52, height: 52, fontSize: 20 }}>{fa(s.phone.slice(-2))}</div>
          <div className="sp"><div className="xb ltr num" style={{ fontSize: 18, textAlign: 'right' }}>{phone(s.phone)}</div><div className="small sub">{s.mode === 'personal' ? 'حالت شخصی' : 'حالت کسب‌وکار'} · {fa(s.devices)} دستگاه وارد شده</div></div>
        </div>
        <div className="tagrow" style={{ marginTop: 10 }}>
          {(s.tags ?? []).map((t) => <span key={t} className="utag">{t}</span>)}
          <button className="utag add" onClick={() => setModal({ kind: 'tags', id })}>{(s.tags ?? []).length ? 'ویرایش برچسب' : '+ برچسب'}</button>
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
            {canMoney && <button className="btn pri" onClick={() => setModal({ kind: 'extend', id })}>تمدید / ثبت پرداخت</button>}
            <button className="btn" onClick={() => setModal({ kind: 'gift', id })}>هدیه‌ی روز</button>
            <button className="btn" onClick={() => setModal({ kind: 'ai', id })}>پیام هوش مصنوعی</button>
            {me.pages.includes('messages') && <button className="btn" onClick={() => setModal({ kind: 'message', id })}>پیام داخل برنامه</button>}
            {s.suspended
              ? <button className="btn" onClick={() => act(() => api.unsuspend(id), 'تعلیق برداشته شد')}>رفع تعلیق</button>
              : <button className="btn danger" onClick={() => setModal({ kind: 'suspend', id })}>تعلیق</button>}
          </div>
        )}
      </div>

      {canManage && <AppsAccess id={id} off={s.appsOff ?? []} />}
      {canManage && <DeviceLimit id={id} cur={s.maxDevices ?? null} signedIn={s.devices} def={data.maxDevicesDefault ?? 3} />}
      {s.memberOf && <div className="card small">عضو تیم فروشگاه <b className="ltr num">{phone(s.memberOf)}</b> · با اشتراک و اطلاعات همون فروشگاه کار می‌کنه.</div>}
      {(s.teamSize ?? 0) > 0 && <TeamCard id={id} canManage={canManage} />}
      {me.role === 'owner' && <AiCostCap id={id} cost={s.aiCost ?? 0} cap={s.aiCap ?? 0} own={s.aiCapOwn ?? null} />}
      {me.role === 'owner' && <LegalHold id={id} on={!!s.legalHold} />}
      {s.syncOff && <div className="card small sub">این کاربر همگام‌سازی رو از «حریم خصوصی» خاموش کرده و نسخه‌ی روی سرور رو پاک کرده.</div>}

      <div className="card">
        <h3 style={{ marginBottom: 8 }}>دستگاه و استفاده</h3>
        <div className="grid" style={{ gridTemplateColumns: '1fr 1fr', gap: 8 }}>
          <div className="stat"><div className="k">دستگاه</div><div className="v small">{s.modelName || (s.platform ? PLATFORMS[s.platform] ?? s.platform : '—')}{s.model && s.modelName !== s.model && <div className="tiny mute ltr" style={{ textAlign: 'right' }}>{s.model}</div>}</div></div>
          <div className="stat"><div className="k">نسخه‌ی برنامه</div><div className="v small ltr" style={{ textAlign: 'right' }}>{s.appVersion ? fa(s.appVersion) : '—'}{s.platform && <span className="tiny sub"> · {PLATFORMS[s.platform] ?? s.platform}</span>}</div></div>
          {s.partner && <div className="stat" style={{ gridColumn: 'span 2' }}><div className="k">از طرف همکار</div><div className="v small">{s.partner}</div></div>}
        </div>
        {s.usage ? (
          <>
            {s.usage.channels.length > 0 && <div className="chips" style={{ marginTop: 10 }}>{s.usage.channels.map((c) => <span key={c} className="pill p-brand">{CHANNEL_NAMES[c] ?? c}</span>)}</div>}
            <div className="grid" style={{ gridTemplateColumns: 'repeat(3, 1fr)', gap: 8, marginTop: 10 }}>
              {([['گفتگو', s.usage.chats], ['پیام دریافتی', s.usage.msgs_in], ['پیام ارسالی', s.usage.msgs_out], ['پاسخ خودکار', s.usage.auto_replies], ['پاسخ هوش مصنوعی', s.usage.ai_replies], ['سفارش', s.usage.orders]] as const).map(([k, v]) => <div key={k} className="stat"><div className="k">{k}</div><div className="v num">{num(v)}</div></div>)}
            </div>
            <div className="tiny sub" style={{ marginTop: 6 }}>آمار {s.usage.day ? jdate(new Date(s.usage.day + 'T12:00:00').getTime()) : 'آخرین روز فعالیت'}</div>
          </>
        ) : <div className="tiny sub" style={{ marginTop: 8 }}>هنوز آماری از برنامه نرسیده.</div>}
      </div>

      <div className="card">
        <div className="cardhead"><h3>یادداشت داخلی</h3>{note === null && canManage && <button className="btn sm ghost" onClick={() => setNote(s.note ?? '')}>ویرایش</button>}</div>
        {note === null ? <div className="small">{s.note || <span className="mute">یادداشتی نیست.</span>}</div> : (
          <div className="col"><textarea className="inp" value={note} onChange={(e) => setNote(e.target.value)} /><div className="row"><button className="btn sm pri" onClick={async () => { const old = s.note ?? ''; await act(() => api.setNote(id, note), 'ذخیره شد', () => api.setNote(id, old)); setNote(null); }}>ذخیره</button><button className="btn sm" onClick={() => setNote(null)}>انصراف</button></div></div>
        )}
      </div>

      <div className="card">
        <div className="cardhead"><h3>خط زمانی</h3>{tl && <span className="tiny sub">{fa(tl.length)} رویداد</span>}</div>
        {!tl ? <Skel h={120} /> : tl.length === 0 ? <div className="small mute">هنوز اتفاقی ثبت نشده.</div> : (
          <div className="timeline">
            {(allTl ? tl : tl.slice(0, 12)).map((e, i) => (
              <div key={i} className={'ev k-' + e.kind}>
                <span className="dot">{TL_ICON[e.kind]}</span>
                <div className="sp" style={{ minWidth: 0 }}>
                  <div className="small"><b>{e.text}</b>{e.by && <span className="sub"> · {e.by}</span>}</div>
                  {e.detail && <div className="tiny sub">{fa(e.detail)}</div>}
                </div>
                <span className="tiny mute num" title={`${jdate(e.at)} ${jtime(e.at)}`}>{jdate(e.at)}<br />{jtime(e.at)}</span>
              </div>
            ))}
            {tl.length > 12 && !allTl && <button className="btn ghost sm" onClick={() => setAllTl(true)}>همه‌ی {fa(tl.length)} رویداد</button>}
          </div>
        )}
      </div>

      {data.money && data.txs.length > 0 && (
        <div className="card">
          <h3 style={{ marginBottom: 6 }}>پرداخت‌ها</h3>
          {data.txs.map((t) => (
            <div key={t.id} className="list-item small" {...ctx(() => [{ label: 'کپی کد پیگیری', icon: <Icon.copy />, disabled: !t.ref, onClick: async () => { await copy(t.ref ?? ''); toast('کپی شد'); } }])}>
              <span className={'pill ' + (t.kind === 'refund' ? 'p-warn' : 'p-good')}>{TX_KINDS[t.kind]}</span>
              <span className="sp">{planOf(t.plan!).name} · {t.method && METHODS[t.method]?.name}{t.coupon && <span className="pill p-brand" style={{ marginInlineStart: 6 }}>{t.coupon}</span>}<div className="tiny sub num">{jdate(t.at)}{t.ref && ` · ${fa(t.ref)}`}{t.by && ` · ${t.by}`}</div></span>
              <span className={'b num ' + (t.kind === 'refund' ? 'bad' : '')}>{t.kind === 'refund' ? '−' : ''}{toman(t.amount)}</span>
            </div>
          ))}
        </div>
      )}

      <UserModals m={modal} onClose={() => setModal(null)} />
    </Drawer>
  );
}

const AUD_LABEL: Record<Exclude<GiftAudience, 'ids'>, string> = { all: 'همه‌ی کاربرها', paid: 'اشتراک فعال', trial: 'دوره‌ی رایگان', expired: 'منقضی‌شده‌ها' };

/** Gift days to a group, everyone, or the selected people — with the exact count before saving. */
function BulkGiftModal({ ids, onClose }: { ids?: string[]; onClose: () => void }) {
  const [aud, setAud] = useState<GiftAudience>(ids ? 'ids' : 'all');
  const [platform, setPlatform] = useState('');
  const [days, setDays] = useState(3);
  const [reason, setReason] = useState('');
  const [notify, setNotify] = useState(true);
  const [msg, setMsg] = useState({ title: '🎁 هدیه از Inzo', body: '' });
  const { data: count } = useQuery(() => api.giftBulk({ audience: aud, platform, ids, dry: true }).then((r) => r.count), [aud, platform]);
  const act = useAction();
  const body = msg.body || `${fa(days)} روز به اشتراکت اضافه شد. ممنون که با Inzo هستی 💜`;
  return (
    <Modal title={ids ? `هدیه‌ی روز به ${fa(ids.length)} نفر` : 'هدیه‌ی گروهی روز رایگان'} onClose={onClose}>
      {!ids && (
        <>
          <div className="small sub">به کی؟</div>
          <div className="chips">{(Object.keys(AUD_LABEL) as (keyof typeof AUD_LABEL)[]).map((k) => <button key={k} className={'chip' + (aud === k ? ' on' : '')} onClick={() => setAud(k)}>{AUD_LABEL[k]}</button>)}</div>
          <div className="chips"><button className={'chip' + (!platform ? ' on' : '')} onClick={() => setPlatform('')}>همه‌ی دستگاه‌ها</button>{Object.entries(PLATFORMS).map(([k, l]) => <button key={k} className={'chip' + (platform === k ? ' on' : '')} onClick={() => setPlatform(k)}>{l}</button>)}</div>
        </>
      )}
      <div className="small sub">چند روز؟</div>
      <div className="chips">{[1, 3, 7, 15, 30].map((d) => <button key={d} className={'chip' + (days === d ? ' on' : '')} onClick={() => setDays(d)}>{fa(d)} روز</button>)}</div>
      <label className="field">دلیل (در گزارش تغییرات می‌مونه)<input className="inp" value={reason} onChange={(e) => setReason(e.target.value)} placeholder="مثلاً: جبران قطعی سرور" /></label>
      <label className="row small"><input type="checkbox" checked={notify} onChange={(e) => setNotify(e.target.checked)} /> یه پیام هم توی برنامه براشون بیاد</label>
      {notify && (
        <div className="col" style={{ gap: 6 }}>
          <input className="inp" value={msg.title} onChange={(e) => setMsg({ ...msg, title: e.target.value })} aria-label="عنوان پیام" />
          <textarea className="inp" rows={2} value={msg.body} placeholder={body} onChange={(e) => setMsg({ ...msg, body: e.target.value })} aria-label="متن پیام" />
        </div>
      )}
      <div className="note-box">{count === null ? 'در حال شمردن…' : count === 0 ? 'کسی با این شرایط نیست.' : <>به <b>{fa(count)} نفر</b> {fa(days)} روز اضافه می‌شه. کاربرهای معلق جزوش نیستن.</>}</div>
      <div className="row">
        <button className="btn pri" disabled={!reason.trim() || !count} onClick={async () => {
          if (count && count > 50 && !confirm(`${count} نفر هدیه می‌گیرن. مطمئنی؟`)) return;
          if (await act(() => api.giftBulk({ audience: aud, platform, ids, days, reason: reason.trim(), ...(notify ? { msgTitle: msg.title, msgBody: body } : {}) }), `به ${fa(count ?? 0)} نفر ${fa(days)} روز هدیه داده شد`)) onClose();
        }}>هدیه بده</button>
        <button className="btn" onClick={onClose}>انصراف</button>
      </div>
    </Modal>
  );
}

function BulkAiModal({ ids, onClose }: { ids: string[]; onClose: () => void }) {
  const [n, setN] = useState(100);
  const act = useAction();
  return (
    <Modal title={`پیام هوش مصنوعی برای ${fa(ids.length)} نفر`} onClose={onClose}>
      <div className="small sub">به بسته‌ی اضافه‌ی هر کدوم اضافه می‌شه و تا پایان اشتراکشون معتبره.</div>
      <div className="chips">{[50, 100, 500, 1500].map((d) => <button key={d} className={'chip' + (n === d ? ' on' : '')} onClick={() => setN(d)}>{num(d)}</button>)}</div>
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.aiGiftBulk(ids, n), 'ثبت شد')) onClose(); }}>اضافه کن</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

function BulkTagModal({ ids, onClose }: { ids: string[]; onClose: () => void }) {
  const [tag, setTag] = useState('');
  const act = useAction();
  return (
    <Modal title={`برچسب برای ${fa(ids.length)} نفر`} onClose={onClose}>
      <input className="inp" value={tag} onChange={(e) => setTag(e.target.value)} placeholder="مثلاً VIP" autoFocus />
      <div className="chips">{SUGGESTED_TAGS.map((t) => <button key={t} className={'chip' + (tag === t ? ' on' : '')} onClick={() => setTag(t)}>{t}</button>)}</div>
      <div className="row">
        <button className="btn pri" disabled={!tag.trim()} onClick={async () => { const t = tag.trim(); if (await act(() => api.tagBulk(ids, t), 'برچسب زده شد', () => api.tagBulk(ids, t, true))) onClose(); }}>بزن</button>
        <button className="btn" disabled={!tag.trim()} onClick={async () => { if (await act(() => api.tagBulk(ids, tag.trim(), true), 'برچسب برداشته شد')) onClose(); }}>بردار</button>
        <button className="btn ghost" onClick={onClose}>انصراف</button>
      </div>
    </Modal>
  );
}

function TagsModal({ id, tags, onClose }: { id: string; tags: string[]; onClose: () => void }) {
  const [list, setList] = useState<string[]>(tags);
  const [v, setV] = useState('');
  const act = useAction();
  const add = (t: string) => { t = t.trim(); if (t && !list.includes(t) && list.length < 8) setList([...list, t]); setV(''); };
  return (
    <Modal title="برچسب‌ها" onClose={onClose}>
      <div className="tagrow">{list.map((t) => <button key={t} className="utag" onClick={() => setList(list.filter((x) => x !== t))} title="حذف">{t} ✕</button>)}{!list.length && <span className="small mute">برچسبی نداره</span>}</div>
      <form className="row" onSubmit={(e) => { e.preventDefault(); add(v); }}><input className="inp sp" value={v} onChange={(e) => setV(e.target.value)} placeholder="برچسب جدید و Enter" autoFocus /><button className="btn" type="submit">افزودن</button></form>
      <div className="chips">{SUGGESTED_TAGS.filter((t) => !list.includes(t)).map((t) => <button key={t} className="chip" onClick={() => add(t)}>+ {t}</button>)}</div>
      <div className="row"><button className="btn pri" onClick={async () => { if (await act(() => api.setTags(id, list), 'ذخیره شد', () => api.setTags(id, tags))) onClose(); }}>ذخیره</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
  );
}

/** An in-app message to one person or to the selected people. */
function MessageModal({ ids, onClose }: { ids: string[]; onClose: () => void }) {
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [link, setLink] = useState('');
  const act = useAction();
  return (
    <Modal title={ids.length === 1 ? 'پیام داخل برنامه به این کاربر' : `پیام داخل برنامه به ${fa(ids.length)} نفر`} onClose={onClose}>
      <label className="field">عنوان<input className="inp" value={title} onChange={(e) => setTitle(e.target.value)} autoFocus /></label>
      <label className="field">متن<textarea className="inp" rows={4} value={body} onChange={(e) => setBody(e.target.value)} /></label>
      <label className="field">لینک (اختیاری)<input className="inp ltr" value={link} onChange={(e) => setLink(e.target.value)} placeholder="https://…" /></label>
      <div className="tiny sub">دفعه‌ی بعد که برنامه رو باز کنن می‌بینن. توی «پیام‌ها و یادآورها» هم ثبت می‌شه.</div>
      <div className="row"><button className="btn pri" disabled={!title.trim() || !body.trim()} onClick={async () => {
        const m = ids.length === 1 ? { audience: 'user' as const, userId: ids[0] } : { audience: 'ids' as const, ids };
        if (await act(() => api.saveMessage({ title: title.trim(), body: body.trim(), link: link.trim() || undefined, ...m }), 'فرستاده شد')) onClose();
      }}>بفرست</button><button className="btn" onClick={onClose}>انصراف</button></div>
    </Modal>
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
